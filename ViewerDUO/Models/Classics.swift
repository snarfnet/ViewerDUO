import Foundation

/// A book out of copyright that can be fetched and put on the shelf.
struct Classic: Identifiable, Hashable {
    /// Where the books come from: Japanese ones from Aozora Bunko, English ones from Standard Ebooks.
    enum Home: String { case aozora, standard }

    let home: Home
    /// Its address there: "81/43754_ruby_17594" is the author's folder and the file, "jane-austen/emma" author and title.
    let path: String
    let title: String
    var subtitle = ""
    var reading = ""
    let author: String
    var translator = ""
    /// 0 new characters and new kana, 1 new and old, 2 old and new, 3 both old, 4 something else.
    var spelling = 0
    var forChildren = false
    /// Hundreds of characters, in English hundreds of words; 0 if nobody has counted.
    var length = 0

    /// The number of the work, which stays when the file is corrected and gets a new name.
    var id: String {
        guard home == .aozora, let slash = path.firstIndex(of: "/") else { return home.rawValue + ":" + path }
        return "aozora:" + path[path.index(after: slash)...].prefix { $0.isNumber }
    }

    /// Which part this is, if the work comes in several: "02 地の巻".
    var part: Int? {
        let digits = subtitle.prefix { $0.isASCII && $0.isNumber }
        let rest = subtitle.dropFirst(digits.count)
        return rest.isEmpty || rest.first?.isWhitespace == true || rest.first == "（" ? Int(digits) : nil
    }

    /// The writer as named on the spines of books: ドストエフスキー rather than all three of his names.
    var writer: String { Self.known(author) }

    static func known(_ author: String) -> String {
        if let name = pen[author] { return name }
        return author.components(separatedBy: "、").map { one in
            let names = one.components(separatedBy: "・")
            guard names.count > 2, one.unicodeScalars.allSatisfy({ (0x30A0...0x30FF).contains($0.value) }) else { return one }
            return pen[one] ?? names.last ?? one
        }.joined(separator: "、")
    }

    private static let pen = [
        "ヴィルヘルム・カール・グリム、ヤーコプ・ルートヴィッヒ・カール・グリム": "グリム兄弟", "ヤーコプ・ルートヴィッヒ・カール・グリム、ヴィルヘルム・カール・グリム": "グリム兄弟",
        "岡倉覚三、岡倉天心": "岡倉天心", "岡倉天心、岡倉覚三": "岡倉天心", "アーサー・コナン・ドイル": "コナン・ドイル", "エドガー・アラン・ポー": "エドガー・アラン・ポー",
        "ハーバート・ジョージ・ウェルズ": "H・G・ウェルズ", "エクトール・アンリ・マロ": "エクトール・マロ", "マリー・ルイーズ・ド・ラ・ラメー": "ウィーダ",
        "Miguel de Cervantes Saavedra": "Miguel de Cervantes", "Jacob Grimm and Wilhelm Grimm": "The Brothers Grimm",
    ]

    /// The title as it stands on the shelf, with its part.
    var name: String { part == nil ? title : title + " " + subtitle.replacingOccurrences(of: "\u{3000}", with: " ") }

    /// Time to read it, at a usual pace.
    var minutes: Int { length == 0 ? 0 : max(1, Int((Double(length) * 100 / (home == .aozora ? 550 : 240)).rounded())) }

    /// Every address the file can be fetched from, the best one first; for Standard Ebooks the page that hands it over.
    var addresses: [URL] {
        switch home {
        case .aozora:
            guard let slash = path.firstIndex(of: "/"), let card = Int(path[..<slash]) else { return [] }
            let folder = String(format: "%06d", card), file = path[path.index(after: slash)...]
            return ["https://www.aozora.gr.jp/cards/\(folder)/files/\(file).zip",
                    "https://raw.githubusercontent.com/aozorahack/aozorabunko_text/master/cards/\(folder)/files/\(file)/\(file).txt"].compactMap(URL.init(string:))
        case .standard:
            return ["https://standardebooks.org/ebooks/\(path)/downloads/\(path.replacingOccurrences(of: "/", with: "_")).epub"].compactMap(URL.init(string:))
        }
    }

    /// The page about the work.
    var page: URL? {
        switch home {
        case .aozora:
            guard let slash = path.firstIndex(of: "/"), let card = Int(path[..<slash]) else { return nil }
            return URL(string: "https://www.aozora.gr.jp/cards/\(String(format: "%06d", card))/card\(id.dropFirst(7)).html")
        case .standard: return URL(string: "https://standardebooks.org/ebooks/\(path)")
        }
    }
}

/// The shelves the best known works stand on.
enum ClassicGenre: String, CaseIterable, Identifiable {
    case tale, eerie, mystery, youth, life, history, essay, world
    var id: String { rawValue }

    func name(_ home: Classic.Home) -> String {
        switch self {
        case .tale: return home == .aozora ? L10n.t("童話とメルヘン", "Tales for children") : L10n.t("子どもと大人の童話", "Tales for all ages")
        case .eerie: return L10n.t("怪奇と幻想", "Ghosts and dreams")
        case .mystery: return L10n.t("探偵とミステリー", "Detectives and mysteries")
        case .youth: return L10n.t("恋と青春", "Love and youth")
        case .life: return L10n.t("人間と人生", "Life and people")
        case .history: return home == .aozora ? L10n.t("時代と歴史", "Samurai and history") : L10n.t("冒険と歴史", "Adventure and history")
        case .essay: return L10n.t("随筆と詩", "Essays and poems")
        case .world: return home == .aozora ? L10n.t("海外の名作", "From other languages") : L10n.t("世界の名作", "From around the world")
        }
    }
}

/// How long a work may take. Most of the Japanese works are stories, the English ones are whole novels.
struct ClassicTime: Identifiable, Hashable {
    let name: String
    let minutes: ClosedRange<Int>
    var id: Int { minutes.lowerBound }

    func fits(_ work: Classic) -> Bool { minutes.contains(work.minutes) }

    /// The first one lets everything pass.
    static func all(_ home: Classic.Home) -> [ClassicTime] {
        let any = ClassicTime(name: L10n.t("すべて", "All"), minutes: 0...Int.max), long = L10n.t("じっくり長編", "Long reads")
        switch home {
        case .aozora:
            return [any, ClassicTime(name: L10n.t("10分で", "10 min"), minutes: 1...12), ClassicTime(name: L10n.t("30分で", "30 min"), minutes: 13...35),
                    ClassicTime(name: L10n.t("1時間で", "1 hour"), minutes: 36...75), ClassicTime(name: long, minutes: 76...Int.max)]
        case .standard:
            return [any, ClassicTime(name: L10n.t("ひと晩で", "An evening"), minutes: 1...180), ClassicTime(name: L10n.t("週末に", "A weekend"), minutes: 181...360),
                    ClassicTime(name: L10n.t("一週間で", "A week"), minutes: 361...720), ClassicTime(name: long, minutes: 721...Int.max)]
        }
    }
}

// MARK: - Opening lines

/// A well-known work with the words it begins with.
struct Opening: Identifiable, Hashable {
    let genre: ClassicGenre
    let work: Classic
    let text: String
    var id: String { work.id }

    /// One work a line: genre, address, title, subtitle, author, translator, spelling, length, opening words.
    static func parse(_ file: String, home: Classic.Home) -> [Opening] {
        file.split(separator: "\n").compactMap { line in
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 9, let genre = ClassicGenre(rawValue: f[0]) else { return nil }
            let work = Classic(home: home, path: f[1], title: f[2], subtitle: f[3], author: f[4], translator: f[5], spelling: Int(f[6]) ?? 0, length: Int(f[7]) ?? 0)
            return Opening(genre: genre, work: work, text: f[8].replacingOccurrences(of: "⏎", with: "\n"))
        }
    }

    /// The cards of a day: another one on top every day until all have had their turn, the rest shuffled.
    static func deal(_ all: [Opening], day: Int) -> [Opening] {
        let n = all.count
        guard n > 2 else { return all }
        func divisor(_ a: Int, _ b: Int) -> Int { b == 0 ? a : divisor(b, a % b) }
        var step = n * 3 / 5
        while divisor(step, n) != 1 { step += 1 }
        let first = (day % n + n) % n * step % n
        var rest = all.indices.filter { $0 != first }
        var state = UInt64(bitPattern: Int64(day)) &* 0x9E3779B97F4A7C15 | 1
        for i in stride(from: rest.count - 1, to: 0, by: -1) {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            rest.swapAt(i, Int(state % UInt64(i + 1)))
        }
        return ([first] + rest).map { all[$0] }
    }

    /// Days since 2001, counted from midnight where the reader is.
    static func day(_ date: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0)), to: calendar.startOfDay(for: date)).day ?? 0
    }
}

// MARK: - The whole catalogue

struct ClassicAuthor: Identifiable, Hashable {
    let id: Int
    let name: String
    let reading: String
    /// Year of death, as far as it is known.
    let died: String
    let count: Int

    /// The row of the table of kana a name belongs to: か for ごとう.
    static func row(_ reading: String) -> String {
        guard let first = ClassicCatalogue.fold(reading).unicodeScalars.first?.value, (0x3041...0x3096).contains(first) else { return "他" }
        let starts: [(UInt32, String)] = [(0x3094, "あ"), (0x308E, "わ"), (0x3089, "ら"), (0x3083, "や"), (0x307E, "ま"), (0x306F, "は"), (0x306A, "な"), (0x305F, "た"), (0x3055, "さ"), (0x304B, "か")]
        return starts.first { first >= $0.0 }?.1 ?? "あ"
    }
}

/// A work, or the parts of one that comes in several files.
struct ClassicSet: Identifiable, Hashable {
    let parts: [Classic]
    var first: Classic { parts[0] }
    var id: String { first.id }
    var isSeries: Bool { parts.count > 1 }

    /// What it looks like as one book: a work in parts without the name of the first one.
    var face: Classic {
        guard isSeries else { return first }
        var w = first
        w.subtitle = ""
        w.length = parts.reduce(0) { $0 + $1.length }
        return w
    }

    /// Keeps the order; a work in parts stands where its first part would.
    static func group(_ works: [Classic]) -> [ClassicSet] {
        var parts: [String: [Classic]] = [:]
        func key(_ w: Classic) -> String { w.title + "\t" + w.author + "\t" + w.translator }
        for w in works where w.part != nil { parts[key(w), default: []].append(w) }
        var placed = Set<String>()
        return works.compactMap { w in
            guard w.part != nil, let all = parts[key(w)], all.count > 1 else { return ClassicSet(parts: [w]) }
            guard placed.insert(key(w)).inserted else { return nil }
            return ClassicSet(parts: all.sorted { ($0.part ?? 0, $0.path) < ($1.part ?? 0, $1.path) })
        }
    }
}

/// Every work of Aozora Bunko that is out of copyright, and a quick search through titles, readings and names.
final class ClassicCatalogue: Sendable {
    let works: [Classic]
    let authors: [ClassicAuthor]
    private let written: [[Int]]
    /// Everything that can be searched, a line for every work: title, subtitle, reading, author, reading of the author, translator.
    private let keys: [UInt8]
    /// Where each line ends.
    private let ends: [Int]
    private let famous: Set<String>

    /// `file` as scripts/make_aozora.py writes it: people, an empty line, works.
    init(_ file: String, famous: Set<String> = []) {
        self.famous = famous
        func fields(_ line: Substring.UTF8View) -> [String] {
            line.split(separator: 9, omittingEmptySubsequences: false).map { String(Substring($0)) }
        }
        let lines = file[...].utf8.split(separator: 10, omittingEmptySubsequences: false)
        let gap = lines.firstIndex { $0.isEmpty } ?? lines.count
        let people = lines[..<gap].map(fields)
        var works: [Classic] = [], written = [[Int]](repeating: [], count: people.count)
        var keys: [UInt8] = [], ends: [Int] = []
        keys.reserveCapacity(file.utf8.count * 2)
        let names = people.map { p in p.count > 2 ? (name: p[1], key: Self.fold(p[1]), reading: Self.fold(p[2])) : (name: "", key: "", reading: "") }
        for line in lines[min(gap + 1, lines.count)...] where !line.isEmpty {
            let f = fields(line)
            guard f.count >= 7 else { continue }
            let writers = f[4].split(separator: ",").compactMap { Int($0) }.filter(people.indices.contains)
            let translators = f[5].split(separator: ",").compactMap { Int($0) }.filter(people.indices.contains)
            for p in writers + translators { written[p].append(works.count) }
            works.append(Classic(home: .aozora, path: f[0], title: f[1], subtitle: f[2], reading: f[3], author: writers.map { names[$0].name }.joined(separator: "、"),
                                 translator: translators.map { names[$0].name }.joined(separator: "、"), spelling: Int(f[6]) ?? 4, forChildren: f.count > 7 && f[7] == "K", length: f.count > 8 ? Int(f[8]) ?? 0 : 0))
            let title = Self.fold(f[1])
            let line = [title, Self.fold(f[2]), f[3].isEmpty ? title : Self.fold(f[3]), writers.map { names[$0].key }.joined(separator: " "),
                        writers.map { names[$0].reading }.joined(separator: " "), translators.map { names[$0].key + " " + names[$0].reading }.joined(separator: " ")]
            keys.append(contentsOf: line.joined(separator: "\t").utf8)
            keys.append(10)
            ends.append(keys.count)
        }
        authors = people.enumerated().compactMap { i, p in
            p.count > 2 ? ClassicAuthor(id: i, name: p[1], reading: p[2], died: p.count > 3 ? p[3] : "", count: written[i].count) : nil
        }
        self.works = works
        self.written = written
        self.keys = keys
        self.ends = ends
    }

    /// What an author wrote and translated, the best known works first.
    func works(by author: ClassicAuthor) -> [ClassicSet] {
        guard written.indices.contains(author.id) else { return [] }
        let all = written[author.id].map { works[$0] }
        return ClassicSet.group(all.filter { famous.contains($0.id) } + all.filter { !famous.contains($0.id) })
    }

    func author(named name: String) -> ClassicAuthor? { authors.first { $0.name == name } }

    /// The same work in another spelling or translation.
    func editions(of work: Classic) -> [Classic] {
        guard work.part == nil else { return [] }
        return works.filter { $0.title == work.title && $0.author == work.author && $0.subtitle == work.subtitle && $0.id != work.id }
    }

    /// The parts of the work `part` belongs to, in order.
    func parts(of part: Classic) -> [Classic] {
        guard part.part != nil else { return [part] }
        return works.filter { $0.title == part.title && $0.author == part.author && $0.translator == part.translator && $0.part != nil }.sorted { ($0.part ?? 0) < ($1.part ?? 0) }
    }

    func find(_ query: String, limit: Int = 150) -> (authors: [ClassicAuthor], works: [ClassicSet]) {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.fold(String($0)) }.filter { !$0.isEmpty }
        guard let longest = words.max(by: { $0.utf8.count < $1.utf8.count }) else { return ([], []) }
        let whole = words.joined()
        var hits: [(rank: Int, index: Int)] = []
        for i in lines(with: Array(longest.utf8)) {
            let line = String(decoding: keys[(i == 0 ? 0 : ends[i - 1])..<ends[i] - 1], as: UTF8.self)
            guard words.allSatisfy({ $0 == longest || line.contains($0) }) else { continue }
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            var rank = 4
            if f[0] == whole || f[2] == whole { rank = 0 }
            else if f[3] == whole || f[4] == whole { rank = 1 }
            else if f[0].hasPrefix(whole) || f[2].hasPrefix(whole) { rank = 2 }
            else if f[0].contains(whole) || f[2].contains(whole) { rank = 3 }
            hits.append((rank * 4 + (famous.contains(works[i].id) ? 0 : 2) + (works[i].spelling == 0 ? 0 : 1), i))
        }
        hits.sort { $0 < $1 }
        let people = authors.filter { a in
            let name = Self.fold(a.name), reading = Self.fold(a.reading)
            return a.count > 0 && words.allSatisfy { name.contains($0) || reading.contains($0) }
        }
        return (Array(people.sorted { $0.count > $1.count }.prefix(12)), Array(ClassicSet.group(hits.prefix(1200).map { works[$0.index] }).prefix(limit)))
    }

    /// The lines that contain a word, looked up in one go through everything.
    private func lines(with word: [UInt8]) -> [Int] {
        var found: [Int] = []
        keys.withUnsafeBufferPointer { k in
            word.withUnsafeBufferPointer { w in
                guard !w.isEmpty, k.count >= w.count else { return }
                let first = w[0], last = k.count - w.count
                var i = 0, line = 0
                while i <= last {
                    if k[i] == first {
                        var j = 1
                        while j < w.count, k[i + j] == w[j] { j += 1 }
                        if j == w.count {
                            while ends[line] <= i { line += 1 }
                            found.append(line)
                            i = ends[line]
                            continue
                        }
                    }
                    i += 1
                }
            }
        }
        return found
    }

    // MARK: - Spelling

    /// Characters as they were before 1946, each followed by its present form.
    private static let reformed = """
    亞亜惡悪壓圧圍囲醫医爲為壹壱榮栄營営衞衛驛駅圓円鹽塩緣縁艷艶應応歐欧櫻桜奧奥橫横溫温穩穏假仮價価畫画會会繪絵壞壊懷懐擴拡殼殻覺覚學学嶽岳樂楽勸勧卷巻寬寛歡歓\
    觀観關関陷陥歸帰氣気龜亀僞偽戲戯犧犠舊旧據拠擧挙虛虚峽峡狹狭鄕郷曉暁區区驅駆勳勲薰薫惠恵揭掲溪渓經経螢蛍輕軽繼継鷄鶏藝芸擊撃缺欠劍剣圈圏檢検權権獻献縣県險険\
    顯顕驗験嚴厳廣広恆恒鑛鉱號号國国濟済碎砕齋斎劑剤雜雑參参慘惨棧桟蠶蚕贊賛殘残齒歯兒児辭辞濕湿實実寫写釋釈壽寿收収從従澁渋獸獣縱縦肅粛處処敍叙奬奨將将燒焼證証\
    乘乗剩剰壤壌孃嬢條条淨浄疊畳讓譲釀醸囑嘱觸触寢寝愼慎眞真盡尽圖図粹粋醉酔隨随髓髄數数樞枢瀨瀬聲声靜静齊斉攝摂竊窃專専戰戦淺浅潛潜纖繊踐践錢銭禪禅雙双壯壮搜捜\
    插挿爭争總総聰聡莊荘裝装騷騒臟臓藏蔵屬属續続墮堕體体對対帶帯滯滞臺台瀧滝擇択澤沢單単擔担膽胆團団彈弾斷断癡痴晝昼蟲虫鑄鋳廳庁聽聴鎭鎮遞逓鐵鉄轉転點点傳伝黨党\
    盜盗燈灯當当鬭闘獨独讀読屆届貳弐惱悩腦脳霸覇廢廃拜拝賣売麥麦發発髮髪拔抜蠻蛮祕秘濱浜拂払佛仏竝並變変邊辺辯弁寶宝豐豊飜翻萬万滿満默黙彌弥譯訳藥薬與与餘余譽誉\
    搖揺樣様謠謡來来賴頼亂乱覽覧龍竜兩両獵猟壘塁淚涙勵励隸隷靈霊齡齢戀恋爐炉勞労樓楼祿禄灣湾鷗鴎
    """
    private static let modern: [UInt32: UnicodeScalar] = {
        let all = Array(reformed.unicodeScalars)
        var out: [UInt32: UnicodeScalar] = [:]
        for i in stride(from: 0, to: all.count - 1, by: 2) { out[all[i].value] = all[i + 1] }
        return out
    }()

    /// The way words are compared: kana as hiragana, letters small and narrow, old characters as today's, no spaces, dots or brackets.
    static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            var v = u.value
            if (0xFF01...0xFF5E).contains(v) { v -= 0xFEE0 }
            switch v {
            case 0x30A1...0x30F6: v -= 0x60
            case 0x41...0x5A: v += 0x20
            case 0x30FC, 0x30...0x39, 0x61...0x7A: break
            case ..<0x80, 0x2010...0x2026, 0x3000...0x3004, 0x3008...0x301F, 0x30FB: continue
            default: break
            }
            if v >= 0x4E00, let new = modern[v] { out.append(new) } else if let c = UnicodeScalar(v) { out.append(c) }
        }
        return String(out)
    }
}
