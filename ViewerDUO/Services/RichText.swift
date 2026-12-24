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
    static let duoSmall = NSAttributedString.Key("duo.small")       // notes about the text rather than the text
}

/// A reading printed beside a word. An object, so that two equal readings next to each other
/// (人《ひと》人《ひと》) stay two attributes instead of melting into one.
final class RubyReading: NSObject {
    let text: String
    init(_ text: String) { self.text = text }
}

struct ChapterText {
    var title: String
    var rich: NSAttributedString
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
        if let r = markup.legend { whole.addAttribute(.duoSmall, value: true, range: r) }

        struct Line {
            var range: NSRange
            var text: String
            var level: Int
        }
        let ns = whole.string as NSString
        var lines: [Line] = []
        var declared = markup.headings.sorted { $0.range.location < $1.range.location }[...]
        var location = 0
        for text in markup.text.components(separatedBy: "\n") {
            let range = NSRange(location: location, length: (text as NSString).length)
            location += range.length + 1
            var level = 0
            while let h = declared.first, h.range.location < location {
                if h.range.location >= range.location, h.range.length <= 60 { level = h.level }
                declared.removeFirst()
            }
            let inLegend = markup.legend.map { NSLocationInRange(range.location, $0) } ?? false
            if level == 0, !inLegend, isHeading(text) { level = 2 }
            lines.append(Line(range: range, text: text, level: level))
        }
        let headingIdx = lines.indices.filter { lines[$0].level > 0 }
        var chapters: [ChapterText] = []

        func trimmed(_ r: NSRange) -> NSRange {
            var a = r.location, b = r.location + r.length
            let blank = CharacterSet.whitespaces
            func isBlank(_ i: Int) -> Bool { UnicodeScalar(ns.character(at: i)).map(blank.contains) ?? false }
            while a < b, isBlank(a) { a += 1 }
            while b > a, isBlank(b - 1) { b -= 1 }
            return NSRange(location: a, length: b - a)
        }

        func build(_ slice: ArraySlice<Line>, title: String, heading: Line?) -> ChapterText {
            let out = NSMutableAttributedString(string: "")
            if let h = heading {
                let line = NSMutableAttributedString(attributedString: whole.attributedSubstring(from: trimmed(h.range)))
                line.append(NSAttributedString(string: "\n"))
                line.addAttributes([.duoHeading: min(3, max(2, h.level)), .duoBold: true], range: NSRange(location: 0, length: line.length))
                out.append(line)
            }
            var blank = 0
            for line in slice {
                if line.text.trimmingCharacters(in: .whitespaces).isEmpty {
                    blank += 1
                    if blank == 1 { out.append(NSAttributedString(string: "\n")) }
                    continue
                }
                blank = 0
                out.append(whole.attributedSubstring(from: line.range))
                out.append(NSAttributedString(string: "\n"))
            }
            return ChapterText(title: title, rich: out)
        }

        if headingIdx.count >= 2 {
            if headingIdx[0] > 0 {
                let pre = lines[0..<headingIdx[0]]
                if pre.contains(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
                    chapters.append(build(pre, title: fallbackTitle, heading: nil))
                }
            }
            for (k, h) in headingIdx.enumerated() {
                let end = k + 1 < headingIdx.count ? headingIdx[k + 1] : lines.count
                let body = lines[(h + 1)..<end]
                chapters.append(build(body, title: lines[h].text.trimmingCharacters(in: .whitespaces), heading: lines[h]))
            }
        } else {
            chapters.append(build(lines[...], title: fallbackTitle, heading: nil))
        }
        return chapters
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
