import Foundation

/// The cover queue and the reader can ask for the same book at once (for example after iOS purged the
/// cache). Without this they both deleted and refilled the same folder and one of them saw half a book.
enum ExtractionLock {
    private static let guardLock = NSLock()
    private static var locks: [UUID: NSLock] = [:]

    static func run(_ id: UUID, _ body: () throws -> Void) rethrows {
        guardLock.lock()
        let l = locks[id] ?? NSLock()
        locks[id] = l
        guardLock.unlock()
        l.lock()
        defer { l.unlock() }
        try body()
    }
}

enum ArchivePath {
    /// A path from inside an archive that is safe to create below our own folder; nil for one to leave out.
    static func safe(_ name: String) -> String? {
        let parts = name.split(separator: "/").map(String.init)
        if parts.isEmpty || parts.contains("..") || parts.contains(where: { $0.hasPrefix("__MACOSX") }) { return nil }
        if parts.last?.hasPrefix(".") == true { return nil }
        return parts.joined(separator: "/")
    }
}
