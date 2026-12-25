import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

func testTextMap() {
    // Two lines of ten letters, 10 points each; the page text starts at character 100 of the book.
    let text = "abcdefghijklmnopqrst"
    func line(_ i: Int) -> PageTextMap.Line {
        .init(range: NSRange(location: 100 + i * 10, length: 10), rect: CGRect(x: 20, y: 30 + CGFloat(i) * 24, width: 100, height: 16),
              edges: (0...10).map { 20 + CGFloat($0) * 10 })
    }
    let map = PageTextMap(page: 4, vertical: false, text: text, base: 100, lines: [line(0), line(1)])
    equal(map.index(at: CGPoint(x: 21, y: 38)), 100)
    equal(map.index(at: CGPoint(x: 119, y: 38)), 109)
    equal(map.index(at: CGPoint(x: 300, y: 60)), 119, "past the end of a line")
    equal(map.index(at: CGPoint(x: 300, y: 60), slop: 24), nil, "too far from any word")
    equal(map.index(at: CGPoint(x: 55, y: 49)), 103, "between lines goes to the nearer one")
    equal(map.caret(at: CGPoint(x: 54, y: 38)), 103)
    equal(map.caret(at: CGPoint(x: 56, y: 38)), 104)
    let rects = map.rects(for: NSRange(location: 105, length: 10))
    equal(rects, [CGRect(x: 70, y: 30, width: 50, height: 16), CGRect(x: 20, y: 54, width: 50, height: 16)])
    equal(map.string(in: NSRange(location: 105, length: 10)), "fghijklmno")
    equal(map.string(in: NSRange(location: 0, length: 103)), "abc", "only the part on this page")
    equal(map.rects(for: NSRange(location: 0, length: 50)), [])

    // Vertical writing: columns from right to left, characters downwards.
    let v = PageTextMap(page: 0, vertical: true, text: "いろはにほへと", base: 0, lines: [
        .init(range: NSRange(location: 0, length: 4), rect: CGRect(x: 80, y: 10, width: 16, height: 64), edges: [10, 26, 42, 58, 74]),
        .init(range: NSRange(location: 4, length: 3), rect: CGRect(x: 50, y: 10, width: 16, height: 48), edges: [10, 26, 42, 58]),
    ])
    equal(v.index(at: CGPoint(x: 88, y: 30)), 1)
    equal(v.index(at: CGPoint(x: 55, y: 45)), 6)
    equal(v.rects(for: NSRange(location: 3, length: 2)), [CGRect(x: 80, y: 58, width: 16, height: 16), CGRect(x: 50, y: 10, width: 16, height: 16)])

    // Emoji and accents stay whole.
    let e = PageTextMap(page: 0, vertical: false, text: "a👍🏽b", base: 10, lines: [])
    equal(e.snapped(NSRange(location: 12, length: 1)), NSRange(location: 11, length: 4))

    let s = "「行くよ。」と彼は言った。値は3.14だ！？本当に。 Yes. Mr.X came" as NSString
    func sentence(_ probe: String) -> String {
        s.substring(with: PageTextMap.sentence(in: s, at: s.range(of: probe).location))
    }
    equal(sentence("行く"), "「行くよ。」")
    equal(sentence("彼"), "と彼は言った。")
    equal(sentence("14"), "値は3.14だ！？")
    equal(sentence("本当"), "本当に。")
    equal(sentence("Yes"), "Yes.")
    equal(sentence("came"), "Mr.X came")
    equal(PageTextMap.sentence(in: "", at: 0), NSRange(location: 0, length: 0))
}

func testMarkup() {
    // What 1.2 did to a text. The new parser must give the same characters, or every saved position moves.
    func cleanedBefore(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if s.contains("《") {
            s = s.replacingOccurrences(of: "《[^》]{0,40}》", with: "", options: .regularExpression)
            s = s.replacingOccurrences(of: "｜", with: "")
        }
        if s.contains("［＃") { s = s.replacingOccurrences(of: "［＃[^］]{0,80}］", with: "", options: .regularExpression) }
        return s
    }
    let samples = [
        "吾輩《わがはい》は猫《ねこ》である。\r\n名前はまだ無い。",
        "｜昼寝《ひるね》をし、武蔵野｜全体《ぜんたい》を｜見る",
        "［＃８字下げ］一［＃「一」は中見出し］\n　すごい［＃「すごい」に傍点］と旦那《だんな》［＃「旦那《だんな》」に傍点］は言った。",
        "ジョバンニ《主人公》とＡ組《えーぐみ》、《》空、々《どう》",
        "閉じない《ルビ と ［＃注記",
        "",
    ]
    for t in samples { equal(TextMarkup.parse(t).text, cleanedBefore(t), "same characters as before") }

    func ruby(_ t: String) -> [String] {
        let r = TextMarkup.parse(t)
        return r.ruby.map { (r.text as NSString).substring(with: $0.range) + "=" + $0.text }
    }
    equal(ruby(samples[0]), ["吾輩=わがはい", "猫=ねこ"])
    equal(ruby(samples[1]), ["昼寝=ひるね", "全体=ぜんたい"])
    equal(ruby(samples[2]), ["旦那=だんな"])
    equal(ruby("時々《ときどき》、ヴェネツィア《水の都》"), ["時々=ときどき", "ヴェネツィア=水の都"])
    equal(ruby("｜お母《かあ》さん"), ["お母=かあ"])

    let notes = TextMarkup.parse(samples[2])
    let ns = notes.text as NSString
    equal(notes.headings.map { ns.substring(with: $0.range) + "\($0.level)" }, ["一2"])
    equal(notes.dots.map { ns.substring(with: $0) }, ["すごい", "旦那"])
    let block = TextMarkup.parse("［＃大見出し］序の章［＃大見出し終わり］\n本文")
    equal(block.headings.map { (block.text as NSString).substring(with: $0.range) }, ["序の章"])

    let dashes = String(repeating: "-", count: 55)
    let legend = "銀河鉄道の夜\n宮沢賢治\n\n\(dashes)\n【テキスト中に現れる記号について】\n\n《》：ルビ\n（例）北十字《きたじふじ》\n\(dashes)\n\n一、午后の授業"
    let parsed = TextMarkup.parse(legend)
    let l = (parsed.text as NSString).substring(with: parsed.legend!)
    check(l.hasPrefix("---") && l.hasSuffix("---") && l.contains("記号について") && !l.contains("午后"), "legend found")

    // Vertical writing.
    func up(_ t: String) -> (String, [String]) {
        let r = TextMarkup.upright(t)
        equal((r.text as NSString).length, (t as NSString).length, "length never changes")
        return (r.text, r.combined.map { (r.text as NSString).substring(with: $0) })
    }
    check(up("12月24日の午後3時") == ("12月24日の午後３時", ["12", "24"]), "\(up("12月24日の午後3時"))")
    check(up("2026年に100人") == ("２０２６年に100人", ["100"]), "\(up("2026年に100人"))")
    check(up("本当!?まさか！？嘘!") == ("本当!?まさか!?嘘！", ["!?", "!?"]), "\(up("本当!?まさか！？嘘!"))")
    check(up("iPhone 18とA4、3.14、1,000円、A組") == ("iPhone 18とA4、3.14、1,000円、Ａ組", ["18"]), "\(up("iPhone 18とA4、3.14、1,000円、A組"))")
}

/// Notes about characters, and about where lines stand.
func testAozora() {
    func clean(_ t: String) -> String { TextMarkup.parse(t).text }
    equal(clean("慈※［＃「口＋它」、第3水準1-14-88］《いつくし》み、稍※［＃二の字点、1-2-22］、※［＃ローマ数字1、1-13-21］"), "慈咜み、稍〻、Ⅰ")
    equal(clean("※［＃「けものへん＋葛」の「人」に代えて「ヒ」、U+733A、123-4］だ"), "猺だ".replacingOccurrences(of: "猺", with: "\u{733A}"))
    equal(clean("兵馬倥※［＃「てへん＋怱」］と"), "兵馬倥※と", "a character without a number stays a mark")
    let rare = TextMarkup.parse("※［＃「てへん＋劣」、第3水準1-84-77］《むし》る")
    equal(rare.ruby, [TextMarkup.Ruby(range: NSRange(location: 0, length: 1), text: "むし")], "a rare character carries its reading")
    equal(clean("〔E'mile Zola〕と〔c,a va〕、〔n'est pas〕、〔Tu:bingen〕"), "Émile Zolaとça va、〔n'est pas〕、Tübingen")

    let raw = "本文\n［＃３字下げ］三字\n［＃ここから２字下げ、折り返して４字下げ］\nあ\nい\n［＃ここで字下げ終わり］\n［＃地から１字上げ］（大正十年）\n［＃地付き］終\n次の行に［＃２字下げ］途中\n［＃傍点］点々［＃傍点終わり］\n［＃改ページ］\n新"
    let r = TextMarkup.parse(raw)
    let ns = r.text as NSString
    equal(r.indents.map { "\($0.first)/\($0.rest) " + ns.substring(with: $0.range).trimmingCharacters(in: .newlines) }, ["2/4 あ\nい", "3/3 三字"])
    equal(r.ends.map { "\($0.up) " + ns.substring(with: $0.range).trimmingCharacters(in: .newlines) }, ["1 （大正十年）", "0 終"])
    equal(r.dots.map { ns.substring(with: $0) }, ["点々"])
    let pages = RichText.fromPlainText(raw, fallbackTitle: "x")[0]
    equal(pages.cuts.map { (pages.plain as NSString).substring(from: $0.to) }, ["新\n"], "a new page where the text asks for one")
    let at = (pages.plain as NSString).range(of: "い").location
    equal(pages.rich.attribute(.duoIndent, at: at, effectiveRange: nil) as? Int, 204)

    // The legend of a file shows a note as an example; the book below it is not set in for that.
    let shown = TextMarkup.parse("題\n（例）［＃ここから４字下げ、横書き］\n-----\n\n　本文の一行目\n［＃ここから３字下げ］\n札\n［＃ここで字下げ終わり］\n")
    equal(shown.indents.map { "\($0.first) " + (shown.text as NSString).substring(with: $0.range).trimmingCharacters(in: .newlines) }, ["3 札"], "an example is no instruction")

    let v = TextMarkup.upright("いろ／＼、しみ／″＼と")
    equal(v.text, "いろ\u{3033}\u{3035}、しみ\u{3034}\u{3035}\u{200B}と")
}

/// The first and the last pages of a book.
func testBookEnds() {
    let dashes = String(repeating: "-", count: 55)
    let raw = "モルグ街の殺人事件\nTHE MURDERS IN THE RUE MORGUE\nエドガー・アラン・ポー\n佐々木直次郎訳\n\n\(dashes)\n【テキスト中に現れる記号について】\n\n《》：ルビ\n（例）謎《なぞ》\n\(dashes)\n\n　本文の謎《なぞ》。\n\n\n\n底本：「黒猫」新潮文庫\n　　　1951（昭和26）年8月15日発行\n入力：だれか\n"
    let book = RichText.fromPlainText(raw, fallbackTitle: "モルグ街の殺人事件")
    equal(book.count, 1)
    let ns = book[0].plain as NSString
    equal(ns.substring(to: book[0].titleLength), "モルグ街の殺人事件\nTHE MURDERS IN THE RUE MORGUE\nエドガー・アラン・ポー\n佐々木直次郎訳")
    func role(_ s: String) -> Int? { book[0].rich.attribute(.duoTitle, at: ns.range(of: s).location, effectiveRange: nil) as? Int }
    equal([role("モルグ"), role("THE"), role("エドガー"), role("佐々木"), role("本文")], [1, 2, 3, 3, nil])
    equal(book[0].cuts.count, 2)
    let hidden = ns.substring(with: NSRange(location: book[0].cuts[0].from, length: book[0].cuts[0].to - book[0].cuts[0].from))
    check(hidden.hasPrefix("---") && hidden.hasSuffix("---\n\n") && hidden.contains("（例）"), "the explanations are on no page: \(hidden)")
    equal(ns.substring(from: book[0].cuts[1].to).prefix(4), "底本：「", "the edition has a page of its own")
    equal(book[0].rich.attribute(.duoSmall, at: ns.range(of: "入力").location, effectiveRange: nil) as? Bool, true)
    // The characters are still the ones 1.2 counted.
    equal(book[0].plain.replacingOccurrences(of: "\n", with: ""), raw.replacingOccurrences(of: "《なぞ》", with: "").replacingOccurrences(of: "《》", with: "").replacingOccurrences(of: "\n", with: ""))

    let giant = RichText.fromPlainText("The Selfish Giant\n\nEvery afternoon, they came.\n\nIt was a garden.", fallbackTitle: "selfish-giant")
    equal(giant[0].cuts, [.init(from: 19, to: 19)])
    equal(RichText.fromPlainText("Dear Sir,\n\nEvery afternoon.", fallbackTitle: "letter")[0].titleLength, 0, "an ordinary first line is no title")
    equal(RichText.fromPlainText("今日は雨。\n\n第一章\nあ\n第二章\nい", fallbackTitle: "x")[0].titleLength, 0)
    equal(RichText.fromPlainText("本の名\n\n第一章\nあ\n第二章\nい", fallbackTitle: "x")[0].titleLength, 3)
}

/// Files that break every line after seventy letters.
func testWrappedLines() {
    var lines: [String] = []
    let words = "It was a large lovely garden with soft green grass and here and there over the grass stood beautiful flowers like stars".split(separator: " ")
    var paragraphs: [String] = []
    for k in 0..<6 {
        let text = (0..<60 + k * 7).map { String(words[($0 * 7 + k) % words.count]) }
        paragraphs.append(text.joined(separator: " "))
        var line = ""
        for w in text {
            if line.count + 1 + w.count > 72 { lines.append(line); line = w } else { line += (line.isEmpty ? "" : " ") + w }
        }
        lines += [line, ""]
    }
    let verse = ["Tyger Tyger, burning bright,", "In the forests of the night;", "What immortal hand or eye,"]
    lines += verse
    let raw = lines.joined(separator: "\n")
    let out = RichText.fromPlainText(raw, fallbackTitle: "x")[0].plain
    equal(out.components(separatedBy: "\n").filter { !$0.isEmpty }, paragraphs + verse, "paragraphs are whole again and verse is left alone")
    equal((out as NSString).length, (raw as NSString).length + 1, "nothing has moved")
    let japanese = (0..<30).map { _ in "あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをん、これはぺんです" }.joined(separator: "\n")
    equal(RichText.fromPlainText(japanese, fallbackTitle: "x")[0].plain, japanese + "\n")
}

/// A thick novel with a reading every few words has to be ready in a moment.
func testLongText() {
    let paragraph = "　吾輩《わがはい》は猫である。名前はまだ無い。どこで生れたかとんと見当《けんとう》がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。\n"
    #if os(Linux)
    let count = 300     // Strings are slow here, and nobody reads on Linux.
    #else
    let count = 5000
    #endif
    let raw = "長い本\nだれか\n\n" + String(repeating: paragraph, count: count)
    let start = Date()
    let book = RichText.fromPlainText(raw, fallbackTitle: "長い本")
    let took = Date().timeIntervalSince(start)
    print("A text of \(raw.utf16.count) characters took \(took) s")
    equal(book[0].titleLength, 7)
    check(took < 6, "opening a long text took \(took) s")
}

func testPlainText() {
    let raw = "題\n\n第一章　はじめ\n\n　吾輩《わがはい》は猫である。\n\n\n　つづき\n第二章　おわり\n　完《かん》"
    let ch = RichText.fromPlainText(raw, fallbackTitle: "本")
    equal(ch.map(\.title), ["本", "第一章　はじめ", "第二章　おわり"])
    equal(ch[1].plain, "第一章　はじめ\n\n　吾輩は猫である。\n\n　つづき\n")
    let at = (ch[1].plain as NSString).range(of: "吾輩")
    var r = NSRange()
    equal((ch[1].rich.attribute(.duoRuby, at: at.location, effectiveRange: &r) as? RubyReading)?.text, "わがはい")
    equal(r, at)
    var readings = 0
    let twins = RichText.fromPlainText("人《ひと》人《ひと》", fallbackTitle: "x")[0].rich
    twins.enumerateAttribute(.duoRuby, in: NSRange(location: 0, length: twins.length), options: []) { v, _, _ in if v != nil { readings += 1 } }
    equal(readings, 2, "equal readings side by side stay apart")
    equal(ch[1].rich.attribute(.duoHeading, at: 0, effectiveRange: nil) as? Int, 2)
    equal(ch[2].plain, "第二章　おわり\n　完\n")
    // Headings that only the notes give away.
    let notes = "［＃７字下げ］一［＃「一」は中見出し］\nあ\n［＃７字下げ］二［＃「二」は中見出し］\nい"
    equal(RichText.fromPlainText(notes, fallbackTitle: "x").map(\.title), ["一", "二"])
}

func testEPUB() throws {
    let page = """
    <?xml version="1.0" encoding="UTF-8"?><html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head><body>
    <h1>一章</h1><p><ruby>銀<rt>ぎん</rt>河<rt>が</rt></ruby>の<ruby><rb>岸</rb><rp>(</rp><rt>きし</rt><rp>)</rp></ruby>に<ruby><rb>北</rb><rb>極</rb><rt>ほっ</rt><rt>きょく</rt></ruby>。</p></body></html>
    """
    let opf = """
    <?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>夜</dc:title><dc:creator>賢治</dc:creator></metadata><manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/></manifest>
    <spine page-progression-direction="rtl"><itemref idref="a"/></spine></package>
    """
    let container = """
    <?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
    """
    let zip = makeZip([("META-INF/container.xml", Data(container.utf8)), ("OPS/book.opf", Data(opf.utf8)), ("OPS/a.xhtml", Data(page.utf8)),
                       ("../evil.txt", Data("no".utf8))])
    try FileManager.default.createDirectory(at: Library.root, withIntermediateDirectories: true)
    let url = Library.root.appendingPathComponent("t.epub")
    try zip.write(to: url)
    let pkg = try EPUBParser.open(fileURL: url, bookID: UUID())
    equal(pkg.title, "夜")
    equal(pkg.author, "賢治")
    equal(pkg.rightToLeft, true)
    equal(FileManager.default.fileExists(atPath: Library.root.appendingPathComponent("evil.txt").path), false)
    let ch = RichText.fromXHTML(url: pkg.spine[0], title: "t")
    equal(ch.plain, "一章\n銀河の岸に北極。\n")
    var found: [String] = []
    ch.rich.enumerateAttribute(.duoRuby, in: NSRange(location: 0, length: ch.rich.length), options: []) { v, r, _ in
        if let v = v as? RubyReading { found.append((ch.plain as NSString).substring(with: r) + "=" + v.text) }
    }
    equal(found, ["銀=ぎん", "河=が", "岸=きし", "北=ほっ", "極=きょく"])
}

func testZip() throws {
    let files = [("001.jpg", Data("one".utf8)), ("絵/002.jpg", Data(repeating: 7, count: 300)), ("空/", Data())]
    for wide in [false, true] {
        let z = try MiniZip(data: makeZip(files, zip64: wide))
        equal(z.entries.map(\.name), files.map(\.0), "zip64 \(wide)")
        for (e, f) in zip(z.entries, files) { equal(try z.extract(e), f.1) }
        equal(z.entries[2].isDirectory, true)
    }
    // Damaged archives have to be refused, never trap.
    let good = makeZip(files, zip64: true)
    var refused = 0
    for cut in stride(from: 0, to: good.count, by: 7) {
        do {
            let z = try MiniZip(data: good.prefix(cut))
            for e in z.entries { _ = try? z.extract(e) }
        } catch { refused += 1 }
    }
    check(refused > 0, "cut archives")
    var seed: UInt64 = 42
    for _ in 0..<500 {
        var bad = good
        for _ in 0..<3 {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            bad[Int(seed >> 33) % bad.count] = UInt8(truncatingIfNeeded: seed >> 20)
        }
        if let z = try? MiniZip(data: bad) { for e in z.entries { _ = try? z.extract(e) } }
    }
    check(ArchivePath.safe("a/../b") == nil && ArchivePath.safe("__MACOSX/x") == nil && ArchivePath.safe("a//b.jpg") == "a/b.jpg", "paths")
}
