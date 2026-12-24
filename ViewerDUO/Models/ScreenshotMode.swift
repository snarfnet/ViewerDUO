import Foundation

enum ScreenshotMode {
    static let target: String? = value(after: "-screenshot")
    /// "desk" or "spine": pretends that iPhone Duo is half folded, which the simulator cannot be told to do.
    static let fold: String? = value(after: "-fold")
    /// Desk and paper other than the usual ones, by their ids.
    static let desk: String? = value(after: "-desk")
    static let paper: String? = value(after: "-paper")
    /// How many seconds into the turn the hand and its page are shown ("-screenshot hand").
    static let moment: Double? = value(after: "-moment").flatMap { Double($0) }
    static var isActive: Bool { target != nil }

    private static func value(after name: String) -> String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}
