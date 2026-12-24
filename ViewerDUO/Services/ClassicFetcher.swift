import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fetches a work from the library it belongs to, as a file that can be put on the shelf.
enum ClassicFetcher {
    enum Trouble: Error { case offline, missing }

    struct File: Sendable {
        let data: Data
        let ext: String
    }

    /// What one address had to say.
    enum Answer: Sendable {
        case file(File)
        /// The device has no network at all; nobody else needs asking.
        case offline
        /// No book came from there. `dropped`: the line or the house failed, which a second try may mend; otherwise
        /// the address answered, and has no such book.
        case nothing(dropped: Bool, why: String)
    }

    /// How long the library's own house may keep silent before the copy kept elsewhere is asked as well.
    static let patience = 4.0

    /// For Aozora Bunko, which offers plain files. Standard Ebooks hands its books over in person.
    static func fetch(_ work: Classic) async throws -> File {
        let home = work.home
        return try await fetch(from: work.addresses, patience: patience, pause: 1.5) { await ask($0, of: home) }
    }

    /// The addresses are asked in their order. One that has no book is followed by the next at once. One that keeps
    /// silent is given `patience` seconds; then the next is asked beside it, and the first book to arrive is taken:
    /// a reader should not look at a turning wheel for half a minute because one of two houses is slow today.
    static func fetch(from addresses: [URL], patience: Double, pause: Double, ask: @escaping @Sendable (URL) async -> Answer) async throws -> File {
        lastTrouble = ""
        // A line that drops for a moment, on a train or between two networks, is worth one more round before giving up.
        for attempt in 0..<2 {
            try Task.checkCancellation()
            switch await round(addresses, patience: patience, ask: ask) {
            case .file(let file): return file
            case .offline: throw Trouble.offline
            case .nothing(let dropped, let why):
                lastTrouble = why
                guard dropped, attempt == 0 else { throw Trouble.missing }
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            }
        }
        throw Trouble.missing
    }

    private enum Event: Sendable {
        case answered(Int, Answer)
        /// The address with this number has been given its time.
        case waited(Int)
    }

    private static func round(_ addresses: [URL], patience: Double, ask: @escaping @Sendable (URL) async -> Answer) async -> Answer {
        await withTaskGroup(of: Event.self) { group -> Answer in
            // How many have been asked, how many should have been by now, and which have not answered yet.
            var asked = 0, wanted = 1, silent = Set<Int>()
            var dropped = false, why = ""
            while true {
                while asked < min(wanted, addresses.count) {
                    let i = asked, address = addresses[i]
                    asked += 1
                    silent.insert(i)
                    group.addTask {
                        let answer = await ask(address)
                        return .answered(i, answer)
                    }
                    guard asked < addresses.count else { continue }
                    group.addTask {
                        try? await Task.sleep(nanoseconds: UInt64(patience * 1_000_000_000))
                        return .waited(i)
                    }
                }
                guard !silent.isEmpty, let event = await group.next() else { break }
                switch event {
                case .answered(let i, .nothing(let d, let w)):
                    silent.remove(i)
                    dropped = dropped || d
                    why = why.isEmpty ? w : why + "; " + w
                    // Nothing will come from there. If nobody else is being waited for, the next is asked at once.
                    if silent.isEmpty { wanted = asked + 1 }
                case .answered(_, let answer):
                    group.cancelAll()
                    return answer
                case .waited(let i):
                    if silent.contains(i), i == asked - 1 { wanted = asked + 1 }
                }
            }
            group.cancelAll()
            return .nothing(dropped: dropped, why: addresses.isEmpty ? "no address" : why)
        }
    }

    /// Asks one address for a work.
    static func ask(_ address: URL, of home: Classic.Home) async -> Answer {
        let host = address.host ?? "?"
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: address, timeoutInterval: 20))
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200, let file = file(from: data, of: home) { return .file(file) }
            return .nothing(dropped: status >= 500, why: "\(host): \(status), \(data.count) bytes")
        } catch let e as URLError where [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff].contains(e.code) {
            return .offline
        } catch {
            return .nothing(dropped: true, why: "\(host): \((error as? URLError).map { "\($0.code.rawValue)" } ?? "\(error)")")
        }
    }

    /// Why the last work did not arrive, for whoever looks into it; readers are told in plain words.
    private(set) static var lastTrouble = ""

    /// The book came, and then something else went wrong with it.
    static func note(_ why: String) { lastTrouble = why }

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
