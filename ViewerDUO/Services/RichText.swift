import Foundation

/// Semantic attributes carried by a chapter's text before typography is applied.
extension NSAttributedString.Key {
    static let duoBold = NSAttributedString.Key("duo.bold")
    static let duoItalic = NSAttributedString.Key("duo.italic")
    static let duoHeading = NSAttributedString.Key("duo.heading")   // Int 1...6
    static let duoCenter = NSAttributedString.Key("duo.center")
    static let duoQuote = NSAttributedString.Key("duo.quote")
    static let duoImage = NSAttributedString.Key("duo.image")       // URL
    static let duoPre = NSAttributedString.Key("duo.pre")
    static let duoRuby = NSAttributedString.Key("duo.ruby")         // RubyReading
    static let duoDots = NSAttributedString.Key("duo.dots")         // a dot beside every character
    static let duoSmall = NSAttributedString.Key("duo.small")       // the small print at the end: edition, typists
    static let duoTitle = NSAttributedString.Key("duo.title")       // Int, a TitleLine
    static let duoIndent = NSAttributedString.Key("duo.indent")     // Int: characters before the first line * 100 + before the others
    static let duoEnd = NSAttributedString.Key("duo.end")           // Int: stands at the far end, that many characters away from it
}

/// What a line on the title page says.
enum TitleLine: Int { case title = 1, subtitle, name }

/// A reading printed beside a word. An object, so that two equal readings next to each other
/// (人《ひと》人《ひと》) stay two attributes instead of melting into one.
final class RubyReading: NSObject {
    let text: String
    init(_ text: String) { self.text = text }
}

struct ChapterText {
    /// What follows begins on a new page; the text between the two places is on no page at all.
    struct Cut: Equatable { var from, to: Int }

    var title: String
    var rich: NSAttributedString
    /// Characters at the top that name the book and its author and get a page of their own.
    var titleLength = 0
    var cuts: [Cut] = []
    var plain: String { rich.string }
}

enum RichText {
    static let objectReplacement = "\u{FFFC}"

    // MARK: Plain text (TXT)

    private static let headingPatterns: [NSRegularExpression] = {
        let pats = [
            "^(第[0-9０-９〇一二三四五六七八九十百千]+[章話部節幕巻編])(\\s|$|[　：:].*$)",
            "^(序章|終章|序|跋|前書き|あとがき|プロローグ|エピローグ|序幕|終幕)(\\s|$|[　：:].*$)",
            "^(CHAPTER|Chapter|PART|Part|BOOK|Book)\\s+([0-9]+|[IVXLC]+|[A-Za-z]+)\\b.*$",
            "^(PROLOGUE|Prologue|EPILOGUE|Epilogue|PREFACE|Preface|INTRODUCTION|Introduction|AFTERWORD|Afterword)\\s*$",
            "^([0-9]{1,3})\\.?\\s+[A-Z][A-Za-z ,'’-]{2,60}$",
        ]
        return pats.compactMap { try? NSRegularExpression(pattern: $0, options: []) }
    }()

    static func isHeading(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, t.count <= 60 else { return false }
        let r = NSRange(t.startIndex..., in: t)
        return headingPatterns.contains { $0.firstMatch(in: t, options: [], range: r) != nil }
    }

    /// The words of an Aozora-Bunko style text without its typesetting notes.
    static func cleanPlain(_ raw: String) -> String { TextMarkup.parse(raw).text }

    static func fromPlainText(_ raw: String, fallbackTitle: String) -> [ChapterText] {
        let markup = TextMarkup.parse(raw)
        let whole = NSMutableAttributedString(string: markup.text)
        for r in markup.ruby { whole.addAttribute(.duoRuby, value: RubyReading(r.text), range: r.range) }
        for r in markup.dots { whole.addAttribute(.duoDots, value: true, range: r) }
        for i in markup.indents { whole.addAttribute(.duoIndent, value: min(i.first, 60) * 100 + min(i.rest, 60), range: i.range) }
        for e in markup.ends { whole.addAttribute(.duoEnd, value: min(e.up, 60), range: e.range) }

        enum Role: Equatable { case body, title(TitleLine), hidden, small }
        struct Line {
            var range: NSRange
            var text: String
            var level = 0
            var role = Role.body
            /// A new page has to begin here or at the next line with words.
            var breaks = false
            var isBlank: Bool { text.allSatisfy(\.isWhitespace) }
        }
        let ns = whole.string as NSString
        var lines: [Line] = []
        var location = 0
        for text in markup.text.components(separatedBy: "\n") {
            lines.append(Line(range: NSRange(location: location, length: (text as NSString).length), text: text))
            location += lines[lines.count - 1].range.length + 1
        }
        let legend = markup.legend.map { l in lines.indices.filter { NSLocationInRange(lines[$0].range.location, l) } } ?? []
        for i in legend { lines[i].role = .hidden }
        // The edition the file was made from, near the end: small print on a page of its own.
        if let first = lines.indices.last(where: { lines[$0].text.hasPrefix("底本：") || lines[$0].text.hasPrefix("底本:") }), first > 0, lines.count - first <= 90 {
            for i in first..<lines.count { lines[i].role = .small }
        }
        var declared = markup.headings.sorted { $0.range.location < $1.range.location }[...]
        var breaks = markup.breaks[...]
        for i in lines.indices {
            let start = lines[i].range.location, next = start + lines[i].range.length + 1
            while let h = declared.first, h.range.location < next {
                if h.range.location >= start, h.range.length <= 60 { lines[i].level = h.level }
                declared.removeFirst()
            }
            while let b = breaks.first, b < next {
                lines[i].breaks = true
                breaks.removeFirst()
            }
            if lines[i].level == 0, lines[i].role == .body, isHeading(lines[i].text) { lines[i].level = 2 }
        }
        let headingIdx = lines.indices.filter { lines[$0].level > 0 }

        // The lines at the top that name the book. Aozora puts its explanations right below them; elsewhere they are short,
        // stand apart from the text, and one of them says what the file is called.
        if let first = lines.firstIndex(where: { !$0.isBlank }), lines[first].role == .body, lines[first].level == 0 {
            let limit = legend.first ?? (headingIdx.count >= 2 ? headingIdx[0] : lines[first...].firstIndex { $0.isBlank } ?? lines.count)
            let said = (first..<max(first, limit)).filter { !lines[$0].isBlank }
            let short = said.allSatisfy { lines[$0].text.count <= 60 && !"。、」』".contains(lines[$0].text.last ?? " ") }
            let named = alike(lines[first].text, fallbackTitle)
            if !said.isEmpty, limit < lines.count, legend.isEmpty ? short && said.count <= 4 && (named || headingIdx.count >= 2 && said.count <= 3) : said.count <= 8 {
                // The author comes last, or before the translator.
                let last = said.count - 1
                let names = last > 1 && lines[said[last]].text.hasSuffix("訳") ? last - 1 : last
                for (k, i) in said.enumerated() { lines[i].role = .title(k == 0 ? .title : k < names ? .subtitle : .name) }
            }
        }
        for l in lines {
            if case .title(let t) = l.role { whole.addAttribute(.duoTitle, value: t.rawValue, range: l.range) }
            if l.role == .small { whole.addAttribute(.duoSmall, value: true, range: l.range) }
        }
        let wraps = wrapped(lines.map(\.text), except: Set(headingIdx))

        func trimmed(_ r: NSRange) -> NSRange {
            var a = r.location, b = r.location + r.length
            let blank = CharacterSet.whitespaces
            func isBlank(_ i: Int) -> Bool { UnicodeScalar(ns.character(at: i)).map(blank.contains) ?? false }
            while a < b, isBlank(a) { a += 1 }
            while b > a, isBlank(b - 1) { b -= 1 }
            return NSRange(location: a, length: b - a)
        }

        func build(_ slice: Range<Int>, title: String, heading: Line?) -> ChapterText {
            let out = NSMutableAttributedString(string: "")
            var chapter = ChapterText(title: title, rich: out)
            if let h = heading {
                let line = NSMutableAttributedString(attributedString: whole.attributedSubstring(from: trimmed(h.range)))
                line.append(NSAttributedString(string: "\n"))
                line.addAttributes([.duoHeading: min(3, max(2, h.level)), .duoBold: true], range: NSRange(location: 0, length: line.length))
                out.append(line)
            }
            var blank = 0
            var before: Role?
            var hiddenSince: Int?
            var breaks = false
            for i in slice {
                let line = lines[i]
                if line.breaks { breaks = true }
                if line.isBlank {
                    blank += 1
                    if blank == 1 { out.append(NSAttributedString(string: "\n")) }
                    continue
                }
                blank = 0
                if line.role == .hidden {
                    if hiddenSince == nil { hiddenSince = out.length }
                } else {
                    var fresh = breaks && before != nil
                    if case .title = before { if case .title = line.role {} else { fresh = true } }
                    if line.role == .small, before != .small, before != nil { fresh = true }
                    if fresh || hiddenSince != nil { chapter.cuts.append(.init(from: hiddenSince ?? out.length, to: out.length)) }
                    hiddenSince = nil
                    breaks = false
                }
                before = line.role
                out.append(whole.attributedSubstring(from: line.range))
                if case .title = line.role { chapter.titleLength = out.length }
                // A line that ends only because the file was wrapped goes on; the place keeps its one character.
                out.append(NSAttributedString(string: wraps.contains(i) ? (line.text.hasSuffix("-") ? "\u{200B}" : " ") : "\n"))
            }
            if let h = hiddenSince { chapter.cuts.append(.init(from: h, to: out.length)) }
            chapter.rich = out
            return chapter
        }

        guard headingIdx.count >= 2 else { return [build(lines.indices, title: fallbackTitle, heading: nil)] }
        var chapters: [ChapterText] = []
        if lines[..<headingIdx[0]].contains(where: { !$0.isBlank }) {
            chapters.append(build(0..<headingIdx[0], title: fallbackTitle, heading: nil))
        }
        for (k, h) in headingIdx.enumerated() {
            let end = k + 1 < headingIdx.count ? headingIdx[k + 1] : lines.count
            chapters.append(build(h + 1..<end, title: lines[h].text.trimmingCharacters(in: .whitespaces), heading: lines[h]))
        }
        return chapters
    }

    /// Whether two titles speak of the same book: "giant_en" and "The Selfish Giant" do not, "selfish-giant" does.
    private static func alike(_ a: String, _ b: String) -> Bool {
        let a = SeriesName.key(for: a), b = SeriesName.key(for: b)
        return min(a.count, b.count) >= 2 && (a.contains(b) || b.contains(a))
    }

    /// The lines of a hard-wrapped English text that end only because the next word did not fit, as in the files of
    /// Project Gutenberg. Verse and short lines stay as they are.
    private static func wrapped(_ lines: [String], except headings: Set<Int>) -> Set<Int> {
        var inner: [Int] = []
        for i in lines.indices.dropLast() where !lines[i].isEmpty && !lines[i + 1].isEmpty { inner.append(i) }
        guard inner.count >= 12 else { return [] }
        let lengths = inner.map { lines[$0].utf16.count }.sorted()
        let width = lengths[lengths.count * 49 / 50]
        guard (45...110).contains(width), lengths.filter({ $0 * 4 > width * 3 }).count * 2 > lengths.count else { return [] }
        let sample = lines.lazy.flatMap(\.unicodeScalars).prefix(4000)
        guard sample.filter({ $0.value >= 0x2E80 }).count * 20 < sample.count else { return [] }
        return Set(inner.filter { i in
            guard !headings.contains(i), !headings.contains(i + 1), let next = lines[i + 1].first, !next.isWhitespace else { return false }
            let word = lines[i + 1].prefix { !$0.isWhitespace }.utf16.count
            return (lines[i].utf16.count + 1 + word) * 100 >= width * 86
        })
    }

    // MARK: XHTML (EPUB)

    private static let namedEntities: [String: String] = [
        "&nbsp;": "\u{00A0}", "&ensp;": "\u{2002}", "&emsp;": "\u{2003}", "&thinsp;": "\u{2009}",
        "&copy;": "©", "&reg;": "®", "&trade;": "™", "&mdash;": "—", "&ndash;": "–", "&hellip;": "…",
        "&ldquo;": "“", "&rdquo;": "”", "&lsquo;": "‘", "&rsquo;": "’", "&laquo;": "«", "&raquo;": "»",
        "&bull;": "•", "&middot;": "·", "&deg;": "°", "&times;": "×", "&divide;": "÷", "&euro;": "€",
        "&pound;": "£", "&yen;": "¥", "&sect;": "§", "&para;": "¶", "&dagger;": "†", "&Dagger;": "‡",
        "&iexcl;": "¡", "&iquest;": "¿", "&shy;": "", "&zwj;": "\u{200D}", "&zwnj;": "\u{200C}",
        "&eacute;": "é", "&egrave;": "è", "&agrave;": "à", "&aacute;": "á", "&ouml;": "ö", "&uuml;": "ü",
        "&auml;": "ä", "&ccedil;": "ç", "&ntilde;": "ñ", "&oacute;": "ó", "&iacute;": "í", "&uacute;": "ú",
    ]

    private static let blockTags: Set<String> = [
        "p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "li", "ul", "ol", "blockquote", "pre", "table", "tr",
        "section", "article", "aside", "header", "footer", "nav", "figure", "figcaption", "hr", "dt", "dd", "dl",
        "address", "body", "main", "center",
    ]
    private static let skipTags: Set<String> = ["head", "script", "style", "rt", "rp", "title", "math"]

    static func fromXHTML(url: URL, title: String) -> ChapterText {
        let data = (try? Data(contentsOf: url)) ?? Data()
        guard var raw = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .shiftJIS) else {
            return ChapterText(title: title, rich: NSAttributedString(string: ""))
        }
        raw = raw.replacingOccurrences(of: "<!DOCTYPE[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])
        for (k, v) in namedEntities where raw.contains(k) {
            raw = raw.replacingOccurrences(of: k, with: v)
        }
        let out = NSMutableAttributedString(string: "")
        if let data = raw.data(using: .utf8), let root = DVXMLTreeParser.parse(data) {
            let body = root.first("body") ?? root
            var ctx = WalkContext(baseURL: url.deletingLastPathComponent())
            walk(body, into: out, ctx: &ctx)
        } else {
            // Malformed XHTML: strip tags and keep paragraphs.
            let stripped = raw
                .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "</(p|div|h[1-6]|li|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            for line in stripped.components(separatedBy: "\n") {
                let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(NSAttributedString(string: t + "\n")) }
            }
        }
        trimTrailingNewlines(out)
        return ChapterText(title: title, rich: out)
    }

    private struct WalkContext {
        var baseURL: URL
        var bold = 0
        var italic = 0
        var heading = 0
        var center = 0
        var quote = 0
        var pre = 0
        var pendingSpace = false
    }

    private static func endsWithNewline(_ s: NSMutableAttributedString) -> Bool {
        s.length == 0 || s.mutableString.hasSuffix("\n")
    }

    private static func attributes(_ ctx: WalkContext) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [:]
        if ctx.bold > 0 { a[.duoBold] = true }
        if ctx.italic > 0 { a[.duoItalic] = true }
        if ctx.heading > 0 { a[.duoHeading] = ctx.heading }
        if ctx.center > 0 { a[.duoCenter] = true }
        if ctx.quote > 0 { a[.duoQuote] = true }
        if ctx.pre > 0 { a[.duoPre] = true }
        return a
    }

    private static func appendText(_ text: String, into out: NSMutableAttributedString, ctx: inout WalkContext) {
        if ctx.pre > 0 {
            out.append(NSAttributedString(string: text, attributes: attributes(ctx)))
            return
        }
        var collapsed = ""
        var lastSpace = endsWithNewline(out) || ctx.pendingSpace
        for ch in text {
            if ch == " " || ch == "\n" || ch == "\t" || ch == "\r" {
                if !lastSpace { collapsed.append(" ") }
                lastSpace = true
            } else {
                collapsed.append(ch)
                lastSpace = false
            }
        }
        if endsWithNewline(out) { collapsed = String(collapsed.drop(while: { $0 == " " })) }
        guard !collapsed.isEmpty else { return }
        out.append(NSAttributedString(string: collapsed, attributes: attributes(ctx)))
        ctx.pendingSpace = false
    }

    private static func newline(_ out: NSMutableAttributedString, ctx: WalkContext) {
        // Remove a trailing space before closing the block.
        if out.mutableString.hasSuffix(" ") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        if !endsWithNewline(out) { out.append(NSAttributedString(string: "\n", attributes: attributes(ctx))) }
    }

    private static func walk(_ node: DVXMLNode, into out: NSMutableAttributedString, ctx: inout WalkContext) {
        let name = node.name.lowercased()
        if skipTags.contains(name) { return }
        let isBlock = blockTags.contains(name)
        if isBlock { newline(out, ctx: ctx) }

        switch name {
        case "b", "strong": ctx.bold += 1
        case "i", "em", "cite": ctx.italic += 1
        case "h1", "h2", "h3", "h4", "h5", "h6":
            ctx.heading = Int(String(name.last!)) ?? 2
            ctx.bold += 1
        case "blockquote": ctx.quote += 1
        case "center": ctx.center += 1
        case "pre": ctx.pre += 1
        case "br":
            out.append(NSAttributedString(string: "\n", attributes: attributes(ctx)))
            return
        case "hr":
            out.append(NSAttributedString(string: "\u{2014}\u{2014}\u{2014}\n", attributes: [.duoCenter: true]))
            return
        case "ruby":
            walkRuby(node, into: out, ctx: &ctx)
            return
        case "svg":
            // Many Japanese EPUBs wrap each illustration in <svg><image xlink:href=…/></svg>; keep only the pictures.
            for img in node.all("image") + node.all("img") { walk(img, into: out, ctx: &ctx) }
            return
        case "img", "image":
            if let src = node.attr("src") ?? node.attr("href") {
                let cleaned = src.removingPercentEncoding ?? src
                let u = URL(fileURLWithPath: cleaned, relativeTo: ctx.baseURL).standardizedFileURL
                if FileManager.default.fileExists(atPath: u.path) {
                    newline(out, ctx: ctx)
                    out.append(NSAttributedString(string: objectReplacement + "\n", attributes: [.duoImage: u, .duoCenter: true]))
                }
            }
            return
        default: break
        }
        if let style = node.attr("style")?.lowercased(), style.contains("text-align") && style.contains("center") {
            ctx.center += 1
            defer { ctx.center -= 1 }
            appendChildren(node, into: out, ctx: &ctx)
        } else if let cls = node.attr("class")?.lowercased(), cls.contains("center") || cls == "title" {
            ctx.center += 1
            defer { ctx.center -= 1 }
            appendChildren(node, into: out, ctx: &ctx)
        } else {
            appendChildren(node, into: out, ctx: &ctx)
        }

        switch name {
        case "b", "strong": ctx.bold -= 1
        case "i", "em", "cite": ctx.italic -= 1
        case "h1", "h2", "h3", "h4", "h5", "h6":
            ctx.heading = 0
            ctx.bold -= 1
        case "blockquote": ctx.quote -= 1
        case "center": ctx.center -= 1
        case "pre": ctx.pre -= 1
        default: break
        }
        if isBlock { newline(out, ctx: ctx) }
    }

    /// <ruby>漢<rt>かん</rt>字<rt>じ</rt></ruby>: every reading belongs to the letters since the one before it.
    private static func walkRuby(_ node: DVXMLNode, into out: NSMutableAttributedString, ctx: inout WalkContext) {
        var start = out.length
        /// <rb>…</rb><rb>…</rb><rt>…</rt><rt>…</rt>: bases first, then their readings in the same order.
        var bases: [NSRange] = []
        func attach(_ reading: String, to range: NSRange) {
            let text = reading.trimmingCharacters(in: .whitespacesAndNewlines)
            guard range.length > 0, !text.isEmpty else { return }
            out.addAttribute(.duoRuby, value: RubyReading(text), range: range)
        }
        func visit(_ n: DVXMLNode) {
            for piece in n.pieces {
                switch piece {
                case .text(let t):
                    // Indentation between the tags is not part of the word.
                    if !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { appendText(t, into: out, ctx: &ctx) }
                case .child(let c):
                    switch c.name.lowercased() {
                    case "rt":
                        let reading = flatText(c)
                        if !bases.isEmpty {
                            attach(reading, to: bases.removeFirst())
                        } else {
                            attach(reading, to: NSRange(location: start, length: out.length - start))
                        }
                        start = out.length
                    case "rp":
                        break
                    case "rtc":
                        visit(c)
                    case "rb":
                        let from = out.length
                        appendChildren(c, into: out, ctx: &ctx)
                        if out.length > from { bases.append(NSRange(location: from, length: out.length - from)) }
                    default:
                        walk(c, into: out, ctx: &ctx)
                    }
                }
            }
        }
        visit(node)
    }

    private static func flatText(_ n: DVXMLNode) -> String {
        n.pieces.reduce(into: "") { s, piece in
            switch piece {
            case .text(let t): s += t
            case .child(let c): s += flatText(c)
            }
        }
    }

    private static func appendChildren(_ node: DVXMLNode, into out: NSMutableAttributedString, ctx: inout WalkContext) {
        // DVXMLNode stores text as one blob and children separately; interleave using the recorded order.
        for piece in node.pieces {
            switch piece {
            case .text(let t): appendText(t, into: out, ctx: &ctx)
            case .child(let c): walk(c, into: out, ctx: &ctx)
            }
        }
    }

    private static func trimTrailingNewlines(_ s: NSMutableAttributedString) {
        while s.length > 0, s.mutableString.hasSuffix("\n\n") {
            s.deleteCharacters(in: NSRange(location: s.length - 1, length: 1))
        }
    }
}
