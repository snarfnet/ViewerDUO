import Foundation

/// Reads the notes Aozora Bunko writes into plain text: ｜漢字《かんじ》 for furigana, ［＃「語」に傍点］ for emphasis dots.
///
/// The cleaned text must stay exactly what earlier versions produced (notes removed, nothing else touched), because
/// saved positions and bookmarks count characters in it.
enum TextMarkup {
    struct Ruby: Equatable {
        var range: NSRange
        var text: String
    }

    struct Result {
        var text: String
        var ruby: [Ruby] = []
        /// Words with a dot beside every character.
        var dots: [NSRange] = []
        /// Lines the text itself declares to be headings, with their level (1...3).
        var headings: [(range: NSRange, level: Int)] = []
        /// The explanation of these notes that Aozora puts at the top of every file.
        var legend: NSRange?
    }

    private static let rubyPattern = try! NSRegularExpression(pattern: "｜|《([^》]{0,40})》")
    private static let notePattern = try! NSRegularExpression(pattern: "［＃([^］]{0,80})］")
    private static let quotedNote = try! NSRegularExpression(pattern: "^「(.+)」(に|は)(.+)$")
    private static let legendPattern = try! NSRegularExpression(
        pattern: "^-{20,}[ \\t]*\\n【テキスト中に現れる記号について】[\\s\\S]{0,2000}?\\n-{20,}[ \\t]*$", options: [.anchorsMatchLines])

    static func parse(_ raw: String) -> Result {
        let source = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var out = Result(text: source)
        if source.contains("《") { readRuby(&out) }
        if out.text.contains("［＃") { readNotes(&out) }
        if out.text.contains("【テキスト中に現れる記号について】") {
            let ns = out.text as NSString
            // The legend sits right after the title, so there is no need to look through the whole book.
            let head = NSRange(location: 0, length: min(ns.length, 4000))
            let r = legendPattern.rangeOfFirstMatch(in: out.text, range: head)
            if r.location != NSNotFound { out.legend = r }
        }
        return out
    }

    // MARK: - Furigana

    private static func readRuby(_ out: inout Result) {
        let ns = out.text as NSString
        let clean = NSMutableString(capacity: 0)
        var copied = 0
        /// Where the last ｜ stood in the cleaned text; it says where the word below the next 《》 begins.
        var bar: Int?
        /// End of the last word that got a reading; the next word cannot reach back over it.
        var taken = 0
        for m in rubyPattern.matches(in: out.text, range: NSRange(location: 0, length: ns.length)) {
            clean.append(ns.substring(with: NSRange(location: copied, length: m.range.location - copied)))
            copied = m.range.location + m.range.length
            if m.range(at: 1).location == NSNotFound {
                bar = clean.length
                continue
            }
            let reading = ns.substring(with: m.range(at: 1))
            let end = clean.length
            var start = end
            if let b = bar, b < end, end - b <= 40, clean.range(of: "\n", options: [], range: NSRange(location: b, length: end - b)).location == NSNotFound {
                start = b
            } else {
                start = wordStart(in: clean, before: end, notBefore: taken)
            }
            bar = nil
            taken = end
            if start < end, !reading.isEmpty, !reading.contains("\n") {
                out.ruby.append(Ruby(range: NSRange(location: start, length: end - start), text: reading))
            }
        }
        clean.append(ns.substring(from: copied))
        out.text = clean as String
    }

    private enum Script { case kanji, hiragana, katakana, latin, other }

    private static func script(_ c: unichar) -> Script {
        switch c {
        case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x3005, 0x3006, 0x3007, 0x303B, 0x30F5, 0x30F6, 0xD800...0xDFFF, 0x203B:
            return .kanji
        case 0x3041...0x309F: return .hiragana
        case 0x30A1...0x30FF: return .katakana
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0xFF10...0xFF19, 0xFF21...0xFF3A, 0xFF41...0xFF5A: return .latin
        default: return .other
        }
    }

    /// Without a ｜ the reading belongs to the run of kanji (or of one other script) right before it.
    private static func wordStart(in s: NSString, before end: Int, notBefore limit: Int) -> Int {
        guard end > limit else { return end }
        let kind = script(s.character(at: end - 1))
        guard kind != .other else { return end }
        var start = end - 1
        while start > limit, end - start < 24, script(s.character(at: start - 1)) == kind { start -= 1 }
        return start
    }

    // MARK: - Other notes

    private static func readNotes(_ out: inout Result) {
        let ns = out.text as NSString
        let clean = NSMutableString(capacity: 0)
        var copied = 0
        /// Cut-out pieces: where they were in the old text, and characters removed up to and including them.
        var cuts: [(start: Int, end: Int, removed: Int)] = []
        var removed = 0
        var openHeading: (start: Int, level: Int)?
        for m in notePattern.matches(in: out.text, range: NSRange(location: 0, length: ns.length)) {
            clean.append(ns.substring(with: NSRange(location: copied, length: m.range.location - copied)))
            copied = m.range.location + m.range.length
            removed += m.range.length
            cuts.append((m.range.location, copied, removed))
            let note = ns.substring(with: m.range(at: 1))
            if let level = headingLevel(note) {
                if note.hasSuffix("終わり") {
                    if let o = openHeading, clean.length > o.start {
                        out.headings.append((NSRange(location: o.start, length: clean.length - o.start), o.level))
                    }
                    openHeading = nil
                    continue
                } else if !note.contains("「") {
                    openHeading = (clean.length, level)
                    continue
                }
            }
            guard let q = quotedNote.firstMatch(in: note, range: NSRange(location: 0, length: (note as NSString).length)) else { continue }
            let word = (note as NSString).substring(with: q.range(at: 1))
            let what = (note as NSString).substring(with: q.range(at: 3))
            let length = (word as NSString).length
            guard length > 0, length <= clean.length,
                  clean.substring(from: clean.length - length) == word else { continue }
            let range = NSRange(location: clean.length - length, length: length)
            if let level = headingLevel(what) {
                out.headings.append((range, level))
            } else if what.contains("傍点") {
                out.dots.append(range)
            }
        }
        clean.append(ns.substring(from: copied))
        out.text = clean as String

        /// Nil for a place inside a note.
        func moved(_ p: Int) -> Int? {
            // The last cut that ends at or before p.
            var lo = 0, hi = cuts.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if cuts[mid].end <= p { lo = mid + 1 } else { hi = mid }
            }
            if lo < cuts.count, cuts[lo].start < p { return nil }
            return lo == 0 ? p : p - cuts[lo - 1].removed
        }
        out.ruby = out.ruby.compactMap { r in
            guard let a = moved(r.range.location), let b = moved(r.range.location + r.range.length) else { return nil }
            return b > a && b <= clean.length ? Ruby(range: NSRange(location: a, length: b - a), text: r.text) : nil
        }
    }

    private static func headingLevel(_ note: String) -> Int? {
        if note.contains("大見出し") { return 1 }
        if note.contains("中見出し") { return 2 }
        if note.contains("小見出し") { return 3 }
        return nil
    }

    // MARK: - Vertical writing

    private static let shortNumber = try! NSRegularExpression(
        pattern: "(?<![0-9A-Za-z.,:/%+\\-])([0-9]+|[A-Z])(?![0-9A-Za-z%]|[.,:/\\-][0-9A-Za-z])")
    private static let marks = try! NSRegularExpression(pattern: "(?<![!?！？])[!?！？]{1,2}(?![!?！？])")

    /// Prepares a line of vertical writing: short numbers and "!?" stand upright inside one character cell
    /// (tate-chu-yoko), single digits and longer numbers become full-width. The length never changes.
    static func upright(_ text: String) -> (text: String, combined: [NSRange], changed: [Int]) {
        let out = NSMutableString(string: text)
        var combined: [NSRange] = []
        var changed: [Int] = []
        let full = NSRange(location: 0, length: out.length)
        func widen(_ r: NSRange) {
            for i in r.location..<(r.location + r.length) {
                let c = out.character(at: i)
                guard c > 0x20, c < 0x7F, let u = UnicodeScalar(c + 0xFEE0) else { continue }
                out.replaceCharacters(in: NSRange(location: i, length: 1), with: String(Character(u)))
                changed.append(i)
            }
        }
        for m in shortNumber.matches(in: text, range: full) {
            if (2...3).contains(m.range.length) { combined.append(m.range) } else { widen(m.range) }
        }
        for m in marks.matches(in: text, range: full) {
            if m.range.length == 2 {
                for i in m.range.location..<(m.range.location + 2) {
                    let c = out.character(at: i)
                    guard c == 0xFF01 || c == 0xFF1F else { continue }
                    out.replaceCharacters(in: NSRange(location: i, length: 1), with: c == 0xFF01 ? "!" : "?")
                    changed.append(i)
                }
                combined.append(m.range)
            } else {
                widen(m.range)
            }
        }
        return (out as String, combined, changed)
    }
}
