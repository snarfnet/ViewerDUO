import Foundation
import Unrar

enum ArchiveError: Error {
    case noImages
    case cannotOpen
}

/// Extracts ZIP/CBZ/RAR/CBR image archives into the cache and returns image page URLs in natural order.
enum ArchiveExtractor {
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "bmp", "heic", "tif", "tiff", "avif"]

    static func imagePages(fileURL: URL, format: BookFormat, bookID: UUID) throws -> [URL] {
        let dir = Library.cacheDir(for: bookID)
        let marker = dir.appendingPathComponent(".extracted")
        try ExtractionLock.run(bookID) {
            guard !FileManager.default.fileExists(atPath: marker.path) else { return }
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            switch format {
            case .zip: try extractZip(fileURL, to: dir)
            case .rar: try extractRar(fileURL, to: dir)
            default: throw ArchiveError.cannotOpen
            }
            try Data().write(to: marker)
        }
        let pages = listImages(in: dir)
        if pages.isEmpty { throw ArchiveError.noImages }
        return pages
    }

    private static func extractZip(_ url: URL, to dir: URL) throws {
        let zip = try MiniZip(url: url)
        for e in zip.entries where !e.isDirectory {
            let name = e.name.replacingOccurrences(of: "\\", with: "/")
            guard let rel = ArchivePath.safe(name) else { continue }
            let ext = (rel as NSString).pathExtension.lowercased()
            guard imageExtensions.contains(ext) else { continue }
            let out = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            // One page at a time: without the pool a large archive kept every extracted page in memory until the loop ended.
            try autoreleasepool { if let d = try? zip.extract(e) { try d.write(to: out) } }
        }
    }

    private static func extractRar(_ url: URL, to dir: URL) throws {
        let archive = try Archive(fileURL: url)
        let entries = try archive.entries()
        for e in entries where !e.directory {
            let name = e.fileName.replacingOccurrences(of: "\\", with: "/")
            guard let rel = ArchivePath.safe(name) else { continue }
            let ext = (rel as NSString).pathExtension.lowercased()
            guard imageExtensions.contains(ext) else { continue }
            let out = dir.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            try autoreleasepool { if let d = try? archive.extract(e) { try d.write(to: out) } }
        }
    }

    static func listImages(in dir: URL) -> [URL] {
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey],
                                                      options: [.skipsHiddenFiles]) else { return [] }
        var urls: [URL] = []
        for case let u as URL in en {
            if imageExtensions.contains(u.pathExtension.lowercased()) { urls.append(u) }
        }
        let base = dir.path
        return urls.sorted { a, b in
            let ra = String(a.path.dropFirst(base.count))
            let rb = String(b.path.dropFirst(base.count))
            return ra.localizedStandardCompare(rb) == .orderedAscending
        }
    }
}
