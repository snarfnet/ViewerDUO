import Foundation

/// Reads the notes Aozora Bunko writes into plain text: ｜漢字《かんじ》 for furigana, ［＃「語」に傍点］ for emphasis dots.
///
/// The cleaned text must stay what earlier versions produced (notes removed, nothing else touched), because saved
/// positions and bookmarks count characters in it. Only rare characters that take two units and accented letters move
/// what follows them, by one place each.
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
        /// Where a new page has to begin.
        var breaks: [Int] = []
        /// Lines set in from the margin, in characters: the first line of a paragraph and the ones after it.
        var indents: [(range: NSRange, first: Int, rest: Int)] = []
        /// Lines standing at the far end, and how many characters they stay away from it.
        var ends: [(range: NSRange, up: Int)] = []
    }

    /// The words of a text file, whatever encoding it is in. A few damaged bytes must not turn the whole book into gibberish.
    static func decode(_ data: Data) -> String {
        let bom = [UInt8](data.prefix(2))
        let utf16 = bom == [0xFF, 0xFE] || bom == [0xFE, 0xFF]
        let text = (utf16 ? String(data: data, encoding: .utf16) : nil)
            ?? String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .shiftJIS)
            ?? String(data: data, encoding: .japaneseEUC)
            ?? damaged(data)
            ?? String(decoding: data, as: UTF8.self)
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    /// The likeliest encoding, with a mark in place of what cannot be read.
    private static func damaged(_ data: Data) -> String? {
        #if canImport(Darwin)
        var text: NSString?
        let likely = [String.Encoding.utf8, .shiftJIS, .japaneseEUC].map { NSNumber(value: $0.rawValue) }
        let encoding = NSString.stringEncoding(for: data, encodingOptions: [.suggestedEncodingsKey: likely, .allowLossyKey: true], convertedString: &text, usedLossyConversion: nil)
        return encoding == 0 ? nil : text as String?
        #else
        return nil
        #endif
    }

    private static let rubyPattern = try! NSRegularExpression(pattern: "｜|《([^》]{0,40})》")
    private static let notePattern = try! NSRegularExpression(pattern: "［＃([^］]{0,80})］")
    private static let quotedNote = try! NSRegularExpression(pattern: "^「(.+)」(に|は)(.+)$")
    private static let legendPattern = try! NSRegularExpression(
        pattern: "^-{20,}\\s*\\n【テキスト中に現れる記号について】[\\s\\S]{0,2000}?\\n-{20,}[ \\t]*$", options: [.anchorsMatchLines])

    static func parse(_ raw: String) -> Result {
        var source = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if source.contains("※［＃") { source = replacing(rareNote, in: source, with: rareCharacter) }
        if source.contains("〔") { source = replacing(accented, in: source, with: accentedWord) }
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

    // MARK: - Characters written as notes

    private static let rareNote = try! NSRegularExpression(pattern: "※［＃([^］]{0,120})］")
    private static let place = try! NSRegularExpression(pattern: "(?:第[34]水準|、)([12])-([0-9]{1,2})-([0-9]{1,2})")
    private static let codePoint = try! NSRegularExpression(pattern: "U\\+([0-9A-Fa-f]{4,6})")
    private static let accented = try! NSRegularExpression(pattern: "〔([^〔〕\\n]{1,200})〕")
    /// Only pairs that mean an accent: the apostrophe in n'est, the comma after a word stay what they are.
    private static let accentPair = try! NSRegularExpression(pattern: "ae&|AE&|oe&|OE&|s&|[oO]/|[aeiouyAEIOUY][`':_]|[a-zA-Z]\\^|[anoiuANOIU]~|[aAuU]&|[cC],")

    /// The characters of JIS X 0213 that a Shift JIS file cannot hold, by plane and row.
    private static let rareCharacters: [String: [Substring]] = {
        guard let text = rareTable() else { return [:] }
        var out: [String: [Substring]] = [:]
        for line in text.split(separator: "\n") {
            let cells = line.split(separator: " ")
            if let row = cells.first { out[String(row)] = Array(cells.dropFirst()) }
        }
        return out
    }()

    /// Set by the tests, which have no bundle.
    static var rareTable: () -> String? = {
        Bundle.main.url(forResource: "gaiji", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    private static func replacing(_ pattern: NSRegularExpression, in text: String, with new: (String) -> String?) -> String {
        let ns = text as NSString
        let out = NSMutableString(capacity: 0)
        var copied = 0
        for m in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let word = new(ns.substring(with: m.range(at: 1))) else { continue }
            out.append(ns.substring(with: NSRange(location: copied, length: m.range.location - copied)))
            out.append(word)
            copied = m.range.location + m.range.length
        }
        guard copied > 0 else { return text }
        out.append(ns.substring(from: copied))
        return out as String
    }

    /// ※［＃「てへん＋劣」、第3水準1-84-77］ is 挘. A character nobody has given a number stays a ※.
    private static func rareCharacter(_ note: String) -> String? {
        let ns = note as NSString, all = NSRange(location: 0, length: ns.length)
        if let m = place.firstMatch(in: note, range: all) {
            let row = rareCharacters[ns.substring(with: m.range(at: 1)) + "-" + ns.substring(with: m.range(at: 2))]
            if let row, let cell = Int(ns.substring(with: m.range(at: 3))), row.indices.contains(cell - 1), row[cell - 1] != "-" { return String(row[cell - 1]) }
        }
        if let m = codePoint.firstMatch(in: note, range: all), let v = UInt32(ns.substring(with: m.range(at: 1)), radix: 16), let u = UnicodeScalar(v), v > 0x20 {
            return String(Character(u))
        }
        return "※"
    }

    /// 〔Ame'lie〕 is Amélie: accents follow their letters.
    private static func accentedWord(_ word: String) -> String? {
        let ns = word as NSString
        var out = "", copied = 0
        for m in accentPair.matches(in: word, range: NSRange(location: 0, length: ns.length)) {
            let pair = ns.substring(with: m.range)
            let letter: String?
            switch pair {
            case "ae&": letter = "æ"
            case "AE&": letter = "Æ"
            case "oe&": letter = "œ"
            case "OE&": letter = "Œ"
            case "s&": letter = "ß"
            case "o/": letter = "ø"
            case "O/": letter = "Ø"
            default:
                let marks: [Character: String] = ["`": "\u{300}", "'": "\u{301}", "^": "\u{302}", "~": "\u{303}", ":": "\u{308}", "&": "\u{30A}", ",": "\u{327}", "_": "\u{304}"]
                let joined = marks[pair.last!].map { (String(pair.first!) + $0).precomposedStringWithCanonicalMapping }
                letter = joined.flatMap { $0.unicodeScalars.count == 1 ? $0 : nil }
            }
            guard let letter else { continue }
            out += ns.substring(with: NSRange(location: copied, length: m.range.location - copied)) + letter
            copied = m.range.location + m.range.length
        }
        return copied == 0 ? nil : out + ns.substring(from: copied)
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
        var openDots: Int?
        var openIndent: (start: Int, first: Int, rest: Int)?
        var openEnd: (start: Int, up: Int)?
        /// Notes that hold for the line they begin.
        var single: [(at: Int, first: Int?, up: Int?)] = []

        func closeIndent() {
            if let o = openIndent, clean.length > o.start { out.indents.append((NSRange(location: o.start, length: clean.length - o.start), o.first, o.rest)) }
            openIndent = nil
        }
        func closeEnd() {
            if let o = openEnd, clean.length > o.start { out.ends.append((NSRange(location: o.start, length: clean.length - o.start), o.up)) }
            openEnd = nil
        }
        /// Notes about where a line stands. False for a note about something else.
        func setting(_ note: String) -> Bool {
            let numbers = Self.numbers(in: note)
            // A block opens only where its note stands at the head of a line. The legend at the top of a file shows
            // such a note as an example, behind "（例）": taken at its word, it set the first pages of the book in.
            let atHead = clean.length == 0 || clean.character(at: clean.length - 1) == 10
            if note.hasPrefix("ここで") {
                if note.contains("字下げ終わり") { closeIndent() } else if note.contains("字上げ終わり") || note.contains("地付き終わり") { closeEnd() } else { return false }
                return true
            }
            if note.contains("字下げ") {
                if note.hasPrefix("ここから") {
                    guard atHead else { return true }
                    closeIndent()
                    guard let n = numbers.first else { return true }
                    openIndent = note.hasPrefix("ここから改行天付き") ? (clean.length, 0, n) : (clean.length, n, note.contains("折り返して") ? numbers.dropFirst().first ?? n : n)
                } else if let n = numbers.first {
                    single.append((clean.length, n, nil))
                }
                return true
            }
            if note.contains("地付き") || note.contains("字上げ") {
                let up = note.contains("字上げ") ? numbers.first ?? 0 : 0
                if note.hasPrefix("ここから") {
                    guard atHead else { return true }
                    closeEnd()
                    openEnd = (clean.length, up)
                } else {
                    single.append((clean.length, nil, up))
                }
                return true
            }
            if ["改ページ", "改丁", "改段", "改見開き"].contains(note) {
                out.breaks.append(clean.length)
                return true
            }
            return false
        }

        for m in notePattern.matches(in: out.text, range: NSRange(location: 0, length: ns.length)) {
            clean.append(ns.substring(with: NSRange(location: copied, length: m.range.location - copied)))
            copied = m.range.location + m.range.length
            removed += m.range.length
            cuts.append((m.range.location, copied, removed))
            let note = ns.substring(with: m.range(at: 1))
            if !note.contains("「"), setting(note) { continue }
            if note == "傍点" { openDots = clean.length; continue }
            if note == "傍点終わり" {
                if let o = openDots, clean.length > o { out.dots.append(NSRange(location: o, length: clean.length - o)) }
                openDots = nil
                continue
            }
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
        closeIndent()
        closeEnd()
        for s in single {
            // Only at the head of a line does such a note say where the line stands.
            guard s.at == 0 || clean.character(at: s.at - 1) == 10 else { continue }
            let line = NSRange(location: s.at, length: clean.paragraphRange(for: NSRange(location: s.at, length: 0)).upperBound - s.at)
            guard line.length > 0 else { continue }
            if let first = s.first { out.indents.append((line, first, first)) }
            if let up = s.up { out.ends.append((line, up)) }
        }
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

    private static let digits = try! NSRegularExpression(pattern: "[0-9０-９]+")

    private static func numbers(in note: String) -> [Int] {
        digits.matches(in: note, range: NSRange(location: 0, length: (note as NSString).length)).compactMap { m in
            let narrow = (note as NSString).substring(with: m.range).unicodeScalars.map { $0.value >= 0xFF10 ? UnicodeScalar($0.value - 0xFEE0)! : $0 }
            return Int(String(String.UnicodeScalarView(narrow)))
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
    private static let again = try! NSRegularExpression(pattern: "／″?＼")

    /// Prepares a line of vertical writing: short numbers and "!?" stand upright inside one character cell
    /// (tate-chu-yoko), single digits and longer numbers become full-width, and the two strokes ／＼ that stand for a long
    /// repetition mark become one. The length never changes.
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
        for m in again.matches(in: text, range: full) {
            out.replaceCharacters(in: m.range, with: m.range.length == 2 ? "\u{3033}\u{3035}" : "\u{3034}\u{3035}\u{200B}")
            changed.append(contentsOf: m.range.location..<m.range.upperBound)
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
