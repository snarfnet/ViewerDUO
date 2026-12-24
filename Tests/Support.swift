import Foundation

/// Stands in for the app's library: the parsers only ask it where to unpack a book.
enum Library {
    static let root = FileManager.default.temporaryDirectory.appendingPathComponent("viewerduo-tests-\(ProcessInfo.processInfo.processIdentifier)")
    static func cacheDir(for id: UUID) -> URL { root.appendingPathComponent(id.uuidString) }
}

#if !canImport(QuartzCore)
typealias CFTimeInterval = Double
func CACurrentMediaTime() -> CFTimeInterval { ProcessInfo.processInfo.systemUptime }
#endif

var checks = 0
var failures = 0

func check(_ ok: Bool, _ what: @autoclosure () -> String, line: UInt = #line, file: String = #fileID) {
    checks += 1
    if !ok {
        failures += 1
        print("FAILED \(file):\(line) \(what())")
    }
}

func equal<T: Equatable>(_ a: T, _ b: T, _ what: String = "", line: UInt = #line, file: String = #fileID) {
    check(a == b, "\(what) got \(a), expected \(b)", line: line, file: file)
}

/// Writes a ZIP with stored (uncompressed) files; `zip64` keeps every number in the 64-bit fields.
func makeZip(_ files: [(String, Data)], zip64: Bool = false) -> Data {
    /// Little-endian numbers, each given with its size in bytes. (Adding Data to Data takes the compiler seconds per line.)
    func pack(_ fields: [(value: Int, size: Int)]) -> Data {
        var d = Data()
        for f in fields { for i in 0..<f.size { d.append(UInt8((f.value >> (i * 8)) & 0xFF)) } }
        return d
    }
    let big = 0xFFFF_FFFF
    var out = Data(), directory = Data()
    for (name, body) in files {
        let n = Data(name.utf8), offset = out.count, size = body.count
        out.append(pack([(0x04034b50, 4), (20, 2), (0, 2), (0, 2), (0, 4), (0, 4), (size, 4), (size, 4), (n.count, 2), (0, 2)]))
        out.append(n)
        out.append(body)
        let extra = zip64 ? pack([(0x9999, 2), (2, 2), (7, 2), (1, 2), (24, 2), (size, 8), (size, 8), (offset, 8)]) : Data()
        directory.append(pack([(0x02014b50, 4), (20, 2), (20, 2), (0, 2), (0, 2), (0, 4), (0, 4)]))
        directory.append(pack([(zip64 ? big : size, 4), (zip64 ? big : size, 4), (n.count, 2), (extra.count, 2), (0, 2)]))
        directory.append(pack([(0, 2), (0, 2), (0, 4), (zip64 ? big : offset, 4)]))
        directory.append(n)
        directory.append(extra)
    }
    let start = out.count, count = files.count
    out.append(directory)
    if zip64 {
        let record = out.count
        out.append(pack([(0x06064b50, 4), (44, 8), (45, 2), (45, 2), (0, 4), (0, 4)]))
        out.append(pack([(count, 8), (count, 8), (directory.count, 8), (start, 8)]))
        out.append(pack([(0x07064b50, 4), (0, 4), (record, 8), (1, 4)]))
        out.append(pack([(0x06054b50, 4), (0, 4), (0xFFFF, 2), (0xFFFF, 2), (big, 4), (big, 4), (0, 2)]))
    } else {
        out.append(pack([(0x06054b50, 4), (0, 4), (count, 2), (count, 2), (directory.count, 4), (start, 4), (0, 2)]))
    }
    return out
}
