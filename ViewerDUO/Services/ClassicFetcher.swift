import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches a work from the library it belongs to, as a file that can be put on the shelf.
enum ClassicFetcher {
    enum Trouble: Error { case offline, missing }

    struct File {
        let data: Data
        let ext: String
    }

    /// For Aozora Bunko, which offers plain files. Standard Ebooks hands its books over in person.
    static func fetch(_ work: Classic) async throws -> File {
        // A line that drops for a moment, on a train or between two networks, is worth one more try before giving up.
        for attempt in 0..<2 {
            var dropped = false
            for address in work.addresses {
                do {
                    let (data, response) = try await URLSession.shared.data(for: URLRequest(url: address, timeoutInterval: 25))
                    if (response as? HTTPURLResponse)?.statusCode == 200, let file = file(from: data, of: work.home) { return file }
                    lastTrouble = "\(address.host ?? "?"): \((response as? HTTPURLResponse)?.statusCode ?? 0), \(data.count) bytes"
                } catch let e as URLError where [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(e.code) {
                    throw Trouble.offline
                } catch {
                    // The next address may do.
                    dropped = true
                    lastTrouble = "\(address.host ?? "?"): \((error as? URLError).map { "\($0.code.rawValue)" } ?? "\(error)")"
                }
            }
            guard dropped, attempt == 0 else { break }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
        throw Trouble.missing
    }

    /// Why the last work did not arrive, for whoever looks into it; readers are told in plain words.
    private(set) static var lastTrouble = ""

    /// What has arrived, if it is a book at all and not a page that says something went wrong.
    static func file(from data: Data, of home: Classic.Home) -> File? {
        let packed = data.starts(with: [0x50, 0x4B])
        switch home {
        case .standard:
            return packed ? File(data: data, ext: "epub") : nil
        case .aozora:
            var text = data
            if packed {
                guard let zip = try? MiniZip(data: data), let entry = zip.entries.first(where: { $0.name.lowercased().hasSuffix(".txt") }),
                      let content = try? zip.extract(entry) else { return nil }
                text = content
            }
            let words = TextMarkup.decode(text).replacingOccurrences(of: "\r\n", with: "\n")
            guard words.count > 20, !words.hasPrefix("<"), words.unicodeScalars.contains(where: { (0x3041...0x30FF).contains($0.value) }) else { return nil }
            return File(data: Data(words.utf8), ext: "txt")
        }
    }
}
