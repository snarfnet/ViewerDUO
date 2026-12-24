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
    /// Light letters on dark paper: markers have to glow there instead of soaking in.
    func isDark(page: Int, style: TextStyle) -> Bool
    /// The undivided picture this page is one half of, `size` being one page of it; nil for all other pages.
    func undivided(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage?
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
    func isDark(page: Int, style: TextStyle) -> Bool { isReflowable && style.paper.isDark }
    func undivided(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? { nil }
}

/// What the chosen paper does to pages that bring a colour of their own: scans, comics and PDFs.
enum PageTone {
    case asIs
    /// White takes the colour of the paper and everything else darkens with it, as if printed on it.
    case paper(UIColor)
    /// Light print on dark paper. Colours keep their hue.
    case negative(paper: UIColor, ink: UIColor)

    init(style: TextStyle, words: Bool) {
        if !style.tintsPictures {
            self = .asIs
        } else if !style.paper.isDark {
            self = .paper(style.paper.background)
        } else if words {
            self = .negative(paper: style.paper.background, ink: style.paper.text)
        } else {
            // A drawing turned into its negative is no longer the same drawing; at night it is only dimmed.
            self = .paper(style.paper.text)
        }
    }
}

private extension UIColor {
    /// What is left of each channel once the other colour has been taken away.
    func less(_ other: UIColor) -> UIColor {
        var a: (CGFloat, CGFloat, CGFloat) = (0, 0, 0), b: (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        getRed(&a.0, green: &a.1, blue: &a.2, alpha: nil)
        other.getRed(&b.0, green: &b.1, blue: &b.2, alpha: nil)
        return UIColor(red: max(0, a.0 - b.0), green: max(0, a.1 - b.1), blue: max(0, a.2 - b.2), alpha: 1)
    }
}

enum PageRasterizer {
    /// Draws `image` fitted inside a page of `size` on top of the paper colour, showing only its `crop` part.
    /// `lean` 0 keeps the picture at the left edge of the paper, 1 at the right one.
    static func fitted(image: CGImage?, size: CGSize, scale: CGFloat, paper: UIColor, crop: CGRect = PageFit.whole, lean: CGFloat = 0.5,
                       tone: PageTone = .asIs) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let out = renderer.image { ctx in
            let cg = ctx.cgContext, page = CGRect(origin: .zero, size: size)
            paper.setFill()
            ctx.fill(page)
            cg.interpolationQuality = .high
            func draw(_ mode: CGBlendMode) {
                guard let image, image.width > 0, image.height > 0 else { return }
                let fit = PageFit(content: CGSize(width: image.width, height: image.height), crop: crop, paper: size, lean: lean)
                cg.saveGState()
                if crop != PageFit.whole { cg.clip(to: fit.visible) }
                UIImage(cgImage: image).draw(in: fit.full, blendMode: mode, alpha: 1)
                cg.restoreGState()
            }
            // The tone goes over the whole sheet, so no seam shows where a page ends and bare paper begins.
            func wash(_ color: UIColor, _ mode: CGBlendMode) {
                cg.setBlendMode(mode)
                cg.setFillColor(color.cgColor)
                cg.fill(page)
            }
            draw(.normal)
            switch tone {
            case .asIs:
                break
            case .paper(let color):
                wash(color, .multiply)
            case .negative(let dark, let ink):
                wash(.white, .difference)
                // That turned every colour into its opposite. Drawn once more for the hue alone, red is red again.
                draw(.hue)
                // Black, which was white, becomes the paper; white, which was black, becomes the ink.
                wash(ink.less(dark), .multiply)
                wash(dark, .plusLighter)
            }
        }
        return out.cgImage
    }

    /// The colour around a page that does not fill the paper, before the tone is laid over everything.
    static func surround(_ tone: PageTone, style: TextStyle, dark: CGFloat) -> UIColor {
        switch tone {
        case .negative: return .white
        case .paper where !style.paper.isDark: return .white
        case .paper, .asIs: return style.paper.isDark ? UIColor(white: dark, alpha: 1) : style.paper.background
        }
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
        let tone = PageTone(style: style, words: hasWords(p))
        return PageRasterizer.fitted(image: thumb.cgImage, size: size, scale: scale, paper: PageRasterizer.surround(tone, style: style, dark: 0.16),
                                     crop: crop, tone: tone)
    }

    /// A page of text, as opposed to a scan or a comic, which has at most a page number to select.
    private func hasWords(_ page: PDFPage) -> Bool { page.numberOfCharacters > 24 }

    func isDark(page: Int, style: TextStyle) -> Bool {
        guard style.paper.isDark, style.tintsPictures, let p = doc.page(at: page) else { return false }
        return hasWords(p)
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
    private let sizes: [CGSize]
    private let sheets: Sheets
    /// Chapters as given, by picture.
    private let sections: [Chapter]
    let chapters: [Chapter]
    var pageCount: Int { sheets.count }
    var aspect: CGFloat { sheets.aspect }
    var isReflowable: Bool { false }

    /// `dividing`: whether pictures of two facing pages become two pages; nil lets the pictures decide.
    convenience init(urls: [URL], chapters: [Chapter] = [], dividing: Bool? = false) {
        self.init(urls: urls, sizes: urls.map(ImageLoader.size), sections: chapters, dividing: dividing)
    }

    private init(urls: [URL], sizes: [CGSize], sections: [Chapter], dividing: Bool?) {
        self.urls = urls
        self.sizes = sizes
        self.sections = sections
        let sheets = Sheets(sizes: sizes, dividing: dividing)
        self.sheets = sheets
        chapters = sheets.isDivided ? sections.map { Chapter(title: $0.title, page: sheets.page(ofPicture: $0.page), depth: $0.depth) } : sections
    }

    var canDivide: Bool { sheets.canDivide }
    var isDivided: Bool { sheets.isDivided }

    /// The same book divided the other way, and where each of its pages is found there.
    func divided(_ on: Bool) -> (source: ImageSource, move: (Int) -> Int) {
        let other = ImageSource(urls: urls, sizes: sizes, sections: sections, dividing: on)
        let before = sheets, after = other.sheets
        return (other, { after.page(ofPicture: before.picture(at: $0)) })
    }

    func render(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? {
        guard page >= 0, page < pageCount else { return nil }
        let sheet = sheets.all[page], url = urls[sheet.picture]
        let tone = PageTone(style: style, words: false), paper = PageRasterizer.surround(tone, style: style, dark: 0.12)
        if let half = sheet.half {
            let s = sizes[sheet.picture]
            // Large enough for one half to fill the page.
            let fit = min(size.width / max(1, s.width / 2), size.height / max(1, s.height)) * scale
            guard let whole = ImageLoader.downsampled(url, maxPixel: max(s.width, s.height) * fit)?.cgImage else {
                return PageRasterizer.fitted(image: nil, size: size, scale: scale, paper: paper, tone: tone)
            }
            // A book bound on the right starts with the right half. Both halves lean against the spine and meet there.
            let right = (half == 0) == style.rightToLeft
            let middle = whole.width / 2
            let part = right ? CGRect(x: middle, y: 0, width: whole.width - middle, height: whole.height) : CGRect(x: 0, y: 0, width: middle, height: whole.height)
            return PageRasterizer.fitted(image: whole.cropping(to: part), size: size, scale: scale, paper: paper, lean: right ? 0 : 1, tone: tone)
        }
        let crop = style.trimMargins ? self.crop : PageFit.whole
        let maxPx = max(size.width, size.height) * scale / max(0.5, min(crop.width, crop.height))
        return PageRasterizer.fitted(image: ImageLoader.downsampled(url, maxPixel: maxPx)?.cgImage, size: size, scale: scale, paper: paper, crop: crop, tone: tone)
    }

    func undivided(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? {
        guard page >= 0, page < pageCount, sheets.all[page].half != nil else { return nil }
        let spread = CGSize(width: size.width * 2, height: size.height)
        let tone = PageTone(style: style, words: false)
        let image = ImageLoader.downsampled(urls[sheets.all[page].picture], maxPixel: max(spread.width, spread.height) * scale)
        return PageRasterizer.fitted(image: image?.cgImage, size: spread, scale: scale, paper: PageRasterizer.surround(tone, style: style, dark: 0.12), tone: tone)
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
        // Pictures of two pages have no margin like the others.
        let single = sheets.all.filter { $0.half == nil }.map(\.picture)
        for i in PageRasterizer.samplePages(of: single.count) {
            autoreleasepool {
                guard let image = ImageLoader.downsampled(urls[single[i]], maxPixel: 320)?.cgImage, let g = PageRasterizer.gray(image),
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
