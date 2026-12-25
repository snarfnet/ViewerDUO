import XCTest
import UIKit

/// Uses the app the way a reader does, with taps, swipes and long presses, and takes a picture at every stop.
/// Built and run on CI only, from project-flow.yml; the project that is released knows nothing of it.
final class FlowTests: XCTestCase {
    private let app = XCUIApplication()
    private var stop = 0

    private var pictured = false
    private var issues = 0
    private var keyboardNoted = false

    private let guide = "Viewer DUO の使い方", story = "注文の多い料理店"

    override func setUpWithError() throws {
        continueAfterFailure = false
        // The pace of pages that turn themselves begins where a new reader finds it, whatever an earlier test chose;
        // so does the shelf, with covers and not backs, should a try have ended while the books stood the other way.
        app.launchArguments = ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP", "-readerGuideShown", "YES", "-autoTurnSeconds", "20", "-turningHand", "YES",
                               "-spines", "NO"]
        app.launch()
    }

    /// Whatever is held against a test leaves a picture of the screen as it was at that moment, and its words in the
    /// log: not all of it fails the test, and what does not is otherwise never seen.
    override func record(_ issue: XCTIssue) {
        // With the name of the test, and with what the system adds about where it came from: a warning of the app's
        // own (it publishes changes while its views are being made, say) is only worth having if it can be found.
        let more = (issue.detailedDescription ?? "").replacingOccurrences(of: "\n", with: " ⏎ ").prefix(700)
        print("ISSUE \(name) \(issue.type.rawValue) \(issue.compactDescription)\(more.isEmpty ? "" : " — \(more)")")
        if !pictured, issues < 3 {
            issues += 1
            keep(XCUIScreen.main.screenshot(), "issue")
        }
        super.record(issue)
    }

    // MARK: - Tools

    private func snap(_ name: String) {
        stop += 1
        // The whole screen, not the app's own picture: with the device on its side that one is cut out of the screen
        // where the app would be if it stood upright, half of it empty. And should the screen come lying on its side,
        // with or without a note that says so, it is drawn upright here; whatever shrinks it later loses such a note.
        var shot = XCUIScreen.main.screenshot().image
        let side = XCUIDevice.shared.orientation
        if side.isLandscape, shot.size.width < shot.size.height, let pixels = shot.cgImage {
            shot = UIImage(cgImage: pixels, scale: shot.scale, orientation: side == .landscapeRight ? .right : .left)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = shot.scale
        format.opaque = true
        let upright = UIGraphicsImageRenderer(size: shot.size, format: format).image { _ in shot.draw(in: CGRect(origin: .zero, size: shot.size)) }
        let picture = XCTAttachment(image: upright)
        picture.name = String(format: "%02d_%@", stop, name)
        picture.lifetime = .keepAlways
        add(picture)
    }

    private func wait(_ what: String, _ seconds: TimeInterval = 10, until done: () -> Bool) {
        let began = Date(), end = began.addingTimeInterval(seconds)
        func came() -> Bool {
            guard done() else { return false }
            // What came late came all the same; but a machine that needs most of the time it is given is worth knowing of.
            let took = Date().timeIntervalSince(began)
            if took > max(6, seconds * 0.6) { print("SLOW \(name): \(Int(took)) of \(Int(seconds)) s for: \(what)") }
            return true
        }
        while Date() < end {
            if came() { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        if came() { return }
        pictured = true
        snap("stuck")
        let screen = app.frame
        var covered: [(label: String, at: CGPoint)] = []
        for b in app.buttons.allElementsBoundByIndex.prefix(60) {
            let label = b.label, frame = b.frame, free = b.isHittable
            print("STUCK \(label) \(frame) \(free ? "" : "covered")")
            if !free, !label.isEmpty, screen.contains(CGPoint(x: frame.midX, y: frame.midY)) { covered.append((label, CGPoint(x: frame.midX, y: frame.midY))) }
        }
        // A button that stands on the screen and cannot be reached: the picture shows what covers it only if that can
        // be seen. So everything the app holds at that place is named, from the bottom up.
        for (label, point) in covered.prefix(2) {
            for (i, thing) in things(at: point).suffix(40).enumerated() { print("STUCK over \(label) \(String(format: "%02d", i)) \(thing)") }
        }
        print("STUCK page of a book: \(paper.exists ? "there, \(place())" : "none")")
        XCTFail("waited \(Int(seconds)) s for: \(what)")
    }

    /// Everything the app holds at one point of the screen, in the order in which it lies there, each in a line: its
    /// kind, its place, its name. Read off one description of the whole app, which costs one look at it and no more.
    private func things(at point: CGPoint) -> [String] {
        let number = "(-?[0-9.]+)"
        guard let frame = try? NSRegularExpression(pattern: "\\{\\{\(number), \(number)\\}, \\{\(number), \(number)\\}\\}"),
              let address = try? NSRegularExpression(pattern: "0x[0-9a-fA-F]+, ") else { return [] }
        var found: [String] = []
        for line in app.debugDescription.split(separator: "\n") {
            let text = String(line), all = NSRange(text.startIndex..., in: text)
            guard let m = frame.firstMatch(in: text, range: all) else { continue }
            let n = (1...4).compactMap { Range(m.range(at: $0), in: text).flatMap { Double(text[$0]) } }
            guard n.count == 4, CGRect(x: n[0], y: n[1], width: n[2], height: n[3]).contains(point) else { continue }
            let depth = text.prefix { $0 == " " }.count / 2
            let words = address.stringByReplacingMatches(in: text, range: all, withTemplate: "").trimmingCharacters(in: .whitespaces)
            found.append("depth \(depth): \(words.prefix(200))")
        }
        return found
    }

    private func button(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch }

    /// The button that says exactly this: 「表紙で並べる」 is not 「背表紙で並べる」.
    private func exactly(_ label: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch }

    /// The book standing on the shelf, not the card with the book last read.
    private func book(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }

    private func tap(_ label: String) {
        let b = button(label)
        XCTAssertTrue(b.waitForExistence(timeout: 8), "no button “\(label)”")
        b.tap()
    }

    private var pages: XCUIElementQuery { app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["本のページ", "Book page"])) }
    private var paper: XCUIElement { pages.firstMatch }

    /// Page number and number of pages, as VoiceOver would read them.
    private func place(_ element: XCUIElement? = nil) -> (page: Int, count: Int) {
        let numbers = ((element ?? paper).value as? String ?? "").split(separator: "/").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        return numbers.count == 2 ? (numbers[0], numbers[1]) : (0, 0)
    }

    private func at(_ x: Double, _ y: Double) -> XCUICoordinate { paper.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }

    /// A finger drawn across the page at half its height, from one place to another (parts of its width), and lifted
    /// at once. Said in places and not as "a swipe to the left": which page a finger turns has to do with where it is
    /// set down and which way it goes, and both are to be known here.
    private func draw(from a: Double, to b: Double) {
        at(a, 0.5).press(forDuration: 0.05, thenDragTo: at(b, 0.5), withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// Draws a list up or down, slowly and by a measured stretch, until `element` stands well inside the screen:
    /// only there is a tap on it a tap on it. A quick swipe throws a list as far as it will go, and a row that has
    /// run under the bar at the top still has a place, where a tap then meets whatever lies over it.
    private func bringIntoReach(_ element: XCUIElement, _ what: String) {
        let window = app.windows.firstMatch
        // A list makes its rows as they come near; one far down is not there at all yet. Drawn up stretch by stretch
        // it comes into being. (The first stretch may only raise a sheet that stood at half its height.)
        var drawn = 0
        while !element.waitForExistence(timeout: drawn == 0 ? 4 : 1.5), drawn < 12 {
            if drawn == 0 { unasked("over the list in which the \(what) is looked for, before the list is drawn up") }
            let hold = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.82))
            hold.press(forDuration: 0.08, thenDragTo: hold.withOffset(CGVector(dx: 0, dy: -window.frame.height * 0.3)), withVelocity: .slow,
                       thenHoldForDuration: 0.4)
            drawn += 1
        }
        if !element.exists {
            // A keyboard over the list takes the finger that should draw the list: then that is what went wrong.
            if app.keyboards.firstMatch.exists { print("KEYBOARD over the list in which the \(what) was looked for; \(keyboardHolder())") }
            pictured = true
            snap("not_in_the_list")
        }
        XCTAssertTrue(element.exists, "no \(what), though the list was drawn up \(drawn) times")
        for _ in 0..<14 {
            guard element.exists else { break }
            let screen = window.frame, frame = element.frame
            let off = frame.midY - screen.midY
            if abs(off) < screen.height * 0.22 {
                if element.isHittable { return }
                // In its place, but something is still on its way: a sheet rising, a list coming to rest.
                RunLoop.current.run(until: Date().addingTimeInterval(0.7))
                continue
            }
            let by = min(max(off, -screen.height * 0.3), screen.height * 0.3)
            // Taken by the names at the left of the rows: a finger set on a slider would move the slider.
            let hold = window.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5 + by / screen.height / 2))
            hold.press(forDuration: 0.08, thenDragTo: hold.withOffset(CGVector(dx: 0, dy: -by)), withVelocity: .slow, thenHoldForDuration: 0.4)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        pictured = true
        snap("out_of_reach")
        XCTFail("could not bring \(what) into reach: \(element.exists ? "\(element.frame)" : "it is gone")")
    }

    /// Says so, the first time in a test, when a keyboard stands on the screen where nothing has asked for one, and
    /// keeps a picture of it. One has stood over the settings, held by nothing, with no field for words anywhere near,
    /// and kept the list beneath it from being drawn up; nothing told after which step it had come.
    private func unasked(_ here: String) {
        guard !keyboardNoted, app.keyboards.firstMatch.exists else { return }
        keyboardNoted = true
        print("KEYBOARD that nothing asked for, \(here); \(keyboardHolder())")
        snap("keyboard")
    }

    /// Opens a menu that hangs from a button, writes down whether a keyboard stands on the screen with it, and sends
    /// the menu away by choosing what is chosen already. Nothing is asked of it: it is here to find out where the
    /// keyboard comes from that comes up with the reader's menu on these machines. Is it the reader's, or does every
    /// such menu bring one?
    private func menuAndKeyboard(_ label: String, shows other: String, chosen: String, _ here: String) {
        let opener = button(label)
        guard opener.waitForExistence(timeout: 6) else { return print("MENU \(here): no button “\(label)”") }
        let before = app.keyboards.firstMatch.exists
        opener.tap()
        guard button(other).waitForExistence(timeout: 6) else { return print("MENU \(here): it did not open") }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let shown = app.keyboards.firstMatch.exists
        print("MENU \(here): a keyboard before it opened: \(before ? "yes" : "no"); with it open: \(shown ? "yes" : "no")\(shown ? "; " + keyboardHolder() : "")")
        snap("menu_and_keyboard")
        for _ in 0..<2 where button(other).exists {
            let line = button(chosen)
            if line.exists { line.tap() }
            let until = Date().addingTimeInterval(4)
            while button(other).exists, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        print("MENU \(here): a keyboard after it went: \(app.keyboards.firstMatch.exists ? "yes" : "no")\(button(other).exists ? "; the menu is still open" : "")")
    }

    /// What holds the keyboard, in a few words: for the log, when keys did not arrive where they were sent.
    private func keyboardHolder() -> String {
        let holder = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard holder.exists else { return "nothing holds the keyboard" }
        return "the keyboard is held by “\(holder.label)” (a thing of kind \(holder.elementType.rawValue)) at \(holder.frame)"
    }

    /// Whether a field for words holds the keyboard: only then do keys that are struck arrive in one. (To the system
    /// a field to search with is a kind of its own, and so is one of several lines: neither is a "text field".)
    private func aFieldHoldsTheKeyboard() -> Bool {
        let holder = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard holder.exists else { return false }
        let fields: [XCUIElement.ElementType] = [.textField, .searchField, .secureTextField, .textView]
        return fields.contains(holder.elementType)
    }

    /// What is written in a field. An empty one gives the words it shows in place of any; those are not written.
    private func written(in field: XCUIElement) -> String {
        let value = field.value as? String ?? ""
        return value == field.placeholderValue ? "" : value
    }

    /// Types words into a field and looks whether they arrived. On a machine that cannot keep up a tap on the field
    /// takes ten seconds, keys struck while the keyboard is still on its way are lost, and the letters that are not
    /// lost stand in the field long after they were struck. So nothing is struck before the field holds the keyboard,
    /// and the letters are waited for.
    private func type(_ words: String, into field: XCUIElement) {
        let delete = XCUIKeyboardKey.delete.rawValue
        for attempt in 0..<4 {
            if attempt > 0 || !aFieldHoldsTheKeyboard() {
                // Near the field's far end: the caret then stands behind whatever is written there.
                field.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
                let until = Date().addingTimeInterval(8)
                while !aFieldHoldsTheKeyboard(), Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
            }
            guard aFieldHoldsTheKeyboard() else {
                print("TYPED nothing of “\(words)” at try \(attempt + 1): the field was tapped, and \(keyboardHolder())")
                continue
            }
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(0.6 + Double(attempt)))
            // What an earlier try left there is taken out first, letter by letter.
            let left = written(in: field)
            if !left.isEmpty {
                field.typeText(String(repeating: delete, count: left.count))
                let until = Date().addingTimeInterval(5)
                while !written(in: field).isEmpty, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
            }
            field.typeText(words)
            var arrived = written(in: field)
            let until = Date().addingTimeInterval(5 + 2 * Double(attempt))
            while arrived != words, Date() < until {
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                arrived = written(in: field)
            }
            if arrived == words { return }
            print("TYPED “\(words)” at try \(attempt + 1), arrived “\(arrived)”; \(keyboardHolder())")
        }
        XCTFail("the words “\(words)” did not arrive in the field; \(keyboardHolder())")
    }

    /// Holds a book on the shelf until its menu is there. A machine that cannot keep up has taken a finger held
    /// still for a tap, and the book opened: then it is closed again and held once more, for longer.
    private func hold(_ title: String, for item: String) {
        for attempt in 0..<3 {
            XCTAssertTrue(book(title).waitForExistence(timeout: 8), "no book “\(title)” on the shelf")
            let seconds = 1.1 + 0.5 * Double(attempt)
            book(title).press(forDuration: seconds)
            if button(item).waitForExistence(timeout: 5) { return }
            print("NO MENU for \(title) after a press of \(seconds) s")
            if paper.waitForExistence(timeout: 3) { close() }
        }
        XCTFail("held, “\(title)” did not show a menu with “\(item)”")
    }

    /// Takes a book down from the shelf, the way a reader does: by its menu, and by saying yes when asked.
    private func takeDown(_ title: String) {
        hold(title, for: "削除")
        tap("削除")
        let asked = app.alerts.firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 8), "nothing asks before a book is taken down")
        asked.buttons["削除"].tap()
        wait("the book to be gone from the shelf") { !asked.exists && !book(title).exists }
    }

    private func open(_ title: String) {
        tap(title)
        XCTAssertTrue(paper.waitForExistence(timeout: 12), "the book did not open")
        wait("the book to be laid out", 20) { place().count > 2 }
        wait("the controls") { button("ライブラリへ戻る").isHittable }
        behindTheBook("opened from the shelf")
    }

    /// Says which of the shelf's own buttons are still to be found behind an open book, as the tests see the app.
    /// For reading, not for failing. (They are found there. Hiding the dock from VoiceOver by a word of its own did
    /// not take them away, and gave 「２冊を比較」 the place of the whole dock, so that 「本を追加」 lay beneath it.)
    private func behindTheBook(_ how: String) {
        let ofTheShelf = NSPredicate(format: "label IN %@", ["本を追加", "２冊を比較", "Add books", "Compare two books"])
        let found = app.buttons.matching(ofTheShelf).allElementsBoundByIndex.map(\.label)
        print("AUDIT \(name) behind the book, \(how): \(found.isEmpty ? "nothing of the shelf" : found.joined(separator: ", "))")
    }

    /// A tap in the middle of the page brings the controls; if words are selected, a first one lets go of them.
    private func showControls() {
        for _ in 0..<2 where !button("ライブラリへ戻る").isHittable {
            at(0.5, 0.86).tap()
            // They take their time on a machine that cannot keep up, and a second tap that came too early would
            // send them away again.
            let until = Date().addingTimeInterval(4)
            while !button("ライブラリへ戻る").isHittable, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
        }
        wait("the controls") { button("ライブラリへ戻る").isHittable }
    }

    private func close() {
        showControls()
        tap("ライブラリへ戻る")
        wait("the shelf") { button("本を追加").isHittable && !paper.exists }
    }

    private func go(to chapter: String) {
        showControls()
        tap("目次")
        // The line in the list begins with the chapter; the title above the page only ends with the one being read.
        let row = book(chapter)
        XCTAssertTrue(row.waitForExistence(timeout: 6), "no chapter \(chapter) in the list")
        snap("contents")
        row.tap()
        wait("the list to close") { !button("完了").exists }
    }

    // MARK: - From outside

    /// A long press on the icon leads straight back to the page.
    func testFromTheIcon() {
        open(guide)
        // From the first page, wherever an earlier try left the book. The page after it begins the first chapter in
        // whatever type the book is set, and only of such a place does the number of its page say where it is:
        // started from its icon the app speaks the language of the telephone, not the one it is given here, and that
        // sets the same book in another type, with other pages. (A second try that began one page on has looked for
        // the third page where the book, rightly, lay open at the second.)
        var back = 0
        while back < 12, place().page > 1 {
            let was = place().page
            at(0.04, 0.5).tap()
            wait("a page back, towards the first") { place().page < was }
            back += 1
        }
        at(0.96, 0.5).tap()
        wait("the second page") { place().page == 2 }
        let page = place().page
        close()
        XCUIDevice.shared.press(.home)
        chooseInIconMenu(guide)
        wait("the book to open where it was left", 20) { paper.exists && place().page == page }
        // The page is there for the machine a moment before it is there for the eye: the picture is of the latter.
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        snap("straight_in")
        behindTheBook("straight in from the icon")

        // Once more with the app not running at all.
        close()
        XCUIDevice.shared.press(.home)
        app.terminate()
        chooseInIconMenu(guide, closed: true)
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20), "the app did not start")
        wait("the book to open from nothing", 40) { paper.exists && place().page == page }
        // The page is known before it is seen: the cover is still on its way from the shelf, and on a machine that
        // has only just started the app that way is long.
        RunLoop.current.run(until: Date().addingTimeInterval(6))
        snap("from_nothing")
        behindTheBook("from nothing")
    }

    private func chooseInIconMenu(_ words: String, closed: Bool = false) {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The icon is on one page of the Home screen, and there is another of it in the App Library. The one that can
        // be touched is the one to press; the first one found may be neither on the screen nor of any size.
        let icons = home.icons.matching(NSPredicate(format: "label == %@ OR identifier == %@", "Viewer DUO", "Viewer DUO"))
        func inReach() -> XCUIElement? {
            for i in 0..<min(icons.count, 6) {
                let icon = icons.element(boundBy: i)
                if icon.exists, icon.isHittable, icon.frame.width > 20 { return icon }
            }
            return nil
        }
        func reach() -> XCUIElement? {
            // The Home screen is still on its way in when the button has only just been pressed.
            var found: XCUIElement?
            let settled = Date().addingTimeInterval(4)
            while found == nil, Date() < settled {
                found = inReach()
                if found == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
            }
            for turn in 0..<10 where found == nil {
                // Through the pages to the last, then all the way back.
                if turn < 4 { home.swipeLeft() } else { home.swipeRight() }
                RunLoop.current.run(until: Date().addingTimeInterval(1))
                found = inReach()
            }
            return found
        }
        XCTAssertTrue(icons.firstMatch.waitForExistence(timeout: 10), "no icon")
        let item = home.buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
        // Pressed long enough for the menu, but not so long that the icons begin to tremble, ready to be moved about.
        // How long that is depends on how fast the machine is; so it is tried, and what came of it is looked at.
        var tried = 0
        for seconds in [1.0, 0.7, 1.3, 0.6] {
            guard let icon = reach() else {
                keep(XCUIScreen.main.screenshot(), "no_icon")
                XCTFail("the icon is on no page of the Home screen; \(icons.count) of it known")
                return
            }
            tried += 1
            icon.press(forDuration: seconds)
            if item.waitForExistence(timeout: 5) { break }
            keep(XCUIScreen.main.screenshot(), "no_menu_\(tried)")
            print("NO MENU after a press of \(seconds) s")
            if app.state == .runningForeground {
                // Taken for a tap: the app has come to the front.
                if closed { app.terminate() } else { XCUIDevice.shared.press(.home) }
            } else {
                // The icons tremble, or a menu without the book in it is open. The Home button puts an end to both.
                XCUIDevice.shared.press(.home)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(2))
        }
        keep(XCUIScreen.main.screenshot(), "icon_menu")
        XCTAssertTrue(item.exists, "“\(words)” is not in the icon's menu, pressed \(tried) times")
        item.tap()
    }

    /// A picture of the whole screen, whatever app is on it.
    private func keep(_ shot: XCUIScreenshot, _ name: String) {
        stop += 1
        let picture = XCTAttachment(screenshot: shot)
        picture.name = String(format: "%02d_%@", stop, name)
        picture.lifetime = .keepAlways
        add(picture)
    }

    // MARK: - Classics

    /// From the first words of a book to its first page. Needs the network, as it does for every reader.
    func testClassics() {
        // From a shelf without the work: a try that ended after fetching it has left it there, and its line among
        // the works found would be taken for the book on the shelf behind them.
        let work = "走れメロス"
        XCTAssertTrue(button("名作文庫").waitForExistence(timeout: 8), "no shelf")
        if book(work).exists {
            print("LEFT BEHIND by an earlier try: \(work) on the shelf")
            takeDown(work)
        }
        tap("名作文庫")
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "書き出しで出会う")).firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the classics did not open")
        snap("classics")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait("the slip to turn over") { button("」を読む").exists }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("turned")

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field")
        type("はしれめろす", into: field)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "走れメロス", "太宰治")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 60), "走れメロス was not found by its reading")
        snap("found")
        row.tap()
        wait("the page of the work") { button("本棚に置く").isHittable }
        snap("work")
        tap("本棚に置く")
        // It arrives, or the reader is told that it did not and to try again in a while, and does so: a simulator that
        // has only just started may have no line yet. What the network answered each time is kept and printed.
        let told = app.alerts.firstMatch
        var answers: [String] = []
        for attempt in 1...3 {
            wait("the work to be fetched", 150) { button("本棚にあります").exists || told.exists }
            guard told.exists else { break }
            answers.append(told.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " / "))
            print("NOT FETCHED \(attempt): \(answers.last ?? "")")
            snap("not_fetched")
            told.buttons.firstMatch.tap()
            wait("the words to go away") { !told.exists }
            guard attempt < 3 else { break }
            RunLoop.current.run(until: Date().addingTimeInterval(10))
            tap("本棚に置く")
        }
        XCTAssertTrue(button("本棚にあります").exists, "the work was not fetched: " + answers.joined(separator: " | "))
        tap("「走れメロス」を読む")
        wait("the book to open", 20) { paper.exists && place().count > 2 }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("opened")
        close()
        XCTAssertTrue(book(work).exists, "the work stands on the shelf")
        snap("shelf")
        // And taken down again, the shelf is as the test found it.
        takeDown(work)
        snap("taken_down")
    }

    // MARK: - Reading

    func testTurning() {
        snap("shelf")
        open(guide)
        snap("open")
        go(to: "第一章")
        var from = place().page
        at(0.96, 0.5).tap()
        wait("a tap on the edge to turn the page") { place().page == from + 1 }
        wait("the controls to step aside") { !button("ライブラリへ戻る").isHittable }

        at(0.96, 0.5).tap()
        at(0.96, 0.5).tap()
        wait("two quick taps to turn two pages") { place().page == from + 3 }
        from = place().page
        draw(from: 0.78, to: 0.3)
        wait("a swipe to turn the page") { place().page == from + 1 }
        draw(from: 0.22, to: 0.7)
        wait("a swipe back") { place().page == from }
        // The finger turns the page the way it goes, on whichever half it was set down: the thumb of the hand that
        // holds the telephone does not reach across.
        draw(from: 0.42, to: 0.08)
        wait("a swipe onward that begins on the left half") { place().page == from + 1 }
        draw(from: 0.58, to: 0.92)
        wait("a swipe back that begins on the right half") { place().page == from }

        // A corner lifted and put down again.
        // Slowly: at the speed called slow, a machine that does not keep time makes a flick of it now and then.
        at(0.92, 0.8).press(forDuration: 0.05, thenDragTo: at(0.74, 0.76), withVelocity: XCUIGestureVelocity(rawValue: 120), thenHoldForDuration: 1)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(place().page, from, "a page let go early falls back")

        // Turned over and held there, the page is followed by others until the finger goes up.
        at(0.92, 0.6).press(forDuration: 0.05, thenDragTo: at(0.12, 0.6), withVelocity: .default, thenHoldForDuration: 6)
        wait("more pages to follow") { place().page > from + 4 }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        let far = place().page
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(place().page, far, "the pages stop when the finger is lifted")
        snap("riffled")
        tap("\(from)ページに戻る")
        wait("the page where the riffle began") { place().page == from }

        at(0.5, 0.5).tap()
        wait("a tap in the middle to bring the controls back") { button("ライブラリへ戻る").isHittable }
        go(to: "第四章")
        XCTAssertGreaterThan(place().page, from + 1, "a chapter further on")
        wait("the way back") { button("ページに戻る").isHittable }
        snap("way_back")
        tap("ページに戻る")
        wait("the old page") { place().page == from }

        tap("しおりを挟む")
        wait("the bookmark") { button("しおりを外す").exists }
        snap("ribbon")
        tap("しおりを外す")

        close()
        snap("shelf_after")
    }

    /// The hand that turns the page can be sent away in the settings, and pages turn without it as they did before.
    func testWithoutTheHand() {
        open(guide)
        go(to: "第二章")
        var from = place().page
        at(0.96, 0.5).tap()
        // With luck the hand is still over the page; nothing depends on it.
        snap("hand")
        wait("the hand to turn the page") { place().page == from + 1 }

        func handSwitch(_ on: Bool) {
            showControls()
            unasked("with the controls shown, before the menu (the hand is to go \(on ? "on" : "off"))")
            tap("表示と設定")
            let settings = exactly("設定")
            XCTAssertTrue(settings.waitForExistence(timeout: 6), "no settings in the menu")
            unasked("with the menu open (the hand is to go \(on ? "on" : "off"))")
            settings.tap()
            let hand = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "手でめくる")).firstMatch
            bringIntoReach(hand, "switch for the hand in the settings")
            snap(on ? "switch_back" : "switch")
            if (hand.value as? String == "1") != on { hand.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
            // Asked only of a switch that is there: should the tap have sent the settings away, the wait says so.
            wait("the switch to go \(on ? "on" : "off")") { hand.exists && (hand.value as? String == "1") == on }
            tap("完了")
            wait("the settings to close") { !hand.exists }
        }
        handSwitch(false)
        from = place().page
        at(0.96, 0.5).tap()
        wait("the page to turn without a hand") { place().page == from + 1 }
        at(0.04, 0.5).tap()
        wait("and back") { place().page == from }
        handSwitch(true)
        close()
    }

    /// Not yet a test of the app: it finds out, on the machines these run on, what the keyboard of the screen has to
    /// do with the reader's menu. It comes up with that menu there and not with the shelf's, and from outside nothing
    /// says why. So the app is asked to write down who is asked to hold the keys and from where the keyboard is
    /// called (KeyboardProbe, in builds for these tests only), and the menu is opened with the page listening for
    /// keys as it does, and with the page told not to. It is also seen whether keys struck on a keyboard with keys
    /// reach the page here at all: after the menus, since a key struck may change what these machines take to be
    /// attached. Whatever is seen is written down; nothing is held against the app.
    ///
    /// Named to come last among the tests it runs with, for the same reason.
    func testWhereTheKeyboardComesFrom() {
        let usual = app.launchArguments
        func begin(_ how: String, _ more: [String]) {
            app.terminate()
            app.launchArguments = usual + ["-keyboardProbe", "YES", "-probeTag", how.replacingOccurrences(of: " ", with: "_")] + more
            app.launch()
            open(guide)
        }
        func menu(_ how: String, _ picture: String) {
            showControls()
            let before = app.keyboards.firstMatch.exists
            tap("表示と設定")
            let settings = exactly("設定")
            guard settings.waitForExistence(timeout: 6) else { return print("MENU \(how): it did not open") }
            RunLoop.current.run(until: Date().addingTimeInterval(1.5))
            let shown = app.keyboards.firstMatch.exists
            print("MENU \(how): a keyboard before it opened: \(before ? "yes" : "no"); with it open: \(shown ? "yes" : "no")\(shown ? "; " + keyboardHolder() : "")")
            snap(picture)
            // The menu goes with a tap beside it: at the very top, where nothing of the reader waits for a finger.
            for x in [0.5, 0.3] where settings.exists {
                app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.02)).tap()
                let until = Date().addingTimeInterval(4)
                while settings.exists, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            let left = app.keyboards.firstMatch.exists
            print("MENU \(how): a keyboard after it went: \(left ? "yes" : "no")\(settings.exists ? "; the menu is still open" : "")")
            if left { snap("keyboard_left") }
        }
        func keys(_ how: String) {
            var from = place().page
            for (key, called) in [(XCUIKeyboardKey.space.rawValue, "the long key"), (XCUIKeyboardKey.rightArrow.rawValue, "the arrow to the right")] {
                // Should these machines not let a key be struck where no field waits for one, that is not the app's.
                let lenient = XCTExpectedFailure.Options()
                lenient.isStrict = false
                XCTExpectFailure("a key struck with no field to take it", options: lenient) {
                    app.typeKey(key, modifierFlags: [])
                }
                let until = Date().addingTimeInterval(6)
                while place().page == from, Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.3)) }
                let now = place().page
                print("KEYS \(how): \(called) \(now == from ? "turned nothing" : "turned the page from \(from) to \(now)")")
                from = now
            }
        }
        begin("the page listening for keys", [])
        menu("with the page listening for keys", "menu_listening")
        begin("the page not listening", ["-pageDoesNotListen", "YES"])
        menu("with the page not listening", "menu_not_listening")
        keys("with the page not listening")
        begin("the page listening for keys again", [])
        keys("with the page listening for keys")
        menu("with the page listening for keys, after keys were struck", "menu_after_keys")
        // The app as whatever comes next expects it: started the usual way.
        app.terminate()
        app.launchArguments = usual
    }

    /// Pages that turn themselves, at a pace the reader sets.
    func testTurnsByItself() {
        open(guide)
        go(to: "第一章")
        // Read before the panel covers the page.
        let from = place().page
        showControls()
        tap("聴く・自動")
        let longer = button("長くする")
        XCTAssertTrue(longer.waitForExistence(timeout: 8), "no way to choose the time for a page")
        func pace(_ words: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", words)).firstMatch
        }
        wait("the usual pace of twenty seconds") { pace("20秒ごと").exists }
        longer.tap()
        wait("one step longer") { pace("25秒ごと").exists }
        button("短くする").tap()
        button("短くする").tap()
        wait("two steps shorter") { pace("19秒ごと").exists }
        snap("pace")
        tap("5秒")
        wait("the panel to step aside") { !longer.exists }
        wait("the page to turn by itself", 30) { place().page == from + 1 }
        snap("by_itself")
        tap("自動読書を止める")
        wait("the sign to go") { !button("自動読書を止める").exists }

        // The hand alone can be sent away, right where the pages are set going; they turn all the same.
        showControls()
        tap("聴く・自動")
        let hand = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "手でめくる")).firstMatch
        XCTAssertTrue(hand.waitForExistence(timeout: 8), "no switch for the hand beside the pace")
        if hand.value as? String == "1" { hand.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() }
        wait("the hand to be sent away") { hand.value as? String == "0" }
        snap("no_hand")
        tap("5秒")
        wait("the panel to step aside again") { !longer.exists }
        wait("a page to turn without the hand", 30) { self.place().page == from + 2 }
        tap("自動読書を止める")
        wait("the sign to go again") { !self.button("自動読書を止める").exists }
        close()
    }

    func testWritingInTheBook() {
        open(guide)
        // On a page that is known to have words where the finger goes down, the first of the first chapter: wherever
        // the test before this one left the book, one page on from there may be the short last page of a chapter.
        // A page on and back again, and the controls have stepped aside as they have for a reader who is reading.
        go(to: "第一章")
        let page = place().page
        at(0.96, 0.5).tap()
        wait("a page on") { place().page == page + 1 }
        at(0.04, 0.5).tap()
        wait("and back to the page with the words") { place().page == page }
        let words = at(0.5, 0.42)
        words.press(forDuration: 0.9)
        wait("the marker colours") { button("黄色のマーカー").isHittable }
        snap("selected")
        tap("黄色のマーカー")
        wait("the menu to go") { !button("黄色のマーカー").exists }
        words.tap()
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "メモを書く")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 6), "a tap on the mark opens its note")
        note.tap()
        note.typeText("memo")
        snap("note")
        tap("削除")
        wait("the note to close") { !note.exists }
        close()
    }

    func testLookAndSearch() {
        open(guide)
        let before = place().count
        tap("見た目")
        XCTAssertTrue(button("文字を大きく").waitForExistence(timeout: 6), "no look panel")
        for _ in 0..<4 { button("文字を大きく").tap() }
        wait("larger type to need more pages", 15) { place().count > before }
        snap("larger")
        for _ in 0..<4 { button("文字を小さく").tap() }
        wait("the old number of pages", 15) { place().count == before }
        // The panel is pulled down by its upper edge. A tap above it would not do: there the page stays the page.
        let row = button("文字を大きく").frame
        let edge = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.midX, dy: row.minY - 92))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        if button("文字を大きく").exists { button("文字を大きく").swipeDown(velocity: .fast) }
        wait("the panel to go") { !button("文字を大きく").exists }

        showControls()
        tap("検索")
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6), "no search field")
        type("iPhone", into: field)
        field.typeText("\n")
        let hit = app.cells.element(boundBy: 1)
        // The keyboard still standing after the key to search: that key was lost too.
        if !hit.waitForExistence(timeout: 8), app.keyboards.firstMatch.exists { field.typeText("\n") }
        XCTAssertTrue(hit.waitForExistence(timeout: 8), "nothing found")
        snap("results")
        hit.tap()
        wait("the steps through the results") { button("次の結果").isHittable }
        snap("found")
        tap("次の結果")
        tap("検索を終える")
        close()
    }

    /// A book set vertically is bound on the right and read towards the left.
    func testVerticalBook() {
        open(story)
        let from = place().page
        at(0.04, 0.5).tap()
        wait("a tap on the left edge to go on") { place().page == from + 1 }
        draw(from: 0.22, to: 0.7)
        wait("a swipe to the right to go on") { place().page == from + 2 }
        // From the middle and from the right half as well: that is where the right thumb is.
        draw(from: 0.5, to: 0.84)
        wait("a swipe to the right from the middle to go on") { place().page == from + 3 }
        draw(from: 0.6, to: 0.94)
        wait("a swipe to the right from the right half to go on") { place().page == from + 4 }
        draw(from: 0.4, to: 0.06)
        wait("a swipe to the left from the left half to go back") { place().page == from + 3 }
        draw(from: 0.5, to: 0.16)
        wait("a swipe to the left from the middle to go back") { place().page == from + 2 }
        snap("vertical")
        at(0.5, 0.4).press(forDuration: 0.9)
        wait("the marker colours") { button("青のマーカー").isHittable }
        snap("vertical_selected")
        close()
    }

    /// The phone lying on its side: low screens are where panels and cards run out of room.
    func testLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        wait("the shelf to turn") { app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("shelf")
        open(guide)
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("open")
        let from = place().page
        at(0.96, 0.5).tap()
        wait("the page to turn") { place().page > from }
        wait("the controls to step aside") { !button("ライブラリへ戻る").isHittable }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("turned")
        showControls()
        tap("表示と設定")
        tap("操作のしかた")
        wait("the guide") { button("読みはじめる").exists }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("guide")
        app.swipeUp()
        tap("読みはじめる")
        wait("the guide to go") { !button("読みはじめる").exists }
        tap("見た目")
        XCTAssertTrue(button("文字を大きく").waitForExistence(timeout: 6), "no look panel")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("look")
    }

    // MARK: - Shelf

    func testShelf() {
        let favorites = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "お気に入り 1")).firstMatch
        /// The menu of the book takes its star off again, and the filter goes with the last favourite.
        func takeTheStarOff() {
            tap("お気に入りを解除")
            wait("the filter for favorites to go") { !favorites.exists && !button("お気に入りを解除").exists }
        }
        // Held for a line that the menu has with or without the star, and the shelf never: the filter for
        // favourites says 「お気に入り」 too.
        hold(story, for: "表紙を替える")
        // A try that ended early has left the star on the book: the same line of the menu would take it off now.
        if button("お気に入りを解除").exists {
            print("LEFT BEHIND by an earlier try: the star on \(story)")
            takeTheStarOff()
            hold(story, for: "お気に入りに追加")
        }
        snap("menu")
        tap("お気に入りに追加")
        wait("the filter for favorites") { favorites.exists }
        // Its far end may still be beyond the edge of the row.
        favorites.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).tap()
        wait("only the favorite") { book(story).exists && !book(guide).exists }
        snap("favorites")
        tap("すべて")

        tap("読書の記録")
        XCTAssertTrue(app.staticTexts.firstMatch.waitForExistence(timeout: 6))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("journal")
        app.swipeUp()
        snap("journal_below")
        tap("完了")

        tap("設定")
        XCTAssertTrue(button("大理石").waitForExistence(timeout: 6), "no desks to choose from")
        button("大理石").tap()
        snap("settings")
        tap("完了")
        wait("the shelf") { button("本を追加").isHittable }
        snap("marble")

        // The star comes off the way it went on, and the shelf is as the test found it.
        hold(story, for: "お気に入りを解除")
        takeTheStarOff()
        snap("star_off")

        // Last, so that whatever it brings up lies over nothing that is still to be done: no book was opened in this
        // test, and no page is there to listen for keys.
        menuAndKeyboard("並べ替え", shows: "タイトル順", chosen: "最近開いた順", "of the order, at the shelf, with no book opened")
    }

    /// Backs instead of covers: the first tap turns a book round, the second one opens it.
    func testSpines() {
        // Right below these buttons lies the card of the book last read; it must not take what is meant for them.
        XCTAssertTrue(exactly("背表紙で並べる").waitForExistence(timeout: 8), "no button for the backs")
        exactly("背表紙で並べる").tap()
        wait("the backs of the books") { exactly("表紙で並べる").exists && book(guide).isHittable && !paper.exists }
        snap("backs")
        book(guide).tap()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("face")
        XCTAssertFalse(paper.exists, "the first tap only turns it round")
        book(guide).tap()
        wait("the book to open", 20) { paper.exists && place().count > 2 }
        close()
        snap("back_in_place")
        exactly("表紙で並べる").tap()
        wait("the covers") { exactly("背表紙で並べる").exists && book(guide).isHittable }
    }

    /// Another binding from the menu of a book, and back again.
    func testCover() {
        hold(story, for: "表紙を替える")
        tap("表紙を替える")
        wait("the covers to choose from") { button("七宝").isHittable }
        tap("七宝")
        tap("臙脂")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("covers")
        tap("完了")
        wait("the shelf") { button("本を追加").isHittable }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("bound")
        hold(story, for: "表紙を替える")
        tap("表紙を替える")
        wait("the binding to be known") { button("七宝").isSelected && button("臙脂").isSelected }
        tap("おまかせ")
        tap("完了")
        wait("the shelf") { button("本を追加").isHittable }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        snap("as_it_was")
    }

    func testTwoBooksTurnTogether() {
        tap("２冊を比較")
        tap(guide)
        tap(story)
        wait("two books", 20) { pages.count == 2 && place(pages.element(boundBy: 0)).count > 2 && place(pages.element(boundBy: 1)).count > 2 }
        let first = pages.element(boundBy: 0), second = pages.element(boundBy: 1)
        let a = place(first).page, b = place(second).page
        tap("2冊をいっしょにめくる")
        first.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.5)).tap()
        wait("both books to turn") { place(first).page == a + 1 && place(second).page == b + 1 }
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        snap("together")
    }

    // MARK: - Everybody

    /// Lists what Apple's own check finds; for reading, not for failing.
    func testAudit() throws {
        func audit(_ screen: String) throws {
            try app.performAccessibilityAudit { issue in
                print("AUDIT \(screen): \(issue.compactDescription) — \(issue.element?.label ?? "?") \(issue.element.map { "\($0.frame)" } ?? "")")
                return true
            }
        }
        try audit("shelf")
        open(guide)
        try audit("reader")
        tap("見た目")
        _ = button("文字を大きく").waitForExistence(timeout: 6)
        try audit("look")
    }
}
