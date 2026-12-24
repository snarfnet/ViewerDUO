import SwiftUI

/// Everything about one work: what it looks like, how long it takes, how it begins, and what else there is by the same hand.
struct ClassicPage: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    @ObservedObject private var room = ClassicsRoom.shared
    let work: Classic
    let onRead: (Classic) -> Void
    let go: (ClassicPlace) -> Void
    @State private var parts: [Classic] = []
    @State private var editions: [Classic] = []
    @State private var others: [Classic] = []
    /// Fetching all parts of a work, one after the other.
    @State private var gathering: Task<Void, Never>?

    private var opening: Opening? { ClassicsRoom.openings(work.home).first { $0.id == work.id } }
    private var isSeries: Bool { parts.count > 1 }
    private var face: Classic { ClassicSet(parts: isSeries ? parts : [work]).face }

    /// Where to go on in a work of several parts.
    private var next: Classic {
        guard isSeries else { return work }
        return parts.first { p in library.book(of: p).map { $0.shelf != .finished } ?? true } ?? parts[0]
    }

    var body: some View {
        let desk = settings.desk
        ScrollView {
            VStack(spacing: 24) {
                front(desk)
                VStack(spacing: 24) {
                    buttons(desk)
                    facts(desk)
                    if let opening { words(opening) }
                    if isSeries { list(desk) }
                    if !editions.isEmpty { spellings(desk) }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: 560)
                if !others.isEmpty {
                    ClassicShelf(title: L10n.t("\(work.writer)のほかの作品", "More by \(work.writer)"), works: others, desk: desk, owned: library.origins, onAll: { go(.author(work.author)) }) {
                        settings.tap()
                        go(.work($0))
                    }
                }
                if let page = work.page {
                    Link(destination: page) {
                        Label(work.home == .aozora ? L10n.t("青空文庫の図書カード", "Card at Aozora Bunko") : "Standard Ebooks", systemImage: "safari").font(DuoFont.caption(13))
                    }
                }
            }
            .padding(.bottom, 34)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background { DeskBackground(desk: desk) }
        .navigationTitle(work.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: room.catalogue != nil) { await look() }
        .onDisappear { gathering?.cancel() }
    }

    /// Goes through the catalogue for whatever belongs to this work.
    private func look() async {
        let work = work, near = ClassicsRoom.openings(work.home).map(\.work).filter { $0.author == work.author && $0.id != work.id }
        others = near
        guard work.home == .aozora, let all = room.catalogue else { return }
        let found = await Task.detached(priority: .userInitiated) { () -> ([Classic], [Classic], [Classic]) in
            let more = all.author(named: work.author).map { all.works(by: $0).map(\.face) } ?? []
            return (all.parts(of: work), all.editions(of: work), more)
        }.value
        parts = found.0
        editions = found.1
        let known = Set(near.map(\.id) + found.0.map(\.id) + found.1.map(\.id) + [work.id])
        others = near + found.2.filter { !known.contains($0.id) }.prefix(max(0, 16 - near.count))
    }

    // MARK: - The book

    private func front(_ desk: DeskStyle) -> some View {
        VStack(spacing: 6) {
            ClassicFace(face, height: 236, large: true)
                .id(face.name)
                .shadow(color: .black.opacity(0.5), radius: 14, x: work.home == .aozora ? -5 : 5, y: 10)
                .padding(.bottom, 14)
            Text(work.title).font(DuoFont.title(23)).foregroundStyle(desk.ink).multilineTextAlignment(.center)
            if !isSeries, !work.subtitle.isEmpty { Text(work.subtitle).font(DuoFont.title(14)).foregroundStyle(desk.ink.opacity(0.82)).multilineTextAlignment(.center) }
            Button { settings.tap(); go(.author(work.author)) } label: {
                HStack(spacing: 4) {
                    Text(work.writer).font(DuoFont.title(15))
                    if work.home == .aozora { Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)) }
                }
                .foregroundStyle(desk.accent).frame(minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle(scale: 0.97))
            .disabled(work.home != .aozora && others.isEmpty)
            if !work.translator.isEmpty {
                Text(L10n.t("\(Classic.known(work.translator)) 訳", "Translated by \(work.translator)")).font(DuoFont.caption(12.5)).foregroundStyle(desk.ink.opacity(0.76))
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 26)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            // The colour of the binding shines on the desk around it.
            RadialGradient(colors: [Color(CoverArt(title: face.name, author: work.author).dye.light).opacity(desk.isDark ? 0.42 : 0.5), .clear], center: UnitPoint(x: 0.5, y: 0.34), startRadius: 20, endRadius: 330)
                .frame(height: 520)
                .offset(y: -90)
                .allowsHitTesting(false)
        }
    }

    // MARK: - What to do with it

    @ViewBuilder
    private func buttons(_ desk: DeskStyle) -> some View {
        let target = next, shelved = library.book(of: target) != nil
        VStack(spacing: 10) {
            ReadButton(work: target, desk: desk, title: isSeries ? L10n.t("「\(partName(target))」を読む", "Read “\(partName(target))”") : L10n.t("読む", "Read"), height: 52) { onRead(target) }
            if isSeries {
                if parts.count <= 60 { gather(desk) }
            } else {
                Button {
                    settings.tap()
                    Task { _ = await room.fetch(work, into: library) }
                } label: {
                    Label(shelved ? L10n.t("本棚にあります", "On your shelf") : L10n.t("本棚に置く", "Put on the shelf"), systemImage: shelved ? "checkmark.circle.fill" : "plus")
                        .plainPill(desk)
                }
                .buttonStyle(PressableStyle(scale: 0.97))
                .disabled(shelved || room.fetching.contains(work.id))
            }
        }
        .frame(maxWidth: 420)
    }

    private func gather(_ desk: DeskStyle) -> some View {
        let owned = library.origins, missing = parts.filter { !owned.contains($0.id) }
        return Button {
            settings.tap()
            if let g = gathering {
                g.cancel()
                gathering = nil
                return
            }
            gathering = Task {
                for p in missing {
                    guard !Task.isCancelled, await room.fetch(p, into: library) != nil else { break }
                }
                gathering = nil
            }
        } label: {
            Group {
                if missing.isEmpty {
                    Label(L10n.t("全\(parts.count)篇が本棚にあります", "All \(parts.count) parts are on your shelf"), systemImage: "checkmark.circle.fill")
                } else if gathering != nil {
                    Label(L10n.t("\(parts.count - missing.count)／\(parts.count)篇　中止", "\(parts.count - missing.count) of \(parts.count) – stop"), systemImage: "stop.circle")
                } else {
                    Label(L10n.t("全\(parts.count)篇を本棚に置く", "Put all \(parts.count) parts on the shelf"), systemImage: "plus")
                }
            }
            .plainPill(desk)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .disabled(missing.isEmpty)
    }

    private func partName(_ w: Classic) -> String { SeriesName.parse(w.name)?.part ?? w.name }

    // MARK: - Facts

    private func facts(_ desk: DeskStyle) -> some View {
        let w = face
        var all: [(String, String)] = []
        if w.minutes > 0 {
            all.append((w.time, L10n.t("読了目安", "reading time")))
            all.append(((w.length * 100).formatted(.number.locale(L10n.locale)), w.home == .aozora ? L10n.t("文字", "characters") : L10n.t("語", "words")))
        }
        if w.home == .aozora { all.append((w.spellingName, L10n.t("かなづかい", "spelling"))) }
        return HStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.offset) { i, f in
                if i > 0 { Rectangle().fill(desk.ink.opacity(0.2)).frame(width: 0.7, height: 30) }
                VStack(spacing: 3) {
                    Text(f.0).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(desk.ink).lineLimit(1).minimumScaleFactor(0.7)
                    Text(f.1).font(DuoFont.caption(11)).foregroundStyle(desk.ink.opacity(0.76))
                }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func words(_ o: Opening) -> some View {
        OpeningWords(text: o.text, vertical: work.home == .aozora, sizes: 14...21)
            .padding(.horizontal, 26).padding(.vertical, 26)
            .frame(maxWidth: .infinity).frame(height: work.home == .aozora ? 250 : 200)
            .background { PaperSlip() }
    }

    // MARK: - Parts and other spellings

    private func list(_ desk: DeskStyle) -> some View {
        let owned = library.origins
        return LazyVStack(spacing: 0) {
            ForEach(parts) { p in
                Button { onRead(p) } label: {
                    HStack(spacing: 12) {
                        Text("\(p.part ?? 0)").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(desk.accent).frame(width: 34, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(partName(p)).font(DuoFont.title(14)).foregroundStyle(desk.ink).lineLimit(2).multilineTextAlignment(.leading)
                            if p.minutes > 0 { Text(p.time).font(DuoFont.caption(11)).foregroundStyle(desk.ink.opacity(0.76)) }
                        }
                        Spacer(minLength: 0)
                        if room.fetching.contains(p.id) {
                            ProgressView().tint(desk.accent)
                        } else {
                            Image(systemName: owned.contains(p.id) ? "checkmark.circle.fill" : "arrow.down.circle").font(.system(size: 17)).foregroundStyle(owned.contains(p.id) ? desk.accent : desk.ink.opacity(0.5))
                                .accessibilityLabel(owned.contains(p.id) ? L10n.t("本棚にあります", "On your shelf") : L10n.t("取りに行く", "Fetch"))
                        }
                    }
                    .padding(.vertical, 11).padding(.trailing, 14)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                if p.id != parts.last?.id { Rectangle().fill(desk.ink.opacity(0.12)).frame(height: 0.7).padding(.leading, 46) }
            }
        }
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(desk.isDark ? desk.shadow.opacity(0.55) : .white.opacity(0.6)))
    }

    private func spellings(_ desk: DeskStyle) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.t("ほかの版", "Other editions")).font(DuoFont.title(16)).foregroundStyle(desk.ink).accessibilityAddTraits(.isHeader)
            ForEach(editions) { e in
                Button { settings.tap(); go(.work(e)) } label: { ClassicRow(set: ClassicSet(parts: [e]), desk: desk, showsAuthor: false, owned: library.book(of: e) != nil) }
                    .buttonStyle(PressableStyle(scale: 0.98))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private extension View {
    func plainPill(_ desk: DeskStyle) -> some View {
        font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(desk.ink)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity).frame(height: 46)
            .background(Capsule().fill(desk.ink.opacity(0.11)))
    }
}

// MARK: - Authors

/// All works of a writer, the best known ones first.
struct ClassicAuthorPage: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    @ObservedObject private var room = ClassicsRoom.shared
    let name: String
    let go: (ClassicPlace) -> Void
    @State private var works: [ClassicSet]?
    @State private var author: ClassicAuthor?
    @State private var query = ""

    private var shown: [ClassicSet] {
        let q = ClassicCatalogue.fold(query)
        guard !q.isEmpty else { return works ?? [] }
        return (works ?? []).filter { s in ClassicCatalogue.fold(s.first.title + s.first.subtitle).contains(q) || ClassicCatalogue.fold(s.first.reading).contains(q) }
    }

    var body: some View {
        let desk = settings.desk, owned = library.origins
        ScrollView {
            LazyVStack(spacing: 10) {
                if query.isEmpty { head(desk) }
                if works == nil {
                    ProgressView().tint(desk.accent).padding(40)
                } else if shown.isEmpty {
                    Text(L10n.noResults).font(DuoFont.body(14)).foregroundStyle(desk.ink.opacity(0.76)).padding(40)
                }
                ForEach(shown) { set in
                    Button { settings.tap(); go(.work(set.first)) } label: { ClassicRow(set: set, desk: desk, showsAuthor: false, owned: owned.contains(set.id)) }
                        .buttonStyle(PressableStyle(scale: 0.98))
                }
            }
            .padding(16)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.immediately)
        .background { DeskBackground(desk: desk) }
        .navigationTitle(Classic.known(name))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: Text(L10n.t("この作家の作品をさがす", "Search this author's works")))
        .task(id: room.catalogue != nil) { await look() }
    }

    private func look() async {
        let name = name
        guard let all = room.catalogue, let who = all.author(named: name) else {
            let near = ClassicsRoom.openings(.standard).map(\.work).filter { $0.author == name }
            if !near.isEmpty { works = near.map { ClassicSet(parts: [$0]) } } else if room.catalogue != nil { works = [] }
            return
        }
        author = who
        works = await Task.detached(priority: .userInitiated) { all.works(by: who) }.value
    }

    private func head(_ desk: DeskStyle) -> some View {
        VStack(spacing: 6) {
            Text(name).font(DuoFont.title(24)).foregroundStyle(desk.ink).multilineTextAlignment(.center)
            if let a = author {
                Text([a.reading, a.died.isEmpty ? "" : L10n.t("\(a.died)年没", "died \(a.died)"), L10n.t("\(a.count)作品", "\(a.count) works")].filter { !$0.isEmpty }.joined(separator: "　"))
                    .font(DuoFont.caption(12.5)).foregroundStyle(desk.ink.opacity(0.76)).multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Every author of the catalogue, by the sound of the name.
struct ClassicAuthorList: View {
    @EnvironmentObject private var settings: DuoSettings
    @ObservedObject private var room = ClassicsRoom.shared
    let go: (ClassicPlace) -> Void
    @State private var query = ""

    private struct Row: Identifiable {
        let id: String
        var authors: [ClassicAuthor]
    }

    /// あ, か, さ …
    private var rows: [Row] {
        let q = ClassicCatalogue.fold(query)
        var out: [Row] = []
        for a in room.catalogue?.authors ?? [] where a.count > 0 {
            guard q.isEmpty || ClassicCatalogue.fold(a.name).contains(q) || ClassicCatalogue.fold(a.reading).contains(q) else { continue }
            let id = ClassicAuthor.row(a.reading)
            if out.last?.id == id { out[out.count - 1].authors.append(a) } else { out.append(Row(id: id, authors: [a])) }
        }
        return out
    }

    var body: some View {
        let desk = settings.desk, rows = rows
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        Text(row.id).font(DuoFont.title(18)).foregroundStyle(desk.accent).padding(.top, 22).padding(.bottom, 6).id(row.id).accessibilityAddTraits(.isHeader)
                        ForEach(row.authors) { a in line(a, desk) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 30)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if query.isEmpty, rows.count > 1 {
                    HStack(spacing: 0) {
                        ForEach(rows) { row in
                            Button { settings.tap(); withAnimation { reader.scrollTo(row.id, anchor: .top) } } label: {
                                Text(row.id).font(DuoFont.title(15)).foregroundStyle(desk.ink).frame(maxWidth: .infinity).frame(height: 40).contentShape(Rectangle())
                            }
                            .buttonStyle(PressableStyle())
                        }
                    }
                    .frame(maxWidth: 640)
                    .padding(.horizontal, 10)
                    .deskGlass(desk, in: Capsule())
                    .padding(.horizontal, 12)
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .background { DeskBackground(desk: desk) }
        .navigationTitle(L10n.t("作家", "Authors"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: Text(L10n.t("作家名・よみ", "Name")))
    }

    private func line(_ a: ClassicAuthor, _ desk: DeskStyle) -> some View {
        Button { settings.tap(); go(.author(a.name)) } label: {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(a.name).font(DuoFont.title(15)).foregroundStyle(desk.ink).lineLimit(1).minimumScaleFactor(0.7)
                        Text(a.reading).font(DuoFont.caption(10.5)).foregroundStyle(desk.ink.opacity(0.76)).lineLimit(1)
                    }
                    Spacer()
                    Text("\(a.count)").font(DuoFont.caption(13)).monospacedDigit().foregroundStyle(desk.ink.opacity(0.76))
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(desk.ink.opacity(0.4))
                }
                .padding(.vertical, 9)
                Rectangle().fill(desk.ink.opacity(0.12)).frame(height: 0.7)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(PressableStyle(scale: 0.99))
    }
}
