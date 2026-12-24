import SwiftUI

/// Everything that can be set. When `book` is given, what applies to this book alone is shown too.
struct SettingsView: View {
    @EnvironmentObject var settings: DuoSettings
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    var book: Book?

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            Form {
                Section {
                    OpenBookPreview()
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Group {
                    look(desk)
                    letters(desk)
                    if let book { alone(library.book(withID: book.id) ?? book) }
                    turning(desk)
                    reading(desk)
                    Section {
                        NavigationLink { AboutView() } label: { name("info.circle", L10n.about) }
                    }
                }
                .listRowBackground(desk.row)
            }
            .onDesk(desk)
            .navigationTitle(L10n.settings)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } }
            }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
    }

    private func name(_ symbol: String, _ title: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: symbol).foregroundStyle(settings.desk.accent) }
    }

    private func slider(_ symbol: String, _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 14) {
            name(symbol, title)
            Spacer(minLength: 0)
            Slider(value: value, in: range).frame(maxWidth: 170).accessibilityLabel(title)
        }
    }

    // MARK: - Look

    private func look(_ desk: DeskStyle) -> some View {
        Section(L10n.appearance) {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.desk).font(DuoFont.caption(12)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(DeskStyle.all) { d in
                            sample(d.name, selected: d.id == settings.deskID) {
                                // Drawn large and shown small, or the grain would be coarser than on the desk itself.
                                DeskBackground(desk: d).frame(width: 232, height: 232).scaleEffect(0.25).frame(width: 58, height: 58)
                            } pick: {
                                settings.deskID = d.id
                            }
                        }
                    }
                    .padding(4)
                }
                .padding(-4)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.paper).font(DuoFont.caption(12)).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(PaperStyle.all) { p in
                            sample(p.name, selected: p.id == settings.paperID) {
                                Text(L10n.t("あ", "Aa")).font(DuoFont.passage(20)).foregroundStyle(Color(p.text)).frame(width: 58, height: 58).background(p.color)
                            } pick: {
                                settings.paperID = p.id
                            }
                        }
                    }
                    .padding(4)
                }
                .padding(-4)
            }
            Toggle(isOn: $settings.nightPaper) {
                name("moon.stars", L10n.t("ダークモード中は夜間の紙にする", "Night paper while the device is in dark mode"))
            }
            Toggle(isOn: $settings.tintsPictures) {
                name("paintpalette", L10n.t("絵やPDFにも紙の色をのせる", "Tint pictures and PDFs with the paper"))
            }
            slider("sun.max", L10n.warmth, $settings.warmth, 0...1)
            slider("moon", L10n.t("さらに暗く", "Extra dim"), $settings.dim, 0...1)
        }
    }

    private func sample<C: View>(_ title: String, selected: Bool, @ViewBuilder _ face: () -> C, pick: @escaping () -> Void) -> some View {
        Button { settings.tap(); pick() } label: {
            VStack(spacing: 6) {
                face()
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.7))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(settings.desk.accent, lineWidth: selected ? 2.5 : 0).padding(-3))
                Text(title).font(DuoFont.caption(11)).foregroundStyle(selected ? Color.primary : Color.secondary).lineLimit(1)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - Letters

    private func letters(_ desk: DeskStyle) -> some View {
        Section(L10n.typography) {
            Picker(selection: $settings.fontID) {
                ForEach(FontChoice.allCases) { f in Text(f.name).font(f.swiftUIFont).tag(f.id) }
            } label: { name("character.textbox", L10n.font) }
            Stepper(value: $settings.fontSize, in: 11...34, step: 1) {
                HStack {
                    name("textformat.size", L10n.fontSize)
                    Spacer()
                    Text("\(Int(settings.fontSize))").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 14) {
                name("arrow.up.and.down.text.horizontal", L10n.lineSpacing)
                Spacer(minLength: 0)
                DeferredSlider(value: $settings.lineSpacing, range: 1.3...2.4, step: 0.05).frame(maxWidth: 170).accessibilityLabel(L10n.lineSpacing)
            }
            HStack(spacing: 14) {
                name("rectangle.portrait.arrowtriangle.2.inward", L10n.margins)
                Spacer(minLength: 0)
                DeferredSlider(value: $settings.margin, range: 0.5...1.8, step: 0.05).frame(maxWidth: 170).accessibilityLabel(L10n.margins)
            }
            Toggle(isOn: $settings.verticalText) { name("text.line.first.and.arrowtriangle.forward", L10n.vertical) }
            Toggle(isOn: $settings.rightToLeft) { name("arrow.left", L10n.rtl) }
        }
    }

    // MARK: - This book alone

    private func alone(_ book: Book) -> some View {
        Section(L10n.thisBook) {
            if !book.format.isReflowable {
                Toggle(L10n.t("余白を自動で切り取る", "Trim empty margins"), isOn: Binding(
                    get: { book.trimMargins ?? false }, set: { library.setTrimMargins(book, $0) }))
            }
            Picker(L10n.layout, selection: Binding(
                get: { book.layoutOverride ?? "global" }, set: { library.setLayoutOverride(book, LayoutMode(rawValue: $0)) })) {
                Text(L10n.followGlobal).tag("global")
                ForEach(LayoutMode.allCases) { Text($0.name).tag($0.rawValue) }
            }
            Picker(L10n.turnStyle, selection: Binding(
                get: { book.turnStyle ?? "global" }, set: { library.setTurnStyle(book, $0 == "global" ? nil : $0) })) {
                Text(L10n.followGlobal).tag("global")
                Text(L10n.turnCurl).tag("curl")
                Text(L10n.turnSlide).tag("slide")
            }
            threeWay(L10n.rtl, book.rightToLeft) { library.setOverrides(book, rightToLeft: $0, verticalText: book.verticalText) }
            if book.format.isReflowable {
                threeWay(L10n.vertical, book.verticalText) { library.setOverrides(book, rightToLeft: book.rightToLeft, verticalText: $0) }
            }
        }
    }

    /// On, off, or whatever holds for all books.
    private func threeWay(_ title: String, _ value: Bool?, _ set: @escaping (Bool?) -> Void) -> some View {
        Picker(title, selection: Binding(get: { value }, set: set)) {
            Text(L10n.followGlobal).tag(Bool?.none)
            Text(L10n.on).tag(Bool?.some(true))
            Text(L10n.off).tag(Bool?.some(false))
        }
    }

    // MARK: - Turning pages

    private func turning(_ desk: DeskStyle) -> some View {
        Section {
            Picker(selection: $settings.tapMode) {
                ForEach(TapMode.allCases) { Text($0.name).tag($0) }
            } label: { name("hand.tap", L10n.t("端をたたくと", "Tapping an edge")) }
            Picker(selection: $settings.turnStyle) {
                Text(L10n.turnCurl).tag("curl")
                Text(L10n.turnSlide).tag("slide")
            } label: { name("book.pages", L10n.turnStyle) }
            Picker(selection: $settings.layoutMode) {
                ForEach(LayoutMode.allCases) { Text($0.name).tag($0) }
            } label: { name("book", L10n.layout) }
            slider("wind", L10n.curlSoftness, $settings.curlSoftness, 0...1)
            Toggle(isOn: $settings.coverAlone) { name("book.closed", L10n.coverAlone) }
            Toggle(isOn: $settings.pageStack) { name("square.stack.3d.up", L10n.pageStack) }
            Toggle(isOn: $settings.haptics) { name("iphone.radiowaves.left.and.right", L10n.haptics) }
            Toggle(isOn: $settings.turningHand) { name("hand.point.up.left", L10n.t("手でめくる", "A hand turns the page")) }
        } header: {
            Text(L10n.t("ページめくり", "Turning pages"))
        } footer: {
            Text(L10n.t("「手でめくる」をオンにすると、端をたたいたとき、自動めくり、読み上げのときに、手があらわれてページをめくります。自分の指でめくるときや、スライド式のときには出てきません。",
                        "With “A hand turns the page” on, a hand comes and turns the page after a tap on the edge, on the timer and while reading aloud. It stays away while you turn the page with your own finger, and with sliding pages."))
        }
    }

    // MARK: - Reading

    private func reading(_ desk: DeskStyle) -> some View {
        Section(L10n.reading) {
            Picker(selection: $settings.footer) {
                ForEach(PageFooter.allCases) { Text($0.name).tag($0) }
            } label: { name("number", L10n.t("ページの下に出すもの", "Below the page")) }
            Stepper(value: $settings.dailyGoal, in: 5...240, step: 5) {
                HStack {
                    name("target", L10n.t("１日の目標", "Daily goal"))
                    Spacer()
                    Text(L10n.t("\(settings.dailyGoal)分", "\(settings.dailyGoal) min")).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            slider("waveform", L10n.speechRate, $settings.speechRate, 0.3...0.65)
            Toggle(isOn: $settings.keepAwake) { name("lock.open.iphone", L10n.keepAwake) }
        }
    }
}

// MARK: - Preview

/// The open book on the desk in miniature. The type is set by the renderer of the real pages, so this is how they will look.
private struct OpenBookPreview: View {
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.displayScale) private var displayScale
    @State private var pages: [CGImage] = []

    /// Sets the sample once and keeps it, whatever style is tried.
    private actor Typesetter {
        static let shared = Typesetter()
        static let paper = CGSize(width: 330, height: 420)
        private let source: TextSource

        init() {
            let title = L10n.t("吾輩は猫である", "Moby-Dick")
            source = TextSource(chapters: RichText.fromPlainText(L10n.t(
                "　吾輩《わがはい》は猫である。名前はまだ無い。\n　どこで生れたかとんと見当《けんとう》がつかぬ。何でも薄暗いじめじめした所でニャーニャー泣いていた事だけは記憶している。吾輩はここで始めて人間というものを見た。しかもあとで聞くとそれは書生という人間中で一番獰悪《どうあく》な種族であったそうだ。この書生というのは時々我々を捕《つかま》えて煮て食うという話である。しかしその当時は何という考もなかったから別段恐しいとも思わなかった。ただ彼の掌《てのひら》に載せられてスーと持ち上げられた時何だかフワフワした感じがあったばかりである。掌の上で少し落ちついて書生の顔を見たのがいわゆる人間というものの見始《みはじめ》であろう。この時妙なものだと思った感じが今でも残っている。第一毛をもって装飾されべきはずの顔がつるつるしてまるで薬缶《やかん》だ。",
                "Call me Ishmael. Some years ago—never mind how long precisely—having little or no money in my purse, and nothing particular to interest me on shore, I thought I would sail about a little and see the watery part of the world.\n\nIt is a way I have of driving off the spleen and regulating the circulation. Whenever I find myself growing grim about the mouth; whenever it is a damp, drizzly November in my soul; whenever I find myself involuntarily pausing before coffin warehouses, and bringing up the rear of every funeral I meet; then, I account it high time to get to sea as soon as I can.\n\nThis is my substitute for pistol and ball. There is nothing surprising in this. If they but knew it, almost all men in their degree, some time or other, cherish very nearly the same feelings towards the ocean with me."),
                fallbackTitle: title), title: title)
        }

        func pages(_ style: TextStyle, scale: CGFloat) -> [CGImage] {
            [0, 1].compactMap { source.render(page: $0, size: Self.paper, scale: scale, style: style) }
        }
    }

    var body: some View {
        let desk = settings.desk, paper = Typesetter.paper
        GeometryReader { geo in
            let h = geo.size.height - 34, w = min(h * paper.width / paper.height, (geo.size.width - 36) / 2)
            ZStack {
                DeskBackground(desk: desk)
                HStack(spacing: 0) {
                    leaf(settings.verticalText ? 1 : 0, w, h, fold: .trailing)
                    leaf(settings.verticalText ? 0 : 1, w, h, fold: .leading)
                }
                .overlay {
                    if settings.warmth > 0.01 { Color(red: 1.0, green: 0.62, blue: 0.25).opacity(settings.warmth * 0.28).blendMode(.multiply) }
                    if settings.dim > 0.01 { Color.black.opacity(settings.dim * 0.72) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .shadow(color: .black.opacity(desk.isDark ? 0.6 : 0.35), radius: 9, y: 6)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .task(id: settings.textStyle) {
            pages = await Typesetter.shared.pages(settings.textStyle, scale: displayScale * 0.6)
        }
        .accessibilityHidden(true)
    }

    private func leaf(_ n: Int, _ w: CGFloat, _ h: CGFloat, fold: HorizontalEdge) -> some View {
        ZStack {
            settings.paper.color
            if n < pages.count { Image(decorative: pages[n], scale: 1).resizable().interpolation(.high) }
            LinearGradient(colors: [.black.opacity(0.24), .black.opacity(0.05), .clear], startPoint: fold == .leading ? .leading : .trailing, endPoint: .center)
        }
        .frame(width: w, height: h)
    }
}
