import SwiftUI

/// Two open books that turn their pages together: an original and its translation, two editions, a score and its notes.
final class PageLink: ObservableObject {
    @Published var on = false
    private let books = NSHashTable<CurlController>.weakObjects()

    func join(_ book: CurlController) {
        books.add(book)
        book.onMoved = { [weak self, weak book] move in
            guard let self, self.on else { return }
            for other in self.books.allObjects where other !== book { other.follow(move) }
        }
    }
}

/// Each pane owns a separate reader and controller, so the books keep separate positions.
struct ComparisonView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var settings: DuoSettings
    let onClose: () -> Void
    @State private var first: Book?
    @State private var second: Book?
    @StateObject private var link = PageLink()

    var body: some View {
        Group {
            if let first, let second {
                GeometryReader { geometry in
                    Group {
                        if geometry.size.width >= 700 {
                            HStack(spacing: 0) { pane(first); seam.frame(width: 1); pane(second) }
                        } else {
                            VStack(spacing: 0) { pane(first); seam.frame(height: 1); pane(second) }
                        }
                    }
                    // Each book keeps to its half; the desk goes on under the clock and to the edges of the glass.
                    .background { DeskBackground(desk: settings.desk) }
                }
            } else {
                NavigationStack {
                    List(library.sorted(by: settings.sortOrder)) { book in
                        Button {
                            if first == nil { first = book }
                            else if first?.id != book.id { second = book }
                        } label: {
                            HStack(spacing: 14) {
                                CoverImage(book: book, version: library.coverVersion)
                                    .frame(width: 36, height: 51)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(book.title).font(DuoFont.title(15)).lineLimit(2)
                                    if !book.author.isEmpty { Text(book.author).font(DuoFont.caption(12)).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if first?.id == book.id { Image(systemName: "checkmark").foregroundStyle(settings.desk.accent) }
                            }
                            .contentShape(Rectangle())
                        }
                        .foregroundStyle(Color.primary)
                        .disabled(first?.id == book.id)
                        .listRowBackground(settings.desk.row)
                    }
                    .onDesk(settings.desk)
                    .navigationTitle(first == nil ? L10n.t("１冊目を選ぶ", "Choose the first book") : L10n.t("２冊目を選ぶ", "Choose the second book"))
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button(L10n.cancel) { onClose() }
                        }
                    }
                }
            }
        }
        .onAppear {
            if ScreenshotMode.target == "comparison", library.books.count >= 2 {
                first = library.books[0]
                second = library.books[1]
                link.on = true
            }
        }
    }

    /// The line between the two books.
    private var seam: some View {
        Color.black.opacity(settings.desk.isDark ? 0.55 : 0.28)
    }

    private func pane(_ book: Book) -> some View {
        ReaderView(book: book, comparisonMode: true, link: link, onClose: onClose)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
    }
}
