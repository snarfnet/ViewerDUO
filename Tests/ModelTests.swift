import Foundation

func testBookModel(_ old: Data) throws {
    var b = try JSONDecoder().decode(Book.self, from: old)
    check(b.highlights == nil && b.paceSeconds == nil && b.finishedAt == nil, "old book has no new fields")
    check(b.cover == nil && b.dress == nil && b.wearsPicture == (b.format != .txt), "old book wears its own cover")
    equal(b.shelf, .unread)
    b.lastOpened = Date()
    equal(b.shelf, .reading)
    b.highlights = [Highlight(page: 3, offset: 120, length: 5, text: "銀河の岸", ink: .rose, note: "すき")]
    b.lastPage = 99
    equal(b.shelf, .finished)
    let json = try JSONEncoder().encode(b)
    equal(try JSONDecoder().decode(Book.self, from: json), b, "book round trip")
    // Another cover, and what is not one.
    var dressed = b
    for dress in [Dress.picture("0A1B2C3D"), .bound(style: 3, dye: 9), .bound(style: 0, dye: 0)] {
        dressed.dress = dress
        equal(try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(dressed)).dress, dress, "cover round trip")
    }
    check(!dressed.wearsPicture, "a binding is no picture")
    dressed.dress = .picture("0A1B2C3D")
    check(dressed.wearsPicture, "a picture is one")
    dressed.dress = nil
    check(dressed == b, "back in its own cover")
    for wrong in ["", "-", "cloth", "3", "x-4", "3-y", "-1-2"] { check(Dress(rawValue: wrong) == nil, "no cover: \(wrong)") }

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

func testSpines() {
    func b(_ t: String, _ pages: Int) -> Book { Book(id: UUID(), title: t, fileName: "x", format: .txt, addedAt: Date(), pageCount: pages) }
    check((0...40).map { SpineRow.breadth($0 * 50 + 1) }.allSatisfy { $0 >= 20 && $0 <= 46 } && SpineRow.breadth(900) > SpineRow.breadth(300), "a thick book has a broad back")
    equal(SpineRow.breadth(0), SpineRow.breadth(160), "a book never opened is of middling size")
    equal(SpineRow.height("呪術廻戦（3）", in: 168), SpineRow.height("呪術廻戦（11）", in: 168), "volumes of a series are of one height")
    let books = (0..<61).map { b("Book \(Character(UnicodeScalar(65 + $0 % 26)!)) of \($0 * 7919 % 101) stars", $0 * 53 % 900) }
    for width in [CGFloat(346), 700, 60] {
        let rows = SpineRow.fill(books, width: width, room: 168)
        equal(rows.flatMap(\.places).map(\.id), books.map(\.id), "every book has its place, in the same order")
        check(rows.allSatisfy { r in r.places.allSatisfy { $0.x >= 0 && $0.x + $0.size.width <= width && $0.size.height <= 168 && $0.size.height > 140 } }, "no book sticks out")
        check(rows.allSatisfy { r in zip(r.places, r.places.dropFirst()).allSatisfy { $0.x + $0.size.width < $1.x } }, "no two books in one place")
        check(rows.dropLast().allSatisfy { r in r.places.allSatisfy { $0.lean == 0 } }, "only the last book leans")
    }
    let few = SpineRow.fill(Array(books.prefix(5)), width: 346, room: 168)
    check(few.count == 1 && few[0].places[4].lean == 7 && few[0].places[4].x > few[0].places[3].x + few[0].places[3].size.width + 12, "with room to spare the last one leans")
    check(SpineRow.fill(Array(books.prefix(1)), width: 346, room: 168)[0].places[0].lean == 0 && SpineRow.fill([], width: 346, room: 168).isEmpty, "a single book stands upright")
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

/// The time a page stays when the book turns its own pages.
func testAutoPace() {
    equal(AutoPace.step(from: 5, by: 1), 6)
    equal(AutoPace.step(from: 5, by: -1), 4)
    equal(AutoPace.step(from: 2, by: -1), 2, "never shorter than two seconds")
    equal(AutoPace.step(from: 20, by: 1), 25)
    equal(AutoPace.step(from: 20, by: -1), 19)
    equal(AutoPace.step(from: 62, by: 1), 70, "onto the grid of the step")
    equal(AutoPace.step(from: 62, by: -1), 60)
    equal(AutoPace.step(from: 60, by: -1), 55)
    equal(AutoPace.step(from: 180, by: 1), 210)
    equal(AutoPace.step(from: 180, by: -1), 170)
    equal(AutoPace.step(from: 600, by: 1), 600, "never longer than ten minutes")
    equal(AutoPace.step(from: 9999, by: -1), 570)
    // Up from the shortest and down again passes the same places.
    var up: [Int] = [], s = AutoPace.shortest
    while s < AutoPace.longest { up.append(s); s = AutoPace.step(from: s, by: 1) }
    var down: [Int] = []
    while s > AutoPace.shortest { s = AutoPace.step(from: s, by: -1); down.append(s) }
    equal(up, down.reversed(), "the way down is the way up")
    check(AutoPace.usual.allSatisfy(up.contains), "the usual paces lie on the way")
    equal([45, 60, 90, 120, 1].map(AutoPace.words), L10n.isJa ? ["45秒", "1分", "1分30秒", "2分", "1秒"] : ["45 seconds", "1 minute", "1 min 30 s", "2 minutes", "1 second"])
}
