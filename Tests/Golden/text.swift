import Foundation

// What is made of a text: the notes taken out of it, and the chapters, title page and small print it is divided into.
// One line of JSON for every text; the Kotlin test reads the same texts and compares
// (android/core/src/test/resources/text_golden.jsonl).

private func fnv(_ s: String) -> String {
    var h: UInt64 = 0xcbf2_9ce4_8422_2325
    for u in s.utf16 { h = (h ^ UInt64(u)) &* 0x100_0000_01b3 }
    return String(h, radix: 16)
}

/// Short texts as they are, long ones by their length and a number that changes with any of their characters.
private func brief(_ s: String) -> Any {
    s.utf16.count <= 1500 ? s : ["length": s.utf16.count, "hash": fnv(s)] as [String: Any]
}

private func json(_ o: [String: Any]) -> String {
    String(data: try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]), encoding: .utf8)!
}

private func dump(_ c: ChapterText) -> [String: Any] {
    let full = NSRange(location: 0, length: c.rich.length)
    func runs(_ key: NSAttributedString.Key, _ value: (Any) -> Any?) -> [[Any]] {
        var out: [[Any]] = []
        c.rich.enumerateAttribute(key, in: full, options: []) { v, r, _ in
            if let v, let x = value(v) { out.append([r.location, r.length, x]) }
        }
        return out
    }
    return ["title": c.title, "text": brief(c.plain), "titleLength": c.titleLength, "cuts": c.cuts.map { [$0.from, $0.to] },
            "ruby": runs(.duoRuby) { ($0 as? RubyReading)?.text },
            "dots": runs(.duoDots) { _ in 1 }, "headings": runs(.duoHeading) { $0 as? Int }, "bold": runs(.duoBold) { _ in 1 },
            "titles": runs(.duoTitle) { $0 as? Int }, "small": runs(.duoSmall) { _ in 1 },
            "indents": runs(.duoIndent) { $0 as? Int }, "ends": runs(.duoEnd) { $0 as? Int }]
}

func goldenText() -> String {
    let resources = "ViewerDUO/Resources/"
    TextMarkup.rareTable = { try? String(contentsOfFile: resources + "gaiji.txt", encoding: .utf8) }
    var cases: [(name: String, title: String, raw: String, file: String?)] = []
    for (file, title) in [("sample_ja.txt", "Viewer DUO の使い方"), ("sample_en.txt", "How to use Viewer DUO"),
                          ("restaurant_ja.txt", "注文の多い料理店"), ("giant_en.txt", "The Selfish Giant")] {
        let data = FileManager.default.contents(atPath: resources + file) ?? Data()
        cases.append((file, title, TextMarkup.decode(data), file))
    }
    let dashes = String(repeating: "-", count: 55)
    // A text broken at seventy letters, as the files of Project Gutenberg are.
    var wrapped = "THE HAPPY TRAVELLER\n\nCHAPTER I\n\n"
    let sentence = "The road went on over the hill and down to the river, where the ferry waited for anyone who had a penny. "
    for chapter in 0..<2 {
        if chapter == 1 { wrapped += "\nCHAPTER II\n\n" }
        for _ in 0..<3 {
            var line = ""
            for word in String(repeating: sentence, count: 5).split(separator: " ") {
                if line.count + word.count + 1 > 70 { wrapped += line + "\n"; line = "" }
                line += (line.isEmpty ? "" : " ") + word
            }
            wrapped += line + "\n\n"
        }
        wrapped += "  A line of verse that is short,\n  and another one.\n"
    }
    let crafted: [(String, String, String)] = [
        ("ruby", "x", "吾輩《わがはい》は猫《ねこ》である。\r\n名前はまだ無い。"),
        ("bars", "x", "｜昼寝《ひるね》をし、武蔵野｜全体《ぜんたい》を｜見る"),
        ("notes", "x", "［＃８字下げ］一［＃「一」は中見出し］\n　すごい［＃「すごい」に傍点］と旦那《だんな》［＃「旦那《だんな》」に傍点］は言った。"),
        ("scripts", "x", "ジョバンニ《主人公》とＡ組《えーぐみ》、《》空、々《どう》"),
        ("open", "x", "閉じない《ルビ と ［＃注記"),
        ("empty", "x", ""),
        ("kana", "x", "時々《ときどき》、ヴェネツィア《水の都》\n｜お母《かあ》さん、人《ひと》人《ひと》"),
        ("block", "x", "［＃大見出し］序の章［＃大見出し終わり］\n本文\n［＃小見出し］その一［＃小見出し終わり］\nつづき"),
        ("legend", "銀河鉄道の夜", "銀河鉄道の夜\n宮沢賢治\n\n\(dashes)\n【テキスト中に現れる記号について】\n\n《》：ルビ\n（例）北十字《きたじふじ》\n\(dashes)\n\n一、午后の授業\n\n「ではみなさんは、そういうふうに川だと云《い》われたり」\n\n\n\n底本：「新編　銀河鉄道の夜」新潮文庫\n入力：ｘ\n校正：ｙ\n"),
        ("rare", "x", "慈※［＃「口＋它」、第3水準1-14-88］《いつくし》み、稍※［＃二の字点、1-2-22］、※［＃ローマ数字1、1-13-21］\n※［＃「けものへん＋葛」の「人」に代えて「ヒ」、U+733A、123-4］だ\n兵馬倥※［＃「てへん＋怱」］と\n※［＃「てへん＋劣」、第3水準1-84-77］《むし》る"),
        ("accents", "x", "〔E'mile Zola〕と〔c,a va〕、〔n'est pas〕、〔Tu:bingen〕、〔A&ngstro:m〕、〔OEuvre〕 〔oe&il〕"),
        ("places", "x", "本文\n［＃３字下げ］三字\n［＃ここから２字下げ、折り返して４字下げ］\nあ\nい\n［＃ここで字下げ終わり］\n［＃地から１字上げ］（大正十年）\n［＃地付き］終\n次の行に［＃２字下げ］は効かない\n［＃ここから地付き］\n甲\n乙\n［＃ここで地付き終わり］\n［＃ここから改行天付き、折り返して１字下げ］\n一、長い項目\n［＃ここで字下げ終わり］\n［＃改ページ］\n新\n点々［＃「点々」に傍点］、［＃傍点］囲み［＃傍点終わり］。"),
        ("book", "吾輩は猫である", "吾輩は猫である\n夏目漱石\n\n第一章　はじまり\n\n　吾輩《わがはい》は猫である。\n\n\n　名前はまだ無い。\n\n第二章　つづき\n\n　どこで生れたか頓《とん》と見当がつかぬ。\n"),
        ("translated", "老人と海", "老人と海\nヘミングウェイ\n福田恆存訳\n\n彼は年をとっていた。\n\n小舟でひとり漁をしていた。\n"),
        ("untitled", "memo", "今日は雨。\n明日は晴れるだろう、たぶん。\n\nそうして日がくれた。\n"),
        ("wrapped", "The Happy Traveller", wrapped),
        ("numbered", "Tales", "Tales\n\n1. The First Tale\n\nOnce there was a king.\n\n2. The Second Tale\n\nOnce there was a queen.\n\nPROLOGUE\n\nBefore all that.\n"),
    ]
    for c in crafted { cases.append((c.0, c.1, c.2, nil)) }

    var lines: [String] = []
    for c in cases {
        let m = TextMarkup.parse(c.raw)
        var o: [String: Any] = ["name": c.name, "title": c.title, "text": brief(m.text)]
        if let f = c.file { o["file"] = f } else { o["raw"] = c.raw }
        o["ruby"] = m.ruby.map { [$0.range.location, $0.range.length, $0.text] as [Any] }
        o["dots"] = m.dots.map { [$0.location, $0.length] }
        o["headings"] = m.headings.map { [$0.range.location, $0.range.length, $0.level] }
        if let l = m.legend { o["legend"] = [l.location, l.length] }
        o["breaks"] = m.breaks
        o["indents"] = m.indents.map { [$0.range.location, $0.range.length, $0.first, $0.rest] }
        o["ends"] = m.ends.map { [$0.range.location, $0.range.length, $0.up] }
        o["chapters"] = RichText.fromPlainText(c.raw, fallbackTitle: c.title).map(dump)
        lines.append(json(o))
    }
    for t in ["12月24日の午後3時", "2026年に100人", "本当!?まさか！？嘘!", "iPhone 18とA4、3.14、1,000円、A組", "いろ／＼、しみ／″＼と", "第3章 A B C!", "100%と50%、1/2、No.7、3-4、+5", ""] {
        let u = TextMarkup.upright(t)
        lines.append(json(["upright": t, "text": u.text, "combined": u.combined.map { [$0.location, $0.length] }, "changed": u.changed]))
    }
    for t in ["第一章　めくる", "第十二話", "序", "序章：朝", "あとがき", "CHAPTER IV", "Chapter One. The Start", "Part 2", "PROLOGUE", "Prologue ", "12. A Long Walk", "3 Three Men",
              "第一に、これは違う", "本文です。", "", "  第3部　", "Chapter", "１２３"] {
        lines.append(json(["heading": t, "is": RichText.isHeading(t) ? 1 : 0]))
    }
    return lines.joined(separator: "\n") + "\n"
}
