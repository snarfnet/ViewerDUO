import SwiftUI

enum ContentsTab: String, CaseIterable, Identifiable {
    case chapters, pages, bookmarks, marks
    var id: String { rawValue }

    var name: String {
        switch self {
        case .chapters: return L10n.chapters
        case .pages: return L10n.t("ページ", "Pages")
        case .bookmarks: return L10n.bookmarks
        case .marks: return L10n.t("マーカー", "Marks")
        }
    }
}

/// Every way into another part of the book: chapters, all pages at a glance, bookmarks and marked passages.
struct ContentsSheet: View {
    @EnvironmentObject var settings: DuoSettings
    @EnvironmentObject var library: Library
    @Environment(\.dismiss) private var dismiss
    let book: Book
    @ObservedObject var controller: CurlController
    let rtl: Bool
    @State var tab: ContentsTab
    let onSelect: (_ page: Int, _ offset: Int?) -> Void
    @State private var editingBookmark: Bookmark?

    private var liveBook: Book { library.book(withID: book.id) ?? book }
    private var isReflowable: Bool { book.format.isReflowable }

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    ForEach(ContentsTab.allCases) { t in Text(t.name).tag(t) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                switch tab {
                case .chapters: chapterList(desk)
                case .pages: pageGrid(desk)
                case .bookmarks: bookmarkList(desk)
                case .marks: markList(desk)
                }
            }
            .onDesk(desk)
            .navigationTitle(liveBook.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if tab == .marks, !(liveBook.highlights ?? []).isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        ShareLink(item: MarksText.make(for: liveBook)) { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel(L10n.t("マーカーを書き出す", "Export marks"))
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } }
            }
            .sheet(item: $editingBookmark) { bookmark in
                BookmarkNoteSheet(bookmark: bookmark) { note in
                    library.setBookmarkNote(book, id: bookmark.id, note: note)
                }
            }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
    }

    // MARK: - Chapters

    private var activeChapter: Chapter? { controller.chapters.last { $0.page <= controller.page } }

    @ViewBuilder
    private func chapterList(_ desk: DeskStyle) -> some View {
        if controller.chapters.isEmpty {
            emptyState(L10n.noChapters, symbol: "list.bullet")
        } else {
            let active = activeChapter?.id
            ScrollViewReader { proxy in
                List {
                    ForEach(controller.chapters) { ch in
                        Button { onSelect(ch.page, ch.offset) } label: {
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(ch.id == active ? desk.accent : .clear)
                                    .frame(width: 3, height: 20)
                                Text(ch.title)
                                    .font(DuoFont.title(ch.depth == 0 ? 15 : 14))
                                    .padding(.leading, CGFloat(ch.depth) * 16)
                                    .lineLimit(2)
                                Spacer()
                                Text("\(ch.page + 1)").font(DuoFont.caption(13)).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .foregroundStyle(ch.id == active ? desk.accent : Color.primary)
                        }
                        .id(ch.id)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .onAppear { if let active { proxy.scrollTo(active, anchor: .center) } }
            }
        }
    }

    // MARK: - Pages

    private func pageGrid(_ desk: DeskStyle) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88, maximum: 130), spacing: 14)], spacing: 16) {
                    ForEach(0..<max(1, controller.pageCount), id: \.self) { p in
                        Button { onSelect(p, nil) } label: { pageCell(p, desk: desk) }
                            .buttonStyle(PressableStyle(scale: 0.95))
                            .id(p)
                    }
                }
                // Pages of a right-to-left book run from the right here too.
                .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .onAppear { proxy.scrollTo(controller.page, anchor: .center) }
        }
    }

    private func pageCell(_ p: Int, desk: DeskStyle) -> some View {
        let open = controller.visiblePages.contains(p)
        return VStack(spacing: 5) {
            PageThumb(store: controller.thumbs, page: p, paper: settings.paper.color)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(open ? desk.accent : Color.primary.opacity(0.12), lineWidth: open ? 3 : 0.6))
                .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
            Text("\(p + 1)")
                .font(DuoFont.caption(11)).monospacedDigit()
                .foregroundStyle(open ? desk.accent : Color.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(L10n.page) \(p + 1)")
    }

    // MARK: - Bookmarks

    @ViewBuilder
    private func bookmarkList(_ desk: DeskStyle) -> some View {
        if liveBook.bookmarks.isEmpty {
            emptyState(L10n.noBookmarks, symbol: "bookmark")
        } else {
            List {
                ForEach(liveBook.bookmarks) { bm in
                    HStack {
                        Button { onSelect(bm.page, isReflowable ? bm.offset : nil) } label: { bookmarkRow(bm) }
                            .buttonStyle(.borderless)
                        Button { editingBookmark = bm } label: { Image(systemName: "square.and.pencil") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(L10n.t("しおりのメモを編集", "Edit bookmark note"))
                    }
                    .listRowBackground(Color.clear)
                }
                .onDelete { idx in
                    // Take the ids first: liveBook shrinks after each removal, so later indices would point
                    // at the wrong bookmark or past the end.
                    let marks = liveBook.bookmarks
                    let ids = idx.compactMap { $0 < marks.count ? marks[$0].id : nil }
                    for id in ids { library.removeBookmark(book, id: id) }
                }
            }
            .listStyle(.plain)
        }
    }

    private func bookmarkRow(_ bm: Bookmark) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "bookmark.fill").foregroundStyle(Color(red: 0.72, green: 0.16, blue: 0.17))
            VStack(alignment: .leading, spacing: 2) {
                Text(bm.label).lineLimit(1)
                if let note = bm.note, !note.isEmpty {
                    Text(note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(bm.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !isReflowable { Text("\(bm.page + 1)").foregroundStyle(.secondary).monospacedDigit() }
        }
        .foregroundStyle(Color.primary)
        .contentShape(Rectangle())
    }

    // MARK: - Marked passages

    @ViewBuilder
    private func markList(_ desk: DeskStyle) -> some View {
        let marks = liveBook.highlights ?? []
        if marks.isEmpty {
            emptyState(L10n.t("文字を長押しして、マーカーを引けます", "Touch and hold words to mark them"), symbol: "highlighter")
        } else {
            List {
                ForEach(marks) { m in
                    Button { onSelect(m.page, isReflowable ? m.offset : nil) } label: { MarkRow(mark: m) }
                        .contextMenu {
                            Button { UIPasteboard.general.string = m.quote } label: { Label(L10n.t("コピー", "Copy"), systemImage: "doc.on.doc") }
                            Button(role: .destructive) { library.removeHighlight(book, id: m.id) } label: { Label(L10n.delete, systemImage: "trash") }
                        }
                        .listRowBackground(Color.clear)
                }
                .onDelete { idx in
                    let ids = idx.compactMap { $0 < marks.count ? marks[$0].id : nil }
                    for id in ids { library.removeHighlight(book, id: id) }
                }
            }
            .listStyle(.plain)
        }
    }

    private func emptyState(_ text: String, symbol: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(.secondary)
            Text(text).font(DuoFont.body(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A marked passage as it is listed, with its colour down the side.
struct MarkRow: View {
    let mark: Highlight
    var bookTitle: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(mark.ink.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 5) {
                Text(mark.quote).font(DuoFont.passage(14)).lineSpacing(3).lineLimit(4).foregroundStyle(Color.primary)
                if let note = mark.note, !note.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Image(systemName: "pencil")
                        Text(note).lineLimit(3)
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 6) {
                    if let bookTitle { Text(bookTitle).lineLimit(1); Text("·") }
                    Text(mark.createdAt.formatted(date: .abbreviated, time: .omitted))
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Marked passages as plain text for another app.
enum MarksText {
    static func make(for book: Book) -> String {
        var out = book.title
        if !book.author.isEmpty { out += L10n.t("（\(book.author)）", " (\(book.author))") }
        out += "\n"
        for m in book.highlights ?? [] {
            out += "\n> " + m.quote.replacingOccurrences(of: "\n", with: "\n> ") + "\n"
            if let note = m.note, !note.isEmpty { out += note + "\n" }
        }
        return out
    }
}

private struct BookmarkNoteSheet: View {
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let bookmark: Bookmark
    let onSave: (String) -> Void
    @State private var note = ""

    var body: some View {
        NavigationStack {
            TextEditor(text: $note)
                .font(DuoFont.body(16))
                .padding()
                .onDesk(settings.desk)
                .navigationTitle(L10n.t("しおりのメモ", "Bookmark note"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L10n.cancel) { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.done) { onSave(note); dismiss() }
                    }
                }
                .onAppear { note = bookmark.note ?? "" }
                .onChange(of: note) { _, newValue in
                    if newValue.count > 2000 { note = String(newValue.prefix(2000)) }
                }
        }
    }
}
