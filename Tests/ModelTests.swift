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
