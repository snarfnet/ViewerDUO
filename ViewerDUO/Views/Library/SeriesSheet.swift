import SwiftUI

/// The volumes of a series, with the one to read next in front.
struct SeriesSheet: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let item: ShelfItem
    let act: (ShelfAction) -> Void

    private var books: [Book] { item.books.compactMap { library.book(withID: $0.id) } }

    var body: some View {
        let desk = settings.desk
        let next = ShelfItem(id: item.id, title: item.title, books: books)
        NavigationStack {
            ScrollView {
                if !books.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 130), spacing: 18)], spacing: 22) {
                        ForEach(books) { book in volume(book, isNext: book.id == next.front.id, desk) }
                    }
                    .padding(20)
                }
            }
            .background { DeskBackground(desk: desk) }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } } }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .presentationDetents([.medium, .large])
        .onChange(of: books.count) { _, n in if n == 0 { dismiss() } }
    }

    private func volume(_ book: Book, isNext: Bool, _ desk: DeskStyle) -> some View {
        Button { act(.open(book, slot: item.id)) } label: {
            VStack(spacing: 7) {
                CoverLoader(book: book, version: library.coverVersion) { image in
                    let rtl = book.opensRight(settings), size = coverSize(image, in: CGSize(width: 92, height: 132))
                    BookFace(book: book, image: image, rtl: rtl, size: size)
                        .overlay(alignment: rtl ? .bottomLeading : .bottomTrailing) {
                            if book.shelf == .finished { FinishedSeal(size: 24).padding(6) }
                        }
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(desk.accent, lineWidth: isNext ? 2.5 : 0).padding(-4))
                        .shadow(color: .black.opacity(0.4), radius: 5, x: rtl ? -2 : 2, y: 3)
                }
                .frame(height: 134, alignment: .bottom)
                Text(SeriesName.parse(book.title).map { L10n.t("\($0.mark)巻", "Vol. \($0.volume)") } ?? book.title)
                    .font(DuoFont.title(13)).foregroundStyle(desk.ink).lineLimit(1)
                Group {
                    switch book.shelf {
                    case .unread: Text(isNext ? L10n.t("つぎに読む", "Read next") : L10n.t("未読", "Unread"))
                    case .finished: Text(L10n.t("読了", "Finished"))
                    case .reading: Text("\(Int(book.progress * 100))%")
                    }
                }
                .font(DuoFont.caption(11)).monospacedDigit().foregroundStyle(desk.ink.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle(scale: 0.96))
        .contextMenu { BookMenu(book: book, act: act) }
        .accessibilityElement(children: .combine)
    }
}
