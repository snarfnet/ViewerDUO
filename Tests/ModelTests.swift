import Foundation

func testBookModel(_ old: Data) throws {
    var b = try JSONDecoder().decode(Book.self, from: old)
    check(b.highlights == nil && b.paceSeconds == nil && b.finishedAt == nil, "old book has no new fields")
    equal(b.shelf, .unread)
    b.lastOpened = Date()
    equal(b.shelf, .reading)
    b.highlights = [Highlight(page: 3, offset: 120, length: 5, text: "銀河の岸", ink: .rose, note: "すき")]
    b.lastPage = 99
    equal(b.shelf, .finished)
    let json = try JSONEncoder().encode(b)
    equal(try JSONDecoder().decode(Book.self, from: json), b, "book round trip")

    // One damaged mark must not cost the others, and an unknown colour falls back.
    var text = String(decoding: json, as: UTF8.self)
    text = text.replacingOccurrences(of: "\"ink\":\"rose\"", with: "\"ink\":\"glitter\"")
    equal(try JSONDecoder().decode(Book.self, from: Data(text.utf8)).highlights?.first?.ink, .lemon)
    text = text.replacingOccurrences(of: "\"length\":5", with: "\"length\":\"five\"")
    equal(try JSONDecoder().decode(Book.self, from: Data(text.utf8)).highlights?.count, 0)

    // Pace: 100 pages at 30 s each.
    var p = Book(id: UUID(), title: "t", fileName: "f", format: .txt, addedAt: Date(), pageCount: 101)
    equal(p.estimatedSeconds(for: 0.5), nil)
    for _ in 0..<20 { p.recordPace(seconds: 30, share: 0.01) }
    check(abs((p.estimatedSeconds(for: 0.5) ?? 0) - 1500) < 1, "half the book takes 25 minutes")
    p.recordPace(seconds: 0.4, share: 0.01)    // flicking
    p.recordPace(seconds: 4000, share: 0.01)   // left open
    p.recordPace(seconds: 30, share: -0.1)
    check(abs((p.estimatedSeconds(for: 0.5) ?? 0) - 1500) < 1, "flicking and pauses do not count")
}

func testReadingLog() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    cal.firstWeekday = 1
    func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h))!
    }
    var log = ReadingLog()
    let a = UUID(), b = UUID()
    let now = d(2026, 12, 24, 23)
    equal(log.streak(asOf: now, calendar: cal), 0)
    for day in [20, 21, 22, 23] { log.add(seconds: 600, pages: 5, book: a, on: d(2026, 12, day), calendar: cal) }
    equal(log.streak(asOf: now, calendar: cal), 4, "today is still open")
    log.add(seconds: 30, pages: 1, book: b, on: now, calendar: cal)
    equal(log.streak(asOf: now, calendar: cal), 4, "half a minute is not a day of reading")
    log.add(seconds: 1200, pages: 9, book: b, on: now, calendar: cal)
    equal(log.streak(asOf: now, calendar: cal), 5)
    equal(log.day(now, calendar: cal).pages, 10)
    equal(log.mainBook(on: now, calendar: cal), b)
    equal(log.streak(asOf: d(2026, 12, 26), calendar: cal), 0, "a missed day ends it")
    let week = log.recent(7, asOf: now, calendar: cal)
    equal(week.count, 7)
    equal(week.last?.day.seconds, 1230)
    equal(week.first?.day.seconds, 0)
    // Across a year boundary, and a day that starts at midnight in the reader's zone rather than in UTC.
    log.add(seconds: 100, pages: 1, book: a, on: d(2027, 1, 1, 0), calendar: cal)
    equal(ReadingLog.key(d(2027, 1, 1, 0), calendar: cal), "2027-01-01")
    let grid = ReadingLog.monthGrid(containing: now, calendar: cal)
    equal(grid.count, 5)
    equal(grid[0].filter { $0 == nil }.count, 2, "December 2026 starts on a Tuesday")
    equal(grid.flatMap { $0 }.compactMap { $0 }.count, 31)
    equal(ReadingLog.monthGrid(containing: d(2026, 2, 3), calendar: cal).flatMap { $0 }.compactMap { $0 }.count, 28)
    let round = try? JSONDecoder().decode(ReadingLog.self, from: JSONEncoder().encode(log))
    equal(round, log)
}

func testPainting() {
    // Ten characters per mark, cut from this line.
    let line = "0123456789abcdefghijABCDEFGHIJ" as NSString
    func mark(_ a: Int, _ b: Int, _ ink: Highlight.Ink, page: Int = 0, note: String? = nil) -> Highlight {
        Highlight(page: page, offset: a, length: b - a, text: line.substring(with: NSRange(location: a, length: b - a)), ink: ink, note: note)
    }
    func show(_ marks: [Highlight]) -> [String] { marks.map { "\($0.offset)-\($0.offset + $0.length) \($0.ink.rawValue) \($0.text)" + ($0.note.map { " [\($0)]" } ?? "") } }

    let old = mark(5, 15, .lemon, note: "n")
    // Same colour inside: nothing changes and the old mark is the answer.
    var r = Highlight.painting(mark(7, 10, .lemon), over: [old], byPage: false)
    equal(show(r.marks), show([old]))
    equal(r.id, old.id)
    // Same colour, overlapping: one longer mark.
    r = Highlight.painting(mark(10, 20, .lemon), over: [old], byPage: false)
    equal(show(r.marks), ["5-20 lemon 56789abcdefghij [n]"])
    r = Highlight.painting(mark(0, 8, .lemon, note: "m"), over: [old], byPage: false)
    equal(show(r.marks), ["0-15 lemon 0123456789abcde [m\nn]"])
    // A bridge between two marks joins them.
    r = Highlight.painting(mark(4, 21, .sky), over: [mark(0, 5, .sky), mark(20, 25, .sky)], byPage: false)
    equal(show(r.marks), ["0-25 sky 0123456789abcdefghijABCDE"])
    // Another colour takes the place of what it covers.
    r = Highlight.painting(mark(8, 12, .rose), over: [old], byPage: false)
    equal(show(r.marks), ["5-8 lemon 567 [n]", "8-12 rose 89ab", "12-15 lemon cde"])
    equal(Set(r.marks.map(\.id)).count, 3)
    r = Highlight.painting(mark(0, 20, .rose), over: [old], byPage: false)
    equal(show(r.marks), ["0-20 rose 0123456789abcdefghij [n]"], "the note of a covered mark moves over")
    r = Highlight.painting(mark(12, 20, .leaf), over: [old], byPage: false)
    equal(show(r.marks), ["5-12 lemon 56789ab [n]", "12-20 leaf cdefghij"])
    // Touching without overlapping leaves both alone, and pages of a PDF count separately.
    equal(Highlight.painting(mark(15, 20, .lemon), over: [old], byPage: false).marks.count, 2)
    r = Highlight.painting(mark(5, 15, .rose, page: 3), over: [mark(5, 15, .lemon, page: 7), mark(0, 3, .leaf, page: 1)], byPage: true)
    equal(r.marks.map(\.page), [1, 3, 7])
    // Text books are ordered by place, whatever the page number was when the mark was made.
    r = Highlight.painting(mark(0, 3, .rose, page: 9), over: [mark(5, 15, .lemon, page: 2)], byPage: false)
    equal(r.marks.map(\.offset), [0, 5])

    equal(Highlight.tidy(" 吾輩は猫で\nある。名前は\nまだ無い。\n　どこで\u{FFFC}生れたか"), "吾輩は猫である。名前はまだ無い。\nどこで生れたか")
    equal(Highlight.tidy("It was a won-\nderful day\nin May.\nThe end"), "It was a wonderful day in May.\nThe end")
}

func testSeries() {
    func s(_ t: String) -> String { SeriesName.parse(t).map { "\($0.name)|\($0.volume)" } ?? "-" }
    equal(s("鬼滅の刃 第1巻"), "鬼滅の刃|1")
    equal(s("鬼滅の刃　第２３巻 幾星霜を煌めく命"), "鬼滅の刃|23")
    equal(s("呪術廻戦（3）"), "呪術廻戦|3")
    equal(s("ONE PIECE v012"), "ONE PIECE|12")
    equal(s("One Piece, Vol. 3 (Color)"), "One Piece|3")
    equal(s("Sherlock_Holmes_02"), "Sherlock_Holmes|2")
    equal(s("進撃の巨人34"), "進撃の巨人|34")
    equal(s("カラマーゾフの兄弟（上）"), "カラマーゾフの兄弟|1")
    equal(s("カラマーゾフの兄弟 下巻"), "カラマーゾフの兄弟|3")
    equal(s("こころ中巻"), "こころ|2")
    equal(s("宮本武蔵 02 地の巻"), "宮本武蔵|2")
    equal(s("銭形平次捕物控 001 金色の処女"), "銭形平次捕物控|1")
    equal(SeriesName.parse("宮本武蔵 02 地の巻")?.label, "地の巻")
    equal(SeriesName.parse("こころ中巻")?.label, L10n.t("中巻", "Vol. 2"))
    equal(s("歩兵第 12 連隊"), "歩兵第|12", "only stacked if there are more of them")
    // Titles that only look like volumes.
    equal(s("天下"), "-")
    equal(s("地下"), "-")
    equal(s("1984"), "-")
    equal(s("2001年宇宙の旅"), "-")
    equal(s("走れメロス"), "-")
    equal(s("第1巻"), "-", "no name left")
    equal(s("3回目の話"), "-")
    equal(SeriesName.parse("ＯＮＥ　ＰＩＥＣＥ 1")?.key, SeriesName.parse("One Piece 2")?.key)

    func book(_ t: String, opened: Double? = nil, finished: Bool = false) -> Book {
        var b = Book(id: UUID(), title: t, fileName: "x", format: .zip, addedAt: Date(timeIntervalSince1970: 0), lastOpened: opened.map(Date.init(timeIntervalSince1970:)), pageCount: 10)
        if finished { b.finishedAt = Date(timeIntervalSince1970: 1) }
        return b
    }
    let shelf = [book("B 3"), book("A"), book("B 1", opened: 5, finished: true), book("B 2", opened: 9), book("C 1")]
    let items = ShelfItem.group(shelf)
    equal(items.map(\.title), ["B", "A", "C 1"], "one volume alone is no series")
    equal(items[0].books.map(\.title), ["B 1", "B 2", "B 3"])
    equal(items[0].front.title, "B 2")
    equal(ShelfItem.next(after: shelf[2], in: shelf)?.title, "B 2")
    equal(ShelfItem.next(after: shelf[3], in: shelf)?.title, "B 3")
    equal(ShelfItem.next(after: shelf[0], in: shelf)?.title, nil)
    equal(ShelfItem.next(after: shelf[1], in: shelf)?.title, nil)
}
