#if DEBUG
import GameController
import ObjectiveC
import UIKit

/// Only in the builds the tests tap through, and only when a test asks for it (`-keyboardProbe YES`): writes down
/// who is asked to hold the keys, and from where the keyboard of the screen is called up.
///
/// On the machines those tests run on, that keyboard comes up with the reader's menu and not with the shelf's. From
/// outside the app nothing says why: no field holds it. From inside, the way to it can be read. What is written goes
/// to a file among the app's passing things, which the script of the tests prints.
///
/// To be taken out again once the cause is known.
@MainActor
enum KeyboardProbe {
    private static var file: FileHandle?
    private static var ways = 0
    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static var pageDoesNotListen: Bool { UserDefaults.standard.bool(forKey: "pageDoesNotListen") }

    static func start() {
        guard file == nil, UserDefaults.standard.bool(forKey: "keyboardProbe") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("keyboard_probe.txt")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        _ = try? handle.seekToEnd()
        file = handle
        note("LAUNCHED for \(UserDefaults.standard.string(forKey: "probeTag") ?? "nobody"); the page \(pageDoesNotListen ? "is told not to listen for keys" : "listens for keys"); \(attached())")

        // Everything that is asked to hold the keys passes here, whatever it is.
        if let asked = class_getInstanceMethod(UIResponder.self, #selector(UIResponder.becomeFirstResponder)),
           let noted = class_getInstanceMethod(UIResponder.self, #selector(UIResponder.probeBecomesFirst)) {
            method_exchangeImplementations(asked, noted)
        }
        let center = NotificationCenter.default
        // With no queue named, these run where the word is given out: the way there can be read.
        center.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: nil) { n in
            let local = n.userInfo?["UIKeyboardIsLocalUserInfoKey"] as? Bool
            MainActor.assumeIsolated {
                note("A KEYBOARD IS TO COME UP (\(whose(local))); \(state())")
                way()
            }
        }
        center.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: nil) { n in
            let local = n.userInfo?["UIKeyboardIsLocalUserInfoKey"] as? Bool
            MainActor.assumeIsolated { note("the keyboard is gone (\(whose(local))); \(state())") }
        }
        center.addObserver(forName: .GCKeyboardDidConnect, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { note("a keyboard with keys was attached, GameController says") }
        }
        center.addObserver(forName: .GCKeyboardDidDisconnect, object: nil, queue: nil) { _ in
            MainActor.assumeIsolated { note("a keyboard with keys was taken away, GameController says") }
        }
    }

    static func note(_ words: String) {
        guard let file else { return }
        try? file.write(contentsOf: Data("\(clock.string(from: Date())) \(words)\n".utf8))
    }

    /// Something was asked to hold the keys.
    fileprivate static func asked(_ responder: UIResponder, _ done: Bool) {
        guard file != nil else { return }
        note("ASKED TO HOLD THE KEYS: \(named(responder))\(letters(responder)): \(done ? "it holds them" : "it does not")")
        if !(responder is CurlMTKView) { way() }
    }

    /// The page let go of the keys, or would not.
    static func letGo(_ done: Bool) {
        guard file != nil else { return }
        note("THE PAGE WAS ASKED TO LET GO OF THE KEYS: \(done ? "it did" : "it did not")")
        way()
    }

    /// The way that led here, the first few times: which of the system's own steps called for this. Without the
    /// steps of this app itself, which are the probe's.
    private static func way() {
        guard ways < 14 else { return }
        ways += 1
        var told = 0
        for line in Thread.callStackSymbols.dropFirst(2) where told < 40 {
            // "4   UIKitCore   0x000000018507d7a8 -[UIResponder becomeFirstResponder] + 508"
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count > 3, !parts[1].hasPrefix("ViewerDUO"), !parts[1].hasPrefix("libswift") else { continue }
            var step = parts[3...].joined(separator: " ")
            if let plus = step.range(of: " + ", options: .backwards) { step = String(step[..<plus.lowerBound]) }
            note("    from \(parts[1]) \(step.prefix(150))")
            told += 1
        }
    }

    private static func whose(_ local: Bool?) -> String {
        guard let local else { return "whose, is not said" }
        return local ? "this app's" : "another app's"
    }

    private static func attached() -> String {
        GCKeyboard.coalesced == nil ? "GameController knows of no keyboard with keys" : "GameController knows of a keyboard with keys"
    }

    private static func letters(_ responder: UIResponder) -> String {
        var words = ""
        if responder is UITextInput { words += ", a place for text" } else if responder is UIKeyInput { words += ", a place for letters" }
        if let view = responder.inputView { words += ", with a keyboard of its own (\(NSStringFromClass(type(of: view))))" }
        return words
    }

    /// The kind of a thing, and the kinds it is made from.
    private static func named(_ thing: AnyObject) -> String {
        var names: [String] = []
        var kind: AnyClass? = type(of: thing)
        while let k = kind, names.count < 6 {
            let name = NSStringFromClass(k)
            names.append(name)
            if ["UIResponder", "UIView", "UIViewController", "UIControl", "NSObject"].contains(name) { break }
            kind = class_getSuperclass(k)
        }
        return names.joined(separator: " < ")
    }

    /// Who holds the keys now, what is attached, which windows there are and whether a menu hangs in one of them.
    private static func state() -> String {
        var parts: [String] = []
        UIResponder.probed = nil
        UIApplication.shared.sendAction(#selector(UIResponder.probeAnswers(_:)), to: nil, from: nil, for: nil)
        if let first = UIResponder.probed {
            let chain = sequence(first: first, next: { $0.next }).prefix(14).map { NSStringFromClass(type(of: $0)) }
            parts.append("\(first.isFirstResponder ? "the keys are held by" : "nothing holds the keys; what would be asked first is") \(named(first))\(letters(first)), and above it: \(chain.dropFirst().joined(separator: " > "))")
        } else {
            parts.append("nothing holds the keys and nothing answers")
        }
        var windows: [String] = [], holders: [String] = [], menus = Set<String>()
        for scene in UIApplication.shared.connectedScenes {
            guard let scene = scene as? UIWindowScene else { continue }
            for window in scene.windows {
                let kind = NSStringFromClass(type(of: window))
                windows.append("\(kind)\(window.isKeyWindow ? " (key)" : "")\(window.isHidden ? " (hidden)" : "") at level \(Int(window.windowLevel.rawValue))")
                var left: [UIView] = [window], seen = 0
                while let view = left.popLast(), seen < 8000 {
                    seen += 1
                    let name = NSStringFromClass(type(of: view))
                    if view.isFirstResponder { holders.append("\(name) in \(kind)") }
                    if name.contains("ContextMenu") { menus.insert(name) }
                    left.append(contentsOf: view.subviews)
                }
            }
        }
        parts.append("views that say they hold the keys: \(holders.isEmpty ? "none" : holders.joined(separator: ", "))")
        parts.append("windows: \(windows.joined(separator: ", "))")
        parts.append("of a menu: \(menus.isEmpty ? "nothing" : menus.sorted().joined(separator: ", "))")
        parts.append(attached())
        return parts.joined(separator: "; ")
    }
}

extension UIResponder {
    fileprivate static weak var probed: UIResponder?

    /// Sent to nobody in particular, this arrives at whatever holds the keys (or at what would be asked first).
    @objc fileprivate dynamic func probeAnswers(_ sender: Any?) { UIResponder.probed = self }

    /// Stands in the place of `becomeFirstResponder` while the probe runs; by then this name leads to the system's own.
    @objc fileprivate dynamic func probeBecomesFirst() -> Bool {
        let done = probeBecomesFirst()
        KeyboardProbe.asked(self, done)
        return done
    }
}
#endif
