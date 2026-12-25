import SwiftUI

/// The book last read, ready to go on with.
struct ContinueCard: View {
    let book: Book
    let desk: DeskStyle
    let rtl: Bool
    let version: Int
    let away: Bool
    let places: CoverPlaces
    let onOpen: () -> Void

    static let slot = "continue"

    private var left: String? {
        guard book.pageCount > 1, book.shelf != .finished else { return nil }
        guard let s = book.estimatedSeconds(for: 1 - book.progress) else {
            let pages = max(0, book.pageCount - book.lastPage - 1)
            return L10n.t("あと\(pages)ページ", pages == 1 ? "1 page left" : "\(pages) pages left")
        }
        return L10n.t("あと\(L10n.duration(s))", "\(L10n.duration(s)) left")
    }

    var body: some View {
        Button(action: onOpen) {
            CoverLoader(book: book, version: version) { image in
                HStack(spacing: 18) {
                    let size = coverSize(image, in: CGSize(width: 104, height: 146))
                    BookFace(book: book, image: image, rtl: rtl, size: size)
                        .background(PlaceMarker(id: Self.slot, places: places))
                        .shadow(color: .black.opacity(0.5), radius: 9, x: rtl ? -3 : 3, y: 6)
                        .opacity(away ? 0 : 1)
                    words
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 182, alignment: .leading)
                .background { CoverGlow(book: book, image: image) }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                // What is cut away would still be touched: the glow reaches far above and below the card, and took the taps
                // meant for the buttons there.
                .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.7))
                .shadow(color: .black.opacity(desk.isDark ? 0.38 : 0.22), radius: 16, y: 8)
            }
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityLabel("\(L10n.continueReading), \(book.title)")
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(L10n.continueReading, systemImage: "bookmark.fill")
                .font(DuoFont.caption(11)).labelStyle(.titleAndIcon)
                .foregroundStyle(Color(red: 0.95, green: 0.82, blue: 0.55))
            Text(book.title).font(DuoFont.title(19)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.85)
            if !book.author.isEmpty {
                Text(book.author).font(DuoFont.caption(12)).foregroundStyle(.white.opacity(0.76)).lineLimit(1)
            }
            Spacer(minLength: 8)
            if book.pageCount > 1 {
                ProgressLine(value: book.progress, desk: DeskStyle.named("walnut"), height: 4, track: .white.opacity(0.24))
                HStack {
                    Text("\(Int(book.progress * 100))%")
                    Spacer()
                    if let left { Text(left) }
                }
                .font(DuoFont.caption(11)).monospacedDigit().foregroundStyle(.white.opacity(0.82)).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The colours of a cover, dissolved: a backdrop that belongs to the book.
struct CoverGlow: View {
    let book: Book
    let image: UIImage?
    /// The colours, and the book whose cover they were taken from.
    @State private var glow: (of: UUID, colours: UIImage)?

    var body: some View {
        Color(CoverArt(book).dye.deep)
            .overlay {
                // Never those of another book: when the card turns to the book just closed its own are not made yet, and
                // until they are it would lie in the colours of the book before.
                if let glow, glow.of == book.id {
                    Image(uiImage: glow.colours).resizable().interpolation(.high).scaledToFill().transition(.opacity)
                }
            }
            .overlay(Color.black.opacity(0.40))
            .overlay(LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipped()
            // Clipping hides what lies outside but does not keep fingers from it.
            .contentShape(Rectangle())
            .task(id: image.map(ObjectIdentifier.init)) {
                guard let image else { return }
                let of = book.id
                let made = await Task.detached(priority: .utility) { CoverStore.dissolve(image) }.value
                glow = made.map { (of: of, colours: $0) }
            }
    }
}

/// Today's reading beside the goal, with the last seven days.
struct TodayCard: View {
    let today: Double
    let goal: Int
    let streak: Int
    let week: [ReadingDay]
    let desk: DeskStyle
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    GoalRing(seconds: today, goal: goal, desk: desk, line: 7) {
                        Text("\(Int(today / 60))").font(.system(size: 21, weight: .semibold, design: .rounded)).foregroundStyle(desk.ink)
                    }
                    .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(L10n.t("今日の読書", "Today")).font(DuoFont.title(16)).foregroundStyle(desk.ink)
                        Text(L10n.t("\(Int(today / 60))分／目標\(goal)分", "\(Int(today / 60)) of \(goal) min")).font(DuoFont.caption(12)).foregroundStyle(desk.ink.opacity(0.70))
                        if streak > 1 { StreakLabel(days: streak, desk: desk) }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(desk.ink.opacity(0.45))
                }
                WeekBars(days: week, goal: goal, desk: desk, compact: true).frame(height: 62)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 182, alignment: .leading)
            .deskGlass(desk, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .accessibilityLabel(L10n.t("読書の記録。今日\(Int(today / 60))分、目標\(goal)分", "Reading journal. \(Int(today / 60)) of \(goal) minutes today"))
    }
}

/// An empty shelf, waiting for the first book.
struct EmptyShelf: View {
    let desk: DeskStyle

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            HStack(alignment: .bottom, spacing: 16) {
                ForEach([0.86, 1.0, 0.92], id: \.self) { k in
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(desk.ink.opacity(0.34), style: StrokeStyle(lineWidth: 1.3, dash: [6, 5]))
                        .frame(width: 82 * k, height: 118 * k)
                }
            }
            .padding(.bottom, -5)
            .zIndex(1)
            ShelfBoard(desk: desk)
            VStack(spacing: 10) {
                Text(L10n.emptyTitle).font(DuoFont.title(20)).foregroundStyle(desk.ink)
                Text(L10n.emptyBody).font(DuoFont.body(14)).multilineTextAlignment(.center).lineSpacing(3).foregroundStyle(desk.ink.opacity(0.74))
            }
            .padding(.horizontal, 30)
            .padding(.top, 34)
            Spacer(minLength: 120)
        }
        .frame(maxWidth: .infinity)
    }
}
