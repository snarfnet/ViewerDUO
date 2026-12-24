import CoreText
import UIKit

/// Sets a few words as large as they fit, across or down. Covers and quote cards are lettered with it.
struct Lettering {
    var text: String
    var font: (CGFloat) -> UIFont
    var ink: UIColor
    /// Smallest and largest size to try.
    var sizes: ClosedRange<CGFloat>
    /// Distance between lines, as a multiple of the size.
    var leading: CGFloat = 1.3
    var vertical = false
    /// Lines (or columns) the words may be broken into.
    var lines = 3
    var centred = false
    /// How far down the size may go before one line becomes two.
    var singleLineFrom: CGFloat = 0.62
    /// Prose runs on from line to line; titles are broken into lines of about the same length.
    var flowing = false

    private struct Fit {
        var words: NSAttributedString
        var size: CGFloat
        var lines: Int
        /// Along the writing direction, and across it.
        var length: CGFloat
        var depth: CGFloat
    }

    /// Letters the words into `box`, in the middle of it, and returns the room they took.
    /// `height` is the height of the whole picture; the context has its origin at the top, as UIKit sets it up.
    @discardableResult
    func draw(in box: CGRect, height: CGFloat, cg: CGContext, atStart: Bool = false) -> CGRect {
        guard !text.isEmpty, let f = fit(box) else { return .zero }
        var r: CGRect
        if vertical {
            r = CGRect(x: box.midX - f.depth / 2, y: atStart ? box.minY : box.midY - f.length / 2, width: f.depth, height: f.length)
        } else {
            r = CGRect(x: box.minX, y: atStart ? box.minY : box.midY - f.depth / 2, width: box.width, height: f.depth)
        }
        r = r.integral
        cg.saveGState()
        cg.translateBy(x: 0, y: height)
        cg.scaleBy(x: 1, y: -1)
        cg.textMatrix = .identity
        let place = CGRect(x: r.minX, y: height - r.maxY, width: r.width, height: r.height)
        CTFrameDraw(frame(f.words, in: place), cg)
        cg.restoreGState()
        return r
    }

    /// Room the words need inside `box`: along the writing direction and across it.
    func measure(_ box: CGRect) -> CGSize {
        guard let f = fit(box) else { return .zero }
        return vertical ? CGSize(width: f.depth, height: f.length) : CGSize(width: f.length, height: f.depth)
    }

    private func fit(_ box: CGRect) -> Fit? {
        let along = vertical ? box.height : box.width, across = vertical ? box.width : box.height
        if flowing {
            for size in stride(from: sizes.upperBound, through: sizes.lowerBound, by: -0.5) {
                let n = min(lines, Int((across + 1) / (size * leading)))
                guard n > 0, var f = fit(size, lines: n, along: along, across: across) else { continue }
                f.depth = (size * leading * CGFloat(f.lines)).rounded(.up) + 1
                return f
            }
        }
        // One line in smaller type looks better than a single character left over for a second one.
        for size in stride(from: sizes.upperBound, through: max(sizes.lowerBound, sizes.upperBound * singleLineFrom), by: -1) {
            if let f = fit(size, lines: 1, along: along, across: across) { return f }
        }
        if lines > 1 {
            for size in stride(from: sizes.upperBound, through: sizes.lowerBound, by: -1) {
                for n in 2...lines {
                    guard var best = fit(size, lines: n, along: along, across: across) else { continue }
                    // Lines of about the same length instead of one full and one nearly empty.
                    var shorter = best.length - size
                    while shorter > along * 0.3, let f = fit(size, lines: n, along: shorter, across: across) {
                        best = f
                        shorter = min(shorter, f.length) - size * 0.5
                    }
                    return best
                }
            }
        }
        // Too long in any case: as much as fits in the smallest type.
        let words = attributed(sizes.lowerBound)
        let depth = sizes.lowerBound * leading * CGFloat(lines)
        return Fit(words: words, size: sizes.lowerBound, lines: lines, length: along, depth: min(across, depth.rounded(.up) + 1))
    }

    private func fit(_ size: CGFloat, lines n: Int, along: CGFloat, across: CGFloat) -> Fit? {
        let depth = (size * leading * CGFloat(n)).rounded(.up) + 1
        guard depth <= across + 1 else { return nil }
        let words = attributed(size)
        let room = vertical ? CGRect(x: 0, y: 0, width: depth, height: along) : CGRect(x: 0, y: 0, width: along, height: depth)
        let f = frame(words, in: room)
        guard CTFrameGetVisibleStringRange(f).length >= words.length else { return nil }
        let set = CTFrameGetLines(f) as? [CTLine] ?? []
        guard !set.isEmpty, set.count <= n else { return nil }
        let longest = set.map { CGFloat(CTLineGetTypographicBounds($0, nil, nil, nil)) }.max() ?? 0
        return Fit(words: words, size: size, lines: set.count, length: min(along, longest.rounded(.up) + 1), depth: depth)
    }

    private func frame(_ words: NSAttributedString, in rect: CGRect) -> CTFrame {
        let progression: CFDictionary? = vertical
            ? [kCTFrameProgressionAttributeName: NSNumber(value: CTFrameProgression.rightToLeft.rawValue)] as CFDictionary : nil
        return CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words as CFAttributedString), CFRange(location: 0, length: 0),
                                        CGPath(rect: rect, transform: nil), progression)
    }

    private func attributed(_ size: CGFloat) -> NSAttributedString {
        let upright = vertical ? TextMarkup.upright(text) : nil
        let para = NSMutableParagraphStyle()
        para.minimumLineHeight = size * leading
        para.maximumLineHeight = size * leading
        para.alignment = centred ? .center : .natural
        let s = NSMutableAttributedString(string: upright?.text ?? text, attributes: [.font: font(size), .foregroundColor: ink, .paragraphStyle: para])
        if vertical {
            s.addAttribute(NSAttributedString.Key(kCTVerticalFormsAttributeName as String), value: true, range: NSRange(location: 0, length: s.length))
            for r in upright?.combined ?? [] {
                s.addAttribute(NSAttributedString.Key(kCTHorizontalInVerticalFormsAttributeName as String), value: NSNumber(value: r.length), range: r)
            }
        }
        return s
    }
}
