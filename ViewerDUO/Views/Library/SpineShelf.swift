import SwiftUI

/// Backs of books, drawn away from the main thread and kept while there is room.
final class SpineStore {
    static let shared = SpineStore()
    private let memory = NSCache<NSString, UIImage>()

    private init() { memory.totalCostLimit = 24 << 20 }

    private func key(_ b: Book, _ size: CGSize, _ rtl: Bool) -> NSString {
        "\(b.id)|\(b.title)|\(b.author)|\(Int(size.width))|\(Int(size.height))|\(rtl)" as NSString
    }

    func cached(_ b: Book, _ size: CGSize, rtl: Bool) -> UIImage? { memory.object(forKey: key(b, size, rtl)) }

    func image(for b: Book, _ size: CGSize, rtl: Bool) async -> UIImage {
        if let m = cached(b, size, rtl: rtl) { return m }
        // A text book is bound here, so its back needs no picture.
        var picture: UIImage?
        if b.format != .txt { picture = await CoverStore.shared.load(b.id) }
        let cover = picture
        let image = await Task.detached(priority: .userInitiated) {
            CoverArt(title: b.title, author: b.author).spine(size, scale: 3, cover: cover, rtl: rtl)
        }.value
        // Without its cover, which may still be in the making, the back is only a stopgap.
        if b.format == .txt || cover != nil { memory.setObject(image, forKey: key(b, size, rtl), cost: Int(size.width * size.height) * 36) }
        return image
    }
}

/// Books side by side with their backs to the room, as on the shelves at home. A tap turns one round to show its face,
/// a tap on the face opens it.
struct SpineShelf: View, Equatable {
    let books: [Book]
    let desk: DeskStyle
    let rightToLeft: Bool
    let version: Int
    let width: CGFloat
    /// The slot whose book is out.
    let empty: String?
    let places: CoverPlaces
    let act: (ShelfAction) -> Void
    /// The book that shows its face.
    @State private var out: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken

    static func == (a: SpineShelf, b: SpineShelf) -> Bool {
        a.books == b.books && a.desk == b.desk && a.rightToLeft == b.rightToLeft && a.version == b.version && a.width == b.width && a.empty == b.empty
    }

    private var margin: CGFloat { width < 500 ? 22 : 34 }
    private var span: CGFloat { width - 2 * margin }
    private var room: CGFloat { width < 500 ? 172 : 204 }

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(SpineRow.fill(books, width: span, room: room)) { row in board(row) }
        }
        // A book that is taken away to be read comes back to its place among the others.
        .onChange(of: empty) { _, slot in if slot != nil { out = nil } }
        .onAppear { if ScreenshotMode.target == "spines_out" { out = books.dropFirst(4).first?.id } }
    }

    private func turn(_ id: UUID?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.44, dampingFraction: 0.78)) { out = id }
    }

    private func open(_ book: Book) { act(.open(book, slot: book.id.uuidString)) }

    private func board(_ row: SpineRow) -> some View {
        let shown = row.places.first { $0.id == out }
        return VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                ForEach(row.places) { p in
                    BookBack(place: p, desk: desk, rtl: p.book.rightToLeft ?? rightToLeft, version: version, away: p.id == out || p.id.uuidString == empty, places: places, act: act) {
                        if spoken { open(p.book) } else { turn(p.id) }
                    }
                }
                if let shown { face(shown) }
            }
            .frame(width: span, height: room)
            .padding(.top, 20)
            .zIndex(1)
            ShelfBoard(desk: desk).padding(.top, -5)
            ZStack(alignment: .topLeading) {
                Color.clear
                if let shown {
                    let w = min(span, 240)
                    ShelfCaption(item: ShelfItem(id: shown.id.uuidString, title: shown.book.title, books: [shown.book]), desk: desk)
                        .frame(width: w)
                        .offset(x: min(max(0, shown.x + (shown.size.width - w) / 2), span - w))
                        .transition(.opacity)
                }
            }
            .frame(width: span, height: 44)
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity)
        // A tap beside it puts the book back.
        .background {
            if out != nil { Color.clear.contentShape(Rectangle()).onTapGesture { turn(nil) }.accessibilityHidden(true) }
        }
        .zIndex(shown == nil ? 0 : 1)
    }

    private func face(_ p: SpineRow.Place) -> some View {
        let book = p.book, rtl = book.rightToLeft ?? rightToLeft
        let limit = CGSize(width: span * 0.62, height: room * 1.05)
        let w = coverSize(CoverStore.shared.cached(book.id), in: limit).width
        let middle = p.x + (p.size.width - w) / 2, x = min(max(8 - margin, middle), span + margin - 8 - w)
        return Button { open(book) } label: {
            CoverLoader(book: book, version: version) { image in
                let size = coverSize(image, in: limit)
                BookFace(book: book, image: image, rtl: rtl, size: size)
                    .background(PlaceMarker(id: CoverPlaces.face(book.id.uuidString), places: places))
                    .overlay(alignment: rtl ? .bottomLeading : .bottomTrailing) {
                        if book.shelf == .finished { FinishedSeal(size: size.width * 0.25).padding(size.width * 0.07) }
                    }
            }
            .shadow(color: .black.opacity(0.5), radius: 12, x: rtl ? -5 : 5, y: 5)
        }
        .buttonStyle(PressableStyle(scale: 0.97))
        .contextMenu { BookMenu(book: book, act: act) }
        .accessibilityLabel(book.spoken)
        .accessibilityHint(L10n.t("ひらく", "Opens the book"))
        .transition(reduceMotion ? .modifier(active: TurnedRound(x: x, opacity: 0), identity: TurnedRound(x: x))
                    : .modifier(active: TurnedRound(angle: rtl ? -86 : 86, x: middle), identity: TurnedRound(x: x)))
    }
}

/// Turns about the upright axis at its place on the board.
private struct TurnedRound: ViewModifier {
    var angle = 0.0
    let x: CGFloat
    var opacity = 1.0

    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .opacity(opacity)
            .offset(x: x)
    }
}

/// One book with its back to the room.
private struct BookBack: View {
    let place: SpineRow.Place
    let desk: DeskStyle
    let rtl: Bool
    let version: Int
    /// Being read, or showing its face.
    let away: Bool
    let places: CoverPlaces
    let act: (ShelfAction) -> Void
    let onTurn: () -> Void
    @State private var image: UIImage?

    private struct Key: Hashable {
        var id: UUID, title: String, author: String, width: CGFloat, rtl: Bool, version: Int
    }

    private var book: Book { place.book }

    var body: some View {
        let size = place.size
        Button(action: onTurn) {
            Color(CoverArt(title: book.title, author: book.author).dye.base)
                .overlay { if let picture = image ?? SpineStore.shared.cached(book, size, rtl: rtl) { Image(uiImage: picture).resizable() } }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 1.8, style: .continuous))
                .overlay(alignment: .bottom) { if book.shelf == .finished { FinishedSeal(size: min(17, size.width * 0.66)).padding(.bottom, 8) } }
                .background(alignment: .top) {
                    // A slip of paper looks out of a book that is being read.
                    if book.shelf == .reading {
                        RoundedRectangle(cornerRadius: 1.5).fill(LinearGradient(colors: [Paper.seal, Paper.seal.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 7, height: 14).offset(x: size.width * 0.12, y: -8)
                    }
                }
                .background(PlaceMarker(id: book.id.uuidString, places: places))
        }
        .buttonStyle(PressableStyle(scale: 0.985))
        .contextMenu { BookMenu(book: book, act: act) } preview: {
            CoverLoader(book: book, version: version) { cover in
                BookFace(book: book, image: cover, rtl: rtl, size: coverSize(cover, in: CGSize(width: 220, height: 300)))
            }
            .padding(18)
            .background(desk.base)
        }
        .accessibilityLabel(book.spoken)
        .rotationEffect(.degrees(-place.lean), anchor: .bottomLeading)
        .offset(x: place.x)
        .opacity(away ? 0 : 1)
        .allowsHitTesting(!away)
        .accessibilityHidden(away)
        .task(id: Key(id: book.id, title: book.title, author: book.author, width: size.width, rtl: rtl, version: version)) {
            image = await SpineStore.shared.image(for: book, size, rtl: rtl)
        }
    }
}
