import SwiftUI
import UniformTypeIdentifiers

/// Which books the shelf shows.
enum ShelfFilter: String, CaseIterable, Identifiable {
    case all, reading, unread, finished, favorites
    var id: String { rawValue }

    var name: String {
        switch self {
        case .all: return L10n.t("すべて", "All")
        case .reading: return L10n.t("読書中", "Reading")
        case .unread: return L10n.t("未読", "Unread")
        case .finished: return L10n.t("読了", "Finished")
        case .favorites: return L10n.t("お気に入り", "Favorites")
        }
    }

    var symbol: String? { self == .favorites ? "star.fill" : nil }

    func shows(_ b: Book) -> Bool {
        switch self {
        case .all: return true
        case .reading: return b.shelf == .reading
        case .unread: return b.shelf == .unread
        case .finished: return b.shelf == .finished
        case .favorites: return b.favorite == true
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The book lying open, and a passage to turn to in it.
    private struct Opened: Equatable {
        var book: Book
        var visiting: Highlight?
    }

    /// Everything on this screen that is counted or sorted from the library.
    private struct Shelf {
        var items: [ShelfItem] = []
        var counts: [ShelfFilter: Int] = [:]
        var recent: Book?
        var total = 0
        var today = 0.0
        var streak = 0
        var week: [ReadingDay] = []
    }

    /// The way into the classics: the first room, or straight to a work.
    private struct ClassicsDoor: Identifiable {
        let id = UUID()
        var start: ClassicPlace?
        var query = ""
    }

    @State private var opened: Opened?
    /// The reader fades in while the cover is still on its way.
    @State private var readerShown = false
    @State private var flight: BookFlight.Path?
    /// The slot the open book was taken from.
    @State private var taken: String?
    /// What the shelf showed when the book was taken. It rests while the book is read: sorting hundreds of books at every
    /// page turn would only cost battery.
    @State private var resting: Shelf?
    @State private var places = CoverPlaces()

    @State private var filter: ShelfFilter = .all
    @State private var query = ""
    @State private var searching = false
    @FocusState private var typing: Bool

    @State private var series: ShelfItem?
    @State private var renameTarget: Book?
    @State private var coverTarget: Book?
    @State private var deleteTarget: Book?
    @State private var showSettings = false
    @State private var showJournal = false
    @State private var showImporter = false
    @State private var showComparison = false
    /// The classics, open at this place.
    @State private var classics: ClassicsDoor?
    @ObservedObject private var room = ClassicsRoom.shared
    @State private var importFailed = false
    @State private var dropping = false

    private static let importTypes: [UTType] = [.pdf, .epub, .plainText, .text, .zip, .archive, .image, .folder]
        + ["com.rarlab.rar-archive", "com.tokyonasu.cbz", "com.tokyonasu.cbr"].compactMap { UTType($0) }

    // MARK: - Shelf

    private var words: String { query.trimmingCharacters(in: .whitespaces) }

    private func arrange() -> Shelf {
        var s = Shelf()
        let all = library.sorted(by: settings.sortOrder)
        s.total = all.count
        for f in ShelfFilter.allCases { s.counts[f] = all.reduce(0) { $0 + (f.shows($1) ? 1 : 0) } }
        let q = words
        let books = all.filter { filter.shows($0) && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) || $0.author.localizedCaseInsensitiveContains(q)) }
        // Backs need so little room that the volumes of a series can stand side by side.
        let grouped = settings.spines && q.isEmpty ? ShelfItem.group(books).flatMap(\.books) : books
        s.items = settings.groupSeries && !settings.spines && q.isEmpty ? ShelfItem.group(books) : grouped.map { ShelfItem(id: $0.id.uuidString, title: $0.title, books: [$0]) }
        s.recent = filter == .all && q.isEmpty ? library.mostRecent : nil
        s.today = library.log.day(Date()).seconds
        s.streak = library.log.streak()
        s.week = library.log.lastDays(7)
        return s
    }

    // MARK: - Body

    var body: some View {
        let desk = settings.desk
        let shelf = resting ?? arrange()
        GeometryReader { geo in
            ZStack {
                DeskBackground(desk: desk)
                Lamplight(desk: desk)
                room(desk, shelf, geo)
                    .allowsHitTesting(opened == nil)
                    .accessibilityHidden(opened != nil || showComparison)
                if library.importing { importing(desk).transition(.opacity) }
                book(geo).zIndex(5)
            }
            .onChange(of: library.pendingOpen) { _, b in
                guard let b else { return }
                library.pendingOpen = nil
                putAwaySheets()
                if opened != nil { change(to: b) } else { open(b, from: slot(of: b), in: geo) }
            }
            .onReceive(Doorway.shared.$wish.compactMap { $0 }) { wish in
                // The wish is announced a moment before it is kept.
                DispatchQueue.main.async { grant(wish, geo) }
            }
            .onAppear { showDemo(geo) }
            .sheet(item: $series) { item in
                SeriesSheet(item: item) { act($0, geo) }
            }
            .sheet(isPresented: $showJournal) {
                JournalView { book, mark in
                    showJournal = false
                    afterSheet { open(book, from: slot(of: book), visiting: mark, in: geo) }
                }
            }
            .sheet(item: $classics) { door in
                ClassicsView(start: door.start, query: door.query) { book in
                    // Nobody waits for the book any more if the sheet has been closed meanwhile.
                    guard classics != nil else { return }
                    classics = nil
                    afterSheet { open(book, from: slot(of: book), in: geo) }
                }
                .pageSized()
            }
        }
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(item: $renameTarget) { RenameSheet(book: $0).presentationDetents([.height(260)]) }
        .sheet(item: $coverTarget) { CoverSheet(book: $0) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: Self.importTypes, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { importFailed = await library.importFiles(urls).failed > 0 }
        }
        .onDrop(of: Self.importTypes, isTargeted: $dropping) { providers in
            Task { importFailed = await library.importDropped(providers, types: Self.importTypes) > 0 }
            return true
        }
        .onChange(of: library.externalImportFailed) { _, failed in
            guard failed else { return }
            library.externalImportFailed = false
            importFailed = true
        }
        .classicDoor(room, when: classics == nil && opened == nil)
        .alert(L10n.importFailed, isPresented: $importFailed) {
            Button(L10n.ok, role: .cancel) {}
        } message: {
            Text(L10n.importFailedBody)
        }
        .alert(L10n.deleteConfirm, isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), presenting: deleteTarget) { book in
            Button(L10n.delete, role: .destructive) { withAnimation { library.delete(book) } }
            Button(L10n.cancel, role: .cancel) {}
        } message: { book in
            Text("\(book.title)\n\(L10n.deleteMessage)")
        }
    }

    /// The open book, and the cover on its way between shelf and table.
    @ViewBuilder
    private func book(_ geo: GeometryProxy) -> some View {
        ZStack {
            if let opened {
                // Shown inline rather than as a cover, so the reader owns the whole window on every device.
                ReaderView(book: opened.book, visiting: opened.visiting, onNext: { change(to: $0) }) { close(in: geo) }
                    .id(opened.book.id)
                    .opacity(readerShown ? 1 : 0)
            }
            if let flight {
                BookFlight(path: flight, rtl: flight.book.opensRight(settings)) { landed(flight) }.id(flight.opening)
            }
            if showComparison {
                ComparisonView {
                    withAnimation(.easeInOut(duration: 0.25)) { showComparison = false }
                    resting = nil
                }
                .transition(.opacity)
            }
        }
    }

    // MARK: - The room

    private func room(_ desk: DeskStyle, _ shelf: Shelf, _ geo: GeometryProxy) -> some View {
        let wide = geo.size.width >= 700
        return ZStack(alignment: .bottom) {
            ScrollView {
                VStack(spacing: 0) {
                    header(desk, shelf)
                    if shelf.total == 0 {
                        EmptyShelf(desk: desk)
                        daily(desk, geo).padding(.top, 30).padding(.bottom, 110)
                    } else {
                        filters(desk, shelf)
                        if shelf.recent != nil || wide { cards(desk, shelf, wide: wide, geo) }
                        if shelf.items.isEmpty { nothing(desk) }
                        let empty = opened == nil && flight == nil ? nil : taken
                        if settings.spines {
                            SpineShelf(books: shelf.items.map(\.front), desk: desk, rightToLeft: settings.rightToLeft, version: library.coverVersion,
                                       width: geo.size.width, empty: empty, places: places) { act($0, geo) }
                                .equatable()
                                .transition(.opacity)
                        } else {
                            Bookshelf(items: shelf.items, desk: desk, rightToLeft: settings.rightToLeft, version: library.coverVersion,
                                      width: geo.size.width, empty: empty, places: places) { act($0, geo) }
                                .equatable()
                                .transition(.opacity)
                        }
                        if filter == .all, words.isEmpty { daily(desk, geo).padding(.top, 26) }
                        Color.clear.frame(height: 110)
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(ScreenshotMode.target?.hasPrefix("daily") == true ? .bottom : .top)
            // Books slide away beneath the status bar instead of being cut off by the clock.
            .overlay(alignment: .top) {
                LinearGradient(colors: [desk.isDark ? desk.shadow : desk.highlight, (desk.isDark ? desk.shadow : desk.highlight).opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.safeAreaInsets.top + 10)
                    .offset(y: -geo.safeAreaInsets.top)
                    .allowsHitTesting(false)
            }
            // Said of the dock itself as well as of the room around it: with a book open over the shelf these two
            // buttons were still there for VoiceOver to find, when nothing else of the room was.
            dock(desk, shelf)
                .accessibilityHidden(opened != nil || showComparison)
            if dropping {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(desk.accent, style: StrokeStyle(lineWidth: 3, dash: [12, 8]))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
    }

    /// Something to read for those who have nothing at hand.
    private func daily(_ desk: DeskStyle, _ geo: GeometryProxy) -> some View {
        DailyOpening(desk: desk, width: geo.size.width, places: places) { work in
            settings.tap()
            Task {
                guard let book = await room.fetch(work, into: library), opened == nil, classics == nil else { return }
                open(book, from: OpeningCard.slot, in: geo)
            }
        } onLibrary: { work in
            settings.tap()
            classics = ClassicsDoor(start: work.map { .work($0) })
        }
    }

    private func header(_ desk: DeskStyle, _ shelf: Shelf) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.appName).font(.system(size: 30, weight: .bold, design: .serif)).foregroundStyle(desk.ink).lineLimit(1).minimumScaleFactor(0.8)
                Text(shelf.total == 0 ? L10n.librarySubtitle : L10n.t("\(shelf.total)冊の本棚", shelf.total == 1 ? "1 book" : "\(shelf.total) books"))
                    .font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.76))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { settings.tap(); showJournal = true } label: {
                GoalRing(seconds: shelf.today, goal: settings.dailyGoal, desk: desk, line: 4) {
                    if shelf.today >= 60 {
                        Text("\(Int(shelf.today / 60))").font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(desk.ink)
                    } else {
                        Image(systemName: "calendar").font(.system(size: 15, weight: .medium)).foregroundStyle(desk.ink.opacity(0.9))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(L10n.t("読書の記録", "Reading journal"))
            GlyphButton(desk: desk, systemName: "building.columns", label: L10n.t("名作文庫", "Classics"), size: 42) {
                settings.tap()
                classics = ClassicsDoor()
            }
            GlyphButton(desk: desk, systemName: "gearshape", label: L10n.settings, size: 42) {
                settings.tap()
                showSettings = true
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private func filters(_ desk: DeskStyle, _ shelf: Shelf) -> some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ShelfFilter.allCases) { f in
                        let n = shelf.counts[f] ?? 0
                        if f == .all || n > 0 || filter == f {
                            Chip(desk: desk, title: "\(f.name) \(n)", systemName: f.symbol, selected: filter == f) {
                                settings.tap()
                                withAnimation(.easeInOut(duration: 0.22)) { filter = f }
                            }
                        }
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 18)
            }
            // The last chip fades away before it reaches the buttons that always stay in reach.
            .mask {
                HStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 18)
                }
            }
            Button {
                settings.tap()
                withAnimation(.easeInOut(duration: 0.28)) { settings.spines.toggle() }
            } label: { small(settings.spines ? "square.grid.2x2" : "books.vertical", desk) }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(settings.spines ? L10n.t("表紙で並べる", "Show covers") : L10n.t("背表紙で並べる", "Show spines"))
            Menu {
                Picker(L10n.sort, selection: $settings.sortOrder) {
                    Text(L10n.sortRecent).tag("recent")
                    Text(L10n.sortTitle).tag("title")
                    Text(L10n.sortAuthor).tag("author")
                    Text(L10n.sortAdded).tag("added")
                }
                if !settings.spines {
                    Toggle(isOn: $settings.groupSeries) { Label(L10n.t("シリーズをまとめる", "Stack series"), systemImage: "square.stack") }
                }
            } label: { small("arrow.up.arrow.down", desk) }
                .accessibilityLabel(L10n.sort)
        }
        .padding(.trailing, 20)
        .padding(.bottom, 14)
    }

    private func small(_ symbol: String, _ desk: DeskStyle) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(desk.ink.opacity(0.88))
            .frame(width: 40, height: 32)
            .background(Capsule().fill(desk.ink.opacity(0.09)))
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private func cards(_ desk: DeskStyle, _ shelf: Shelf, wide: Bool, _ geo: GeometryProxy) -> some View {
        HStack(alignment: .top, spacing: 16) {
            if let recent = shelf.recent {
                ContinueCard(book: recent, desk: desk, rtl: recent.opensRight(settings), version: library.coverVersion,
                             away: taken == ContinueCard.slot && (opened != nil || flight != nil), places: places) {
                    open(recent, from: ContinueCard.slot, in: geo)
                }
            }
            if wide {
                TodayCard(today: shelf.today, goal: settings.dailyGoal, streak: shelf.streak, week: shelf.week, desk: desk) {
                    settings.tap()
                    showJournal = true
                }
                .frame(maxWidth: shelf.recent == nil ? 420 : 360)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private func nothing(_ desk: DeskStyle) -> some View {
        VStack(spacing: 12) {
            Image(systemName: words.isEmpty ? "books.vertical" : "magnifyingglass").font(.system(size: 34, weight: .light)).foregroundStyle(desk.accent)
            Text(filter == .favorites && words.isEmpty
                 ? L10n.t("本を長押ししてお気に入りに追加できます", "Touch and hold a book to add it to favorites")
                 : L10n.t("該当する本がありません", "No matching books"))
                .font(DuoFont.body(14)).foregroundStyle(desk.ink.opacity(0.76)).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 60)
        .frame(maxWidth: .infinity)
    }

    /// Search and import, within reach of the thumb.
    private func dock(_ desk: DeskStyle, _ shelf: Shelf) -> some View {
        HStack(spacing: 10) {
            if searching {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(desk.ink.opacity(0.6))
                    TextField("", text: $query, prompt: Text(L10n.t("タイトル・著者", "Title or author")).foregroundStyle(desk.ink.opacity(0.5)))
                        .foregroundStyle(desk.ink).textFieldStyle(.plain).submitLabel(.search).focused($typing)
                    Button {
                        query = ""
                        typing = false
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { searching = false }
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(desk.ink.opacity(0.85)).frame(width: 40, height: 50).contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(L10n.t("検索を終える", "End search"))
                }
                .padding(.leading, 18)
                .padding(.trailing, 6)
                .frame(height: 50)
                .frame(maxWidth: 440)
                .deskGlass(desk, in: Capsule())
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            } else {
                if shelf.total > 4 {
                    dockButton("magnifyingglass", L10n.search, desk) {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) { searching = true }
                        typing = true
                    }
                }
                Button { settings.tap(); showImporter = true } label: {
                    Label(L10n.addBooks, systemImage: "plus")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(desk.onAccent)
                        .padding(.horizontal, 24).frame(height: 50)
                        .background(Capsule().fill(desk.accent))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.7))
                        .shadow(color: .black.opacity(0.32), radius: 12, y: 5)
                }
                .buttonStyle(PressableStyle(scale: 0.96))
                if shelf.total > 1 {
                    dockButton("rectangle.split.2x1", L10n.t("２冊を比較", "Compare two books"), desk) {
                        resting = shelf
                        withAnimation(.easeInOut(duration: 0.25)) { showComparison = true }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 10)
    }

    private func dockButton(_ symbol: String, _ label: String, _ desk: DeskStyle, _ action: @escaping () -> Void) -> some View {
        Button { settings.tap(); action() } label: {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium)).foregroundStyle(desk.ink)
                .frame(width: 50, height: 50)
                .contentShape(Circle())
                .deskGlass(desk, in: Circle(), interactive: true)
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(label)
    }

    private func importing(_ desk: DeskStyle) -> some View {
        VStack(spacing: 12) {
            ProgressView().tint(desk.accent).scaleEffect(1.2)
            Text(L10n.importing).font(DuoFont.body(13)).foregroundStyle(desk.ink.opacity(0.9))
        }
        .padding(26)
        .deskGlass(desk, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .zIndex(4)
    }

    // MARK: - Doing things with books

    private func act(_ action: ShelfAction, _ geo: GeometryProxy) {
        switch action {
        case .open(let book, let slot):
            if series != nil {
                series = nil
                afterSheet { open(book, from: slot, in: geo) }
            } else {
                open(book, from: slot, in: geo)
            }
        case .series(let item):
            settings.tap()
            series = item
        case .favorite(let book): library.toggleFavorite(book)
        case .finished(let book, let done): library.setFinished(book, done)
        case .rename(let book): withoutSeries { renameTarget = book }
        case .cover(let book): withoutSeries { coverTarget = book }
        case .delete(let book): withoutSeries { deleteTarget = book }
        }
    }

    /// A sheet cannot be shown from behind another one.
    private func withoutSeries(_ then: @escaping () -> Void) {
        guard series != nil else { return then() }
        series = nil
        afterSheet(then)
    }

    private func afterSheet(_ then: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: then)
    }

    private func putAwaySheets() {
        series = nil
        showJournal = false
        showSettings = false
        classics = nil
        renameTarget = nil
        coverTarget = nil
        showComparison = false
        typing = false
    }

    /// Somebody came in through the icon's menu or the search of the device.
    private func grant(_ wish: Doorway.Wish, _ geo: GeometryProxy) {
        Doorway.shared.wish = nil
        switch wish {
        case .book(let id):
            guard opened?.book.id != id else { return }
            library.pendingOpen = library.book(withID: id)
        case .classics:
            putAwaySheets()
            if opened != nil { close(in: geo) }
            afterSheet { classics = ClassicsDoor() }
        }
    }

    // MARK: - Opening and closing

    private func open(_ book: Book, from place: String, visiting: Highlight? = nil, in geo: GeometryProxy) {
        guard opened == nil, flight == nil, let book = library.book(withID: book.id) else { return }
        settings.tap()
        typing = false
        resting = arrange()
        taken = place
        let from = places.frame(of: place)
        // The reader is made ready first, so that the flight does not stumble over it.
        opened = Opened(book: book, visiting: visiting)
        guard let from, !reduceMotion, !ScreenshotMode.isActive else {
            DispatchQueue.main.async { withAnimation(.easeInOut(duration: 0.3)) { readerShown = true } }
            return
        }
        flight = BookFlight.Path(book: book, slot: place, shelf: from, table: table(for: book, in: geo), opening: true)
        // One turn of the run loop later, because a view that has just come into being cannot fade in yet.
        DispatchQueue.main.async { withAnimation(.easeIn(duration: 0.30).delay(0.06)) { readerShown = true } }
    }

    /// The slot a book has on the shelf, which it may share with other volumes.
    private func slot(of book: Book) -> String {
        arrange().items.first { $0.books.contains { $0.id == book.id } }?.id ?? book.id.uuidString
    }

    /// The next volume, straight from the end of the last one.
    private func change(to book: Book) {
        taken = slot(of: book)
        withAnimation(.easeInOut(duration: 0.3)) { opened = Opened(book: book, visiting: nil) }
        readerShown = true
    }

    private func close(in geo: GeometryProxy) {
        guard let book = opened?.book, flight?.opening != false else { return }
        // Closed again before it was fully open.
        flight = nil
        // The shelf takes its new order behind the closed curtain; the book goes back to wherever it now belongs.
        resting = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            guard let place = taken, let to = places.frame(of: place), !reduceMotion else {
                withAnimation(.easeInOut(duration: 0.28)) { readerShown = false } completion: { opened = nil }
                return
            }
            flight = BookFlight.Path(book: book, slot: place, shelf: to, table: table(for: book, in: geo), opening: false)
            withAnimation(.easeInOut(duration: 0.26).delay(0.10)) { readerShown = false }
        }
    }

    private func landed(_ path: BookFlight.Path) {
        guard flight == path else { return }
        flight = nil
        if !path.opening {
            opened = nil
            taken = nil
        }
    }

    /// Where the closed book comes to lie: on the page it will show, beside the fold if there are two.
    private func table(for book: Book, in geo: GeometryProxy) -> CGRect {
        let area = geo.frame(in: .global).insetBy(dx: 18, dy: 14)
        let cover = CoverStore.shared.cached(book.id)?.size ?? CoverArt.size
        let shape = cover.height / max(1, cover.width)
        let two = area.width > area.height * 1.08
        let w = min(two ? area.width / 2 : area.width, area.height / shape)
        let x = two ? (book.opensRight(settings) ? area.midX - w : area.midX) : area.midX - w / 2
        return CGRect(x: x, y: area.midY - w * shape / 2, width: w, height: w * shape)
    }

    // MARK: - Screenshots

    private func showDemo(_ geo: GeometryProxy) {
        guard let target = ScreenshotMode.target else { return }
        switch target {
        case "library", "daily", "daily_back", "spines", "spines_out": break
        case "comparison": showComparison = true
        case "journal": showJournal = true
        case "settings": showSettings = true
        case "series": DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { series = arrange().items.first { $0.isSeries } }
        case "shelf": filter = .finished
        case "cover": DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { coverTarget = library.books.dropFirst(2).first }
        case "classics", "classics_back": classics = ClassicsDoor()
        case "classics_read":
            // All the way from the library's site to the first page.
            guard let o = ClassicsRoom.openings(ClassicsRoom.home).first(where: { ["aozora:43737", "standard:jane-austen/pride-and-prejudice"].contains($0.id) }) else { return }
            Task {
                guard let book = await room.fetch(o.work, into: library) else { return }
                open(book, from: OpeningCard.slot, in: geo)
            }
        case "classics_search": classics = ClassicsDoor(query: L10n.t("漱石", "dickens"))
        case "classics_work", "classics_series", "classics_author":
            // The page of a work needs nothing but its name; the rest comes from the catalogue.
            let all = ClassicsRoom.openings(ClassicsRoom.home)
            let series = all.first { $0.work.part != nil }, story = all.first { ["aozora:43737", "standard:jane-austen/pride-and-prejudice"].contains($0.id) }
            guard let o = target == "classics_series" ? series : story else { return }
            classics = ClassicsDoor(start: target == "classics_author" ? .author(o.work.author) : .work(o.work))
        default:
            // Everything else is a view of an open book.
            guard let book = library.demoBook(for: target) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { open(book, from: book.id.uuidString, in: geo) }
        }
    }
}

/// Warm light falling on the shelf from above.
private struct Lamplight: View {
    let desk: DeskStyle

    var body: some View {
        RadialGradient(colors: [(desk.isDark ? desk.accent : .white).opacity(desk.isDark ? 0.20 : 0.45), .clear], center: UnitPoint(x: 0.5, y: -0.05), startRadius: 10, endRadius: 520)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

// MARK: - Rename

struct RenameSheet: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @State private var title = ""
    @State private var author = ""

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField(L10n.renameTitle, text: $title)
                    TextField(L10n.author, text: $author)
                }
                .listRowBackground(settings.desk.row)
            }
            .onDesk(settings.desk)
            .navigationTitle(L10n.rename)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.ok) {
                        library.rename(book, title: title, author: author)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                title = book.title
                author = book.author
            }
        }
        .tint(settings.desk.accent)
        .preferredColorScheme(settings.desk.isDark ? .dark : .light)
        .presentationDetents([.medium])
    }
}
