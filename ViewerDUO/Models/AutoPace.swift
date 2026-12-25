import Foundation

/// How long a page stays before it turns by itself: any time the reader chooses, from two seconds to ten minutes.
enum AutoPace {
    static let shortest = 2
    static let longest = 600
    static let standard = 20

    /// The paces most readers want, one tap away.
    static let usual = [5, 10, 20, 30, 60]

    static func clamped(_ seconds: Int) -> Int { min(max(seconds, shortest), longest) }

    /// One step shorter (-1) or longer (+1): by the second where a second matters, by more where it does not.
    /// The result lies on the grid of its step, so that 62 and one step longer is 70, not 72.
    static func step(from seconds: Int, by way: Int) -> Int {
        let s = clamped(seconds)
        if way > 0 {
            let unit = s < 20 ? 1 : s < 60 ? 5 : s < 180 ? 10 : 30
            return clamped((s / unit + 1) * unit)
        }
        let unit = s <= 20 ? 1 : s <= 60 ? 5 : s <= 180 ? 10 : 30
        return clamped(((s + unit - 1) / unit - 1) * unit)
    }

    /// "45秒", "1分30秒", "2分".
    static func words(_ seconds: Int) -> String {
        let minutes = seconds / 60, rest = seconds % 60
        if minutes == 0 { return L10n.t("\(rest)秒", rest == 1 ? "1 second" : "\(rest) seconds") }
        if rest == 0 { return L10n.t("\(minutes)分", minutes == 1 ? "1 minute" : "\(minutes) minutes") }
        return L10n.t("\(minutes)分\(rest)秒", "\(minutes) min \(rest) s")
    }

    /// "45秒ごと": what the small sign on the page says while the book turns its own pages.
    static func every(_ seconds: Int) -> String { L10n.t("\(words(seconds))ごと", "Every \(words(seconds))") }
}
