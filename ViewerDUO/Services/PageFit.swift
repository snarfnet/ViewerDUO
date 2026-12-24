import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How a scanned or PDF page is placed on the paper: the part inside `crop`, scaled to fit and centred, or leaning to a side.
struct PageFit {
    /// The page as shown (after rotation), in its own units.
    let content: CGSize
    /// Part of the page to show, 0...1 from the top left.
    let crop: CGRect
    let paper: CGSize
    let scale: CGFloat
    let origin: CGPoint

    static let whole = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// `lean`: 0 puts the page at the left edge of the paper, 1 at the right one.
    init(content: CGSize, crop: CGRect = PageFit.whole, paper: CGSize, lean: CGFloat = 0.5) {
        self.content = content
        self.crop = crop
        self.paper = paper
        let w = max(0.001, content.width * crop.width), h = max(0.001, content.height * crop.height)
        scale = min(paper.width / w, paper.height / h)
        origin = CGPoint(x: (paper.width - w * scale) * lean, y: (paper.height - h * scale) / 2)
    }

    /// Where the whole, uncropped page would lie; the paper shows the part of it inside `visible`.
    var full: CGRect {
        CGRect(x: origin.x - content.width * crop.minX * scale, y: origin.y - content.height * crop.minY * scale,
               width: content.width * scale, height: content.height * scale)
    }

    var visible: CGRect {
        CGRect(x: origin.x, y: origin.y, width: content.width * crop.width * scale, height: content.height * crop.height * scale)
    }

    /// From a rectangle on the page (top-left origin) to points on the paper.
    func place(_ r: CGRect) -> CGRect {
        CGRect(x: full.minX + r.minX * scale, y: full.minY + r.minY * scale, width: r.width * scale, height: r.height * scale)
    }

    /// A rectangle in PDF page space (origin at the bottom left, before rotation) as it appears on the shown page.
    static func shown(_ r: CGRect, box: CGRect, rotation: Int) -> CGRect {
        let x = r.minX - box.minX, y = r.minY - box.minY
        switch ((rotation % 360) + 360) % 360 {
        case 90: return CGRect(x: y, y: x, width: r.height, height: r.width)
        case 180: return CGRect(x: box.width - x - r.width, y: y, width: r.width, height: r.height)
        case 270: return CGRect(x: box.height - y - r.height, y: box.width - x - r.width, width: r.height, height: r.width)
        default: return CGRect(x: x, y: box.height - y - r.height, width: r.width, height: r.height)
        }
    }
}

/// Finds the empty border of scanned pages.
enum MarginFinder {
    /// The part of a grey picture that holds ink, 0...1 from the top left. Nil for a page with nothing on it.
    static func content(gray: [UInt8], width: Int, height: Int) -> CGRect? {
        guard width > 8, height > 8, gray.count >= width * height else { return nil }
        // The paper is whatever most of the outermost pixels are: white scans, yellowed ones and black manga pages alike.
        var edge: [Int] = Array(repeating: 0, count: 32)
        for x in 0..<width { edge[Int(gray[x]) >> 3] += 1; edge[Int(gray[(height - 1) * width + x]) >> 3] += 1 }
        for y in 0..<height { edge[Int(gray[y * width]) >> 3] += 1; edge[Int(gray[y * width + width - 1]) >> 3] += 1 }
        let paper = (edge.indices.max { edge[$0] < edge[$1] } ?? 31) * 8 + 4
        func isInk(_ v: UInt8) -> Bool { abs(Int(v) - paper) > 40 }
        var rows = Array(repeating: 0, count: height), cols = Array(repeating: 0, count: width)
        for y in 0..<height {
            let base = y * width
            for x in 0..<width where isInk(gray[base + x]) {
                rows[y] += 1
                cols[x] += 1
            }
        }
        // A speck of dust is not content.
        let needRow = max(2, width / 100), needCol = max(2, height / 100)
        guard let top = rows.firstIndex(where: { $0 >= needRow }), let bottom = rows.lastIndex(where: { $0 >= needRow }),
              let left = cols.firstIndex(where: { $0 >= needCol }), let right = cols.lastIndex(where: { $0 >= needCol }) else { return nil }
        return CGRect(x: CGFloat(left) / CGFloat(width), y: CGFloat(top) / CGFloat(height),
                      width: CGFloat(right - left + 1) / CGFloat(width), height: CGFloat(bottom - top + 1) / CGFloat(height))
    }

    /// One crop for a whole book, so the print keeps the same size from page to page. Takes the content of some pages.
    static func common(_ boxes: [CGRect]) -> CGRect {
        guard !boxes.isEmpty else { return PageFit.whole }
        func cut(_ values: [CGFloat]) -> CGFloat {
            // Nearly every page has to fit; one odd page (a picture running off the edge) may lose a sliver.
            let sorted = values.sorted()
            let v = sorted[boxes.count >= 8 ? sorted.count / 10 : 0]
            return min(max(0, v - 0.015), 0.16)
        }
        let left = cut(boxes.map(\.minX)), right = cut(boxes.map { 1 - $0.maxX })
        let top = cut(boxes.map(\.minY)), bottom = cut(boxes.map { 1 - $0.maxY })
        // Left and right pages have their wide margin on opposite sides; cutting both alike keeps them level.
        let side = min(left, right)
        return CGRect(x: side, y: top, width: 1 - side * 2, height: 1 - top - bottom)
    }
}
