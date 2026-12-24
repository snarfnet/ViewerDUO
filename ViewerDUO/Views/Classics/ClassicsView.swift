import SwiftUI

/// Where one can go from the first room of the library.
enum ClassicPlace: Hashable {
    case work(Classic), author(String), authors, genre(ClassicGenre)
}

/// Books out of copyright: found by their first words, by the time they take, by who wrote them, or by name.
struct ClassicsView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var room = ClassicsRoom.shared
    /// Opens a book that is on the shelf.
    let onOpen: (Book) -> Void
    @State private var home: Classic.Home
    @State private var path: [ClassicPlace]
    @State private var query: String
    @State private var found: Found?
    /// Which of the lengths of time is chosen; the first one is any.
    @State private var length = 0

    private struct Found {
        var authors: [ClassicAuthor]
        var works: [ClassicSet]
    }

    private struct Question: Equatable {
        var words: String
        var home: Classic.Home
        var ready: Bool
    }

    init(start: ClassicPlace? = nil, query: String = "", onOpen: @escaping (Book) -> Void) {
        self.onOpen = onOpen
        _home = State(initialValue: ClassicsRoom.home)
        _path = State(initialValue: start.map { [$0] } ?? [])
        _query = State(initialValue: query)
    }

    var body: some View {
        let desk = settings.desk
        NavigationStack(path: $path) {
            GeometryReader { geo in
                ScrollView {
                    if let found { results(found, desk) } else { rooms(desk, geo.size.width) }
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.immediately)
            }
            .background { DeskBackground(desk: desk) }
            .navigationTitle(L10n.t("名作文庫", "Classics"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(L10n.t("題名・作家・よみ", "Title or author")))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { languages }
                ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } }
            }
            .navigationDestination(for: ClassicPlace.self) { place in
                switch place {
                case .work(let w): ClassicPage(work: w, onRead: { read($0) }, go: { path.append($0) })
                case .author(let name): ClassicAuthorPage(name: name) { path.append($0) }
                case .authors: ClassicAuthorList { path.append($0) }
                case .genre(let g): ClassicGenrePage(genre: g, home: home) { path.append(.work($0)) }
                }
            }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .classicDoor(room)
        .onAppear { room.load() }
        .onChange(of: home) { length = 0 }
        .task(id: Question(words: query.trimmingCharacters(in: .whitespaces), home: home, ready: room.catalogue != nil)) { await search() }
    }

    private var languages: some View {
        Menu {
            Picker(L10n.t("本の言語", "Language of the books"), selection: $home) {
                Text(L10n.t("日本語（青空文庫）", "Japanese (Aozora Bunko)")).tag(Classic.Home.aozora)
                Text(L10n.t("英語（Standard Ebooks）", "English (Standard Ebooks)")).tag(Classic.Home.standard)
            }
        } label: {
            Image(systemName: "globe")
        }
        .accessibilityLabel(L10n.t("本の言語", "Language of the books"))
    }

    private func read(_ work: Classic) {
        settings.tap()
        Task { if let b = await room.fetch(work, into: library) { onOpen(b) } }
    }

    // MARK: - Search

    private func search() async {
        let words = query.trimmingCharacters(in: .whitespaces), home = home, catalogue = room.catalogue
        guard !words.isEmpty else { found = nil; return }
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        let famous = ClassicsRoom.openings(home)
        let hits = await Task.detached(priority: .userInitiated) { () -> Found? in
            if home == .aozora {
                guard let r = catalogue?.find(words) else { return nil }
                return Found(authors: r.authors, works: r.works)
            }
            let parts = words.split(separator: " ").map { ClassicCatalogue.fold(String($0)) }
            let works = famous.map(\.work).filter { w in
                let line = ClassicCatalogue.fold(w.title + w.author + w.translator)
                return parts.allSatisfy(line.contains)
            }
            return Found(authors: [], works: ClassicSet.group(works))
        }.value
        guard !Task.isCancelled else { return }
        found = hits
    }

    @ViewBuilder
    private func results(_ found: Found, _ desk: DeskStyle) -> some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            if found.authors.isEmpty && found.works.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .light)).foregroundStyle(desk.accent)
                    Text(L10n.noResults).font(DuoFont.title(16)).foregroundStyle(desk.ink)
                    Text(L10n.t("題名や作家名の一部、ひらがなでも探せます", "Try part of a title or an author's name")).font(DuoFont.body(13)).foregroundStyle(desk.ink.opacity(0.76))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 70)
            }
            if !found.authors.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(found.authors) { a in
                            Chip(desk: desk, title: L10n.t("\(a.name) \(a.count)作品", "\(a.name) · \(a.count)"), systemName: "person.fill", selected: false) {
                                settings.tap()
                                path.append(.author(a.name))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                .padding(.bottom, 4)
            }
            ForEach(found.works) { set in row(set, desk) }
        }
        .padding(16)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
    }

    private func row(_ set: ClassicSet, _ desk: DeskStyle) -> some View {
        Button { settings.tap(); path.append(.work(set.first)) } label: { ClassicRow(set: set, desk: desk, owned: library.book(of: set.first) != nil) }
            .buttonStyle(PressableStyle(scale: 0.98))
    }

    // MARK: - The first room

    private func rooms(_ desk: DeskStyle, _ width: CGFloat) -> some View {
        let all = ClassicsRoom.openings(home), time = ClassicTime.all(home)[length]
        return LazyVStack(spacing: 0) {
            title(L10n.t("書き出しで出会う", "Meet a book by its first words"), L10n.t("気になった一枚を裏返すと、作品がわかります", "Turn a slip over to see which book it is"), desk)
            times(desk)
            openings(time, desk, width)
            ForEach(ClassicGenre.allCases) { g in
                let works = all.filter { $0.genre == g && time.fits($0.work) }.map(\.work)
                if !works.isEmpty {
                    ClassicShelf(title: g.name(home), works: works, desk: desk, owned: library.origins, onAll: { path.append(.genre(g)) }) {
                        settings.tap()
                        path.append(.work($0))
                    }
                }
            }
            authors(desk)
            credit(desk)
        }
        .padding(.bottom, 30)
    }

    private func title(_ words: String, _ detail: String?, _ desk: DeskStyle) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(words).font(DuoFont.title(21)).foregroundStyle(desk.ink)
            if let detail { Text(detail).font(DuoFont.body(13)).foregroundStyle(desk.ink.opacity(0.76)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func times(_ desk: DeskStyle) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(ClassicTime.all(home).enumerated()), id: \.offset) { i, t in
                    Chip(desk: desk, title: t.name, systemName: i == 0 ? nil : "clock", selected: length == i) {
                        settings.tap()
                        withAnimation(.easeInOut(duration: 0.22)) { length = i }
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func openings(_ time: ClassicTime, _ desk: DeskStyle, _ width: CGFloat) -> some View {
        let w = min(308, width * 0.76), size = CGSize(width: w, height: (w * 1.38).rounded())
        let cards = room.cards(home).filter { time.fits($0.work) }
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 18) {
                ForEach(cards) { o in
                    OpeningCard(opening: o, size: size, desk: desk, turned: ScreenshotMode.target == "classics_back" && o == cards.first,
                                onRead: { read(o.work) }, onDetails: { settings.tap(); path.append(.work(o.work)) })
                        .scrollTransition(axis: .horizontal) { card, phase in
                            card.scaleEffect(1 - abs(phase.value) * 0.08)
                                .rotation3DEffect(.degrees(phase.value * -16), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                                .opacity(1 - abs(phase.value) * 0.3)
                        }
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, max(20, (width - w) / 2), for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .frame(height: size.height)
        .padding(.top, 20)
        .padding(.bottom, 34)
        .id("\(home)\(length)")
    }

    // MARK: - Writers

    /// Those with the most works on these shelves.
    private var best: [String] {
        var count: [String: Int] = [:]
        for o in ClassicsRoom.openings(home) { count[o.work.author, default: 0] += 1 }
        return count.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(24).map(\.key)
    }

    private func authors(_ desk: DeskStyle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title(L10n.t("作家からさがす", "By author"), nil, desk)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(best, id: \.self) { name in
                        Button { settings.tap(); path.append(.author(name)) } label: { AuthorSlip(name: name, japanese: home == .aozora) }
                            .buttonStyle(PressableStyle(scale: 0.96))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            if home == .aozora {
                Button { settings.tap(); path.append(.authors) } label: {
                    Label(L10n.t("すべての作家", "All authors"), systemImage: "person.2")
                        .font(DuoFont.caption(14)).foregroundStyle(desk.ink)
                        .frame(maxWidth: .infinity).frame(height: 46)
                        .background(Capsule().fill(desk.ink.opacity(0.10)))
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                .frame(maxWidth: 420)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 14)
            }
        }
    }

    private func credit(_ desk: DeskStyle) -> some View {
        VStack(spacing: 8) {
            Text(home == .aozora
                 ? L10n.t("青空文庫のファイルを利用しています。入力や校正をされた方々のお名前は、各作品の最後のページにあります。Viewer DUO は青空文庫の公式アプリではありません。",
                          "Texts from Aozora Bunko. The volunteers who typed and proofread them are named on the last page of every work. Viewer DUO is not affiliated with Aozora Bunko.")
                 : L10n.t("Standard Ebooks の電子書籍です。ボランティアの手と寄付でつくられ、Standard Ebooks の配布ページから届きます。Viewer DUO は公式アプリではありません。",
                          "Books from Standard Ebooks, made by volunteers and paid for by donations. They are handed over on the publisher's own page. Viewer DUO is not affiliated with Standard Ebooks."))
                .font(DuoFont.body(11.5)).foregroundStyle(desk.ink.opacity(0.72)).multilineTextAlignment(.center)
            if let url = URL(string: home == .aozora ? "https://www.aozora.gr.jp/" : "https://standardebooks.org/") {
                Link(url.host() ?? "", destination: url).font(DuoFont.caption(12))
            }
        }
        .frame(maxWidth: 520)
        .padding(.horizontal, 30)
        .padding(.top, 30)
    }
}

extension Library {
    /// The classics that are on the shelf already.
    var origins: Set<String> { Set(books.compactMap(\.origin)) }
}

// MARK: - A shelf

/// One board with books that can be pushed along it.
struct ClassicShelf: View {
    let title: String
    let works: [Classic]
    let desk: DeskStyle
    let owned: Set<String>
    var height: CGFloat = 132
    var onAll: (() -> Void)?
    let onOpen: (Classic) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(DuoFont.title(17)).foregroundStyle(desk.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                if let onAll {
                    Button(action: onAll) {
                        HStack(spacing: 3) {
                            Text(L10n.t("すべて見る", "See all"))
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        }
                        .font(DuoFont.caption(12.5)).foregroundStyle(desk.accent).frame(minHeight: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                }
            }
            .padding(.horizontal, 20)
            ZStack(alignment: .top) {
                ShelfBoard(desk: desk).padding(.top, 14 + height - 5)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(works) { w in
                            Button { onOpen(w) } label: { ClassicOnBoard(work: w, desk: desk, height: height, owned: owned.contains(w.id)) }
                                .buttonStyle(PressableStyle(scale: 0.96))
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                }
            }
            .frame(height: 14 + height + 78, alignment: .top)
        }
        .padding(.top, 10)
    }
}

/// A book on a board, with its name on the wall below.
struct ClassicOnBoard: View {
    let work: Classic
    let desk: DeskStyle
    let height: CGFloat
    let owned: Bool

    var body: some View {
        VStack(spacing: 0) {
            ClassicFace(work, height: height)
                .shadow(color: .black.opacity(desk.isDark ? 0.5 : 0.32), radius: 5, x: work.home == .aozora ? -3 : 3, y: 2)
            VStack(spacing: 3) {
                Text(work.title).font(DuoFont.title(12)).foregroundStyle(desk.ink).lineLimit(1)
                Text(work.writer).font(DuoFont.caption(10.5)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 3) {
                    if owned { Image(systemName: "checkmark.circle.fill").foregroundStyle(desk.accent) }
                    if work.minutes > 0 { Text(work.time) }
                }
                .font(DuoFont.caption(10)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.top, 21)
        }
        .frame(width: (height * CoverArt.size.width / CoverArt.size.height).rounded() + 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([work.title, work.writer, work.minutes > 0 ? work.time : "", owned ? L10n.t("本棚にあります", "On your shelf") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A name on a strip of coloured paper, hung up by a thread.
struct AuthorSlip: View {
    let name: String
    let japanese: Bool

    var body: some View {
        let dye = CoverArt(title: name, author: "").dye, known = Classic.known(name)
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        Group {
            if japanese {
                ColumnLabel(text: known, size: 18, bold: true, color: UIColor(Paper.light))
                    .padding(.top, 28).padding(.bottom, 10)
                    .frame(width: 44, height: 168)
            } else {
                Text(known).font(.system(size: 15, weight: .semibold, design: .serif)).foregroundStyle(Paper.light)
                    .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).padding(.top, 18)
                    .frame(width: 112, height: 96)
            }
        }
        .background {
            shape.fill(LinearGradient(colors: [Color(dye.base), Color(dye.deep)], startPoint: .top, endPoint: .bottom))
                .overlay(shape.inset(by: 3.5).stroke(Color(dye.trim).opacity(0.55), lineWidth: 0.7))
                .shadow(color: .black.opacity(0.32), radius: 5, y: 3)
        }
        .overlay(alignment: .top) {
            Circle().fill(.black.opacity(0.45)).frame(width: 7, height: 7).overlay(Circle().stroke(Color(dye.trim), lineWidth: 1.4)).padding(.top, 11)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(known)
    }
}

// MARK: - Lists

/// A work in a list.
struct ClassicRow: View {
    let set: ClassicSet
    let desk: DeskStyle
    var showsAuthor = true
    let owned: Bool

    var body: some View {
        let w = set.face
        HStack(spacing: 14) {
            ClassicFace(w, height: 70)
                .shadow(color: .black.opacity(0.3), radius: 4, x: w.home == .aozora ? -2 : 2, y: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).font(DuoFont.title(15)).foregroundStyle(desk.ink).lineLimit(2).multilineTextAlignment(.leading)
                if !w.subtitle.isEmpty { Text(w.subtitle).font(DuoFont.caption(11.5)).foregroundStyle(desk.ink.opacity(0.8)).lineLimit(1) }
                if !people.isEmpty { Text(people).font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.8)).lineLimit(1) }
                if !details.isEmpty { Text(details).font(DuoFont.caption(11)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Image(systemName: owned ? "checkmark.circle.fill" : "chevron.right")
                .font(.system(size: owned ? 18 : 12, weight: .semibold))
                .foregroundStyle(owned ? desk.accent : desk.ink.opacity(0.45))
                .accessibilityLabel(owned ? L10n.t("本棚にあります", "On your shelf") : "")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(desk.isDark ? desk.shadow.opacity(0.55) : .white.opacity(0.6)))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var people: String {
        let w = set.first
        return [showsAuthor ? w.writer : "", w.translator.isEmpty ? "" : L10n.t("\(Classic.known(w.translator)) 訳", "translated by \(w.translator)")].filter { !$0.isEmpty }.joined(separator: "　")
    }

    private var details: String {
        let w = set.face
        return [set.isSeries ? L10n.t("全\(set.parts.count)篇", "\(set.parts.count) parts") : "", w.minutes > 0 ? w.time : "", w.spelling == 0 ? "" : w.spellingName].filter { !$0.isEmpty }.joined(separator: "・")
    }
}

extension Classic {
    /// Many old texts can be had as they were printed, and in the spelling of today.
    var spellingName: String {
        switch spelling {
        case 0: return L10n.t("新字新仮名", "modern spelling")
        case 1: return L10n.t("新字旧仮名", "old kana")
        case 2: return L10n.t("旧字新仮名", "old characters")
        case 3: return L10n.t("旧字旧仮名", "old spelling")
        default: return L10n.t("その他", "other")
        }
    }
}

/// Every work on one of the shelves.
struct ClassicGenrePage: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    let genre: ClassicGenre
    let home: Classic.Home
    let onOpen: (Classic) -> Void

    var body: some View {
        let desk = settings.desk, owned = library.origins
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 140), spacing: 14)], spacing: 22) {
                ForEach(ClassicsRoom.openings(home).filter { $0.genre == genre }) { o in
                    Button { settings.tap(); onOpen(o.work) } label: { ClassicOnBoard(work: o.work, desk: desk, height: 138, owned: owned.contains(o.id)) }
                        .buttonStyle(PressableStyle(scale: 0.96))
                }
            }
            .padding(18)
        }
        .background { DeskBackground(desk: desk) }
        .navigationTitle(genre.name(home))
        .navigationBarTitleDisplayMode(.inline)
    }
}
