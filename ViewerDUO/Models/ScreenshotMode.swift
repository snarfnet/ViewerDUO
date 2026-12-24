import Foundation

enum ScreenshotMode {
    static let target: String? = value(after: "-screenshot")
    /// "desk" or "spine": pretends that iPhone Duo is half folded, which the simulator cannot be told to do.
    static let fold: String? = value(after: "-fold")
    static var isActive: Bool { target != nil }

    private static func value(after name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
