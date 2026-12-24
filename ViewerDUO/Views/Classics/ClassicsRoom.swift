import SwiftUI

/// What the screens of the classics share: opening lines, the catalogue, and works on their way to the shelf.
@MainActor
final class ClassicsRoom: ObservableObject {
    static let shared = ClassicsRoom()

    /// Works being fetched right now.
    @Published private(set) var fetching: Set<String> = []
    @Published var trouble: ClassicFetcher.Trouble?
    @Published private(set) var catalogue: ClassicCatalogue?
    /// A book that its publisher hands over on a page of its own.
    @Published private(set) var handover: Handover?

    struct Handover: Identifiable {
        let work: Classic
        fileprivate let answer: CheckedContinuation<ClassicFetcher.File, Error>
        var id: String { work.id }
    }

    private var loading: Task<ClassicCatalogue, Never>?
    private var hands: [Classic.Home: (day: Int, cards: [Opening])] = [:]

    private static let japanese = Opening.parse(resource("openings_ja"), home: .aozora)
    private static let english = Opening.parse(resource("openings_en"), home: .standard)

    /// The library in the reader's language.
    static var home: Classic.Home { L10n.isJa || english.isEmpty ? .aozora : .standard }

    /// The best known works of a library.
    static func openings(_ home: Classic.Home) -> [Opening] { home == .aozora ? japanese : english }

    nonisolated private static func resource(_ name: String) -> String {
        Bundle.main.url(forResource: name, withExtension: "tsv").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    }

    /// Today's cards, a new one on top every day.
    func cards(_ home: Classic.Home) -> [Opening] {
        let day = Opening.day()
        if let h = hands[home], h.day == day { return h.cards }
        let cards = Opening.deal(Self.openings(home), day: day)
        hands[home] = (day, cards)
        return cards
    }

    /// Reads the whole catalogue, away from the main thread because it has more than sixteen thousand lines.
    func load() { _ = reading() }

    private func reading() -> Task<ClassicCatalogue, Never> {
        if let loading { return loading }
        let famous = Set(Self.japanese.map(\.id))
        let task = Task.detached(priority: .userInitiated) { ClassicCatalogue(Self.resource("aozora"), famous: famous) }
        loading = task
        Task { catalogue = await task.value }
        return task
    }

    /// The part that follows a book, if it is one of a work in several parts.
    func part(after book: Book) async -> Classic? {
        guard let origin = book.origin, origin.hasPrefix("aozora:"), SeriesName.parse(book.title) != nil else { return nil }
        let all = await reading().value
        guard let work = all.works.first(where: { $0.id == origin }), let n = work.part else { return nil }
        return all.parts(of: work).first { ($0.part ?? 0) > n }
    }

    /// Something to read after a book: of the same kind if that is known, and not on the shelf yet.
    func invitation(after book: Book, owned: Set<String>) -> Opening? {
        let rest = cards(Self.home).filter { !owned.contains($0.id) }
        let genre = Self.openings(Self.home).first { $0.id == book.origin }?.genre
        return rest.first { $0.genre == genre } ?? rest.first
    }

    /// The work as a book on the shelf, fetched first if it is not there yet.
    func fetch(_ work: Classic, into library: Library) async -> Book? {
        if let b = library.book(of: work) { return b }
        guard fetching.insert(work.id).inserted else { return nil }
        defer { fetching.remove(work.id) }
        do {
            let file = try await work.home == .standard ? call(for: work) : ClassicFetcher.fetch(work)
            guard let b = await library.shelve(work, file) else {
                ClassicFetcher.note("the shelf did not take it, \(file.data.count) bytes of \(file.ext)")
                throw ClassicFetcher.Trouble.missing
            }
            return b
        } catch is CancellationError {
            return nil
        } catch {
            trouble = error as? ClassicFetcher.Trouble ?? .missing
            return nil
        }
    }

    private func call(for work: Classic) async throws -> ClassicFetcher.File {
        finish(nil)
        let file: ClassicFetcher.File = try await withCheckedThrowingContinuation { handover = Handover(work: work, answer: $0) }
        // While that page slides away nothing else can be shown or closed.
        try? await Task.sleep(for: .milliseconds(500))
        return file
    }

    /// The book has been handed over, or the page has been closed without it.
    func finish(_ file: ClassicFetcher.File?) {
        guard let h = handover else { return }
        handover = nil
        if let file { h.answer.resume(returning: file) } else { h.answer.resume(throwing: CancellationError()) }
    }
}

extension ClassicFetcher {
    /// Whether the reader is also told what the network answered: never in the app as it is released.
    static var tellsWhy: Bool {
        #if DEBUG
        return true
        #else
        return ScreenshotMode.isActive
        #endif
    }
}

extension ClassicFetcher.Trouble {
    var words: String {
        switch self {
        case .offline: return L10n.t("インターネットにつながっていません。つながる場所でもう一度お試しください。", "You are offline. Please try again once you are connected.")
        case .missing: return L10n.t("いまは取りに行けませんでした。しばらくしてからもう一度お試しください。", "The book could not be fetched just now. Please try again in a while.")
        }
    }
}

extension View {
    /// Shows the page of a publisher who hands a book over, and says so when a work could not be fetched.
    func classicDoor(_ room: ClassicsRoom, when showing: Bool = true) -> some View {
        alert(L10n.t("本を取りに行けませんでした", "Could not fetch the book"), isPresented: Binding(get: { showing && room.trouble != nil }, set: { if !$0 { room.trouble = nil } })) {
            Button(L10n.ok, role: .cancel) {}
        } message: {
            // On CI, in its pictures and in the builds it taps through, this also says what the network answered.
            Text((room.trouble?.words ?? "") + (ClassicFetcher.tellsWhy ? "\n" + ClassicFetcher.lastTrouble : ""))
        }
        .sheet(item: Binding(get: { showing ? room.handover : nil }, set: { if $0 == nil { room.finish(nil) } })) { HandoverView(work: $0.work) }
    }
}

// MARK: - Covers

/// Covers of works that are not on the shelf yet, drawn when they come into view.
final class ClassicCovers {
    static let shared = ClassicCovers()
    private let memory = NSCache<NSString, UIImage>()

    private init() { memory.totalCostLimit = 50 << 20 }

    private func key(_ w: Classic, _ large: Bool) -> NSString { "\(w.name)|\(w.author)|\(large)" as NSString }

    func cached(_ w: Classic, large: Bool) -> UIImage? { memory.object(forKey: key(w, large)) }

    func image(for w: Classic, large: Bool) async -> UIImage {
        if let m = cached(w, large: large) { return m }
        return await Task.detached(priority: .userInitiated) {
            let image = CoverArt(title: w.name, author: w.author).image(scale: large ? 2.4 : 1.4)
            self.memory.setObject(image, forKey: self.key(w, large), cost: Int(image.size.width * image.scale * image.size.height * image.scale) * 4)
            return image
        }.value
    }
}

/// A work as the book it will be.
struct ClassicFace: View {
    let work: Classic
    var height: CGFloat
    var large = false
    @State private var image: UIImage?

    private static let nobody = UUID()

    init(_ work: Classic, height: CGFloat, large: Bool = false) {
        self.work = work
        self.height = height
        self.large = large
        _image = State(initialValue: ClassicCovers.shared.cached(work, large: large))
    }

    var body: some View {
        // A page holds about 450 characters or 250 words.
        let pages = work.length * 100 / (work.home == .aozora ? 450 : 250)
        BookFace(book: Book(id: Self.nobody, title: work.name, author: work.author, fileName: "", format: .txt, addedAt: .distantPast, pageCount: pages),
                 image: image, rtl: work.home == .aozora, size: CGSize(width: height * CoverArt.size.width / CoverArt.size.height, height: height))
            .task(id: work.id) { image = await ClassicCovers.shared.image(for: work, large: large) }
            .accessibilityHidden(true)
    }
}
