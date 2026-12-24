import SwiftUI
import UIKit

/// Everything that can lie on top of the open book.
enum ReaderSheet: Identifiable, Equatable {
    case look, listen, settings, recap
    case contents(ContentsTab)
    case search(String?)
    case mark(UUID, writing: Bool)
    case card(String)
    case define(String)

    var id: String {
        switch self {
        case .look: return "look"
        case .listen: return "listen"
        case .settings: return "settings"
        case .recap: return "recap"
        case .contents: return "contents"
        case .search: return "search"
        case .mark(let id, _): return "mark-\(id)"
        case .card: return "card"
        case .define: return "define"
        }
    }

    /// Small panels hang from their button where there is room beside the page.
    var isPanel: Bool { self == .look || self == .listen }
}

struct ReaderView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @StateObject private var controller = CurlController()
    @StateObject private var autoReader = AutoReader()
    @StateObject private var sleep = SleepTimer()
    @ObservedObject private var ambient = AmbientPlayer.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var hSize

    let book: Book
    var comparisonMode = false
    /// Shared with the book beside this one.
    var link: PageLink?
    /// A marked passage to turn to once the book is open; the way back leads to where the reading stopped.
    var visiting: Highlight?
    /// Goes on with the next volume of a series.
    var onNext: ((Book) -> Void)?
    let onClose: () -> Void

    /// The bars are showing.
    @State private var chrome = true
    @State private var sheet: ReaderSheet?
    @State private var trail: SearchTrail?
    @State private var zoomed: UIImage?
    @State private var toast: String?
    @State private var translating: String?
    @State private var showGuide = false
    @State private var showFinished = false
    @State private var arrived = false
    @State private var slowLoad = false
    @State private var fold: Fold = .none
    /// Page under the finger on the scrubber.
    @State private var dragged: Int?
    @State private var clock = ReadingClock()
    /// The chapter to stop after, for the sleep timer.
    @State private var sleepChapter: UUID?

    private var live: Book { library.book(withID: book.id) ?? book }
    private var rtl: Bool { live.rightToLeft ?? settings.rightToLeft }
    private var vertical: Bool { live.verticalText ?? settings.verticalText }
    private var slide: Bool { (live.turnStyle ?? settings.turnStyle) == "slide" }
    private var layout: LayoutMode { live.layoutOverride.flatMap(LayoutMode.init(rawValue:)) ?? settings.layoutMode }
    private var wide: Bool { hSize == .regular && !comparisonMode }

    var body: some View {
        surface(settings.desk)
            .statusBarHidden(!chrome)
            .persistentSystemOverlays(chrome ? .automatic : .hidden)
            .preferredColorScheme(settings.desk.isDark ? .dark : .light)
            .onAppear(perform: begin)
            .onDisappear(perform: end)
            .onReceive(controller.$page) { _ in pageMoved() }
            .onReceive(controller.$pageCount) { _ in DispatchQueue.main.async { savePosition() } }
            .onChange(of: look) { _, _ in pushLook() }
            .onChange(of: live.highlights) { _, _ in controller.showMarks(of: live) }
            .onChange(of: live.bookmarks) { _, _ in controller.showMarks(of: live) }
            .onChange(of: scenePhase) { _, phase in phaseChanged(phase) }
            .onChange(of: controller.isLoading) { _, loading in if !loading { arrive() } }
            .modifier(ReaderListening(settings: settings, reader: autoReader, ambient: ambient, onChange: updateIdleTimer))
            .modifier(ReaderEvents(finishedAt: live.finishedAt, loading: controller.isLoading, riffling: controller.riffling, slowLoad: $slowLoad,
                                   onFinished: celebrate, onRest: pageMoved))
            .sheet(item: sheetOnly) { content(of: $0).environmentObject(settings).environmentObject(library) }
            .translating($translating)
    }

    // MARK: - Layers

    private func surface(_ desk: DeskStyle) -> some View {
        ZStack {
            DeskBackground(desk: desk)
            SteadyTop {
                ZStack {
                    FoldReader(fold: $fold).allowsHitTesting(false)
                    VStack(spacing: 0) {
                        pageArea(desk)
                        if let f = deskFold {
                            Color.clear.frame(height: f.gap)
                            DeskControls(desk: desk, paper: settings.paper.color, controller: controller, title: live.title, chapter: chapter?.title ?? "",
                                         rtl: rtl, haptics: settings.haptics, bookmarked: isBookmarked, remaining: remaining,
                                         listening: listening, dragged: $dragged, act: deskAction, hanging: hanging, panel: panelContent)
                                .frame(height: f.below)
                        }
                    }
                    if deskFold == nil {
                        if !chrome, !comparisonMode { footer(desk) }
                        bars(desk)
                    } else {
                        VStack { Spacer(); pills(desk) }.padding(.bottom, (deskFold?.below ?? 0) + 14)
                    }
                }
            }
            overlays(desk)
        }
        // A note being written in a sheet must not shrink the page behind it: a text book would be divided anew.
        .ignoresSafeArea(.keyboard)
    }

    private func pageArea(_ desk: DeskStyle) -> some View {
        PageCurlView(controller: controller)
            .overlay { PageInkOverlay(ink: controller.ink, controller: controller, desk: desk, actions: inkActions) }
            .padding(.horizontal, 4)
            .padding(.vertical, 6)
            .modifier(StepBack(on: comparisonMode && chrome, top: 64, bottom: 108))
            .overlay { light }
    }

    /// Warm filter and extra dimming lie on the page, not on the controls.
    private var light: some View {
        ZStack {
            if settings.warmth > 0.01 {
                Color(red: 1.0, green: 0.62, blue: 0.25).opacity(settings.warmth * 0.28).blendMode(.multiply)
            }
            if settings.dim > 0.01 { Color.black.opacity(settings.dim * 0.72) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func bars(_ desk: DeskStyle) -> some View {
        VStack(spacing: 9) {
            if chrome {
                ReaderTopBar(desk: desk, title: live.title, subtitle: chapter?.title ?? live.author, bookmarked: isBookmarked, canSearch: controller.supportsSearch,
                             onClose: close, onTitle: { open(.contents(.chapters)) }, onSearch: { open(.search(nil)) }, onBookmark: toggleBookmark) { menu }
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            pills(desk)
            if chrome {
                ReaderBottomBar(desk: desk, paper: settings.paper.color, controller: controller, rtl: rtl, haptics: settings.haptics,
                                listening: listening, remaining: remaining, tools: !comparisonMode, link: link, dragged: $dragged,
                                onJump: { controller.jump(page: $0) }, onContents: { open(.contents(.chapters)) }, onPanel: { open($0) },
                                hanging: hanging, panel: panelContent)
                    .frame(maxWidth: 660)
                    .padding(.leading, spineInset)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .animation(.spring(response: 0.34, dampingFraction: 0.88), value: chrome)
    }

    /// While iPhone Duo is half closed like a book, the controls keep to one side of the fold.
    private var spineInset: CGFloat {
        if case .spine(let x, let gap) = fold { return x + gap / 2 }
        return 0
    }

    private var deskFold: (gap: CGFloat, below: CGFloat)? {
        guard !comparisonMode, case .desk(let gap, let below) = fold else { return nil }
        return (gap, below)
    }

    /// The way back after a jump, the steps through search results, and the voice.
    @ViewBuilder
    private func pills(_ desk: DeskStyle) -> some View {
        let spring = Animation.spring(response: 0.36, dampingFraction: 0.82)
        VStack(spacing: 8) {
            if let toast {
                Text(toast).font(DuoFont.caption(13)).foregroundStyle(desk.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .deskGlass(desk, in: Capsule())
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            if controller.riffling { riffleSign(desk).transition(.scale(scale: 0.9).combined(with: .opacity)) }
            if let trail { trailPill(trail, desk: desk).transition(.scale(scale: 0.9).combined(with: .opacity)) }
            if let r = controller.returnPoint { returnPill(r, desk: desk).transition(.scale(scale: 0.9).combined(with: .opacity)) }
            if autoReader.isActive { MiniPlayer(desk: desk, reader: autoReader).transition(.scale(scale: 0.9).combined(with: .opacity)) }
        }
        .padding(.leading, spineInset)
        .animation(spring, value: toast)
        .animation(spring, value: controller.riffling)
        .animation(spring, value: trail?.index)
        .animation(spring, value: controller.returnPoint)
        .animation(spring, value: autoReader.isActive)
    }

    /// How far the running pages have come.
    private func riffleSign(_ desk: DeskStyle) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(controller.visiblePages.upperBound + 1)").font(.system(size: 26, weight: .semibold, design: .serif)).monospacedDigit()
            if let chapter { Text(chapter.title).font(DuoFont.caption(13)).foregroundStyle(desk.ink.opacity(0.78)).lineLimit(1) }
        }
        .foregroundStyle(desk.ink)
        .padding(.horizontal, 24)
        .frame(height: 52)
        .deskGlass(desk, in: Capsule())
        .frame(maxWidth: 340)
        .transaction { $0.animation = nil }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func returnPill(_ r: CurlController.ReturnPoint, desk: DeskStyle) -> some View {
        let page = controller.sourceIsReflowable ? controller.page(forOffset: r.offset) : r.page
        return ReaderPill(desk: desk) {
            Button {
                settings.tap()
                controller.returnFromJump()
            } label: {
                Label(L10n.t("\(page + 1)ページに戻る", "Back to page \(page + 1)"), systemImage: "arrow.uturn.backward")
                    .padding(.leading, 10)
                    .frame(height: 42)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            PillButton(desk: desk, systemName: "xmark", label: L10n.t("閉じる", "Dismiss")) { controller.forgetReturnPoint() }
        }
    }

    private func trailPill(_ t: SearchTrail, desk: DeskStyle) -> some View {
        ReaderPill(desk: desk) {
            PillButton(desk: desk, systemName: "chevron.left", label: L10n.t("前の結果", "Previous match"), enabled: t.index > 0) { step(-1) }
            Button { open(.search(nil)) } label: {
                Text(L10n.t("「\(t.query)」 \(t.index + 1) / \(t.hits.count)", "“\(t.query)” \(t.index + 1) / \(t.hits.count)"))
                    .monospacedDigit().lineLimit(1).frame(maxWidth: 190).fixedSize(horizontal: false, vertical: true).frame(height: 42)
            }
            .buttonStyle(PressableStyle())
            PillButton(desk: desk, systemName: "chevron.right", label: L10n.t("次の結果", "Next match"), enabled: t.index + 1 < t.hits.count) { step(1) }
            PillButton(desk: desk, systemName: "xmark", label: L10n.t("検索を終える", "End search")) { trail = nil }
        }
    }

    /// Goes on with a work from the classics, if the reader is still waiting for it when it arrives.
    private func fetch(_ work: Classic) {
        settings.tap()
        Task {
            guard let next = await ClassicsRoom.shared.fetch(work, into: library), showFinished else { return }
            savePosition()
            onNext?(next)
        }
    }

    @ViewBuilder
    private func overlays(_ desk: DeskStyle) -> some View {
        if controller.failed {
            VStack(spacing: 14) {
                Image(systemName: "book.closed").font(.system(size: 36)).foregroundStyle(desk.accent)
                Text(L10n.openFailed).font(DuoFont.body(14)).foregroundStyle(desk.ink)
            }
            .padding(28)
            .deskGlass(desk, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else if slowLoad {
            VStack(spacing: 12) {
                ProgressView().tint(desk.accent).scaleEffect(1.2)
                Text(L10n.loading).font(DuoFont.body(13)).foregroundStyle(desk.ink.opacity(0.8))
            }
            .padding(24)
            .deskGlass(desk, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .allowsHitTesting(false)
            .transition(.opacity)
        }
        if showFinished {
            FinishedCard(desk: desk, book: live, next: onNext == nil ? nil : ShelfItem.next(after: live, in: library.books), coverVersion: library.coverVersion, owned: library.origins,
                         onNext: { savePosition(); onNext?($0) }, onFetch: fetch, onShelf: close) { withAnimation { showFinished = false } }
                .classicDoor(ClassicsRoom.shared)
                .transition(.opacity)
                .zIndex(10)
        }
        if showGuide {
            GestureGuide(desk: desk, slide: slide) { withAnimation { showGuide = false } }
                .transition(.opacity)
                .zIndex(12)
        }
        if let zoomed {
            ZoomOverlay(image: zoomed) { withAnimation { self.zoomed = nil } }
                .transition(.opacity)
                .zIndex(20)
        }
    }

    // MARK: - The quiet line under the page

    private func footer(_ desk: DeskStyle) -> some View {
        let words = footerWords
        return VStack {
            Spacer()
            HStack(spacing: 0) {
                if controller.spread {
                    // Chapter under one page, progress under the page read last.
                    footerText(rtl ? words : (chapter?.title ?? ""), desk)
                    footerText(rtl ? (chapter?.title ?? "") : words, desk)
                } else {
                    footerText(words, desk)
                }
            }
        }
        .padding(.bottom, 8)
        .ignoresSafeArea(.container, edges: .bottom)
        .transition(.opacity)
    }

    private func footerText(_ text: String, _ desk: DeskStyle) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
            .foregroundStyle(desk.ink.opacity(0.55))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
            .onTapGesture {
                settings.tap()
                var next = settings.footer.next
                if next == .none { next = next.next }
                withAnimation(.easeInOut(duration: 0.2)) { settings.footer = next }
            }
            .frame(maxWidth: .infinity)
    }

    private var footerWords: String {
        guard controller.source != nil, !controller.isLoading else { return "" }
        let v = controller.visiblePages, count = controller.pageCount
        switch settings.footer {
        case .none: return ""
        case .page: return "\(v.upperBound + 1) / \(count)"
        case .percent: return "\(Int((Double(v.upperBound + 1) / Double(max(1, count)) * 100).rounded()))%"
        case .bookTime: return bookLeft
        case .chapterTime: return chapterLeft
        }
    }

    private var chapter: Chapter? { controller.chapters.last { $0.page <= controller.visiblePages.upperBound } }

    /// Pages between the open ones and `end`, as time at this reader's own speed, or as a number while that is unknown.
    private func left(until end: Int, _ sentence: (String) -> String) -> String {
        let pages = max(0, end - controller.visiblePages.upperBound - 1)
        guard pages > 0 else { return sentence(L10n.t("あと少し", "almost there")) }
        if let s = live.estimatedSeconds(for: Double(pages) / Double(max(1, controller.pageCount))) { return sentence(L10n.duration(s)) }
        return sentence(L10n.t("\(pages)ページ", pages == 1 ? "1 page" : "\(pages) pages"))
    }

    private var bookLeft: String {
        controller.visiblePages.upperBound + 1 >= controller.pageCount ? L10n.t("最後のページ", "Last page")
            : left(until: controller.pageCount) { L10n.t("読み終わるまで \($0)", "\($0) left in book") }
    }

    private var chapterLeft: String {
        let seen = controller.visiblePages.upperBound
        guard let next = controller.chapters.first(where: { $0.page > seen }) else { return bookLeft }
        return next.page == seen + 1 ? L10n.t("章の終わり", "End of chapter")
            : left(until: next.page) { L10n.t("章の終わりまで \($0)", "\($0) left in chapter") }
    }

    private var remaining: String {
        guard controller.source != nil, !controller.isLoading else { return "" }
        return controller.chapters.count > 1 ? chapterLeft : bookLeft
    }

    // MARK: - Panels and sheets

    private var listening: Bool { autoReader.isActive || ambient.sound != nil }

    private func open(_ next: ReaderSheet) {
        settings.tap()
        controller.ink.clear()
        if wide, let now = sheet, now.isPanel, now != next {
            // The hanging panel has to be gone before anything else can be shown.
            sheet = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sheet = next }
        } else {
            sheet = next
        }
    }

    private var sheetOnly: Binding<ReaderSheet?> {
        Binding(get: { wide && (sheet?.isPanel ?? false) ? nil : sheet }, set: { sheet = $0 })
    }

    private func hanging(_ panel: ReaderSheet) -> Binding<Bool> {
        Binding(get: { wide && sheet == panel }, set: { if !$0, sheet == panel { sheet = nil } })
    }

    private func panelContent(_ panel: ReaderSheet) -> AnyView {
        AnyView(content(of: panel).frame(idealWidth: 410, idealHeight: 560).environmentObject(settings).environmentObject(library))
    }

    private var divided: Binding<Bool>? {
        guard controller.canDivide else { return nil }
        return Binding(get: { controller.isDivided }, set: { on in
            settings.tap()
            if let move = controller.divide(on) { library.setDivided(live, on, moving: move) }
        })
    }

    @ViewBuilder
    private func content(of sheet: ReaderSheet) -> some View {
        switch sheet {
        case .look:
            LookPanel(book: live, pictures: controller.source == nil ? !live.format.isReflowable : !controller.sourceIsReflowable, divided: divided) { open(.settings) }
        case .listen:
            ListenPanel(reader: autoReader, ambient: ambient, sleep: sleep, controller: controller,
                        onSpeak: { startReadAloud() }, onTimer: startAutoTurn, onSleepAtChapterEnd: {
                            sleepChapter = chapter?.id
                            sleep.setChapterEnd()
                        })
        case .settings:
            SettingsView(book: live).presentationDetents([.medium, .large])
        case .recap:
            RecapSheet(controller: controller, key: "\(book.id)-\(controller.currentOffset)")
        case .contents(let tab):
            ContentsSheet(book: live, controller: controller, rtl: rtl, tab: tab) { page, offset in
                self.sheet = nil
                controller.jump(page: page, offset: offset)
            }
        case .search(let words):
            SearchSheet(controller: controller, previous: words == nil ? trail : nil, initial: words) { t in
                self.sheet = nil
                trail = t
                show(t.hit, jumping: true)
            }
        case .mark(let id, let writing):
            MarkSheet(book: live, id: id, writing: writing) { text in self.sheet = .card(text) }
        case .card(let text):
            QuoteCardSheet(text: text, title: live.title, author: live.author, vertical: vertical || (L10n.isJa && live.format.isReflowable))
        case .define(let term):
            DictionaryView(term: term).ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var menu: some View {
        Button { open(.contents(.pages)) } label: { Label(L10n.t("ページ一覧", "All pages"), systemImage: "square.grid.3x3") }
        Button { controller.onDoubleTap?(controller.page) } label: { Label(L10n.t("このページを拡大", "Zoom this page"), systemImage: "plus.magnifyingglass") }
        if RecapWriter.isAvailable, controller.supportsSpeech, controller.page > 0 {
            Button { open(.recap) } label: { Label(L10n.t("ここまでのあらすじ", "The story so far"), systemImage: "sparkles") }
        }
        Divider()
        let finished = live.shelf == .finished
        Button { library.setFinished(live, !finished) } label: {
            Label(finished ? L10n.t("読みかけに戻す", "Mark as unfinished") : L10n.t("読了にする", "Mark as finished"), systemImage: finished ? "arrow.uturn.left.circle" : "checkmark.seal")
        }
        Button { withAnimation { showGuide = true } } label: { Label(L10n.t("操作のしかた", "Gestures"), systemImage: "hand.draw") }
        Button { open(.settings) } label: { Label(L10n.settings, systemImage: "gearshape") }
    }

    private func deskAction(_ action: DeskControls.Action) {
        switch action {
        case .close: close()
        case .contents: open(.contents(.chapters))
        case .search: open(.search(nil))
        case .bookmark: toggleBookmark()
        case .panel(let p): open(p)
        case .jump(let page): controller.jump(page: page)
        }
    }

    // MARK: - Words on the page

    private var inkActions: InkActions {
        InkActions(
            mark: { ink in _ = mark(with: ink) },
            note: { if let id = mark(with: settings.lastInk) { sheet = .mark(id, writing: true) } },
            copy: {
                take { UIPasteboard.general.string = $0 }
                say(L10n.t("コピーしました", "Copied"))
            },
            card: { take { sheet = .card($0) } },
            define: { take { sheet = .define($0) } },
            translate: { take { translating = $0 } },
            find: { take { sheet = .search(String($0.prefix(60)).replacingOccurrences(of: "\n", with: " ")) } },
            speak: {
                guard let s = controller.ink.selection else { return }
                let index = controller.sourceIsReflowable ? s.range.location - controller.offset(forPage: s.page) : s.range.location
                controller.ink.clear()
                startReadAloud(page: s.page, index: index)
            })
    }

    /// Hands over the selected words and lets go of them.
    private func take(_ use: (String) -> Void) {
        guard let s = controller.ink.selection else { return }
        settings.tap()
        controller.ink.clear()
        use(Highlight.tidy(s.text))
    }

    private func mark(with ink: Highlight.Ink) -> UUID? {
        guard let s = controller.ink.selection else { return nil }
        settings.tap()
        settings.lastInk = ink
        controller.ink.clear()
        return library.addHighlight(book, Highlight(page: s.page, offset: s.range.location, length: s.range.length, text: s.text, ink: ink))
    }

    private func show(_ hit: SearchHit?, jumping: Bool) {
        guard let hit else { return }
        // Page numbers of a text book move with the type size; the place in the text does not.
        let place = controller.sourceIsReflowable ? hit.range?.location : nil
        if jumping {
            controller.jump(page: hit.page, offset: place)
        } else if let place {
            controller.goTo(offset: place)
        } else {
            controller.goTo(page: hit.page)
        }
        if let r = hit.range { controller.flash(r, page: place.map { controller.page(forOffset: $0) } ?? hit.page) }
    }

    private func step(_ direction: Int) {
        guard var t = trail, t.hits.indices.contains(t.index + direction) else { return }
        settings.tap()
        t.index += direction
        trail = t
        show(t.hit, jumping: false)
    }

    // MARK: - Hands-free reading

    private func startReadAloud(page: Int? = nil, index: Int = 0) {
        autoReader.title = live.title
        autoReader.author = live.author
        autoReader.cover = CoverStore.shared.image(for: book.id)
        autoReader.rate = Float(settings.speechRate)
        autoReader.voiceID = settings.voiceID
        autoReader.startSpeech(controller: controller, page: page, index: index)
        hideForReading()
    }

    private func startAutoTurn(_ seconds: Int) {
        autoReader.startTimer(controller: controller, interval: TimeInterval(seconds))
        hideForReading()
    }

    private func hideForReading() {
        sheet = nil
        chrome = false
    }

    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = settings.keepAwake || (autoReader.isActive && !autoReader.paused)
    }

    private func fallAsleep() {
        autoReader.stop()
        ambient.stop(over: 8)
        // From here on the screen may go dark by itself.
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: - Beginning and end

    private func begin() {
        wire()
        pushLook()
        library.markOpened(book)
        controller.showMarks(of: live)
        controller.open(book: book, url: library.fileURL(for: book), startPage: book.lastPage, startOffset: book.lastOffset)
        updateIdleTimer()
        if ScreenshotMode.isActive {
            runDemo()
        } else {
            clock.start()
            if !comparisonMode, !UserDefaults.standard.bool(forKey: "readerGuideShown") {
                UserDefaults.standard.set(true, forKey: "readerGuideShown")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { withAnimation { showGuide = true } }
            }
        }
    }

    /// The book has been laid out.
    private func arrive() {
        guard !arrived, controller.source != nil else { return }
        arrived = true
        // From now on the page numbers kept for this book count the pages as they are divided today.
        if live.divideSpreads == nil, controller.canDivide { library.setDivided(live, controller.isDivided) }
        guard let m = visiting else { return }
        let place = controller.sourceIsReflowable ? m.offset : nil
        controller.jump(page: m.page, offset: place)
        controller.flash(m.range, page: place.map { controller.page(forOffset: $0) } ?? m.page)
    }

    private func end() {
        savePosition(stopClock: true)
        autoReader.stop()
        autoReader.onNothingToRead = nil
        sleep.cancel()
        sleep.onFire = nil
        ambient.stop()
        controller.close()
        UIApplication.shared.isIdleTimerDisabled = false
        library.flush()
    }

    private func close() {
        settings.tap()
        savePosition()
        onClose()
    }

    private func wire() {
        controller.onCenterTap = { chrome.toggle() }
        controller.onTouchTurn = { if chrome { chrome = false } }
        controller.onTurnBegan = { settings.tap() }
        controller.onTurnCommitted = { settings.pageTurned() }
        controller.onBlocked = { settings.thud() }
        controller.onPastEnd = {
            guard !comparisonMode, !showFinished, !ScreenshotMode.isActive else { return }
            withAnimation(.easeOut(duration: 0.25)) { showFinished = true }
            // Whoever leapt to the last page has not finished the book; whoever turns even that one has.
            if live.finishedAt == nil { library.setFinished(live, true) }
        }
        controller.onMarkTapped = { id in
            settings.tap()
            sheet = .mark(id, writing: false)
        }
        controller.onDoubleTap = { page in
            controller.renderForZoom(page: page) { image in
                if let image { withAnimation { zoomed = image } }
            }
        }
        controller.onPinchIn = { if !comparisonMode { open(.contents(.pages)) } }
        controller.onPageTurned = { from, to in turned(from: from, to: to) }
        controller.onCommand = run
        link?.join(controller)
        autoReader.onNothingToRead = { say(L10n.nothingToRead) }
        sleep.onFire = fallAsleep
    }

    private func run(_ command: ReaderCommand) {
        switch command {
        case .close: close()
        case .contents: open(.contents(.chapters))
        case .search: if controller.supportsSearch { open(.search(nil)) }
        case .bookmark: toggleBookmark()
        case .larger: settings.fontSize = min(34, settings.fontSize + 1)
        case .smaller: settings.fontSize = max(11, settings.fontSize - 1)
        case .back: controller.returnFromJump()
        }
    }

    private func say(_ words: String) {
        toast = words
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { if toast == words { toast = nil } }
    }

    private func celebrate() {
        guard !ScreenshotMode.isActive, !comparisonMode, !showFinished else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            guard !showFinished else { return }
            settings.thud()
            withAnimation(.easeOut(duration: 0.25)) { showFinished = true }
        }
    }

    // MARK: - Look

    /// Everything that decides how the pages look; whatever changes in it, the book is laid out once.
    private struct Look: Equatable {
        var layout: LayoutMode
        var rtl: Bool
        var style: TextStyle
        var coverAlone: Bool
        var stack: Bool
        var softness: Double
        var slide: Bool
        var taps: TapMode
        var hand: Bool
    }

    private var look: Look {
        var style = settings.textStyle
        style.vertical = vertical
        style.title = live.title
        style.trimMargins = live.trimMargins ?? false
        style.rightToLeft = rtl
        // Half a screen is a small page, and small pages are set in smaller type.
        if comparisonMode { style.fontSize = max(11, style.fontSize * 0.86) }
        return Look(layout: layout, rtl: rtl, style: style, coverAlone: settings.coverAlone, stack: settings.pageStack,
                    softness: settings.curlSoftness, slide: slide, taps: settings.tapMode,
                    // Of two books that turn together a hand could only take one.
                    hand: settings.turningHand && !comparisonMode)
    }

    private func pushLook() {
        let l = look
        controller.tapMode = l.taps
        controller.showsHand = l.hand
        controller.applySettings(layoutMode: l.layout, rightToLeft: l.rtl, style: l.style, coverAlone: l.coverAlone,
                                 showStack: l.stack, softness: CGFloat(l.softness), slide: l.slide)
    }

    // MARK: - Position and time

    private func pageMoved() {
        // Pages that rush past are neither read nor worth writing down; the one they come to rest at is.
        guard !controller.riffling else { return }
        // $page fires before the controller stores the new value; reading controller.page here saved the
        // previous page (opening a PDF at page 50 wrote page 0 until the next turn).
        DispatchQueue.main.async {
            savePosition()
            if sleep.setting == .chapterEnd, !controller.isLoading, chapter?.id != sleepChapter { sleep.fire() }
        }
        autoReader.controllerMoved()
    }

    private func turned(from: Int, to: Int) {
        let seconds = clock.pageTurned()
        let auto = autoReader.isActive
        guard to > from, !controller.riffling else { return }
        DispatchQueue.main.async {
            // Pages flicked past are not pages read, and the voice's speed is not the reader's.
            library.recordTurn(book, seconds: auto ? 0 : seconds, share: Double(to - from) / Double(max(1, controller.pageCount)),
                               pages: auto || seconds >= 3 ? to - from : 0)
        }
    }

    private func phaseChanged(_ phase: ScenePhase) {
        // The voice reads on with the screen off; a clock that turns pages nobody sees does not.
        autoReader.inBackground = phase == .background
        controller.setForeground(phase != .background)
        if phase == .background, case .timer = autoReader.mode { autoReader.stop() }
        if phase == .active {
            if !ScreenshotMode.isActive { clock.start() }
        } else if autoReader.mode != .speech {
            savePosition(stopClock: true)
        } else {
            savePosition()
        }
        // An app closed from the switcher never gets onDisappear.
        if phase == .background { library.flush() }
    }

    private func savePosition(stopClock: Bool = false) {
        let seconds = clock.take(stop: stopClock)
        guard !controller.isLoading, controller.source != nil else {
            if seconds > 0 { library.addReadingTime(book, seconds: seconds) }
            return
        }
        library.update(book, page: controller.page, offset: controller.currentOffset, pageCount: controller.pageCount,
                       readingSeconds: seconds, lastVisible: controller.visiblePages.upperBound, leapt: controller.leapt)
    }

    // MARK: - Bookmark

    /// The bookmark on the open page. Text books go by the characters on it, because page numbers change with the type size.
    private var openBookmark: Bookmark? {
        let v = controller.visiblePages
        guard book.format.isReflowable else { return live.bookmarks.first { v.contains($0.page) } }
        let from = controller.offset(forPage: v.lowerBound)
        let to = v.upperBound + 1 < controller.pageCount ? controller.offset(forPage: v.upperBound + 1) : Int.max
        return live.bookmarks.first { $0.offset >= from && $0.offset < to }
    }

    private var isBookmarked: Bool { openBookmark != nil }

    private func toggleBookmark() {
        settings.tap()
        if let b = openBookmark {
            library.removeBookmark(book, id: b.id)
            return
        }
        let label = chapter?.title ?? "\(L10n.page) \(controller.page + 1)"
        library.toggleBookmark(book, page: controller.page, offset: controller.currentOffset, label: label)
    }

    // MARK: - Screenshots

    /// Brings the screen named on the command line into view once the book has been laid out.
    private func runDemo(attempt: Int = 0) {
        guard let target = ScreenshotMode.target else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (attempt == 0 ? 2.0 : 0.5)) {
            if controller.isLoading || controller.source == nil {
                if attempt < 12 { runDemo(attempt: attempt + 1) }
                return
            }
            for m in live.highlights ?? [] {
                guard let r = controller.source?.search(m.text).first?.range else { continue }
                library.changeHighlight(book, id: m.id) { $0.offset = r.location; $0.length = r.length }
            }
            // Open where the marked passages are, not at the title page.
            if ["quiet", "select", "speak", "finished"].contains(target), let mark = live.highlights?.first {
                controller.goTo(offset: mark.offset)
            }
            switch target {
            case "slide": controller.freezeDemoSlide()
            case "reader": controller.freezeDemoCurl()
            case "hand", "hand_rtl":
                chrome = false
                controller.freezeDemoHand()
            case "riffle":
                chrome = false
                controller.goTo(page: controller.pageCount / 2)
                controller.freezeDemoRiffle()
            case "quiet", "title", "spread", "pdf": chrome = false
            case "look", "pictures": sheet = .look
            case "listen": sheet = .listen
            case "chapters": sheet = .contents(.chapters)
            case "pages": sheet = .contents(.pages)
            case "marks": sheet = .contents(.marks)
            case "guide": showGuide = true
            case "finished": showFinished = true
            case "card": sheet = .card(live.highlights?.first?.quote ?? live.title)
            case "select":
                chrome = false
                controller.selectForDemo()
            case "speak":
                chrome = false
                controller.speakForDemo()
            default: break
            }
        }
    }
}

// MARK: - Small helpers

/// Adds up the time a book is really open.
final class ReadingClock {
    private var since: Date?
    private var pageSince: Date?

    func start() {
        guard since == nil else { return }
        since = Date()
        pageSince = Date()
    }

    /// Seconds since the last call, at most ten minutes, so a book left open on the desk does not count as hours of reading.
    func take(stop: Bool) -> Double {
        guard let start = since else { return 0 }
        since = stop ? nil : Date()
        if stop { pageSince = nil }
        return min(max(0, Date().timeIntervalSince(start)), 600)
    }

    /// Seconds the page now leaving has been open; 0 when unknown.
    func pageTurned() -> Double {
        defer { if since != nil { pageSince = Date() } }
        return pageSince.map { max(0, Date().timeIntervalSince($0)) } ?? 0
    }
}

/// Makes room for the bars of a small pane without dividing the book anew: the page as it is moves back a little.
private struct StepBack: ViewModifier {
    let on: Bool
    let top, bottom: CGFloat

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let h = max(1, geo.size.height)
            content
                .scaleEffect(on ? max(0.4, (h - top - bottom) / h) : 1)
                .offset(y: on ? (top - bottom) / 2 : 0)
                .animation(.spring(response: 0.34, dampingFraction: 0.88), value: on)
        }
    }
}

/// Keeps the page clear of the status bar even while that is hidden. Without this the page grew and shrank, and a text
/// book was divided anew, each time the controls came or went on devices without a notch.
private struct SteadyTop<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var inset: CGFloat = 0
    @State private var width: CGFloat = 0

    private struct Edge: Equatable { var width, top: CGFloat }

    var body: some View {
        GeometryReader { geo in
            content
                .padding(.top, max(0, inset - geo.safeAreaInsets.top))
                .onChange(of: Edge(width: geo.size.width, top: geo.safeAreaInsets.top), initial: true) { _, e in
                    if e.width != width {
                        width = e.width
                        inset = e.top
                    } else if e.top > inset {
                        inset = e.top
                    }
                }
        }
    }
}

/// Hands changed listening settings to the voice and the background sound.
private struct ReaderListening: ViewModifier {
    @ObservedObject var settings: DuoSettings
    @ObservedObject var reader: AutoReader
    @ObservedObject var ambient: AmbientPlayer
    let onChange: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: settings.speechRate) { _, v in reader.rate = Float(v) }
            .onChange(of: settings.voiceID) { _, v in reader.voiceID = v }
            .onChange(of: settings.ambientVolume) { _, v in ambient.volume = v }
            .onChange(of: settings.keepAwake) { _, _ in onChange() }
            .onChange(of: reader.mode) { _, _ in onChange() }
            .onChange(of: reader.paused) { _, _ in onChange() }
    }
}

private struct ReaderEvents: ViewModifier {
    let finishedAt: Date?
    let loading: Bool
    let riffling: Bool
    @Binding var slowLoad: Bool
    let onFinished: () -> Void
    /// Pages that ran on by themselves have come to rest.
    let onRest: () -> Void

    func body(content: Content) -> some View {
        content
            .onChange(of: finishedAt) { old, new in if old == nil, new != nil { onFinished() } }
            .onChange(of: riffling) { _, running in if !running { onRest() } }
            .task(id: loading) {
                // Most books are there at once; a sign that flashes up for a moment only disturbs.
                guard loading else {
                    withAnimation(.easeOut(duration: 0.2)) { slowLoad = false }
                    return
                }
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { slowLoad = true } }
            }
    }
}
