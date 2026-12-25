import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers

/// Ways to a book from outside the app: a long press on its icon, and the search of the device.
@MainActor
final class Doorway: ObservableObject {
    enum Wish: Equatable { case book(UUID), classics }

    static let shared = Doorway()
    /// What somebody would like to see, until the shelf has taken care of it.
    @Published var wish: Wish?

    private static let classics = "classics"
    /// What the search of the device has been told about the books.
    nonisolated private static let told = "spotlightTold"

    func ask(_ item: UIApplicationShortcutItem) {
        if item.type == Self.classics {
            wish = .classics
        } else if let id = (item.userInfo?["id"] as? String).flatMap(UUID.init(uuidString:)) {
            wish = .book(id)
        }
    }

    func ask(_ activity: NSUserActivity) {
        guard let id = (activity.userInfo?[CSSearchableItemActivityIdentifier] as? String).flatMap(UUID.init(uuidString:)) else { return }
        wish = .book(id)
    }

    /// Brings both up to date. The right moment is when the app goes out of sight.
    func update(_ books: [Book]) {
        guard !ScreenshotMode.isActive else { return }
        let reading = books.filter { $0.shelf == .reading }.sorted { ($0.lastOpened ?? .distantPast) > ($1.lastOpened ?? .distantPast) }
        var items = reading.prefix(3).map { b -> UIApplicationShortcutItem in
            let done = Int(b.progress * 100)
            return UIApplicationShortcutItem(type: "book", localizedTitle: b.title, localizedSubtitle: L10n.t("つづきを読む　\(done)%", "Continue · \(done)%"),
                                             icon: UIApplicationShortcutIcon(systemImageName: "book"), userInfo: ["id": b.id.uuidString as NSString])
        }
        items.append(UIApplicationShortcutItem(type: Self.classics, localizedTitle: L10n.t("名作文庫", "Classics"), localizedSubtitle: nil,
                                               icon: UIApplicationShortcutIcon(systemImageName: "building.columns")))
        UIApplication.shared.shortcutItems = items
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        Task.detached(priority: .utility) { try? await Self.tell(books) }
    }

    /// Only what has changed since the last time.
    nonisolated private static func tell(_ books: [Book]) async throws {
        let before = UserDefaults.standard.dictionary(forKey: told) as? [String: String] ?? [:]
        var now: [String: String] = [:]
        for b in books {
            let hasCover = FileManager.default.fileExists(atPath: Library.coverURL(for: b.id).path)
            now[b.id.uuidString] = "\(b.title)|\(b.author)|\(hasCover)" + (b.cover.map { "|" + $0 } ?? "")
        }
        guard now != before else { return }
        let index = CSSearchableIndex.default()
        let gone = before.keys.filter { now[$0] == nil }
        if !gone.isEmpty { try await index.deleteSearchableItems(withIdentifiers: Array(gone)) }
        let fresh = books.filter { before[$0.id.uuidString] != now[$0.id.uuidString] }
        for start in stride(from: 0, to: fresh.count, by: 40) {
            try await index.indexSearchableItems(fresh[start..<min(start + 40, fresh.count)].map(entry))
        }
        UserDefaults.standard.set(now, forKey: told)
    }

    nonisolated private static func entry(_ book: Book) -> CSSearchableItem {
        let about = CSSearchableItemAttributeSet(contentType: .content)
        about.title = book.title
        about.contentDescription = [book.author, book.format.label].filter { !$0.isEmpty }.joined(separator: "・")
        if !book.author.isEmpty { about.authorNames = [book.author] }
        about.thumbnailData = UIImage(contentsOfFile: Library.coverURL(for: book.id).path)?.preparingThumbnail(of: CGSize(width: 170, height: 240))?.jpegData(compressionQuality: 0.7)
        let item = CSSearchableItem(uniqueIdentifier: book.id.uuidString, domainIdentifier: "books", attributeSet: about)
        item.expirationDate = .distantFuture
        return item
    }
}

/// SwiftUI does not hear of the icon's menu by itself.
final class AppDoorman: NSObject, UIApplicationDelegate {
    #if DEBUG
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Only in the builds the tests tap through, and only when one of them asks for it.
        KeyboardProbe.start()
        return true
    }
    #endif

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let scene = UISceneConfiguration(name: nil, sessionRole: session.role)
        scene.delegateClass = SceneDoorman.self
        return scene
    }
}

final class SceneDoorman: NSObject, UIWindowSceneDelegate {
    /// The app was not running.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        if let item = options.shortcutItem { Doorway.shared.ask(item) }
    }

    /// It was waiting in the background.
    func windowScene(_ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        Doorway.shared.ask(item)
        completionHandler(true)
    }
}
