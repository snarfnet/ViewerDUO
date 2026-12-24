import SwiftUI

/// The words a work begins with, on a slip of paper. A tap turns it over and shows which book they come from.
struct OpeningCard: View {
    @EnvironmentObject private var settings: DuoSettings
    let opening: Opening
    let size: CGSize
    let desk: DeskStyle
    /// Lies across the screen under this title, instead of standing upright.
    var heading: String?
    /// Names the cover on the back, for the way to the table.
    var places: CoverPlaces?
    let onRead: () -> Void
    let onDetails: (() -> Void)?
    @State private var turned: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The place of the cover on the back of a card that lies across the screen.
    static let slot = "opening"

    private var work: Classic { opening.work }
    private var japanese: Bool { work.home == .aozora }

    init(opening: Opening, size: CGSize, desk: DeskStyle, heading: String? = nil, places: CoverPlaces? = nil, turned: Bool = false,
         onRead: @escaping () -> Void, onDetails: (() -> Void)? = nil) {
        self.opening = opening
        self.size = size
        self.desk = desk
        self.heading = heading
        self.places = places
        self.onRead = onRead
        self.onDetails = onDetails
        _turned = State(initialValue: turned)
    }

    var body: some View {
        TurnedOver(angle: turned ? 180 : 0, flat: reduceMotion, front: front, back: back)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture(perform: turn)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: L10n.t("裏返す", "Turn over"), turn)
    }

    private func turn() {
        settings.tap()
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.62, dampingFraction: 0.78)) { turned.toggle() }
    }

    // MARK: - The words

    private var front: some View {
        Group {
            if let heading {
                if japanese { across(heading) } else { lying(heading) }
            } else {
                standing
            }
        }
        .frame(width: size.width, height: size.height)
        .background { PaperSlip() }
    }

    private var genre: String { opening.genre.name(work.home) }

    private func words(_ sizes: ClosedRange<CGFloat>) -> some View {
        OpeningWords(text: opening.text, vertical: japanese, sizes: sizes)
            .accessibilityHint(L10n.t("裏返すと作品がわかります", "Turn it over to see the book"))
    }

    private var standing: some View {
        VStack(spacing: 10) {
            words(japanese ? 14...24 : 15...25)
            HStack(alignment: .bottom) {
                QuestionSeal(size: 32)
                Spacer()
                Text(genre).font(DuoFont.caption(11)).foregroundStyle(Paper.quiet)
            }
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 20)
    }

    /// Japanese, read from the right: title, words, and the seal at the end.
    private func across(_ heading: String) -> some View {
        HStack(spacing: 14) {
            VStack {
                ColumnLabel(text: genre, size: 10.5, color: UIColor(Paper.quiet))
                Spacer(minLength: 6)
                QuestionSeal(size: 32)
            }
            .frame(width: 32)
            words(13...21)
            Rectangle().fill(Paper.quiet.opacity(0.35)).frame(width: 0.7).accessibilityHidden(true)
            ColumnLabel(text: heading, size: 15, bold: true, color: UIColor(Paper.ink)).frame(width: 22)
        }
        .padding(.horizontal, 22).padding(.vertical, 24)
    }

    /// English, read from the top.
    private func lying(_ heading: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(heading).font(.system(size: 15, weight: .semibold, design: .serif)).foregroundStyle(Paper.ink)
                Spacer()
                Text(genre).font(DuoFont.caption(10.5)).foregroundStyle(Paper.quiet)
            }
            HStack(alignment: .bottom, spacing: 14) {
                words(13...22)
                QuestionSeal(size: 32)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 22)
    }

    // MARK: - The book

    private var back: some View {
        Group {
            if heading != nil {
                HStack(spacing: 20) {
                    cover(size.height - 44).background { if let places { PlaceMarker(id: Self.slot, places: places) } }
                    VStack(alignment: .leading, spacing: 4) {
                        facts(.leading)
                        Spacer(minLength: 6)
                        buttons
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 24).padding(.vertical, 22)
            } else {
                VStack(spacing: 5) {
                    cover(size.height * 0.46).padding(.bottom, 9)
                    facts(.center)
                    Spacer(minLength: 6)
                    buttons
                }
                .padding(.horizontal, 22).padding(.top, 24).padding(.bottom, 20)
            }
        }
        .frame(width: size.width, height: size.height)
        .background { PaperSlip() }
    }

    private func cover(_ height: CGFloat) -> some View {
        ClassicFace(work, height: height, large: true)
            .shadow(color: .black.opacity(0.35), radius: 7, x: japanese ? -3 : 3, y: 5)
    }

    @ViewBuilder
    private func facts(_ side: HorizontalAlignment) -> some View {
        Text(work.title).font(DuoFont.title(18)).foregroundStyle(Paper.ink)
            .lineLimit(2).minimumScaleFactor(0.75).multilineTextAlignment(side == .center ? .center : .leading)
        Text(work.writer).font(DuoFont.body(13)).foregroundStyle(Paper.ink.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.8)
        if work.minutes > 0 {
            Text(work.time).font(DuoFont.caption(11.5)).foregroundStyle(Paper.quiet)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            ReadButton(work: work, desk: desk, action: onRead)
            if let onDetails {
                Button(action: onDetails) {
                    Image(systemName: "info")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(Paper.ink)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Paper.ink.opacity(0.09)))
                        .contentShape(Circle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(L10n.t("くわしく", "Details"))
            }
        }
    }
}

extension Classic {
    /// 約15分. Nobody knows to the minute how long a novel will take.
    var time: String {
        let m = minutes > 300 ? (minutes + 30) / 60 * 60 : minutes > 60 ? (minutes + 5) / 10 * 10 : minutes
        return L10n.duration(Double(m) * 60)
    }
}

/// Fetches a work if need be, and opens it.
struct ReadButton: View {
    let work: Classic
    let desk: DeskStyle
    var title = L10n.t("読む", "Read")
    var height: CGFloat = 44
    let action: () -> Void
    @ObservedObject private var room = ClassicsRoom.shared

    var body: some View {
        let busy = room.fetching.contains(work.id)
        Button(action: action) {
            Label(title, systemImage: "book")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.8)
                .opacity(busy ? 0 : 1)
                .overlay { if busy { ProgressView().tint(desk.onAccent) } }
                .foregroundStyle(desk.onAccent)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(Capsule().fill(desk.accent))
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .disabled(busy)
        .accessibilityLabel(busy ? L10n.t("取りに行っています", "Fetching the book") : L10n.t("「\(work.title)」を読む", "Read “\(work.title)”"))
    }
}

/// Two sides of a slip of paper; the one facing the reader changes when it stands on edge.
private struct TurnedOver<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let flat: Bool
    let front: Front
    let back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    var body: some View {
        let over = angle >= 90
        ZStack {
            front
                .opacity(flat ? 1 - angle / 180 : over ? 0 : 1)
                .allowsHitTesting(!over).accessibilityHidden(over)
            back
                .rotation3DEffect(.degrees(flat ? 0 : 180), axis: (x: 0, y: 1, z: 0))
                .opacity(flat ? angle / 180 : over ? 1 : 0)
                .allowsHitTesting(over).accessibilityHidden(!over)
        }
        .rotation3DEffect(.degrees(flat ? 0 : angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
    }
}

/// Below the books on the shelf: the first words of another work every day.
struct DailyOpening: View {
    @EnvironmentObject private var settings: DuoSettings
    @ObservedObject private var room = ClassicsRoom.shared
    let desk: DeskStyle
    let width: CGFloat
    let places: CoverPlaces
    let onRead: (Classic) -> Void
    /// Opens the library, at a work if one is given.
    let onLibrary: (Classic?) -> Void
    @State private var turn = 0

    var body: some View {
        let cards = room.cards(ClassicsRoom.home)
        if !cards.isEmpty {
            let o = cards[turn % cards.count]
            VStack(spacing: 16) {
                OpeningCard(opening: o, size: CGSize(width: min(width - 36, 540), height: 236), desk: desk,
                            heading: turn == 0 ? L10n.t("きょうの書き出し", "First words of the day") : L10n.t("書き出し", "First words"), places: places,
                            turned: ScreenshotMode.target == "daily_back", onRead: { onRead(o.work) }, onDetails: { onLibrary(o.work) })
                    .id(o.id)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                HStack(spacing: 10) {
                    pill(L10n.t("ほかの書き出し", "Another one"), "shuffle") {
                        withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { turn += 1 }
                    }
                    pill(L10n.t("名作文庫", "Classics"), "building.columns") { onLibrary(nil) }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func pill(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button { settings.tap(); action() } label: {
            Label(title, systemImage: symbol)
                .font(DuoFont.caption(13)).foregroundStyle(desk.ink).lineLimit(1)
                .padding(.horizontal, 16).frame(height: 40)
                .background(Capsule().fill(desk.ink.opacity(0.11)))
        }
        .buttonStyle(PressableStyle(scale: 0.96))
    }
}

// MARK: - Paper

/// Colours of a slip of paper, the same on every desk.
enum Paper {
    static let ink = Color(red: 0.17, green: 0.13, blue: 0.10)
    static let quiet = Color(red: 0.42, green: 0.36, blue: 0.29)
    static let light = Color(red: 0.987, green: 0.966, blue: 0.918)
    static let shade = Color(red: 0.945, green: 0.911, blue: 0.838)
    static let seal = Color(red: 0.76, green: 0.16, blue: 0.13)
}

struct PaperSlip: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        shape.fill(LinearGradient(colors: [Paper.light, Paper.shade], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(shape.inset(by: 7).stroke(Paper.quiet.opacity(0.24), lineWidth: 0.6))
            .overlay(shape.strokeBorder(.white.opacity(0.6), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.36), radius: 12, y: 8)
    }
}

/// Asks which book this may be.
private struct QuestionSeal: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
            .fill(Paper.seal)
            .overlay(RoundedRectangle(cornerRadius: size * 0.1, style: .continuous).strokeBorder(.white.opacity(0.8), lineWidth: 1).padding(size * 0.08))
            .overlay(Text("?").font(.system(size: size * 0.58, weight: .bold, design: .serif)).foregroundStyle(.white))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(-6))
            .accessibilityHidden(true)
    }
}

/// Words from a book, as large as they fit: down the page in Japanese, across it in English.
struct OpeningWords: View {
    let text: String
    let vertical: Bool
    var sizes: ClosedRange<CGFloat> = 13...22

    var body: some View {
        Canvas { ctx, size in
            ctx.withCGContext { cg in
                Lettering(text: text, font: { (vertical ? FontChoice.mincho : .serif).uiFont(size: $0) }, ink: UIColor(Paper.ink), sizes: sizes,
                          leading: vertical ? 1.75 : 1.42, vertical: vertical, lines: 16, flowing: true)
                    .draw(in: CGRect(origin: .zero, size: size), height: size.height, cg: cg)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// One line of Japanese down the page.
struct ColumnLabel: View {
    let text: String
    let size: CGFloat
    var bold = false
    let color: UIColor

    var body: some View {
        Canvas { ctx, room in
            ctx.withCGContext { cg in
                Lettering(text: text, font: { FontChoice.mincho.uiFont(size: $0, bold: bold) }, ink: color, sizes: size * 0.6...size, leading: 1.25, vertical: true, lines: 1)
                    .draw(in: CGRect(origin: .zero, size: room), height: room.height, cg: cg, atStart: true)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}
