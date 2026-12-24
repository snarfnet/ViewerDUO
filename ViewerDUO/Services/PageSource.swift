import Foundation
import UIKit
import PDFKit
import ImageIO

/// A book opened for reading. All rendering methods are called off the main thread on a serial queue,
/// so implementations do not need their own locking as long as they keep state private.
protocol PageSource: AnyObject {
    var pageCount: Int { get }
    var chapters: [Chapter] { get }
    /// Height divided by width of a page.
    var aspect: CGFloat { get }
    var isReflowable: Bool { get }
    var supportsSearch: Bool { get }

    /// Reflowable sources lay their text out for the given page size and style. Others ignore this.
    func prepare(pageSize: CGSize, style: TextStyle)
    /// Renders one page into a bitmap of `size` points at `scale`. Returns nil for out-of-range pages.
    func render(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage?
    /// Character offset of the first character on `page` (reflowable only; 0 otherwise).
    func offset(forPage page: Int) -> Int
    /// Page containing character `offset` (reflowable only; `offset` is treated as a page index otherwise).
    func page(forOffset offset: Int) -> Int
    func search(_ query: String) -> [SearchHit]
    /// Whether `text(forPage:)` can return words to read aloud.
    var supportsSpeech: Bool { get }
    /// The words printed on `page`, for reading aloud. Nil when the page has no text layer.
    func text(forPage page: Int) -> String?
    /// Where every character of the page sits on paper of this size; nil for a page without words.
    func textMap(page: Int, size: CGSize, style: TextStyle) -> PageTextMap?
    /// Looks at the pages for an empty border to cut off. Slow the first time; call it on the render queue.
    func measureMargins()
    /// Height divided by width of the part of a page that is shown with this style.
    func aspect(for style: TextStyle) -> CGFloat
}

extension PageSource {
    func offset(forPage page: Int) -> Int { page }
    func page(forOffset offset: Int) -> Int { offset }
    func prepare(pageSize: CGSize, style: TextStyle) {}
    func search(_ query: String) -> [SearchHit] { [] }
    var supportsSearch: Bool { false }
    var supportsSpeech: Bool { false }
    func text(forPage page: Int) -> String? { nil }
    func textMap(page: Int, size: CGSize, style: TextStyle) -> PageTextMap? { nil }
    func measureMargins() {}
    func aspect(for style: TextStyle) -> CGFloat { aspect }
}

enum PageRasterizer {
    /// Draws `image` fitted inside a page of `size` on top of the paper colour, showing only its `crop` part.
    static func fitted(image: CGImage?, size: CGSize, scale: CGFloat, paper: UIColor, crop: CGRect = PageFit.whole) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let out = renderer.image { ctx in
            paper.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            guard let image, image.width > 0, image.height > 0 else { return }
            let fit = PageFit(content: CGSize(width: image.width, height: image.height), crop: crop, paper: size)
            ctx.cgContext.interpolationQuality = .high
            if crop != PageFit.whole { ctx.cgContext.clip(to: fit.visible) }
            UIImage(cgImage: image).draw(in: fit.full)
        }
        return out.cgImage
    }

    /// The picture in shades of grey, small enough to look at every pixel.
    static func gray(_ image: CGImage, longSide: Int = 260) -> (pixels: [UInt8], width: Int, height: Int)? {
        let k = CGFloat(longSide) / CGFloat(max(1, max(image.width, image.height)))
        let w = max(1, Int(CGFloat(image.width) * k)), h = max(1, Int(CGFloat(image.height) * k))
        var pixels = [UInt8](repeating: 255, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? (pixels, w, h) : nil
    }

    /// Up to `limit` pages spread over a book, without the covers.
    static func samplePages(of count: Int, limit: Int = 14) -> [Int] {
        guard count > 2 else { return Array(0..<max(0, count)) }
        let first = 1, last = count - 2
        let n = min(limit, last - first + 1)
        guard n > 1 else { return [first] }
        return (0..<n).map { first + $0 * (last - first) / (n - 1) }
    }
}

// MARK: - PDF

final class PDFSource: PageSource {
    private let doc: PDFDocument
    let pageCount: Int
    let chapters: [Chapter]
    let aspect: CGFloat
    var isReflowable: Bool { false }
    var supportsSearch: Bool { true }
    var supportsSpeech: Bool { true }

    init?(url: URL) {
        guard let d = PDFDocument(url: url), d.pageCount > 0 else { return nil }
        doc = d
        pageCount = d.pageCount
        if let p = d.page(at: 0) {
            let b = p.bounds(for: .cropBox)
            let rotated = (p.rotation % 180) != 0
            let w = rotated ? b.height : b.width
            let h = rotated ? b.width : b.height
            aspect = (w > 0 && h > 0) ? h / w : 1.414
        } else {
            aspect = 1.414
        }
        chapters = Self.outline(d)
    }

    private static func outline(_ doc: PDFDocument) -> [Chapter] {
        guard let root = doc.outlineRoot else { return [] }
        var out: [Chapter] = []
        func walk(_ n: PDFOutline, depth: Int) {
            for i in 0..<n.numberOfChildren {
                guard let c = n.child(at: i) else { continue }
                if let pg = c.destination?.page, let label = c.label, !label.isEmpty {
                    // index(for:) answers NSNotFound for a page outside this document; "page + 1" on that would trap.
                    let idx = doc.index(for: pg)
                    if idx >= 0, idx < doc.pageCount { out.append(Chapter(title: label, page: idx, depth: depth)) }
                }
                if depth < 2 { walk(c, depth: depth + 1) }
            }
        }
        walk(root, depth: 0)
        return out
    }

    func render(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? {
        guard page >= 0, page < pageCount, let p = doc.page(at: page) else { return nil }
        let px = CGSize(width: size.width * scale, height: size.height * scale)
        let crop = style.trimMargins ? self.crop : PageFit.whole
        // A cut page is shown larger, so it has to be drawn larger too.
        let k = 1 / max(0.5, min(crop.width, crop.height))
        let thumb = p.thumbnail(of: CGSize(width: px.width * k, height: px.height * k), for: .cropBox)
        // PDF pages are white by design; only the letterbox picks up the paper colour.
        let paper = style.paper.isDark ? UIColor(white: 0.16, alpha: 1) : style.paper.background
        return PageRasterizer.fitted(image: thumb.cgImage, size: size, scale: scale, paper: paper, crop: crop)
    }

    // MARK: Margins

    /// Written on the render queue, read on the main thread when the page shape is worked out.
    private let cropLock = NSLock()
    private var measuredCrop: CGRect?
    private var crop: CGRect {
        cropLock.lock(); defer { cropLock.unlock() }
        return measuredCrop ?? PageFit.whole
    }

    func measureMargins() {
        cropLock.lock()
        let done = measuredCrop != nil
        cropLock.unlock()
        guard !done else { return }
        var boxes: [CGRect] = []
        for i in PageRasterizer.samplePages(of: pageCount) {
            autoreleasepool {
                guard let image = doc.page(at: i)?.thumbnail(of: CGSize(width: 300, height: 300), for: .cropBox).cgImage,
                      let g = PageRasterizer.gray(image),
                      let box = MarginFinder.content(gray: g.pixels, width: g.width, height: g.height) else { return }
                boxes.append(box)
            }
        }
        let common = MarginFinder.common(boxes)
        cropLock.lock()
        measuredCrop = common
        cropLock.unlock()
    }

    func aspect(for style: TextStyle) -> CGFloat {
        guard style.trimMargins else { return aspect }
        let c = crop
        return aspect * c.height / c.width
    }

    // MARK: Words

    func textMap(page index: Int, size: CGSize, style: TextStyle) -> PageTextMap? {
        guard index >= 0, index < pageCount, let p = doc.page(at: index), let text = p.string else { return nil }
        let count = min((text as NSString).length, p.numberOfCharacters)
        guard count > 0, count < 60_000, let all = p.selection(for: NSRange(location: 0, length: count)) else { return nil }
        let box = p.bounds(for: .cropBox)
        let turned = (p.rotation % 180) != 0
        let fit = PageFit(content: turned ? CGSize(width: box.height, height: box.width) : box.size,
                          crop: style.trimMargins ? crop : PageFit.whole, paper: size)
        func onPaper(_ r: CGRect) -> CGRect { fit.place(PageFit.shown(r, box: box, rotation: p.rotation)) }
        var lines: [PageTextMap.Line] = []
        for selection in all.selectionsByLine() {
            let whole = onPaper(selection.bounds(for: p))
            for k in 0..<selection.numberOfTextRanges(on: p) {
                let r = selection.range(at: k, on: p)
                guard r.location != NSNotFound, r.length > 0, r.location + r.length <= count else { continue }
                var edges: [CGFloat] = []
                edges.reserveCapacity(r.length + 1)
                var low = CGFloat.greatestFiniteMagnitude, high = -CGFloat.greatestFiniteMagnitude
                var end = whole.minX
                for i in r.location..<(r.location + r.length) {
                    let b = p.characterBounds(at: i)
                    guard b.width > 0, b.height > 0 else { edges.append(end); continue }
                    let c = onPaper(b)
                    low = min(low, c.minX)
                    high = max(high, c.maxX)
                    edges.append(max(edges.last ?? c.minX, c.minX))
                    end = max(end, c.maxX)
                }
                edges.append(max(edges.last ?? end, end))
                // PDFKit sometimes counts line breaks differently for boxes than for text; the boxes then belong to
                // another line. Spreading the characters evenly over the line is close enough in that case.
                if low < whole.minX - 6 || high > whole.maxX + 6 || high <= low {
                    edges = (0...r.length).map { whole.minX + whole.width * CGFloat($0) / CGFloat(r.length) }
                }
                lines.append(.init(range: r, rect: whole, edges: edges))
            }
        }
        return PageTextMap(page: index, vertical: false, text: (text as NSString).substring(to: count), base: 0, lines: lines)
    }

    func search(_ query: String) -> [SearchHit] {
        let sels = doc.findString(query, withOptions: [.caseInsensitive, .diacriticInsensitive])
        var hits: [SearchHit] = []
        var seen: [Int: Int] = [:]
        for s in sels.prefix(400) {
            guard let pg = s.pages.first else { continue }
            let idx = doc.index(for: pg)
            guard idx >= 0, idx < pageCount else { continue }
            if seen[idx, default: 0] >= 3 { continue }
            seen[idx, default: 0] += 1
            let ext = s.copy() as? PDFSelection
            ext?.extend(atStart: 30)
            ext?.extend(atEnd: 40)
            let snippet = (ext?.string ?? s.string ?? "").replacingOccurrences(of: "\n", with: " ")
            let range = s.numberOfTextRanges(on: pg) > 0 ? s.range(at: 0, on: pg) : nil
            hits.append(SearchHit(page: idx, snippet: snippet.trimmingCharacters(in: .whitespaces),
                                  range: range.flatMap { $0.location == NSNotFound ? nil : $0 }))
        }
        return hits
    }

    func text(forPage page: Int) -> String? {
        guard page >= 0, page < pageCount else { return nil }
        return doc.page(at: page)?.string
    }
}

// MARK: - Image archives (ZIP / RAR)

final class ImageSource: PageSource {
    private let urls: [URL]
    let pageCount: Int
    let chapters: [Chapter]
    let aspect: CGFloat
    var isReflowable: Bool { false }

    init(urls: [URL], chapters: [Chapter] = []) {
        self.urls = urls
        self.chapters = chapters
        pageCount = urls.count
        var a: CGFloat = 1.42
        if let first = urls.first, let src = CGImageSourceCreateWithURL(first as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
           w > 0, h > 0 {
            a = h / w
        }
        aspect = min(max(a, 0.6), 2.2)
    }

    func render(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? {
        guard page >= 0, page < pageCount else { return nil }
        let crop = style.trimMargins ? self.crop : PageFit.whole
        let maxPx = max(size.width, size.height) * scale / max(0.5, min(crop.width, crop.height))
        let img = ImageLoader.downsampled(urls[page], maxPixel: maxPx)
        let paper = style.paper.isDark ? UIColor(white: 0.12, alpha: 1) : style.paper.background
        return PageRasterizer.fitted(image: img?.cgImage, size: size, scale: scale, paper: paper, crop: crop)
    }

    private let cropLock = NSLock()
    private var measuredCrop: CGRect?
    private var crop: CGRect {
        cropLock.lock(); defer { cropLock.unlock() }
        return measuredCrop ?? PageFit.whole
    }

    func measureMargins() {
        cropLock.lock()
        let done = measuredCrop != nil
        cropLock.unlock()
        guard !done else { return }
        var boxes: [CGRect] = []
        for i in PageRasterizer.samplePages(of: pageCount) {
            autoreleasepool {
                guard let image = ImageLoader.downsampled(urls[i], maxPixel: 320)?.cgImage, let g = PageRasterizer.gray(image),
                      let box = MarginFinder.content(gray: g.pixels, width: g.width, height: g.height) else { return }
                boxes.append(box)
            }
        }
        let common = MarginFinder.common(boxes)
        cropLock.lock()
        measuredCrop = common
        cropLock.unlock()
    }

    func aspect(for style: TextStyle) -> CGFloat {
        guard style.trimMargins else { return aspect }
        let c = crop
        return min(max(aspect * c.height / c.width, 0.6), 2.4)
    }
}
