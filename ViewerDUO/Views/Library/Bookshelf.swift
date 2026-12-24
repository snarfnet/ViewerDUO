import SwiftUI

/// What can be done with a book on the shelf.
enum ShelfAction {
    case open(Book, slot: String)
    case series(ShelfItem)
    case favorite(Book)
    case finished(Book, Bool)
    case rename(Book)
    case cover(Book)
    case delete(Book)
}

/// How many books stand side by side, and how wide they are.
struct ShelfGrid: Equatable {
    var columns: Int
    var cell: CGFloat
    var gap: CGFloat
    var margin: CGFloat

    init(width: CGFloat) {
        let small = width < 500
        margin = small ? 22 : 34
        gap = small ? 18 : 28
        let least: CGFloat = small ? 94 : 122
        columns = max(2, Int((width - 2 * margin + gap) / (least + gap)))
        cell = max(40, (width - 2 * margin - gap * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// Room for one book: a little higher than a paperback.
    var room: CGSize { CGSize(width: cell, height: (cell * 1.44).rounded()) }
}

/// Books standing on boards. Made of plain values, so SwiftUI can leave it alone while nothing on it has changed.
struct Bookshelf: View, Equatable {
    let items: [ShelfItem]
    let desk: DeskStyle
    let rightToLeft: Bool
    let version: Int
    let width: CGFloat
    /// The slot whose book is out.
    let empty: String?
    let places: CoverPlaces
    let act: (ShelfAction) -> Void

    static func == (a: Bookshelf, b: Bookshelf) -> Bool {
        a.items == b.items && a.desk == b.desk && a.rightToLeft == b.rightToLeft && a.version == b.version && a.width == b.width && a.empty == b.empty
    }

    private struct Row: Identifiable {
        let id: Int
        let items: [ShelfItem]
    }

    var body: some View {
        let grid = ShelfGrid(width: width)
        let rows = stride(from: 0, to: items.count, by: grid.columns).map { i in
            Row(id: i, items: Array(items[i..<min(items.count, i + grid.columns)]))
        }
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in shelf(row.items, grid) }
        }
    }

    private func shelf(_ items: [ShelfItem], _ grid: ShelfGrid) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: grid.gap) {
                ForEach(items) { item in
                    ShelfSlot(item: item, desk: desk, rightToLeft: rightToLeft, version: version, room: grid.room, away: empty == item.id, places: places, act: act)
                        .frame(width: grid.cell, height: grid.room.height, alignment: .bottom)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, grid.margin)
            .padding(.top, 18)
            .zIndex(1)
            ShelfBoard(desk: desk)
                .padding(.top, -5)
            HStack(alignment: .top, spacing: grid.gap) {
                ForEach(items) { item in ShelfCaption(item: item, desk: desk).frame(width: grid.cell) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, grid.margin)
            .padding(.top, 9)
            .padding(.bottom, 12)
        }
    }
}

/// The board the books stand on, seen from a little above.
struct ShelfBoard: View {
    let desk: DeskStyle

    var body: some View {
        VStack(spacing: 0) {
            // The top, darkest where the books stand.
            ZStack {
                desk.highlight
                LinearGradient(colors: [.black.opacity(desk.isDark ? 0.42 : 0.20), .clear], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 8)
            // The front edge catches the light.
            ZStack(alignment: .top) {
                LinearGradient(colors: [desk.highlight, desk.base], startPoint: .top, endPoint: .bottom)
                LinearGradient(colors: [.white.opacity(desk.isDark ? 0.10 : 0.35), .clear], startPoint: .top, endPoint: .bottom)
                Rectangle().fill(.white.opacity(desk.isDark ? 0.20 : 0.75)).frame(height: 0.8)
            }
            .frame(height: 10)
        }
        .background(alignment: .bottom) {
            // The shadow it throws on the wall below.
            LinearGradient(colors: [.black.opacity(desk.isDark ? 0.46 : 0.17), .black.opacity(desk.isDark ? 0.14 : 0.05), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 58)
                .offset(y: 58)
        }
        .accessibilityHidden(true)
    }
}

/// One place on the shelf: a book, or the volumes of a series one behind the other.
private struct ShelfSlot: View {
    let item: ShelfItem
    let desk: DeskStyle
    let rightToLeft: Bool
    let version: Int
    let room: CGSize
    let away: Bool
    let places: CoverPlaces
    let act: (ShelfAction) -> Void

    private var book: Book { item.front }
    private var rtl: Bool { book.rightToLeft ?? rightToLeft }

    var body: some View {
        Button {
            act(item.isSeries ? .series(item) : .open(book, slot: item.id))
        } label: {
            if item.isSeries { stack } else { single(book, in: room) }
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 4))
        .contextMenu { menu }
        .accessibilityLabel(item.isSeries ? "\(item.title), \(L10n.t("\(item.books.count)冊", "\(item.books.count) books"))" : book.spoken)
    }

    private func single(_ book: Book, in room: CGSize) -> some View {
        CoverLoader(book: book, version: version) { image in
            let size = coverSize(image, in: room)
            BookFace(book: book, image: image, rtl: rtl, size: size)
                .background(PlaceMarker(id: item.id, places: places))
                .overlay(alignment: rtl ? .bottomLeading : .bottomTrailing) {
                    if book.shelf == .finished { FinishedSeal(size: size.width * 0.27).padding(size.width * 0.07) }
                }
                .shadow(color: .black.opacity(desk.isDark ? 0.50 : 0.32), radius: 5, x: rtl ? -3 : 3, y: 2)
                .opacity(away ? 0 : 1)
        }
    }

    /// Two more volumes look out behind the one in front.
    private var stack: some View {
        let step = room.width * 0.065
        let others = item.books.filter { $0.id != book.id }.prefix(2)
        let front = CGSize(width: room.width - step * CGFloat(others.count), height: room.height)
        return ZStack(alignment: rtl ? .bottomTrailing : .bottomLeading) {
            ForEach(Array(others.enumerated()).reversed(), id: \.element.id) { i, b in
                CoverLoader(book: b, version: version) { image in
                    let size = coverSize(image, in: front)
                    BookFace(book: b, image: image, rtl: rtl, size: CGSize(width: size.width, height: size.height * (1 - 0.025 * CGFloat(i + 1))))
                        .overlay(Color.black.opacity(0.16 * Double(i + 1)))
                        .shadow(color: .black.opacity(0.35), radius: 3, x: rtl ? -2 : 2, y: 1)
                }
                .offset(x: (rtl ? -1 : 1) * step * CGFloat(i + 1))
            }
            single(book, in: front)
        }
        .frame(width: room.width, alignment: rtl ? .trailing : .leading)
    }

    @ViewBuilder
    private var menu: some View {
        if item.isSeries {
            Button { act(.open(book, slot: item.id)) } label: { Label(L10n.t("「\(book.title)」を読む", "Read “\(book.title)”"), systemImage: "book") }
            Button { act(.series(item)) } label: { Label(L10n.t("すべての巻", "All volumes"), systemImage: "books.vertical") }
        } else {
            BookMenu(book: book, act: act)
        }
    }
}

extension Book {
    /// Title, author and how far it has been read, for VoiceOver.
    var spoken: String {
        var out = [title]
        if !author.isEmpty { out.append(author) }
        switch shelf {
        case .unread: out.append(L10n.t("未読", "Unread"))
        case .reading: out.append("\(Int(progress * 100))%")
        case .finished: out.append(L10n.t("読了", "Finished"))
        }
        return out.joined(separator: ", ")
    }
}

/// The menu of a single book, on the shelf and in the list of a series.
struct BookMenu: View {
    let book: Book
    let act: (ShelfAction) -> Void

    var body: some View {
        let finished = book.shelf == .finished, favorite = book.favorite == true
        Button { act(.favorite(book)) } label: {
            Label(favorite ? L10n.t("お気に入りを解除", "Remove favorite") : L10n.t("お気に入りに追加", "Add favorite"), systemImage: favorite ? "star.slash" : "star")
        }
        Button { act(.finished(book, !finished)) } label: {
            Label(finished ? L10n.t("読みかけに戻す", "Mark as unfinished") : L10n.t("読了にする", "Mark as finished"), systemImage: finished ? "arrow.uturn.left.circle" : "checkmark.seal")
        }
        Button { act(.rename(book)) } label: { Label(L10n.rename, systemImage: "pencil") }
        Button { act(.cover(book)) } label: { Label(L10n.t("表紙を替える", "Change cover"), systemImage: "paintpalette") }
        Divider()
        Button(role: .destructive) { act(.delete(book)) } label: { Label(L10n.delete, systemImage: "trash") }
    }
}

/// Title and progress on the wall below the board.
struct ShelfCaption: View {
    let item: ShelfItem
    let desk: DeskStyle

    var body: some View {
        VStack(spacing: 5) {
            Text(item.title)
                .font(DuoFont.title(12)).foregroundStyle(desk.ink)
                .lineLimit(2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
                if item.front.favorite == true, !item.isSeries {
                    Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(desk.accent)
                }
                status
            }
            .font(DuoFont.caption(10)).monospacedDigit()
            .foregroundStyle(desk.ink.opacity(0.76))
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var status: some View {
        if item.isSeries {
            let done = item.books.filter { $0.shelf == .finished }.count
            Text(L10n.t("全\(item.books.count)冊", "\(item.books.count) books") + (done > 0 ? L10n.t("・\(done)冊読了", " · \(done) read") : ""))
        } else {
            switch item.front.shelf {
            case .unread: Text(item.front.format.label)
            case .finished: Text(L10n.t("読了", "Finished"))
            case .reading:
                ProgressLine(value: item.front.progress, desk: desk).frame(width: 36)
                Text("\(Int(item.front.progress * 100))%")
            }
        }
    }
}

/// How far a book has been read.
struct ProgressLine: View {
    let value: Double
    let desk: DeskStyle
    var height: CGFloat = 3
    var track: Color?

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(track ?? desk.ink.opacity(0.20))
                Capsule().fill(desk.accent).frame(width: max(height, g.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
