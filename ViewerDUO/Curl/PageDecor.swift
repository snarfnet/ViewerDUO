import UIKit

/// What the reader added to the paper: marker, pen lines and bookmark ribbons. It is drawn into the picture of the page,
/// so it bends, casts light and turns together with the sheet.
final class PageDecor {
    struct Mark: Equatable {
        let id: UUID
        /// Page for a PDF; ignored in text books, where the characters decide.
        let page: Int
        let range: NSRange
        let ink: Highlight.Ink
        let hasNote: Bool
    }

    /// Boxes of one mark on one page, kept to recognise a tap on it.
    struct Box {
        let id: UUID
        let rects: [CGRect]
    }

    private let lock = NSLock()
    private var marks: [Mark] = []
    /// Bookmarked places: page numbers, or character offsets in a text book.
    private var ribbons: [Int] = []

    /// Returns false when nothing changed.
    func update(marks: [Mark], ribbons: [Int]) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard marks != self.marks || ribbons != self.ribbons else { return false }
        self.marks = marks
        self.ribbons = ribbons
        return true
    }

    private func snapshot() -> ([Mark], [Int]) {
        lock.lock(); defer { lock.unlock() }
        return (marks, ribbons)
    }

    /// Characters (text books) or the page number itself, used to decide what belongs on a page.
    private static func span(of page: Int, in source: PageSource) -> Range<Int> {
        guard source.isReflowable else { return page..<(page + 1) }
        let from = source.offset(forPage: page)
        let to = page + 1 < source.pageCount ? source.offset(forPage: page + 1) : Int.max
        return from..<max(from + 1, to)
    }

    func isEmpty(page: Int, in source: PageSource) -> Bool {
        let (marks, ribbons) = snapshot()
        if marks.isEmpty && ribbons.isEmpty { return true }
        let span = Self.span(of: page, in: source)
        return !ribbons.contains(where: span.contains) && !marks.contains { Self.touches($0, page: page, span: span, source: source) }
    }

    private static func touches(_ m: Mark, page: Int, span: Range<Int>, source: PageSource) -> Bool {
        source.isReflowable ? m.range.location < span.upperBound && m.range.location + m.range.length > span.lowerBound : m.page == page
    }

    /// Draws everything that belongs on `page`. Runs on the render queue. `size` is the page in points; the context counts
    /// pixels from the bottom left, `width` × `height` of them.
    func draw(in ctx: CGContext, width: Int, height: Int, page: Int, source: PageSource, size: CGSize, style: TextStyle, ribbonLeft: Bool) -> [Box] {
        let (marks, ribbons) = snapshot()
        let span = Self.span(of: page, in: source)
        let mine = marks.filter { Self.touches($0, page: page, span: span, source: source) }
        let ribbon = ribbons.contains(where: span.contains)
        guard !mine.isEmpty || ribbon, size.width > 1 else { return [] }

        ctx.saveGState()
        defer { ctx.restoreGState() }
        let k = CGFloat(width) / size.width
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: k, y: -k)

        var boxes: [Box] = []
        if !mine.isEmpty, let map = source.textMap(page: page, size: size, style: style) {
            let onDark = source.isReflowable && style.paper.isDark
            for m in mine {
                let rects = map.rects(for: m.range)
                guard !rects.isEmpty else { continue }
                boxes.append(Box(id: m.id, rects: rects))
                Self.stroke(rects, ink: m.ink, vertical: map.vertical, onDark: onDark, seed: m.range.location, in: ctx)
                if m.hasNote, let last = rects.last { Self.drawNoteSign(at: last, vertical: map.vertical, ink: m.ink, in: ctx) }
            }
        }
        if ribbon { Self.drawRibbon(size: size, left: ribbonLeft, in: ctx) }
        return boxes
    }

    // MARK: - Marker

    /// The colour of the ink as it looks in a menu.
    static func color(_ ink: Highlight.Ink) -> UIColor {
        switch ink {
        case .lemon: return UIColor(red: 1.00, green: 0.86, blue: 0.30, alpha: 1)
        case .leaf: return UIColor(red: 0.62, green: 0.86, blue: 0.45, alpha: 1)
        case .sky: return UIColor(red: 0.53, green: 0.78, blue: 0.98, alpha: 1)
        case .rose: return UIColor(red: 1.00, green: 0.64, blue: 0.72, alpha: 1)
        case .line: return UIColor(red: 0.82, green: 0.24, blue: 0.22, alpha: 1)
        }
    }

    static func stroke(_ rects: [CGRect], ink: Highlight.Ink, vertical: Bool, onDark: Bool, seed: Int, in ctx: CGContext) {
        var rng = SeededRandom(seed: UInt64(truncatingIfNeeded: seed &* 31 &+ 17))
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if ink == .line {
            // A pen line: under the words, or on their right in vertical writing.
            ctx.setStrokeColor(color(ink).withAlphaComponent(onDark ? 0.95 : 0.85).cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            for r in rects {
                let length = vertical ? r.height : r.width
                let steps = max(2, Int(length / 16))
                for i in 0...steps {
                    let t = length * CGFloat(i) / CGFloat(steps), wobble = CGFloat(rng.range(-0.45, 0.45))
                    let p = vertical ? CGPoint(x: r.maxX + 0.5 + wobble, y: r.minY + t) : CGPoint(x: r.minX + t, y: r.maxY + 0.5 + wobble)
                    if i == 0 { ctx.move(to: p) } else { ctx.addLine(to: p) }
                }
                ctx.strokePath()
            }
            return
        }
        // Ink soaks into light paper and glows softly on dark paper; the letters stay crisp either way.
        ctx.setBlendMode(onDark ? .screen : .multiply)
        let c = color(ink)
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        c.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let fill = onDark ? UIColor(red: red * 0.42, green: green * 0.38, blue: blue * 0.38, alpha: 1)
                          : UIColor(red: red, green: green, blue: blue, alpha: 0.72)
        ctx.setFillColor(fill.cgColor)
        for r in rects {
            // The felt tip covers most of the letter height and never runs perfectly straight.
            let box = vertical ? CGRect(x: r.minX + r.width * 0.06, y: r.minY - 1, width: r.width * 0.88, height: r.height + 2)
                               : CGRect(x: r.minX - 1, y: r.minY + r.height * 0.10, width: r.width + 2, height: r.height * 0.94)
            ctx.addPath(feltPath(box, vertical: vertical, rng: &rng))
            ctx.fillPath()
        }
    }

    private static func feltPath(_ r: CGRect, vertical: Bool, rng: inout SeededRandom) -> CGPath {
        let length = vertical ? r.height : r.width
        let steps = max(1, Int(length / 22))
        var near: [CGPoint] = [], far: [CGPoint] = []
        for i in 0...steps {
            let t = length * CGFloat(i) / CGFloat(steps)
            let a = CGFloat(rng.range(-0.7, 0.7)), b = CGFloat(rng.range(-0.7, 0.7))
            if vertical {
                near.append(CGPoint(x: r.minX + a, y: r.minY + t))
                far.append(CGPoint(x: r.maxX + b, y: r.minY + t))
            } else {
                near.append(CGPoint(x: r.minX + t, y: r.minY + a))
                far.append(CGPoint(x: r.minX + t, y: r.maxY + b))
            }
        }
        let path = CGMutablePath()
        path.addLines(between: near + far.reversed())
        path.closeSubpath()
        return path
    }

    /// A small folded slip at the end of a marked passage that has a note.
    private static func drawNoteSign(at r: CGRect, vertical: Bool, ink: Highlight.Ink, in ctx: CGContext) {
        let side: CGFloat = 8
        let o = vertical ? CGPoint(x: r.midX - side / 2, y: r.maxY + 2) : CGPoint(x: r.maxX + 1, y: r.minY - 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -0.8), blur: 1.6, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        ctx.setFillColor(color(ink).cgColor)
        ctx.move(to: o)
        ctx.addLine(to: CGPoint(x: o.x + side, y: o.y))
        ctx.addLine(to: CGPoint(x: o.x + side, y: o.y + side * 0.6))
        ctx.addLine(to: CGPoint(x: o.x + side * 0.6, y: o.y + side))
        ctx.addLine(to: CGPoint(x: o.x, y: o.y + side))
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
        ctx.setFillColor(UIColor.white.withAlphaComponent(0.65).cgColor)
        ctx.move(to: CGPoint(x: o.x + side, y: o.y + side * 0.6))
        ctx.addLine(to: CGPoint(x: o.x + side * 0.6, y: o.y + side * 0.6))
        ctx.addLine(to: CGPoint(x: o.x + side * 0.6, y: o.y + side))
        ctx.closePath()
        ctx.fillPath()
    }

    // MARK: - Ribbon

    /// A silk ribbon hanging from the top of the page, in the margin so it covers no words.
    private static func drawRibbon(size: CGSize, left: Bool, in ctx: CGContext) {
        let width = min(16, max(10, size.width * 0.036)), length = size.height * 0.105
        let inset = size.width * 0.038
        let x = left ? inset - width / 2 : size.width - inset - width / 2
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: -2))
        path.addLine(to: CGPoint(x: x + width, y: -2))
        path.addLine(to: CGPoint(x: x + width, y: length))
        path.addLine(to: CGPoint(x: x + width / 2, y: length - width * 0.55))
        path.addLine(to: CGPoint(x: x, y: length))
        path.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.2, height: -1.5), blur: 5, color: UIColor.black.withAlphaComponent(0.45).cgColor)
        ctx.setFillColor(UIColor(red: 0.62, green: 0.10, blue: 0.13, alpha: 1).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
        // Silk catches the light along its middle.
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let colors = [UIColor(red: 0.45, green: 0.05, blue: 0.08, alpha: 1), UIColor(red: 0.80, green: 0.20, blue: 0.21, alpha: 1),
                      UIColor(red: 0.52, green: 0.07, blue: 0.10, alpha: 1)].map(\.cgColor)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.42, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: x, y: 0), end: CGPoint(x: x + width, y: 0), options: [])
        }
        ctx.setStrokeColor(UIColor(red: 0.95, green: 0.72, blue: 0.45, alpha: 0.55).cgColor)
        ctx.setLineWidth(0.7)
        for dx in [1.6, width - 1.6] {
            ctx.move(to: CGPoint(x: x + dx, y: 0))
            ctx.addLine(to: CGPoint(x: x + dx, y: length))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
