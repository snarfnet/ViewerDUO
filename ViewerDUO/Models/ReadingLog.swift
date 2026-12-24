import Foundation

/// How long was read on each day. Plain data without any view code, so the counting can be tested on its own.
struct ReadingLog: Codable, Equatable {
    struct Day: Codable, Equatable {
        var seconds: Double = 0
        var pages: Int = 0
        /// Seconds per book (UUID string), to show what was read that day.
        var books: [String: Double] = [:]
    }

    /// Keyed by "yyyy-MM-dd" in the reader's own calendar.
    private(set) var days: [String: Day] = [:]

    static func key(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    mutating func add(seconds: Double, pages: Int, book: UUID, on date: Date = Date(), calendar: Calendar = .current) {
        guard seconds > 0 || pages > 0 else { return }
        let k = Self.key(date, calendar: calendar)
        var d = days[k] ?? Day()
        d.seconds += max(0, seconds)
        d.pages += max(0, pages)
        if seconds > 0 { d.books[book.uuidString, default: 0] += seconds }
        days[k] = d
    }

    func day(_ date: Date, calendar: Calendar = .current) -> Day {
        days[Self.key(date, calendar: calendar)] ?? Day()
    }

    /// The book read longest on that day.
    func mainBook(on date: Date, calendar: Calendar = .current) -> UUID? {
        day(date, calendar: calendar).books.max { a, b in a.value != b.value ? a.value < b.value : a.key < b.key }
            .flatMap { UUID(uuidString: $0.key) }
    }

    /// Days in a row with at least a minute of reading, ending today, or yesterday while today is still open.
    func streak(asOf now: Date = Date(), calendar: Calendar = .current) -> Int {
        var date = calendar.startOfDay(for: now)
        if day(date, calendar: calendar).seconds < Self.countsFrom {
            guard let y = calendar.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = y
        }
        var n = 0
        while day(date, calendar: calendar).seconds >= Self.countsFrom {
            n += 1
            guard let y = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = y
        }
        return n
    }

    static let countsFrom: Double = 60

    /// The last `count` days, oldest first.
    func recent(_ count: Int, asOf now: Date = Date(), calendar: Calendar = .current) -> [(date: Date, day: Day)] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { back in
            calendar.date(byAdding: .day, value: -back, to: today).map { ($0, day($0, calendar: calendar)) }
        }
    }

    var totalSeconds: Double { days.values.reduce(0) { $0 + $1.seconds } }

    /// The weeks of a month as rows of seven, nil where the row belongs to the neighbouring month.
    static func monthGrid(containing date: Date, calendar: Calendar = .current) -> [[Date?]] {
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let lead = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        for i in 0..<count { cells.append(calendar.date(byAdding: .day, value: i, to: month.start)) }
        while cells.count % 7 != 0 { cells.append(nil) }
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }
}
