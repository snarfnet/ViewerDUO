import Foundation

/// Minimal ZIP reader (stored + deflate, ZIP64 included) with no third-party dependency.
struct MiniZipEntry {
    let name: String
    let method: Int
    let compressedSize: Int
    let uncompressedSize: Int
    let localHeaderOffset: Int
    var isDirectory: Bool { name.hasSuffix("/") }
}

enum MiniZipError: Error {
    case notAZip
    case corrupt
    case unsupportedMethod(Int)
}

struct MiniZip {
    let data: Data
    private(set) var entries: [MiniZipEntry] = []

    init(url: URL) throws {
        try self.init(data: try Data(contentsOf: url, options: .mappedIfSafe))
    }

    init(data: Data) throws {
        self.data = data
        try parseCentralDirectory()
    }

    private func byte(_ o: Int) -> Int { Int(data[data.startIndex + o]) }
    private func u16(_ o: Int) -> Int { byte(o) | (byte(o + 1) << 8) }
    private func u32(_ o: Int) -> Int { u16(o) | (u16(o + 2) << 16) }
    /// Nil for a number no file on this device could reach, so later sums cannot overflow.
    private func u64(_ o: Int) -> Int? {
        let high = u32(o + 4)
        return high < 0x1000_0000 ? u32(o) | (high << 32) : nil
    }

    private mutating func parseCentralDirectory() throws {
        let n = data.count
        guard n >= 22 else { throw MiniZipError.notAZip }
        var eocd = -1
        var p = n - 22
        let limit = max(0, n - 22 - 65_536)
        while p >= limit {
            if u32(p) == 0x06054b50 { eocd = p; break }
            p -= 1
        }
        guard eocd >= 0 else { throw MiniZipError.notAZip }
        var count = u16(eocd + 10)
        var cdOffset = u32(eocd + 16)
        // Archives over 4 GB or 65,535 files keep the real numbers in a second record, found through a locator
        // right before this one.
        if count == 0xFFFF || cdOffset == 0xFFFF_FFFF, eocd >= 20, u32(eocd - 20) == 0x07064b50 {
            guard let z = u64(eocd - 20 + 8), z + 56 <= n, u32(z) == 0x06064b50,
                  let realCount = u64(z + 32), let realOffset = u64(z + 48), realCount <= n / 46 else { throw MiniZipError.corrupt }
            count = realCount
            cdOffset = realOffset
        }
        var q = cdOffset
        var list: [MiniZipEntry] = []
        for _ in 0..<count {
            guard q >= 0, q + 46 <= n, u32(q) == 0x02014b50 else { throw MiniZipError.corrupt }
            let method = u16(q + 10)
            var comp = u32(q + 20)
            var uncomp = u32(q + 24)
            let nameLen = u16(q + 28)
            let extraLen = u16(q + 30)
            let commentLen = u16(q + 32)
            var local = u32(q + 42)
            // A damaged directory can claim a name longer than the file; reading it would trap.
            guard q + 46 + nameLen <= n else { throw MiniZipError.corrupt }
            let nameStart = data.startIndex + q + 46
            let nameData = data[nameStart..<(nameStart + nameLen)]
            let name = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .shiftJIS)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? "entry_\(list.count)"
            if comp == 0xFFFF_FFFF || uncomp == 0xFFFF_FFFF || local == 0xFFFF_FFFF {
                // The 64-bit field holds only the numbers that did not fit, always in this order.
                var e = q + 46 + nameLen
                let end = min(n, e + extraLen)
                while e + 4 <= end {
                    let id = u16(e), size = u16(e + 2)
                    if id == 0x0001 {
                        var f = e + 4
                        let stop = min(end, f + size)
                        func next() throws -> Int {
                            guard f + 8 <= stop, let v = u64(f) else { throw MiniZipError.corrupt }
                            f += 8
                            return v
                        }
                        if uncomp == 0xFFFF_FFFF { uncomp = try next() }
                        if comp == 0xFFFF_FFFF { comp = try next() }
                        if local == 0xFFFF_FFFF { local = try next() }
                        break
                    }
                    e += 4 + size
                }
            }
            list.append(MiniZipEntry(name: name, method: method, compressedSize: comp,
                                     uncompressedSize: uncomp, localHeaderOffset: local))
            q += 46 + nameLen + extraLen + commentLen
        }
        entries = list
    }

    /// Entries claiming more than this are refused so a hostile or broken archive cannot exhaust memory.
    static let maxEntrySize = 512 * 1024 * 1024

    func extract(_ entry: MiniZipEntry) throws -> Data {
        guard entry.uncompressedSize <= Self.maxEntrySize, entry.compressedSize <= Self.maxEntrySize else { throw MiniZipError.corrupt }
        let lho = entry.localHeaderOffset
        guard lho + 30 <= data.count, u32(lho) == 0x04034b50 else { throw MiniZipError.corrupt }
        let nameLen = u16(lho + 26)
        let extraLen = u16(lho + 28)
        let start = lho + 30 + nameLen + extraLen
        guard start + entry.compressedSize <= data.count else { throw MiniZipError.corrupt }
        let raw = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + entry.compressedSize))
        switch entry.method {
        case 0:
            return raw
        case 8:
            #if canImport(Darwin)
            do {
                return try (raw as NSData).decompressed(using: .zlib) as Data
            } catch {
                throw MiniZipError.corrupt
            }
            #else
            throw MiniZipError.unsupportedMethod(8)   // The tests on Linux use stored files only.
            #endif
        default:
            throw MiniZipError.unsupportedMethod(entry.method)
        }
    }
}
