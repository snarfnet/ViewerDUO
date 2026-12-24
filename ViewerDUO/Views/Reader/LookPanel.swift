import SwiftUI

/// Paper, letters and layout, changed while the page stays in view.
struct LookPanel: View {
    @EnvironmentObject var settings: DuoSettings
    @EnvironmentObject var library: Library
    let book: Book
    /// The book is made of pictures or a PDF; type and spacing do not apply.
    let pictures: Bool
    /// Whether pictures of two facing pages are divided; nil where there are none.
    let divided: Binding<Bool>?
    let onAllSettings: () -> Void

    static let height: CGFloat = 396

    private var live: Book { library.book(withID: book.id) ?? book }
    private var vertical: Bool { live.verticalText ?? settings.verticalText }
    private var rtl: Bool { live.rightToLeft ?? settings.rightToLeft }
    private var layout: LayoutMode { live.layoutOverride.flatMap(LayoutMode.init(rawValue:)) ?? settings.layoutMode }
    private var slide: Bool { (live.turnStyle ?? settings.turnStyle) == "slide" }

    var body: some View {
        let desk = settings.desk
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                papers(desk)
                if pictures {
                    option("paintpalette", L10n.t("絵やPDFにも紙の色をのせる", "Tint pictures and PDFs with the paper"), $settings.tintsPictures)
                } else {
                    letters(desk)
                }
                pages(desk)
                light(desk)
                Button(action: onAllSettings) {
                    HStack {
                        Text(L10n.t("すべての設定", "All settings"))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .font(DuoFont.body(15))
                    .padding(14)
                    .background(tile)
                }
                .buttonStyle(PressableStyle(scale: 0.98))
                .foregroundStyle(Color.primary)
            }
            .padding(.horizontal, 18)
            .padding(.top, 24)
            .padding(.bottom, 20)
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .presentationDetents([.height(Self.height), .large])
        .presentationDragIndicator(.visible)
        .deskPanel(desk)
        // The page behind stays bright and can still be turned while trying things out.
        .presentationBackgroundInteraction(.enabled(upThrough: .height(Self.height)))
        .presentationContentInteraction(.scrolls)
    }

    private var tile: some View { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.06)) }

    // MARK: - Paper

    private func papers(_ desk: DeskStyle) -> some View {
        HStack(spacing: 10) {
            ForEach(PaperStyle.all) { p in
                Button {
                    settings.tap()
                    settings.nightPaper = false
                    settings.paperID = p.id
                } label: {
                    VStack(spacing: 5) {
                        Text(L10n.t("あ", "Aa"))
                            .font(settings.font.swiftUIFont)
                            .foregroundStyle(Color(p.text))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(p.color))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(p.id == settings.paper.id ? desk.accent : Color.primary.opacity(0.15), lineWidth: p.id == settings.paper.id ? 2.5 : 0.7))
                        Text(p.name).font(DuoFont.caption(10)).foregroundStyle(p.id == settings.paper.id ? Color.primary : Color.secondary).lineLimit(1)
                    }
                }
                .buttonStyle(PressableStyle(scale: 0.94))
                .accessibilityLabel(p.name)
                .accessibilityAddTraits(p.id == settings.paper.id ? .isSelected : [])
            }
        }
    }

    // MARK: - Letters

    private func letters(_ desk: DeskStyle) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                sizeButton(-1, font: 14)
                VStack(spacing: 0) {
                    Text("\(Int(settings.fontSize))").font(.system(size: 19, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(L10n.fontSize).font(DuoFont.caption(10)).foregroundStyle(.secondary)
                }
                .frame(width: 92)
                sizeButton(1, font: 23)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FontChoice.allCases) { f in
                        Button { settings.tap(); settings.fontID = f.id } label: {
                            Text(f.name).font(f.swiftUIFont)
                                .foregroundStyle(f.id == settings.fontID ? desk.onAccent : Color.primary)
                                .padding(.horizontal, 14).frame(height: 36)
                                .background(Capsule().fill(f.id == settings.fontID ? desk.accent : Color.primary.opacity(0.07)))
                        }
                        .buttonStyle(PressableStyle(scale: 0.95))
                        .accessibilityAddTraits(f.id == settings.fontID ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 18)
            }
            .padding(.horizontal, -18)
            HStack(spacing: 14) {
                slider("arrow.up.and.down.text.horizontal", L10n.lineSpacing, $settings.lineSpacing, 1.3...2.4)
                slider("rectangle.portrait.arrowtriangle.2.inward", L10n.margins, $settings.margin, 0.5...1.8)
            }
            choice(L10n.t("組み方向", "Writing"), [(false, L10n.t("横書き", "Horizontal"), "text.alignleft"), (true, L10n.t("縦書き", "Vertical"), "text.line.first.and.arrowtriangle.forward")],
                   selected: vertical) { v in
                // Vertical writing is read from right to left; switching back restores the usual direction.
                library.setOverrides(live, rightToLeft: v, verticalText: v)
            }
        }
    }

    private func sizeButton(_ step: Double, font: CGFloat) -> some View {
        Button {
            settings.tap()
            settings.fontSize = min(34, max(11, settings.fontSize + step))
        } label: {
            Text(L10n.t("あ", "A")).font(.system(size: font, weight: .medium, design: .serif))
                .frame(maxWidth: .infinity).frame(height: 46)
                .background(tile)
        }
        .buttonStyle(PressableStyle(scale: 0.95))
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(Color.primary)
        .accessibilityLabel(step > 0 ? L10n.t("文字を大きく", "Larger text") : L10n.t("文字を小さく", "Smaller text"))
    }

    private func slider(_ symbol: String, _ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
            // Every step lays the whole book out again, so only the final value counts.
            DeferredSlider(value: value, range: range, step: 0.05).accessibilityLabel(label)
        }
    }

    // MARK: - Pages

    private func pages(_ desk: DeskStyle) -> some View {
        VStack(spacing: 12) {
            if pictures {
                choice(L10n.t("開き方", "Binding"), [(false, L10n.t("左開き", "Left to right"), "arrow.right"), (true, L10n.t("右開き", "Right to left"), "arrow.left")],
                       selected: rtl) { v in library.setOverrides(live, rightToLeft: v, verticalText: live.verticalText) }
            }
            choice(L10n.layout, LayoutMode.allCases.map { ($0, $0.name, $0.symbol) }, selected: layout) { m in library.setLayoutOverride(live, m) }
                .disabled(slide)
                .opacity(slide ? 0.45 : 1)
            choice(L10n.turnStyle, [(false, L10n.t("紙", "Paper"), "book.pages"), (true, L10n.t("スライド", "Slide"), "rectangle.split.2x1")], selected: slide) { v in
                library.setTurnStyle(live, v ? "slide" : "curl")
            }
            if pictures {
                if let divided {
                    option("rectangle.split.2x1", L10n.t("見開きの絵を2ページに分ける", "Divide two-page pictures"), divided)
                }
                option("crop", L10n.t("余白を自動で切り取る", "Trim empty margins"),
                       Binding(get: { live.trimMargins ?? false }, set: { library.setTrimMargins(live, $0) }))
            }
        }
    }

    private func option(_ symbol: String, _ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(.secondary).frame(width: 20).accessibilityHidden(true)
                Text(title).font(DuoFont.body(14))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(tile)
    }

    /// A row of equal buttons with a label in front.
    private func choice<V: Equatable>(_ title: String, _ options: [(V, String, String)], selected: V, _ pick: @escaping (V) -> Void) -> some View {
        let desk = settings.desk
        return HStack(spacing: 10) {
            Text(title).font(DuoFont.caption(12)).foregroundStyle(.secondary).frame(width: 74, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
            HStack(spacing: 4) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, o in
                    let on = o.0 == selected
                    Button { settings.tap(); pick(o.0) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: o.2).font(.system(size: 12, weight: .medium))
                            Text(o.1).font(DuoFont.caption(13)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .foregroundStyle(on ? desk.onAccent : Color.primary)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(on ? desk.accent : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.96))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }

    // MARK: - Light

    private func light(_ desk: DeskStyle) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "sun.min").foregroundStyle(.secondary).frame(width: 20)
                Text(L10n.warmth).font(DuoFont.body(14))
                Slider(value: $settings.warmth, in: 0...1).tint(desk.accent)
            }
            HStack(spacing: 10) {
                Image(systemName: "moon").foregroundStyle(.secondary).frame(width: 20)
                Text(L10n.t("さらに暗く", "Extra dim")).font(DuoFont.body(14))
                Slider(value: $settings.dim, in: 0...1).tint(desk.accent)
            }
            Toggle(isOn: $settings.nightPaper) {
                Text(L10n.t("ダークモード中は夜間の紙にする", "Night paper while the device is in dark mode")).font(DuoFont.body(14))
            }
        }
        .padding(14)
        .background(tile)
    }
}

/// A slider that reports its value once the finger lets go.
struct DeferredSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    @State private var moving: Double?

    var body: some View {
        Slider(value: Binding(get: { moving ?? value }, set: { moving = $0 }), in: range, step: step) { editing in
            if !editing, let m = moving {
                value = m
                moving = nil
            }
        }
        .onChange(of: moving) { _, m in
            // VoiceOver adjusts without an editing phase.
            guard let m, UIAccessibility.isVoiceOverRunning else { return }
            value = m
            moving = nil
        }
    }
}
