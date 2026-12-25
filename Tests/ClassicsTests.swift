import Foundation

private func resource(_ name: String) -> String { (try? String(contentsOfFile: "ViewerDUO/Resources/" + name, encoding: .utf8)) ?? "" }

func testClassics() {
    let openings = Opening.parse(resource("openings_ja.tsv"), home: .aozora)
    check(openings.count > 250, "opening lines are read")
    check(openings.count == resource("openings_ja.tsv").split(separator: "\n").count, "every line of the openings can be read")
    check(Set(openings.map(\.id)).count == openings.count, "no work has two openings")
    check(openings.allSatisfy { $0.text.count >= 9 && $0.text.count <= 110 && !$0.work.title.isEmpty && !$0.work.author.isEmpty }, "openings fit a card")
    check(ClassicGenre.allCases.allSatisfy { g in openings.filter { $0.genre == g }.count >= 12 }, "every shelf has books on it")
    check(openings.first { $0.id == "aozora:1565" }?.text.components(separatedBy: "\n").count == 3, "line breaks in an opening")

    let english = Opening.parse(resource("openings_en.tsv"), home: .standard)
    check(english.count > 100 && english.count == resource("openings_en.tsv").split(separator: "\n").count, "every line of the English openings can be read")
    check(Set(english.map(\.id)).count == english.count, "no English work has two openings")
    check(english.allSatisfy { $0.text.count >= 40 && $0.text.count <= 345 && $0.work.minutes > 20 && $0.work.addresses.count == 1 }, "English openings fit a card")
    check(ClassicGenre.allCases.allSatisfy { g in english.filter { $0.genre == g }.count >= 10 }, "every English shelf has books on it")

    let hands = (0..<openings.count).map { Opening.deal(openings, day: 9000 + $0) }
    check(Set(hands.map { $0[0].id }).count == openings.count, "every work has its day before one comes again")
    check(hands[0].count == openings.count && Set(hands[0].map(\.id)).count == openings.count, "a hand holds every card once")
    check(hands[0].dropFirst().map(\.id) != hands[1].dropFirst().map(\.id), "another order every day")
    check(Opening.deal(openings, day: 5) == Opening.deal(openings, day: 5), "the same order all day long")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
    let evening = Date(timeIntervalSince1970: 1_798_037_999), midnight = evening.addingTimeInterval(1)
    check(Opening.day(midnight, calendar: calendar) == Opening.day(evening, calendar: calendar) + 1, "a new day begins at midnight")

    let begun = Date()
    let all = ClassicCatalogue(resource("aozora.tsv"), famous: Set(openings.map(\.id)))
    print("The catalogue of \(all.works.count) works took \(String(format: "%.2f", Date().timeIntervalSince(begun))) s")
    check(all.works.count > 16_000 && all.authors.count > 1000, "the catalogue is read")
    let known = Set(all.works.map(\.id))
    check(known.count == all.works.count, "every work has a number of its own")
    check(openings.allSatisfy { known.contains($0.id) }, "every opening belongs to a work in the catalogue")
    let addresses = Set(all.works.map(\.path))
    check(openings.allSatisfy { addresses.contains($0.work.path) }, "openings and catalogue name the same files")
    check(all.works.allSatisfy { $0.addresses.count == 2 && $0.page != nil && !$0.author.isEmpty }, "every work can be fetched")

    func first(_ q: String) -> Classic? { all.find(q).works.first?.first }
    check(first("走れメロス")?.id == "aozora:1567", "found by title")
    check(first("はしれめろす")?.id == "aozora:1567", "found by reading")
    check(first("こころ 漱石")?.title == "こころ" && first("漱石　こころ")?.author == "夏目漱石", "title and author together")
    check(first("ﾗｼｮｳﾓﾝ") == nil && first("らしょうもん")?.title == "羅生門", "reading with small kana")
    check(first("銀河鉄道の夜")?.id == "aozora:43737", "the well-known version comes first")
    check(all.find("夏目漱石").authors.first?.name == "夏目漱石" && all.find("夏目漱石").works.first?.first.author == "夏目漱石", "found by author")
    check(all.find("なつめそうせき").authors.first?.name == "夏目漱石", "author found by reading")
    check(all.find("芥川竜之介").authors.first?.name == "芥川龍之介", "old and new characters are the same")
    check(all.find("  ").works.isEmpty && all.find("").authors.isEmpty && all.find("ぬるぽがっ").works.isEmpty, "nothing asked, nothing found")
    let musashi = all.find("宮本武蔵 吉川").works.first
    check(musashi?.isSeries == true && musashi?.parts.count == 8 && musashi?.parts.compactMap(\.part) == Array(1...8), "parts of one work stand together, in order")
    check(musashi?.parts[1].name == "宮本武蔵 02 地の巻", "a part is named after the work")
    check(all.parts(of: musashi!.parts[3]).map(\.id) == musashi?.parts.map(\.id), "the other parts of a part")
    if let soseki = all.author(named: "夏目漱石") {
        let shelf = all.works(by: soseki)
        check(shelf.count > 60 && shelf.prefix(9).allSatisfy { s in openings.contains { $0.id == s.id } }, "an author's best known works come first")
    } else { check(false, "夏目漱石 is an author") }

    check(all.editions(of: first("羅生門")!).allSatisfy { $0.title == "羅生門" && $0.author == "芥川龍之介" }, "other editions of the same work")
    equal(Classic.known("フィヨードル・ミハイロヴィチ・ドストエフスキー"), "ドストエフスキー")
    equal(Classic.known("フランツ・カフカ"), "フランツ・カフカ")
    equal(Classic.known("アーサー・コナン・ドイル"), "コナン・ドイル")
    equal(Classic.known("ヴィルヘルム・カール・グリム、ヤーコプ・ルートヴィッヒ・カール・グリム"), "グリム兄弟")
    equal(Classic.known("太安万侶、稗田阿礼"), "太安万侶、稗田阿礼")
    equal(Classic.known("Jane Austen"), "Jane Austen")
    equal(Classic.known("Miguel de Cervantes Saavedra"), "Miguel de Cervantes")
    check(openings.allSatisfy { $0.work.writer.count <= 14 }, "names short enough for a shelf")
    check(openings.allSatisfy { o in all.author(named: o.work.author) != nil || o.work.author.contains("、") }, "the page of an author is found")
    let rows = all.authors.map { ClassicAuthor.row($0.reading) }
    let heads = rows.enumerated().filter { $0.offset == 0 || rows[$0.offset - 1] != $0.element }.map(\.element)
    equal(heads, ["あ", "か", "さ", "た", "な", "は", "ま", "や", "ら", "わ"], "authors stand in the order of the kana")

    let w = Classic(home: .aozora, path: "81/43754_ruby_17594", title: "注文の多い料理店", author: "宮沢賢治", length: 54)
    check(w.id == "aozora:43754" && w.minutes == 10, "number and time of a work")
    check(w.addresses.first?.absoluteString == "https://www.aozora.gr.jp/cards/000081/files/43754_ruby_17594.zip", "address of the file")
    check(w.page?.absoluteString == "https://www.aozora.gr.jp/cards/000081/card43754.html", "address of the page about it")
    check(Classic(home: .aozora, path: "1/2_ruby", title: "名", subtitle: "――１２の話――", author: "").part == nil, "a subtitle is no part")
    let e = Classic(home: .standard, path: "jane-austen/emma", title: "Emma", author: "Jane Austen", length: 1600)
    check(e.id == "standard:jane-austen/emma" && e.minutes == 667, "an English work")
    check(e.addresses.first?.absoluteString == "https://standardebooks.org/ebooks/jane-austen/emma/downloads/jane-austen_emma.epub", "address of an English book")
    check(ClassicCatalogue.fold("ドグラ・マグラ　Ｋの『昇天』 學") == "どぐらまぐらkの昇天学", "letters are compared by what they mean")
    for (home, works) in [(Classic.Home.aozora, openings), (.standard, english)] {
        let times = ClassicTime.all(home)
        check(times.allSatisfy { t in works.filter { t.fits($0.work) }.count >= 8 }, "enough works for every length of time")
        check(works.allSatisfy { o in times[0].fits(o.work) && times.dropFirst().filter { $0.fits(o.work) }.count == 1 }, "every length has one place")
    }

    let page = "<!DOCTYPE html><html><title>お探しのページは見つかりません</title></html>"
    check(ClassicFetcher.file(from: Data(page.utf8), of: .aozora) == nil && ClassicFetcher.file(from: Data(page.utf8), of: .standard) == nil, "an error page is no book")
    let text = "走れメロス\r\n太宰治\r\n\r\n　メロスは激怒した。必ず、かの邪智暴虐の王を除かなければならぬと決意した。\r\n"
    let plain = ClassicFetcher.file(from: Data(text.utf8), of: .aozora)
    check(plain?.ext == "txt" && plain.map { String(decoding: $0.data, as: UTF8.self) } == text.replacingOccurrences(of: "\r\n", with: "\n"), "a text file as it is")
    let packed = ClassicFetcher.file(from: makeZip([("hashire_merosu.txt", Data(text.utf8))]), of: .aozora)
    check(packed?.data == plain?.data, "a text file in an archive")
    check(ClassicFetcher.file(from: makeZip([("readme.html", Data(text.utf8))]), of: .aozora) == nil, "an archive without a text")
    if let japanese = text.data(using: .shiftJIS) {
        check(ClassicFetcher.file(from: japanese, of: .aozora)?.data == plain?.data, "Shift_JIS becomes UTF-8")
    }
    testFetching()
}

/// Who was asked, and when: counted from several tasks at once.
private final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [(String, Double)] = []
    private let began = Date()
    func note(_ url: URL) { lock.lock(); all.append((url.host ?? "", Date().timeIntervalSince(began))); lock.unlock() }
    var hosts: [String] { lock.lock(); defer { lock.unlock() }; return all.map(\.0) }
    func time(of host: String) -> Double? { lock.lock(); defer { lock.unlock() }; return all.first { $0.0 == host }?.1 }
}

/// Runs what waits for the network to its end, from a place that does not wait.
private final class Box<T>: @unchecked Sendable { var value: T? }

private func finished<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
    let box = Box<T>(), done = DispatchSemaphore(value: 0)
    Task.detached {
        box.value = await work()
        done.signal()
    }
    done.wait()
    return box.value!
}

/// Two houses hold every work: the library's own, and a copy kept elsewhere. Which is asked, and when?
private func testFetching() {
    let own = URL(string: "https://own.example/a.zip")!, copy = URL(string: "https://copy.example/a.txt")!
    let book = ClassicFetcher.File(data: Data("本".utf8), ext: "txt")
    enum End: Equatable, Sendable { case book(String), offline, missing }
    /// `answers`: what each house says, and after how many seconds. One that takes for ever neither answers nor lets
    /// itself be called off.
    func fetch(_ answers: [String: (ClassicFetcher.Answer, Double)], patience: Double = 0.25, limit: Double = 30) -> (End, Asked, Double) {
        let asked = Asked(), began = Date()
        let end: End = finished {
            do {
                let file = try await ClassicFetcher.fetch(from: [own, copy], patience: patience, pause: 0.05, limit: limit) { url in
                    asked.note(url)
                    let (answer, after) = answers[url.host ?? ""]!
                    if after == .infinity { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
                    try? await Task.sleep(nanoseconds: UInt64(after * 1_000_000_000))
                    if case .file(let f) = answer { return .file(ClassicFetcher.File(data: f.data + Data((url.host ?? "").utf8), ext: f.ext)) }
                    return answer
                }
                return .book(String(decoding: file.data.dropFirst(3), as: UTF8.self))
            } catch ClassicFetcher.Trouble.offline {
                return .offline
            } catch {
                return .missing
            }
        }
        return (end, asked, Date().timeIntervalSince(began))
    }
    let none = ClassicFetcher.Answer.nothing(dropped: false, why: "404"), dropped = ClassicFetcher.Answer.nothing(dropped: true, why: "-1001")

    // The library's own house answers: nobody else is troubled.
    var (end, asked, took) = fetch(["own.example": (.file(book), 0.02), "copy.example": (.file(book), 0.02)])
    check(end == .book("own.example") && asked.hosts == ["own.example"], "the library's own house first, \(end) \(asked.hosts)")

    // It has no such book: the copy is asked at once, not after the time of patience.
    (end, asked, took) = fetch(["own.example": (none, 0.02), "copy.example": (.file(book), 0.02)], patience: 3)
    check(end == .book("copy.example") && took < 1, "the copy at once when the house says no, \(end) after \(took)")

    // It keeps silent: after a while the copy is asked beside it, and the reader has the book long before the house gives up.
    (end, asked, took) = fetch(["own.example": (dropped, 4), "copy.example": (.file(book), 0.05)])
    check(end == .book("copy.example") && took < 1.5, "a silent house does not hold the book up, \(end) after \(took)")
    check((asked.time(of: "copy.example") ?? 0) >= 0.24, "but it is given its time, \(asked.time(of: "copy.example") ?? -1)")

    // It is slow and the copy is slower: the first book to arrive is taken.
    (end, asked, took) = fetch(["own.example": (.file(book), 0.5), "copy.example": (.file(book), 2)])
    check(end == .book("own.example") && asked.hosts == ["own.example", "copy.example"] && took < 1.5, "whichever comes first, \(end) after \(took)")

    // Both lines drop: one more round, then no more.
    (end, asked, took) = fetch(["own.example": (dropped, 0.01), "copy.example": (dropped, 0.01)])
    check(end == .missing && asked.hosts == ["own.example", "copy.example", "own.example", "copy.example"], "a second round after a dropped line, \(asked.hosts)")

    // Both answer, and neither has it: asking again would change nothing.
    (end, asked, took) = fetch(["own.example": (none, 0.01), "copy.example": (none, 0.01)])
    check(end == .missing && asked.hosts == ["own.example", "copy.example"], "no second round when the answer was no, \(asked.hosts)")

    // No network at all: said at once.
    (end, asked, took) = fetch(["own.example": (.offline, 0.01), "copy.example": (.file(book), 0.01)])
    check(end == .offline && asked.hosts == ["own.example"], "offline is said at once, \(end) \(asked.hosts)")

    // The house neither answers, nor gives up, nor lets itself be called off, as a network gone wrong may do. The
    // book from the copy is not held back until it does.
    (end, asked, took) = fetch(["own.example": (dropped, .infinity), "copy.example": (.file(book), 0.05)])
    check(end == .book("copy.example") && took < 1.5, "a house that never answers does not keep the book, \(end) after \(took)")

    // Both are like that: the reader is told after the time a round may take, once, and not left with a turning wheel.
    (end, asked, took) = fetch(["own.example": (dropped, .infinity), "copy.example": (dropped, .infinity)], limit: 0.7)
    check(end == .missing && took > 0.6 && took < 2 && asked.hosts == ["own.example", "copy.example"], "an end even if nobody answers, \(end) after \(took), \(asked.hosts)")
    check(ClassicFetcher.lastTrouble.contains("own.example, copy.example"), "and it is written down who kept silent: \(ClassicFetcher.lastTrouble)")

    // One says no and the other never answers.
    (end, asked, took) = fetch(["own.example": (none, 0.01), "copy.example": (dropped, .infinity)], limit: 0.7)
    check(end == .missing && took < 2 && ClassicFetcher.lastTrouble.contains("404") && ClassicFetcher.lastTrouble.contains("copy.example"),
          "what was said and who kept silent, \(end) after \(took): \(ClassicFetcher.lastTrouble)")

    // Whoever asked goes away while both are silent: the asking ends, and not as a book that could not be had.
    let gone = Date()
    let how: String = finished {
        let asking = Task { () -> String in
            do {
                _ = try await ClassicFetcher.fetch(from: [own, copy], patience: 0.1, pause: 0.05, limit: 30) { _ in
                    await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
                    return .offline
                }
                return "a book"
            } catch is CancellationError {
                return "called off"
            } catch {
                return "missing"
            }
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        asking.cancel()
        return await asking.value
    }
    check(how == "called off" && Date().timeIntervalSince(gone) < 2, "called off while nobody answers: \(how) after \(Date().timeIntervalSince(gone))")
}
