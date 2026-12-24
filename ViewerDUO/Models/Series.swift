import Foundation

/// Finds out from a title which series a book belongs to and which volume it is, so the volumes can share one place on
/// the shelf and the next one can be offered at the end of the last.
struct SeriesName: Equatable {
    /// The title without its volume, as it is shown.
    let name: String
    let volume: Int
    /// The volume as it was written: "12", "上".
    let mark: String
    /// The name of the volume itself: 地の巻.
    var part: String? = nil

    /// What to call the volume where the name of the series is known.
    var label: String { part ?? L10n.t("\(mark)巻", "Vol. \(volume)") }

    /// Two titles with the same key belong together, whatever their spaces and capitals look like.
    var key: String { Self.key(for: name) }

    static func key(for name: String) -> String {
        String(narrow(name).lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0.value > 0x2E7F })
    }

    /// Full-width digits, letters, brackets and spaces as their plain counterparts; the length stays the same.
    private static func narrow(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0xFF01...0xFF5E: out.append(UnicodeScalar(u.value - 0xFEE0) ?? u)
            case 0x3000: out.append(" ")
            default: out.append(u)
            }
        }
        return String(out)
    }

    private static let patterns: [NSRegularExpression] = [
        // 第3巻, 3巻, 3集 — with or without something behind it
        #"^(.*?)[\s_\-~]*第?\s*(\d{1,4})\s*[巻卷集冊話號号](?!目).*$"#,
        // Vol. 3, v03, #3, No. 3
        #"^(.*?)[\s_\-,(\[]+(?:volume|vol|v|no|book|part|#)\.?\s*(\d{1,4})(?!\d).*$"#,
        // Title (3), Title [03]
        #"^(.*?)[\s_]*[(\[]\s*(\d{1,4})\s*[)\]]\s*$"#,
        // Title 3, Title_03, Title-3
        #"^(.*?)[\s_\-]+(\d{1,3})\s*$"#,
        // 漫画03 — digits right behind Japanese letters
        #"^(.*?[\u3040-\u30FF\u4E00-\u9FFF])(\d{1,3})\s*$"#,
        // 上巻, （下）, 前編 — only when set apart from the title, 地下 is no second volume of 地
        #"^(.*?)(?:[\s_]+[(\[]?|[(\[])(上|中|下|前|後)[巻編]?[)\]]?\s*$"#,
        #"^(.*?)()(上|中|下|前|後)[巻編]\s*$"#,
    ].map { try! NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    /// 宮本武蔵 02 地の巻: parts with names of their own, numbered with two or three digits.
    private static let named = try! NSRegularExpression(pattern: #"^(.*?[\u3040-\u30FF\u4E00-\u9FFF])\s+(\d{2,3})\s+(\S.*)$"#)

    private static let parts: [String: Int] = ["上": 1, "前": 1, "中": 2, "下": 3, "後": 3]

    private static var known: [String: SeriesName?] = [:]
    private static let lock = NSLock()

    /// Nil for a title that names no volume. Answers are remembered, because the shelf asks for every book each time.
    static func parse(_ title: String) -> SeriesName? {
        lock.lock(); defer { lock.unlock() }
        if let answer = known[title] { return answer }
        let answer = find(title)
        if known.count > 5000 { known.removeAll() }
        known[title] = .some(answer)
        return answer
    }

    private static func find(_ title: String) -> SeriesName? {
        let plain = narrow(title) as NSString
        for p in patterns {
            guard let m = p.firstMatch(in: plain as String, range: NSRange(location: 0, length: plain.length)) else { continue }
            let last = m.range(at: m.numberOfRanges - 1)
            guard last.location != NSNotFound else { continue }
            let mark = plain.substring(with: last)
            guard let volume = Int(mark) ?? parts[mark] else { continue }
            // `narrow` keeps the length, so the name can be taken from the title as it was written.
            let original = title as NSString
            guard original.length == plain.length else { return nil }
            let name = original.substring(with: m.range(at: 1)).trimmingCharacters(in: CharacterSet(charactersIn: " 　_-~,(（[［").union(.whitespaces))
            guard !key(for: name).isEmpty else { return nil }
            return SeriesName(name: name, volume: volume, mark: mark)
        }
        let whole = title as NSString
        if whole.length == plain.length, let m = named.firstMatch(in: plain as String, range: NSRange(location: 0, length: plain.length)), let volume = Int(plain.substring(with: m.range(at: 2))) {
            return SeriesName(name: whole.substring(with: m.range(at: 1)), volume: volume, mark: "\(volume)", part: whole.substring(with: m.range(at: 3)))
        }
        return nil
    }
}

/// One place on the shelf: a single book, or the volumes of a series.
struct ShelfItem: Identifiable, Equatable {
    let id: String
    let title: String
    /// In reading order.
    let books: [Book]

    var isSeries: Bool { books.count > 1 }

    /// The volume to show in front: the one being read, or the first one not finished yet.
    var front: Book {
        let reading = books.filter { $0.shelf == .reading }.max { ($0.lastOpened ?? .distantPast) < ($1.lastOpened ?? .distantPast) }
        return reading ?? books.first { $0.shelf != .finished } ?? books[0]
    }

    /// Books keep their order; a series stands where its first book would.
    static func group(_ books: [Book]) -> [ShelfItem] {
        var volumes: [String: [(volume: Int, book: Book)]] = [:]
        for b in books {
            if let s = SeriesName.parse(b.title) { volumes[s.key, default: []].append((s.volume, b)) }
        }
        var out: [ShelfItem] = []
        var placed = Set<String>()
        for b in books {
            guard let s = SeriesName.parse(b.title), let all = volumes[s.key], all.count > 1 else {
                out.append(ShelfItem(id: b.id.uuidString, title: b.title, books: [b]))
                continue
            }
            guard placed.insert(s.key).inserted else { continue }
            let sorted = all.enumerated().sorted { ($0.element.volume, $0.offset) < ($1.element.volume, $1.offset) }.map(\.element.book)
            out.append(ShelfItem(id: "series-" + s.key, title: s.name, books: sorted))
        }
        return out
    }

    /// The volume that follows `book`, if it is here.
    static func next(after book: Book, in books: [Book]) -> Book? {
        guard let s = SeriesName.parse(book.title) else { return nil }
        return books.compactMap { b -> (Int, Book)? in
            guard b.id != book.id, let o = SeriesName.parse(b.title), o.key == s.key, o.volume > s.volume else { return nil }
            return (o.volume, b)
        }.min { $0.0 < $1.0 }?.1
    }
}
