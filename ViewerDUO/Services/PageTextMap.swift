import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where every character of one page sits, as plain numbers: the finger can then be followed on the main thread
/// without touching CoreText or PDFKit. Positions are points on the page with the origin at its top left.
struct PageTextMap {
    struct Line {
        /// Characters on this line, in the book's own counting (see `base`).
        var range: NSRange
        var rect: CGRect
        /// Caret positions along the writing direction (x, or y in vertical writing): one per character plus the end.
        var edges: [CGFloat]
    }

    let page: Int
    let vertical: Bool
    /// The words on the page. Its first character is number `base` of the book (always 0 for a PDF, which counts per page).
    let text: NSString
    let base: Int
    let lines: [Line]

    init(page: Int, vertical: Bool, text: String, base: Int, lines: [Line]) {
        self.page = page
        self.vertical = vertical
        self.text = text as NSString
        self.base = base
        self.lines = lines.filter { $0.range.length > 0 && $0.edges.count == $0.range.length + 1 }
    }

    var range: NSRange { NSRange(location: base, length: text.length) }

    // MARK: - Finger to text

    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }

    private func nearestLine(to p: CGPoint, within slop: CGFloat) -> Line? {
        var best: Line?
        var bestDistance = slop
        for l in lines {
            let d = Self.distance(p, l.rect)
            if d <= bestDistance {
                if d == bestDistance, best != nil { continue }
                best = l
                bestDistance = d
            }
        }
        return best
    }

    /// The character under the finger, or the nearest one no further than `slop` away.
    func index(at p: CGPoint, slop: CGFloat = .greatestFiniteMagnitude) -> Int? {
        guard let l = nearestLine(to: p, within: slop) else { return nil }
        let v = vertical ? p.y : p.x
        for i in 0..<l.range.length where v < max(l.edges[i], l.edges[i + 1]) { return l.range.location + i }
        return l.range.location + l.range.length - 1
    }

    /// The gap between two characters closest to the finger; used while dragging the end of a selection.
    func caret(at p: CGPoint) -> Int? {
        guard let l = nearestLine(to: p, within: .greatestFiniteMagnitude) else { return nil }
        let v = vertical ? p.y : p.x
        var best = 0
        for i in l.edges.indices where abs(l.edges[i] - v) < abs(l.edges[best] - v) { best = i }
        return l.range.location + best
    }

    // MARK: - Text to page

    /// Boxes covering the part of `target` that is on this page, one per line.
    func rects(for target: NSRange) -> [CGRect] {
        lines.compactMap { l in
            guard let hit = l.range.intersection(target), hit.length > 0 else { return nil }
            let a = l.edges[hit.location - l.range.location]
            let b = l.edges[hit.location + hit.length - l.range.location]
            let lo = min(a, b), hi = max(a, b)
            guard hi - lo > 0.2 else { return nil }
            return vertical ? CGRect(x: l.rect.minX, y: lo, width: l.rect.width, height: hi - lo)
                            : CGRect(x: lo, y: l.rect.minY, width: hi - lo, height: l.rect.height)
        }
    }

    func string(in target: NSRange) -> String {
        guard let r = range.intersection(target) else { return "" }
        return text.substring(with: NSRange(location: r.location - base, length: r.length))
    }

    /// Widens a range so it never cuts a surrogate pair or an accent off its letter.
    func snapped(_ target: NSRange) -> NSRange {
        guard let r = range.intersection(target), r.length > 0 else { return target }
        let s = text.rangeOfComposedCharacterSequences(for: NSRange(location: r.location - base, length: r.length))
        return NSRange(location: s.location + base, length: s.length)
    }

    /// The word around a character: what a long press selects first.
    func word(at index: Int) -> NSRange {
        let i = min(max(0, index - base), max(0, text.length - 1))
        guard text.length > 0 else { return NSRange(location: base, length: 0) }
        // Looking at the neighbourhood is enough, and keeps a long page quick.
        let lo = max(0, i - 40), hi = min(text.length, i + 41)
        let window = text.rangeOfComposedCharacterSequences(for: NSRange(location: lo, length: hi - lo))
        var found = NSRange(location: NSNotFound, length: 0)
        #if canImport(Darwin)   // Foundation for Linux, where the tests also run, cannot split words.
        text.enumerateSubstrings(in: window, options: [.byWords]) { _, r, _, stop in
            if NSLocationInRange(i, r) {
                found = r
                stop.pointee = true
            }
        }
        #endif
        if found.location == NSNotFound { found = text.rangeOfComposedCharacterSequence(at: i) }
        return NSRange(location: found.location + base, length: found.length)
    }

    // MARK: - Sentences

    private static let stops = Set("。．！？!?\n".utf16)
    private static let closers = Set("」』）)】”’\"'".utf16)

    /// The sentence around a character, without the blanks at its ends. A full stop ends a sentence only before a space,
    /// so "3.14" and "Mr.X" stay whole.
    static func sentence(in text: NSString, at index: Int) -> NSRange {
        let n = text.length
        guard n > 0 else { return NSRange(location: 0, length: 0) }
        let i = min(max(0, index), n - 1)
        func isStop(_ k: Int) -> Bool {
            let c = text.character(at: k)
            if stops.contains(c) { return true }
            guard c == 0x2E else { return false }
            return k + 1 >= n || CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(text.character(at: k + 1)) ?? " ")
        }
        /// Where the sentence whose stop is at `k` really ends, closing quotes included.
        func end(after k: Int) -> Int {
            var e = k + 1
            while e < n, closers.contains(text.character(at: e)) || (stops.contains(text.character(at: e)) && text.character(at: e) != 0x0A) { e += 1 }
            return e
        }
        var start = 0
        var k = i - 1
        while k >= 0 {
            if isStop(k) {
                let e = end(after: k)
                if e <= i { start = e; break }
            }
            k -= 1
        }
        var stop = n
        k = max(i, start)
        while k < n {
            if isStop(k) { stop = end(after: k); break }
            k += 1
        }
        while start < stop, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(text.character(at: start)) ?? "a") { start += 1 }
        while stop > start, CharacterSet.whitespacesAndNewlines.contains(UnicodeScalar(text.character(at: stop - 1)) ?? "a") { stop -= 1 }
        return NSRange(location: start, length: stop - start)
    }

    func sentence(at index: Int) -> NSRange {
        let r = Self.sentence(in: text, at: index - base)
        return NSRange(location: r.location + base, length: r.length)
    }
}
