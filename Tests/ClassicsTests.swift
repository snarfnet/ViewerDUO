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
    check(e.addresses.first?.absoluteString == "https://standardebooks.org/ebooks/jane-austen/emma/downloads/jane-austen_emma.epub?source=download", "address of an English book")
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
}
