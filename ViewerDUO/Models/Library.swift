import Foundation
import PDFKit
import UIKit
import UniformTypeIdentifiers

@MainActor
final class Library: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published var coverVersion = 0

    nonisolated static let booksDir: URL = {
        let d = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Books", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    nonisolated static let cacheRoot: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Extracted", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// Covers used to live in Caches; iOS purges that, and rebuilding them meant unpacking every comic again.
    /// They now sit in Application Support (excluded from backup) and the old folder is moved over once.
    nonisolated static let coversDir: URL = {
        let fm = FileManager.default
        var d = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Covers", isDirectory: true)
        if !fm.fileExists(atPath: d.path) {
            try? fm.createDirectory(at: d.deletingLastPathComponent(), withIntermediateDirectories: true)
            let old = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Covers", isDirectory: true)
            if (try? fm.moveItem(at: old, to: d)) == nil {
                try? fm.createDirectory(at: d, withIntermediateDirectories: true)
            }
        }
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? d.setResourceValues(rv)
        return d
    }()

    nonisolated static func cacheDir(for id: UUID) -> URL {
        cacheRoot.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    nonisolated static func coverURL(for id: UUID) -> URL {
        coversDir.appendingPathComponent(id.uuidString + ".jpg")
    }

    private var indexURL: URL { Self.booksDir.appendingPathComponent("library.json") }

    init() {
        load()
        loadLog()
        if ScreenshotMode.isActive {
            seedDemo()
        } else if !UserDefaults.standard.bool(forKey: "seededSample") {
            UserDefaults.standard.set(true, forKey: "seededSample")
            if books.isEmpty { seedSamples() }
        }
        if !ScreenshotMode.isActive { restoreMissingCovers() }
    }

    func load() {
        guard let data = try? Data(contentsOf: indexURL) else { return }
        // Decode book by book: one unreadable entry must not empty the whole shelf, because the next save
        // would then overwrite library.json and every bookmark and reading position would be gone.
        if let list = try? JSONDecoder().decode([LossyBook].self, from: data) {
            books = list.compactMap(\.book)
            if books.count < list.count { backUpIndex(data) }
        } else {
            backUpIndex(data)
        }
    }

    /// Keeps a copy of an index that could not be read in full, so nothing is lost for good.
    private func backUpIndex(_ data: Data) {
        let name = "library-backup-\(Int(Date().timeIntervalSince1970)).json"
        try? data.write(to: Self.booksDir.appendingPathComponent(name), options: .atomic)
    }

    private struct LossyBook: Decodable {
        let book: Book?
        init(from decoder: Decoder) throws { book = try? Book(from: decoder) }
    }

    // MARK: - Saving

    private let disk = DispatchQueue(label: "duo.library.save", qos: .utility)
    private var pendingSave: DispatchWorkItem?

    /// Writes the library shortly, off the main thread. Every page turn asks for this, and encoding a large library
    /// each time was a hitch in the middle of the turn.
    private func save() {
        pendingSave?.cancel()
        let books = books, log = log, index = indexURL, journal = logURL
        let work = DispatchWorkItem { Self.write(books, log, index: index, journal: journal) }
        pendingSave = work
        disk.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    /// Writes what is still waiting, before the app can be closed.
    func flush() {
        guard let work = pendingSave, !work.isCancelled else { return }
        work.cancel()
        pendingSave = nil
        let books = books, log = log, index = indexURL, journal = logURL
        disk.sync { Self.write(books, log, index: index, journal: journal) }
    }

    nonisolated private static func write(_ books: [Book], _ log: ReadingLog, index: URL, journal: URL) {
        if let data = try? JSONEncoder().encode(books) { try? data.write(to: index, options: .atomic) }
        if let data = try? JSONEncoder().encode(log) { try? data.write(to: journal, options: .atomic) }
    }

    // MARK: - Reading journal

    @Published private(set) var log = ReadingLog()
    private var logURL: URL { Self.booksDir.appendingPathComponent("reading-log.json") }

    private func loadLog() {
        guard let data = try? Data(contentsOf: logURL) else { return }
        if let l = try? JSONDecoder().decode(ReadingLog.self, from: data) { log = l }
    }

    /// One page turned while reading on: counts for the journal and for the reading speed.
    func recordTurn(_ book: Book, seconds: Double, share: Double, pages: Int) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].recordPace(seconds: seconds, share: share)
        log.add(seconds: 0, pages: pages, book: book.id)
        save()
    }

    func fileURL(for book: Book) -> URL { Self.booksDir.appendingPathComponent(book.fileName) }

    func toggleFavorite(_ book: Book) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index].favorite = !(books[index].favorite ?? false)
        save()
    }

    func setLayoutOverride(_ book: Book, _ layout: LayoutMode?) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index].layoutOverride = layout?.rawValue
        save()
    }

    func setTrimMargins(_ book: Book, _ enabled: Bool) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index].trimMargins = enabled
        save()
    }

    /// Spreads became two pages each, or one again: every page kept for the book moves with them.
    func setDivided(_ book: Book, _ on: Bool, moving page: (Int) -> Int = { $0 }) {
        guard let index = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[index].divideSpreads = on
        books[index].lastPage = page(books[index].lastPage)
        for i in books[index].bookmarks.indices {
            let moved = page(books[index].bookmarks[i].page)
            books[index].bookmarks[i].page = moved
            books[index].bookmarks[i].offset = moved
        }
        save()
    }

    func sorted(by order: String) -> [Book] {
        switch order {
        case "title": return books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case "added": return books.sorted { $0.addedAt > $1.addedAt }
        case "author":
            // Books without an author come last instead of first.
            return books.sorted { a, b in
                if a.author.isEmpty != b.author.isEmpty { return b.author.isEmpty }
                let c = a.author.localizedStandardCompare(b.author)
                return c == .orderedSame ? a.title.localizedStandardCompare(b.title) == .orderedAscending : c == .orderedAscending
            }
        default: return books.sorted { ($0.lastOpened ?? $0.addedAt) > ($1.lastOpened ?? $1.addedAt) }
        }
    }

    var mostRecent: Book? {
        books.filter { $0.lastOpened != nil }.max { ($0.lastOpened ?? .distantPast) < ($1.lastOpened ?? .distantPast) }
    }

    /// True while files are being copied in; the library shows a progress card.
    @Published private(set) var importing = false
    /// Imports can overlap (picker plus "Open in"); the card stays up until the last one ends.
    private var activeImports = 0 { didSet { importing = activeImports > 0 } }
    /// Set when a file handed over from another app could not be imported, so the library can say so.
    @Published var externalImportFailed = false
    /// A book the app was asked to open from outside (share sheet / Files "Open in").
    @Published var pendingOpen: Book?

    /// Imports files and folders off the main thread. Several image files picked together become one book.
    @discardableResult
    func importFiles(_ urls: [URL]) async -> (books: [Book], failed: Int) {
        guard !urls.isEmpty else { return ([], 0) }
        activeImports += 1
        defer { activeImports -= 1 }
        let result = await Task.detached(priority: .userInitiated) { () -> ([Book], Int) in
            var made: [Book] = []
            var failed = 0
            var loose: [URL] = []
            for u in urls {
                if Library.isDirectory(u) {
                    if let b = Library.importImageFolder(u) { made.append(b) } else { failed += 1 }
                } else if ArchiveExtractor.imageExtensions.contains(u.pathExtension.lowercased()) {
                    loose.append(u)
                } else if let b = Library.importDocument(u) {
                    made.append(b)
                } else {
                    failed += 1
                }
            }
            if !loose.isEmpty {
                if let b = Library.importImageFiles(loose) { made.append(b) } else { failed += 1 }
            }
            return (made, failed)
        }.value
        for b in result.0 {
            books.insert(b, at: 0)
            CoverStore.shared.generate(for: b, fileURL: fileURL(for: b)) { [weak self] in self?.coverVersion += 1 }
        }
        if !result.0.isEmpty { save() }
        return (result.0, result.1)
    }

    /// Files dragged in from another app. Returns how many could not be taken.
    func importDropped(_ providers: [NSItemProvider], types: [UTType]) async -> Int {
        var files: [URL] = []
        for p in providers {
            if let f = await Self.receive(p, types: types) { files.append(f) }
        }
        let failed = await importFiles(files).failed
        for f in files { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        return failed + providers.count - files.count
    }

    /// The file behind a dragged item, copied into a folder of its own because the original goes away again.
    nonisolated private static func receive(_ provider: NSItemProvider, types: [UTType]) async -> URL? {
        guard let id = provider.registeredTypeIdentifiers.first(where: { id in
            UTType(id).map { t in types.contains { t.conforms(to: $0) } } ?? false
        }) else { return nil }
        let name = provider.suggestedName
        return await withCheckedContinuation { done in
            _ = provider.loadFileRepresentation(forTypeIdentifier: id) { url, _ in
                guard let url else { return done.resume(returning: nil) }
                let dir = FileManager.default.temporaryDirectory.appendingPathComponent("drop-" + UUID().uuidString, isDirectory: true)
                // The system may hand over a file with a made-up name; the one shown in the other app is better.
                var file = url.lastPathComponent
                if let name, !name.isEmpty { file = (name as NSString).pathExtension.isEmpty ? name + "." + url.pathExtension : name }
                let copy = dir.appendingPathComponent(file.replacingOccurrences(of: "/", with: "-"))
                let ok = (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil
                    && (try? FileManager.default.copyItem(at: url, to: copy)) != nil
                done.resume(returning: ok ? copy : nil)
            }
        }
    }

    /// Opened from another app: import, then open the book straight away.
    @discardableResult
    func importAndOpen(_ url: URL) async -> Bool {
        let r = await importFiles([url])
        if let b = r.books.first { pendingOpen = b } else { externalImportFailed = true }
        return r.failed == 0
    }

    nonisolated private static func isDirectory(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? url.hasDirectoryPath
    }

    /// Copies a file that may still live only in iCloud; the coordinator downloads it first.
    nonisolated private static func coordinatedCopy(_ src: URL, to dst: URL) -> Bool {
        let scoped = src.startAccessingSecurityScopedResource()
        defer { if scoped { src.stopAccessingSecurityScopedResource() } }
        var ok = false
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: src, options: [.withoutChanges], error: &err) { readURL in
            try? FileManager.default.removeItem(at: dst)
            ok = (try? FileManager.default.copyItem(at: readURL, to: dst)) != nil
        }
        // Files handed over through "Open in" sit in Documents/Inbox; tidy them once copied.
        if ok, src.path.contains("/Documents/Inbox/") { try? FileManager.default.removeItem(at: src) }
        return ok
    }

    nonisolated private static func importDocument(_ src: URL) -> Book? {
        guard let format = BookFormat.from(ext: src.pathExtension) else { return nil }
        let id = UUID()
        let fileName = id.uuidString + "." + src.pathExtension.lowercased()
        let dst = booksDir.appendingPathComponent(fileName)
        guard coordinatedCopy(src, to: dst) else { return nil }
        var title = src.deletingPathExtension().lastPathComponent
        var author = ""
        var pageCount = 0
        var rtl: Bool?
        func fail() -> Book? {
            try? FileManager.default.removeItem(at: dst)
            try? FileManager.default.removeItem(at: cacheDir(for: id))
            return nil
        }
        switch format {
        case .pdf:
            guard let doc = PDFDocument(url: dst), doc.pageCount > 0 else { return fail() }
            pageCount = doc.pageCount
            if let t = doc.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String,
               !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                title = t
            }
            if let a = doc.documentAttributes?[PDFDocumentAttribute.authorAttribute] as? String {
                author = a.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case .epub:
            guard let pkg = try? EPUBParser.open(fileURL: dst, bookID: id) else { return fail() }
            pageCount = pkg.imagePages?.count ?? pkg.spine.count
            if let t = pkg.title, !t.isEmpty { title = t }
            if let a = pkg.author { author = a }
            if pkg.rightToLeft { rtl = true }
        case .zip, .rar:
            guard let pages = try? ArchiveExtractor.imagePages(fileURL: dst, format: format, bookID: id) else { return fail() }
            pageCount = pages.count
        case .txt, .images:
            break
        }
        return Book(id: id, title: title, author: author, fileName: fileName, format: format, addedAt: Date(),
                    pageCount: pageCount, rightToLeft: rtl)
    }

    /// A picked folder of numbered images becomes one book (sub-folders included, natural order).
    nonisolated private static func importImageFolder(_ src: URL) -> Book? {
        let scoped = src.startAccessingSecurityScopedResource()
        defer { if scoped { src.stopAccessingSecurityScopedResource() } }
        var book: Book?
        var err: NSError?
        NSFileCoordinator().coordinate(readingItemAt: src, options: [.withoutChanges], error: &err) { dir in
            book = makeImageBook(from: ArchiveExtractor.listImages(in: dir), title: src.lastPathComponent, coordinated: true)
        }
        return book
    }

    nonisolated private static func importImageFiles(_ files: [URL]) -> Book? {
        let sorted = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let parent = sorted.first?.deletingLastPathComponent().lastPathComponent ?? ""
        let generic: Set<String> = ["", "tmp", "Inbox", "Downloads", "Documents", "Pictures"]
        let title = generic.contains(parent) || parent.hasPrefix("com.") || parent.hasPrefix("drop-") || parent.contains("-Inbox")
            ? (sorted.first?.deletingPathExtension().lastPathComponent ?? L10n.imageBook) : parent
        return makeImageBook(from: sorted, title: title, coordinated: false)
    }

    nonisolated private static func makeImageBook(from files: [URL], title: String, coordinated: Bool) -> Book? {
        guard !files.isEmpty else { return nil }
        let id = UUID()
        let dir = booksDir.appendingPathComponent(id.uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Zero-padded names keep the picked order no matter how the originals were numbered.
        var n = 0
        for f in files {
            let dst = dir.appendingPathComponent(String(format: "%05d.", n + 1) + f.pathExtension.lowercased())
            let ok = coordinated ? (try? FileManager.default.copyItem(at: f, to: dst)) != nil : coordinatedCopy(f, to: dst)
            if ok { n += 1 }
        }
        guard n > 0 else {
            try? FileManager.default.removeItem(at: dir)
            return nil
        }
        return Book(id: id, title: title, author: "", fileName: id.uuidString, format: .images, addedAt: Date(), pageCount: n)
    }

    /// Rebuilds covers that went missing, and binds text books again when our own covers have changed.
    private func restoreMissingCovers() {
        let renew = UserDefaults.standard.integer(forKey: "coverEdition") < CoverStore.edition
        UserDefaults.standard.set(CoverStore.edition, forKey: "coverEdition")
        for b in books where (renew && (b.format.isReflowable || !b.wearsPicture)) || !FileManager.default.fileExists(atPath: Self.coverURL(for: b.id).path) {
            CoverStore.shared.generate(for: b, fileURL: fileURL(for: b)) { [weak self] in self?.coverVersion += 1 }
        }
    }

    func delete(_ book: Book) {
        // A book that has no file of its own must not take the folder of all the others with it: without a name,
        // its address is the folder.
        if !book.fileName.isEmpty { try? FileManager.default.removeItem(at: fileURL(for: book)) }
        try? FileManager.default.removeItem(at: Self.cacheDir(for: book.id))
        try? FileManager.default.removeItem(at: Self.coverURL(for: book.id))
        CoverStore.shared.forget(book.id)
        books.removeAll { $0.id == book.id }
        save()
    }

    func rename(_ book: Book, title: String, author: String) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        books[i].title = t
        books[i].author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
        if book.format.isReflowable || !books[i].wearsPicture {
            CoverStore.shared.generate(for: books[i], fileURL: fileURL(for: book)) { [weak self] in self?.coverVersion += 1 }
        }
    }

    /// Gives a book another cover, or back the one it came with; `picture` is what it looks like, if that is known.
    func dress(_ book: Book, _ dress: Dress?, picture: UIImage?) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].dress = dress
        save()
        if let picture {
            CoverStore.shared.put(picture, on: book.id)
            coverVersion += 1
            return
        }
        // Nobody should take the old one for the new one while that is being made.
        try? FileManager.default.removeItem(at: Self.coverURL(for: book.id))
        CoverStore.shared.forget(book.id)
        CoverStore.shared.generate(for: books[i], fileURL: fileURL(for: book)) { [weak self] in self?.coverVersion += 1 }
    }

    func markOpened(_ book: Book) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].lastOpened = Date()
        save()
    }

    /// `lastVisible` is the last page on screen; in a spread it is ahead of `page` and may be the end of the book.
    /// Whoever only leapt to the end to have a look has not finished the book.
    func update(_ book: Book, page: Int, offset: Int, pageCount: Int? = nil, readingSeconds: Double = 0, lastVisible: Int? = nil, leapt: Bool = false) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        if readingSeconds > 0 {
            books[i].readingSeconds += readingSeconds
            log.add(seconds: readingSeconds, pages: 0, book: book.id)
        }
        books[i].lastPage = page
        books[i].lastOffset = offset
        if let pc = pageCount, pc > 0 { books[i].pageCount = pc }
        if !leapt, books[i].finishedAt == nil, let pc = pageCount, pc > 2, lastVisible ?? page >= pc - 1 { books[i].finishedAt = Date() }
        save()
    }

    func addReadingTime(_ book: Book, seconds: Double) {
        guard seconds > 0, let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].readingSeconds += seconds
        log.add(seconds: seconds, pages: 0, book: book.id)
        save()
    }

    /// Moves a book between the shelves by hand.
    func setFinished(_ book: Book, _ finished: Bool) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].finishedAt = finished ? Date() : nil
        // A book read to its last page would otherwise go straight back to the finished shelf.
        if !finished, books[i].shelf == .finished {
            books[i].lastPage = 0
            books[i].lastOffset = 0
        }
        save()
    }

    // MARK: - Marked passages

    /// Draws a mark and returns the one that now covers those words, which may be an older one.
    @discardableResult
    func addHighlight(_ book: Book, _ mark: Highlight) -> UUID? {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return nil }
        let r = Highlight.painting(mark, over: books[i].highlights ?? [], byPage: !book.format.isReflowable)
        books[i].highlights = r.marks
        save()
        return r.id
    }

    func changeHighlight(_ book: Book, id: UUID, _ change: (inout Highlight) -> Void) {
        guard let i = books.firstIndex(where: { $0.id == book.id }),
              let j = books[i].highlights?.firstIndex(where: { $0.id == id }) else { return }
        change(&books[i].highlights![j])
        save()
    }

    func removeHighlight(_ book: Book, id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].highlights?.removeAll { $0.id == id }
        save()
    }

    func setOverrides(_ book: Book, rightToLeft: Bool?, verticalText: Bool?) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].rightToLeft = rightToLeft
        books[i].verticalText = verticalText
        save()
    }

    func setTurnStyle(_ book: Book, _ style: String?) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].turnStyle = style
        save()
    }

    func toggleBookmark(_ book: Book, page: Int, offset: Int, label: String) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        if let idx = books[i].bookmarks.firstIndex(where: { book.format.isReflowable ? $0.offset == offset : $0.page == page }) {
            books[i].bookmarks.remove(at: idx)
        } else {
            books[i].bookmarks.append(Bookmark(id: UUID(), page: page, offset: offset, label: label, createdAt: Date()))
            books[i].bookmarks.sort { $0.offset != $1.offset ? $0.offset < $1.offset : $0.page < $1.page }
        }
        save()
    }

    func removeBookmark(_ book: Book, id: UUID) {
        guard let i = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[i].bookmarks.removeAll { $0.id == id }
        save()
    }

    func setBookmarkNote(_ book: Book, id: UUID, note: String) {
        guard let i = books.firstIndex(where: { $0.id == book.id }),
              let j = books[i].bookmarks.firstIndex(where: { $0.id == id }) else { return }
        books[i].bookmarks[j].note = String(note.prefix(2000))
        save()
    }

    func book(withID id: UUID) -> Book? { books.first { $0.id == id } }

    // MARK: - Classics

    func book(of work: Classic) -> Book? { books.first { $0.origin == work.id } }

    /// Puts a work that has been fetched on the shelf.
    func shelve(_ work: Classic, _ file: ClassicFetcher.File) async -> Book? {
        if let b = book(of: work) { return b }
        if file.ext != "txt" {
            // The same way in as for a file from outside; it knows its title and brings its own cover.
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("classic-" + UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            let url = dir.appendingPathComponent("book." + file.ext)
            guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil,
                  (try? file.data.write(to: url)) != nil, let made = await importFiles([url]).books.first,
                  let i = books.firstIndex(where: { $0.id == made.id }) else { return nil }
            books[i].title = work.title
            books[i].author = work.author
            books[i].origin = work.id
            save()
            return books[i]
        }
        let id = UUID(), name = id.uuidString + ".txt", url = Self.booksDir.appendingPathComponent(name)
        guard (try? file.data.write(to: url, options: .atomic)) != nil else { return nil }
        // Set the way it was printed: down the page, bound on the right.
        var book = Book(id: id, title: work.name, author: work.author, fileName: name, format: .txt, addedAt: Date(), rightToLeft: true, verticalText: true)
        book.origin = work.id
        books.insert(book, at: 0)
        save()
        CoverStore.shared.generate(for: book, fileURL: url) { [weak self] in self?.coverVersion += 1 }
        return book
    }

    // MARK: - Sample / demo

    /// Books that come with the app.
    private enum Sample {
        case guide, story

        var file: String { self == .guide ? L10n.t("sample_ja", "sample_en") : L10n.t("restaurant_ja", "giant_en") }
        var title: String {
            self == .guide ? L10n.t("Viewer DUO の使い方", "How to use Viewer DUO") : L10n.t("注文の多い料理店", "The Selfish Giant")
        }
        var author: String { self == .guide ? L10n.sample : L10n.t("宮沢賢治", "Oscar Wilde") }
    }

    /// A guide to the app and, so that the shelf does not start with a manual alone, a story out of copyright.
    private func seedSamples() {
        seed(.guide)
        seed(.story)
    }

    /// Puts a sample on the shelf, under another title if one is given.
    @discardableResult
    private func seed(_ sample: Sample, title: String? = nil, author: String? = nil) -> Int? {
        guard let src = Bundle.main.url(forResource: sample.file, withExtension: "txt") else { return nil }
        let id = UUID()
        let fileName = id.uuidString + ".txt"
        let dst = Self.booksDir.appendingPathComponent(fileName)
        try? FileManager.default.copyItem(at: src, to: dst)
        var book = Book(id: id, title: title ?? sample.title, author: author ?? sample.author, fileName: fileName, format: .txt, addedAt: Date())
        if L10n.isJa, sample == .story {
            // Set the way it was printed: down the page, bound on the right.
            book.verticalText = true
            book.rightToLeft = true
            if title == nil { book.origin = "aozora:43754" }
        }
        books.append(book)
        save()
        CoverStore.shared.generate(for: book, fileURL: dst) { [weak self] in self?.coverVersion += 1 }
        return books.count - 1
    }

    /// The book a screenshot opens.
    func demoBook(for target: String) -> Book? {
        switch target {
        case "slide", "spread", "pictures": return books.first { $0.format == .images }
        case "pdf": return books.first { $0.format == .pdf }
        case "reader", "riffle", "chapters", "pages", "look", "listen", "guide", "scrub", "hand": return books.first { $0.title == Sample.guide.title }
        default: return books.first { $0.title == Sample.story.title }
        }
    }

    /// A library that has been lived in, for screenshots.
    private func seedDemo() {
        for b in books { delete(b) }
        log = ReadingLog()
        let day: Double = 86_400
        func put(_ sample: Sample, _ title: String? = nil, _ author: String? = nil, page: Int, days: Double, finished: Bool = false, hours: Double = 0.6) -> UUID? {
            guard let i = seed(sample, title: title, author: author) else { return nil }
            books[i].pageCount = 42
            books[i].lastPage = page
            books[i].readingSeconds = hours * 3600
            books[i].paceSeconds = hours * 3600
            books[i].paceProgress = max(0.02, Double(page) / 41)
            if page > 0 || finished { books[i].lastOpened = Date().addingTimeInterval(-days * day) }
            if finished { books[i].finishedAt = books[i].lastOpened }
            return books[i].id
        }
        var ids: [UUID?] = []
        ids.append(put(.story, page: 15, days: 0, hours: 0.9))
        ids.append(put(.guide, page: 0, days: 0.3))
        if L10n.isJa {
            ids.append(put(.guide, "吾輩は猫である 上", "夏目漱石", page: 41, days: 12, finished: true, hours: 4))
            ids.append(put(.guide, "吾輩は猫である 中", "夏目漱石", page: 24, days: 1, hours: 2.2))
            ids.append(put(.guide, "吾輩は猫である 下", "夏目漱石", page: 0, days: 0))
            ids.append(put(.guide, "銀河鉄道の夜", "宮沢賢治", page: 41, days: 3, finished: true, hours: 2.4))
            ids.append(put(.guide, "走れメロス", "太宰治", page: 41, days: 6, finished: true, hours: 0.5))
            ids.append(put(.guide, "羅生門", "芥川龍之介", page: 0, days: 0))
            ids.append(put(.guide, "こころ", "夏目漱石", page: 9, days: 4, hours: 1.1))
            ids.append(put(.guide, "蜘蛛の糸", "芥川龍之介", page: 0, days: 0))
            ids.append(put(.guide, "人間失格", "太宰治", page: 41, days: 20, finished: true, hours: 3))
        } else {
            ids.append(put(.guide, "Sherlock Holmes Vol. 1", "Arthur Conan Doyle", page: 41, days: 12, finished: true, hours: 4))
            ids.append(put(.guide, "Sherlock Holmes Vol. 2", "Arthur Conan Doyle", page: 24, days: 1, hours: 2.2))
            ids.append(put(.guide, "Sherlock Holmes Vol. 3", "Arthur Conan Doyle", page: 0, days: 0))
            ids.append(put(.guide, "Moby-Dick", "Herman Melville", page: 41, days: 3, finished: true, hours: 2.4))
            ids.append(put(.guide, "Pride and Prejudice", "Jane Austen", page: 41, days: 6, finished: true, hours: 0.5))
            ids.append(put(.guide, "The Great Gatsby", "F. Scott Fitzgerald", page: 0, days: 0))
            ids.append(put(.guide, "Dracula", "Bram Stoker", page: 9, days: 4, hours: 1.1))
            ids.append(put(.guide, "Jane Eyre", "Charlotte Brontë", page: 0, days: 0))
            ids.append(put(.guide, "Walden", "Henry David Thoreau", page: 41, days: 20, finished: true, hours: 3))
        }
        if let i = books.firstIndex(where: { $0.id == ids[0] }) {
            // The reader looks the words up and puts the marks where they belong.
            let quotes: [(String, Highlight.Ink, String?)] = L10n.isJa
                ? [("風がどうと吹いてきて、草はざわざわ、木の葉はかさかさ、木はごとんごとんと鳴りました。", .sky, "音だけで、山の気配が変わる"),
                   ("ずいぶん痛快だろうねえ。", .lemon, nil), ("当軒は注文の多い料理店ですからどうかそこはご承知ください", .rose, nil)]
                : [("He was a very selfish Giant.", .rose, nil), ("It was a large lovely garden, with soft green grass.", .leaf, nil),
                   ("“I have many beautiful flowers,” he said; “but the children are the most beautiful flowers of all.”", .lemon, "The turning point")]
            books[i].highlights = quotes.enumerated().map { n, q in
                Highlight(page: 0, offset: n, length: 1, text: q.0, ink: q.1, note: q.2, createdAt: Date().addingTimeInterval(-Double(n) * day))
            }
        }
        // Which book on which day, counted back from today, and for how many minutes.
        let journal: [(Int, Int, Double)] = [(0, 0, 13), (0, 3, 4), (1, 3, 26), (2, 5, 31), (3, 5, 22), (4, 8, 18), (5, 8, 24), (6, 6, 12), (8, 3, 35), (9, 3, 20),
                                             (12, 2, 41), (13, 2, 28), (14, 2, 33), (16, 0, 15), (17, 8, 22), (20, 10, 47), (21, 10, 38), (22, 10, 25), (25, 6, 18),
                                             (26, 5, 30), (27, 5, 14), (30, 2, 36), (31, 2, 44), (33, 8, 21), (36, 10, 27)]
        for (back, which, minutes) in journal {
            guard which < ids.count, let id = ids[which] else { continue }
            log.add(seconds: minutes * 60, pages: Int(minutes * 0.8), book: id, on: Date().addingTimeInterval(-Double(back) * day))
        }
        if ScreenshotMode.target?.hasPrefix("spines") == true {
            // A shelf of some years, with thin and thick books. Only their names are needed.
            let all = ClassicsRoom.openings(ClassicsRoom.home)
            for (n, o) in all.enumerated().filter({ $0.offset % 7 == 3 }).prefix(26) {
                var b = Book(id: UUID(), title: o.work.name, author: o.work.author, fileName: "", format: .txt, addedAt: Date().addingTimeInterval(-Double(n) * day), pageCount: o.work.length * 100 / 420)
                b.rightToLeft = L10n.isJa
                books.append(b)
            }
        }
        if ScreenshotMode.target == "pdf" {
            let b = Book(id: UUID(), title: L10n.t("紙と光", "Paper and Light"), author: "", fileName: "demo.pdf", format: .pdf, addedAt: Date())
            DemoPictures.report(to: fileURL(for: b))
            books.insert(b, at: 0)
        }
        if ["slide", "spread", "pictures"].contains(ScreenshotMode.target), var b = Self.demoPictureBook() {
            // Open at the two pages before the wide picture, or at the picture itself.
            b.divideSpreads = true
            b.lastPage = ScreenshotMode.target == "slide" ? 1 : 3
            books.insert(b, at: 0)
            CoverStore.shared.generate(for: b, fileURL: fileURL(for: b)) { [weak self] in self?.coverVersion += 1 }
        }
        save()
    }

    private static func demoPictureBook() -> Book? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("demo-pictures", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return makeImageBook(from: DemoPictures.write(to: folder), title: L10n.t("月をひろった夜", "The Night We Found the Moon"), coordinated: true)
    }
}
