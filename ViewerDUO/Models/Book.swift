import Foundation

enum BookFormat: String, Codable, CaseIterable {
    case pdf, epub, txt, zip, rar
    /// A folder of numbered image files copied into the library.
    case images

    static func from(ext: String) -> BookFormat? {
        switch ext.lowercased() {
        case "pdf": return .pdf
        case "epub": return .epub
        case "txt", "text", "md": return .txt
        case "zip", "cbz": return .zip
        case "rar", "cbr": return .rar
        default: return nil
        }
    }

    var label: String {
        switch self {
        case .pdf: return "PDF"
        case .epub: return "EPUB"
        case .txt: return "TEXT"
        case .zip: return "ZIP"
        case .rar: return "RAR"
        case .images: return "IMG"
        }
    }

    var isImageArchive: Bool { self == .zip || self == .rar }
    var isImageBook: Bool { isImageArchive || self == .images }
    /// Text-based formats are re-paginated whenever the page size or typography changes.
    var isReflowable: Bool { self == .txt || self == .epub }
}

struct Bookmark: Codable, Identifiable, Hashable {
    var id: UUID
    var page: Int
    /// Character offset for reflowable books so the bookmark survives re-pagination.
    var offset: Int
    var label: String
    var createdAt: Date
    var note: String? = nil
}

/// A passage marked with the highlighter, kept with the words it covers.
struct Highlight: Codable, Identifiable, Hashable {
    /// Marker colours. `line` is a pen line under the words instead of a wash of colour.
    enum Ink: String, Codable, CaseIterable {
        case lemon, leaf, sky, rose, line
    }

    var id: UUID
    /// Page at the time of marking. For a PDF this is the page itself; text books find the page from `offset`.
    var page: Int
    /// First character: counted from the start of the book for text books, from the start of the page for a PDF.
    var offset: Int
    var length: Int
    var text: String
    var ink: Ink
    var note: String?
    var createdAt: Date

    init(id: UUID = UUID(), page: Int, offset: Int, length: Int, text: String, ink: Ink, note: String? = nil, createdAt: Date = Date()) {
        self.id = id
        self.page = page
        self.offset = offset
        self.length = length
        self.text = text
        self.ink = ink
        self.note = note
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        offset = try c.decode(Int.self, forKey: .offset)
        length = try c.decode(Int.self, forKey: .length)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        // A colour added by a later version must not make the whole book unreadable to this one.
        ink = (try? c.decode(Ink.self, forKey: .ink)) ?? .lemon
        note = try c.decodeIfPresent(String.self, forKey: .note)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }

    var range: NSRange { NSRange(location: offset, length: length) }

    /// The words as they are shown, copied and shared. `text` itself stays as it was on the page, character for character.
    var quote: String { Self.tidy(text) }
}

extension Highlight {
    /// Takes out picture placeholders and the line breaks a PDF has at the end of every line.
    static func tidy(_ raw: String) -> String {
        let lines = raw.replacingOccurrences(of: "\u{FFFC}", with: "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var out = ""
        for line in lines {
            guard let last = out.last, let first = line.first else { out += line; continue }
            if "。．.！？!?」』）)”\"…―".contains(last) {
                out += "\n"                         // a sentence ended here: most likely a paragraph
            } else if last == "-", first.isLowercase {
                out.removeLast()                    // a word divided at the end of the line
            } else if last.isASCII && first.isASCII {
                out += " "
            }
            out += line
        }
        return out
    }

    private func cut(from a: Int, to b: Int) -> Highlight? {
        guard a < b else { return nil }
        var h = self
        h.offset = a
        h.length = b - a
        let ns = text as NSString
        if ns.length == length { h.text = ns.substring(with: NSRange(location: a - offset, length: b - a)) }
        return h
    }

    /// The marks of a book after a new one has been drawn, and the one that now covers the chosen words. Ink replaces
    /// what lies under it, strokes of one colour grow together, what sticks out stays, and no note is lost.
    /// `byPage`: offsets start again on every page (PDF) instead of running through the book.
    static func painting(_ new: Highlight, over marks: [Highlight], byPage: Bool) -> (marks: [Highlight], id: UUID) {
        let lo = new.offset, hi = new.offset + new.length
        func touches(_ old: Highlight) -> Bool {
            (!byPage || old.page == new.page) && old.offset < hi && old.offset + old.length > lo
        }
        if let same = marks.first(where: { touches($0) && $0.ink == new.ink && $0.offset <= lo && $0.offset + $0.length >= hi }) {
            return (marks, same.id)
        }
        var mark = new
        var out: [Highlight] = []
        for old in marks {
            guard touches(old) else { out.append(old); continue }
            let before = old.cut(from: old.offset, to: lo), after = old.cut(from: hi, to: old.offset + old.length)
            if old.ink == new.ink || (before == nil && after == nil) {
                if old.ink == new.ink {
                    if let before {
                        mark.text = before.text + mark.text
                        mark.offset = before.offset
                        mark.length += before.length
                        mark.page = min(mark.page, before.page)
                    }
                    if let after {
                        mark.text += after.text
                        mark.length += after.length
                    }
                }
                let notes = [mark.note, old.note].compactMap { $0 }.filter { !$0.isEmpty }
                mark.note = notes.isEmpty ? nil : notes.joined(separator: "\n")
                continue
            }
            if let before { out.append(before) }
            if var after {
                // Cut in two: the second half is a mark of its own, the note stays with the first.
                if before != nil {
                    after.id = UUID()
                    after.note = nil
                }
                out.append(after)
            }
        }
        out.append(mark)
        out.sort { byPage && $0.page != $1.page ? $0.page < $1.page : $0.offset < $1.offset }
        return (out, mark.id)
    }
}

struct Book: Identifiable, Codable, Equatable, Hashable {
    var id: UUID
    var title: String
    var author: String
    var fileName: String
    var format: BookFormat
    var addedAt: Date
    var lastOpened: Date?
    var lastPage: Int
    var lastOffset: Int
    var pageCount: Int
    var bookmarks: [Bookmark]
    /// Per-book overrides; nil means "follow the global setting".
    var rightToLeft: Bool?
    var verticalText: Bool?
    /// "curl" or "slide"; nil follows the global setting.
    var turnStyle: String?
    var hue: Double
    /// Time spent with the book open in the foreground, in seconds.
    var readingSeconds: Double
    /// Optional so older library indexes decode without a migration.
    var favorite: Bool? = nil
    /// Nil follows the global layout setting, preserving older libraries.
    var layoutOverride: String? = nil
    var trimMargins: Bool? = nil
    /// Pictures of two facing pages are shown as two pages. Nil until the book has been opened with such pictures in it.
    var divideSpreads: Bool? = nil
    /// Marked passages. Nil in libraries written before 1.3.
    var highlights: [Highlight]? = nil
    /// Reading speed, measured only while turning forward page by page: time spent, and the share of the book it covered.
    var paceSeconds: Double? = nil
    var paceProgress: Double? = nil
    /// When the last page was first reached.
    var finishedAt: Date? = nil
    /// The work this is, if it was fetched as one of the classics ("aozora:1567").
    var origin: String? = nil
    /// The cover chosen by the reader, as written by `Dress`. Nil: the one the book came with.
    var cover: String? = nil

    init(id: UUID, title: String, author: String = "", fileName: String, format: BookFormat, addedAt: Date,
         lastOpened: Date? = nil, lastPage: Int = 0, lastOffset: Int = 0, pageCount: Int = 0,
         bookmarks: [Bookmark] = [], rightToLeft: Bool? = nil, verticalText: Bool? = nil, turnStyle: String? = nil, hue: Double? = nil, readingSeconds: Double = 0) {
        self.id = id
        self.title = title
        self.author = author
        self.fileName = fileName
        self.format = format
        self.addedAt = addedAt
        self.lastOpened = lastOpened
        self.lastPage = lastPage
        self.lastOffset = lastOffset
        self.pageCount = pageCount
        self.bookmarks = bookmarks
        self.rightToLeft = rightToLeft
        self.verticalText = verticalText
        self.turnStyle = turnStyle
        self.readingSeconds = readingSeconds
        self.hue = hue ?? Double(id.uuidString.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 360) / 360.0
    }

    enum CodingKeys: String, CodingKey {
        case id, title, author, fileName, format, addedAt, lastOpened, lastPage, lastOffset, pageCount, bookmarks, rightToLeft, verticalText, turnStyle, hue, readingSeconds, favorite, layoutOverride, trimMargins, divideSpreads
        case highlights, paceSeconds, paceProgress, finishedAt, origin, cover
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(UUID.self, forKey: .id)
        self.init(id: id,
                  title: try c.decode(String.self, forKey: .title),
                  author: try c.decodeIfPresent(String.self, forKey: .author) ?? "",
                  fileName: try c.decode(String.self, forKey: .fileName),
                  format: try c.decode(BookFormat.self, forKey: .format),
                  addedAt: try c.decode(Date.self, forKey: .addedAt),
                  lastOpened: try c.decodeIfPresent(Date.self, forKey: .lastOpened),
                  lastPage: try c.decodeIfPresent(Int.self, forKey: .lastPage) ?? 0,
                  lastOffset: try c.decodeIfPresent(Int.self, forKey: .lastOffset) ?? 0,
                  pageCount: try c.decodeIfPresent(Int.self, forKey: .pageCount) ?? 0,
                  bookmarks: try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? [],
                  rightToLeft: try c.decodeIfPresent(Bool.self, forKey: .rightToLeft),
                  verticalText: try c.decodeIfPresent(Bool.self, forKey: .verticalText),
                  turnStyle: try c.decodeIfPresent(String.self, forKey: .turnStyle),
                  hue: try c.decodeIfPresent(Double.self, forKey: .hue),
                  readingSeconds: try c.decodeIfPresent(Double.self, forKey: .readingSeconds) ?? 0)
        self.favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite)
        self.layoutOverride = try c.decodeIfPresent(String.self, forKey: .layoutOverride)
        self.trimMargins = try c.decodeIfPresent(Bool.self, forKey: .trimMargins)
        self.divideSpreads = try c.decodeIfPresent(Bool.self, forKey: .divideSpreads)
        // One unreadable mark is dropped on its own instead of taking the book with it.
        self.highlights = try c.decodeIfPresent([Lossy<Highlight>].self, forKey: .highlights)?.compactMap(\.value)
        self.paceSeconds = try c.decodeIfPresent(Double.self, forKey: .paceSeconds)
        self.paceProgress = try c.decodeIfPresent(Double.self, forKey: .paceProgress)
        self.finishedAt = try c.decodeIfPresent(Date.self, forKey: .finishedAt)
        self.origin = try c.decodeIfPresent(String.self, forKey: .origin)
        self.cover = try c.decodeIfPresent(String.self, forKey: .cover)
    }

    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    var progress: Double {
        guard pageCount > 1 else { return 0 }
        return min(1, max(0, Double(lastPage) / Double(pageCount - 1)))
    }

    /// How to divide spreads when opening: as chosen, or as the pictures suggest while no page number is in use yet.
    var dividing: Bool? { divideSpreads ?? (lastPage == 0 && bookmarks.isEmpty ? nil : false) }

    var dress: Dress? {
        get { cover.flatMap(Dress.init(rawValue:)) }
        set { cover = newValue?.rawValue }
    }

    /// Whether the cover is a picture. The others are drawn from the title alone.
    var wearsPicture: Bool {
        switch dress {
        case .picture: return true
        case .bound: return false
        case nil: return format != .txt
        }
    }

    enum Shelf { case unread, reading, finished }

    var shelf: Shelf {
        if finishedAt != nil || (pageCount > 1 && progress >= 0.995) { return .finished }
        return lastOpened == nil ? .unread : .reading
    }

    /// Seconds needed for `share` of the book (0...1) at this reader's own speed; nil until there is enough to go by.
    func estimatedSeconds(for share: Double) -> Double? {
        guard let s = paceSeconds, let p = paceProgress, s >= 60, p > 0.0005, share > 0 else { return nil }
        return share * s / p
    }

    /// Adds one page turned while reading on. Flicking through and pages left open are not reading speed.
    mutating func recordPace(seconds: Double, share: Double) {
        guard seconds >= 3, seconds <= 300, share > 0, share < 0.2 else { return }
        // Older reading counts for less, so the estimate follows a change of pace within a sitting or two.
        let keep = (paceSeconds ?? 0) > 1800 ? 0.94 : 1.0
        paceSeconds = (paceSeconds ?? 0) * keep + seconds
        paceProgress = (paceProgress ?? 0) * keep + share
    }
}

/// A cover the reader gave a book in place of its own.
enum Dress: Equatable, RawRepresentable {
    /// A picture of theirs. The word is a new one for every picture, so that old ones are not mistaken for it.
    case picture(String)
    /// One of our bindings in one of the old colours, by their numbers.
    case bound(style: Int, dye: Int)

    init?(rawValue: String) {
        let parts = rawValue.components(separatedBy: "-")
        guard parts.count == 2 else { return nil }
        if parts[0] == "picture" {
            self = .picture(parts[1])
        } else if let style = Int(parts[0]), let dye = Int(parts[1]), style >= 0, dye >= 0 {
            self = .bound(style: style, dye: dye)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .picture(let word): return "picture-\(word)"
        case .bound(let style, let dye): return "\(style)-\(dye)"
        }
    }
}

struct Chapter: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let page: Int
    let depth: Int
    /// First character of the chapter in a text book. Page numbers change with the type size; this does not.
    let offset: Int?

    init(title: String, page: Int, depth: Int = 0, offset: Int? = nil) {
        self.title = title
        self.page = page
        self.depth = depth
        self.offset = offset
    }
}

struct SearchHit: Identifiable {
    let id = UUID()
    let page: Int
    let snippet: String
    /// The match itself, in the same counting as `Highlight.offset`; lets the page light up the words that were found.
    var range: NSRange? = nil
}
