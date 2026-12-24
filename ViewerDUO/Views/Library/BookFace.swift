import SwiftUI

/// Hands a cover to `content` as soon as it has been read from disk.
struct CoverLoader<Content: View>: View {
    let book: Book
    let version: Int
    private let content: (UIImage?) -> Content
    @State private var image: UIImage?

    private struct Key: Hashable { var id: UUID, version: Int }

    init(book: Book, version: Int, @ViewBuilder content: @escaping (UIImage?) -> Content) {
        self.book = book
        self.version = version
        self.content = content
        _image = State(initialValue: CoverStore.shared.cached(book.id))
    }

    var body: some View {
        content(image)
            .task(id: Key(id: book.id, version: version)) {
                let fresh = await CoverStore.shared.load(book.id)
                if let fresh, fresh !== image { image = fresh }
            }
    }
}

/// A cover filling whatever room it is given.
struct CoverImage: View {
    let book: Book
    let version: Int

    var body: some View {
        CoverLoader(book: book, version: version) { image in
            Color(CoverArt(book).dye.base)
                .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
                .clipped()
                .contentShape(Rectangle())
        }
    }
}

/// A book seen from the front: the cover with its hinge along the spine, and the edges of the pages beside it.
struct BookFace: View {
    let book: Book
    let image: UIImage?
    /// Bound on the right, as books in vertical writing are.
    let rtl: Bool
    let size: CGSize

    /// How far the pages show beside the cover: a thick book shows more.
    private var pages: CGFloat { size.width * min(0.055, 0.018 + CGFloat(book.pageCount) * 0.00008) }

    var body: some View {
        let edge = Alignment(horizontal: rtl ? .leading : .trailing, vertical: .center)
        let board = CGSize(width: size.width - pages, height: size.height)
        ZStack(alignment: edge) {
            pageEdges
                .frame(width: size.width * 0.5, height: size.height * 0.978)
            cover(board)
                .frame(maxWidth: .infinity, alignment: rtl ? .trailing : .leading)
        }
        .frame(width: size.width, height: size.height)
    }

    private var pageEdges: some View {
        let lines = stride(from: 0.0, through: 1, by: 0.125).map { t in
            Gradient.Stop(color: Int(t * 8) % 2 == 0 ? Color(red: 0.96, green: 0.93, blue: 0.86) : Color(red: 0.78, green: 0.73, blue: 0.64), location: t)
        }
        // The lines of the single sheets, crowded into the few points that show.
        return Rectangle()
            .fill(LinearGradient(stops: lines, startPoint: UnitPoint(x: rtl ? 0 : 1, y: 0.5), endPoint: UnitPoint(x: rtl ? 0.14 : 0.86, y: 0.5)))
            .clipShape(RoundedRectangle(cornerRadius: 1))
    }

    private func cover(_ board: CGSize) -> some View {
        let outer = size.width * 0.022, inner = size.width * 0.010
        let shape = UnevenRoundedRectangle(topLeadingRadius: rtl ? outer : inner, bottomLeadingRadius: rtl ? outer : inner,
                                           bottomTrailingRadius: rtl ? inner : outer, topTrailingRadius: rtl ? inner : outer, style: .continuous)
        return Color(CoverArt(book).dye.base)
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .overlay { BookLight(rtl: rtl) }
            .frame(width: board.width, height: board.height)
            .clipShape(shape)
            .contentShape(shape)
            .overlay(shape.stroke(.white.opacity(0.16), lineWidth: 0.6))
    }
}

/// Light on a cover: the groove along the spine and a soft sheen from above.
struct BookLight: View {
    let rtl: Bool

    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: .black.opacity(0.34), location: 0),
                .init(color: .black.opacity(0.06), location: 0.018),
                .init(color: .white.opacity(0.22), location: 0.034),
                .init(color: .black.opacity(0.05), location: 0.050),
                .init(color: .black.opacity(0.26), location: 0.064),
                .init(color: .black.opacity(0.03), location: 0.088),
                .init(color: .clear, location: 0.17),
            ], startPoint: rtl ? .trailing : .leading, endPoint: rtl ? .leading : .trailing)
            LinearGradient(stops: [
                .init(color: .white.opacity(0.13), location: 0),
                .init(color: .clear, location: 0.42),
                .init(color: .black.opacity(0.12), location: 1),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .allowsHitTesting(false)
    }
}

extension Book {
    /// The way the book is bound, for drawing it closed.
    func opensRight(_ settings: DuoSettings) -> Bool { rightToLeft ?? settings.rightToLeft }
}

/// Largest size of a cover in the given room.
func coverSize(_ image: UIImage?, in room: CGSize) -> CGSize {
    let shape = image.map { $0.size } ?? CoverArt.size
    guard shape.width > 0, shape.height > 0 else { return room }
    let k = min(room.width / shape.width, room.height / shape.height)
    return CGSize(width: shape.width * k, height: shape.height * k)
}
