import SwiftUI
import MetalKit
import UIKit
import GameController

/// SwiftUI wrapper around the Metal page-curl surface.
struct PageCurlView: UIViewRepresentable {
    @ObservedObject var controller: CurlController
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.displayScale) private var displayScale

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeUIView(context: Context) -> MTKView {
        let view: CurlMTKView = CurlMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
        view.sampleCount = 4
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.clearDepth = 1
        view.isOpaque = false
        view.backgroundColor = .clear
        view.layer.isOpaque = false
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.framebufferOnly = true
        view.delegate = context.coordinator
        view.isMultipleTouchEnabled = false
        if let device = view.device, let renderer = CurlRenderer(device: device, colorFormat: view.colorPixelFormat, sampleCount: view.sampleCount) {
            context.coordinator.renderer = renderer
            controller.attach(renderer: renderer, view: view)
        }
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        pinch.delegate = context.coordinator
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        let double = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        double.numberOfTapsRequired = 2
        double.delegate = context.coordinator
        view.addGestureRecognizer(double)
        let single = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.singleTap(_:)))
        single.require(toFail: double)
        single.delegate = context.coordinator
        view.addGestureRecognizer(single)
        // Taps on the edges turn the page at once; only the middle has to wait and see whether a second tap follows.
        let edge = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.edgeTap(_:)))
        edge.delegate = context.coordinator
        view.addGestureRecognizer(edge)
        context.coordinator.edge = edge
        // Held still, a finger picks up words (or the magnifying glass on a picture) instead of the sheet.
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.longPress(_:)))
        press.minimumPressDuration = 0.34
        press.allowableMovement = 9
        press.delegate = context.coordinator
        view.addGestureRecognizer(press)
        context.coordinator.view = view
        let c = controller
        // The hand that turns the page lies over the paper and under everything else on the screen.
        let hand = HandView(frame: view.bounds)
        hand.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(hand)
        c.onHand = { [weak hand, weak c] pose in
            hand?.dim = c?.style.paper.isDark ?? false
            hand?.show(pose)
        }
        // Hardware keyboard and VoiceOver turn pages through the same animated path as a tap.
        view.onStep = { [weak c] direction in _ = c?.turn(direction: direction) }
        view.onActivate = { [weak c] in c?.onCenterTap?() }
        view.onCommand = { [weak c] command in c?.onCommand?(command) }
        view.isAccessibilityElement = true
        view.accessibilityTraits = .adjustable
        view.accessibilityLabel = L10n.bookPage
        view.accessibilityHint = L10n.pageTurnA11yHint
        #if DUO_HINGE_SDK
        if #available(iOS 27.1, *) {
            // Folding or unfolding iPhone Duo moves the division region; lay the book out again when it does.
            let hinge = UIHingeInteraction { [weak coordinator = context.coordinator] _, _ in
                coordinator?.pushEnvironment()
            }
            view.addInteraction(hinge)
        }
        #endif
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {
        context.coordinator.regularWidth = hSize == .regular
        context.coordinator.displayScale = displayScale
        context.coordinator.pushEnvironmentSoon()
        if let v = view as? CurlMTKView {
            v.rightToLeft = controller.rightToLeft
            v.accessibilityValue = "\(controller.page + 1) / \(controller.pageCount)"
            v.takeKeyboardFocusIfFree()
        }
    }

    static func dismantleUIView(_ view: MTKView, coordinator: Coordinator) {
        coordinator.controller.stopAnimating()
    }

    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {
        let controller: CurlController
        var renderer: CurlRenderer?
        weak var view: MTKView?
        var regularWidth = false
        var displayScale: CGFloat = 2
        weak var edge: UITapGestureRecognizer?
        private var panActive = false
        /// Where the finger that may become a drag was set down.
        private var panDown: CGPoint?
        private var pinchFired = false

        init(controller: CurlController) {
            self.controller = controller
        }

        /// The same, once the views have been made. SwiftUI calls here while it is making them (and gives the view
        /// its size in the same breath), and what the controller finds out it publishes: published in the middle of
        /// that, a change is not allowed and may be lost. A page drawn before then asks for itself, in `draw(in:)`.
        func pushEnvironmentSoon() {
            DispatchQueue.main.async { [weak self] in self?.pushEnvironment() }
        }

        func pushEnvironment() {
            guard let view else { return }
            let fold = Self.verticalFold(in: view)
            controller.updateEnvironment(viewSize: view.bounds.size, regularWidth: regularWidth, displayScale: displayScale,
                                         hingeX: fold?.x, hingeGap: fold?.gap ?? 0)
        }

        /// The fold of an open iPhone Duo when it runs top to bottom through this view; it becomes the spine.
        static func verticalFold(in view: UIView) -> (x: CGFloat, gap: CGFloat)? {
            #if DUO_HINGE_SDK
            guard #available(iOS 27.1, *) else { return nil }
            let bounds = view.bounds
            for r in view.reservedRegions(kind: .division) where r.isActive {
                let f = r.frame
                guard f.height >= f.width, f.midX > bounds.minX + 40, f.midX < bounds.maxX - 40 else { continue }
                return (f.midX - bounds.minX, f.width + r.margins.left + r.margins.right)
            }
            #endif
            return nil
        }

        // MARK: MTKViewDelegate

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            pushEnvironmentSoon()
        }

        func draw(in view: MTKView) {
            guard let renderer else { return }
            if view.bounds.size != .zero, controller.engine.layout.viewSize != view.bounds.size {
                pushEnvironment()
            }
            renderer.draw(in: view, scene: controller.buildScene())
        }

        // MARK: Gestures

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let view else { return }
            let p = g.location(in: view)
            switch g.state {
            case .began:
                // The way the finger has come since it was set down. The system does not say: it counts the way
                // from where it took the movement for a drag, and that is nothing yet when the drag begins. (So a
                // drag was always turned by the side it began on, whichever way it went.)
                var gone = panDown.map { CGPoint(x: p.x - $0.x, y: p.y - $0.y) } ?? g.translation(in: view)
                if abs(gone.x) + abs(gone.y) < 4 {
                    // Not known, or next to nothing: the way it is going now, as far as it goes in a thirtieth of a second.
                    let v = g.velocity(in: view)
                    gone = CGPoint(x: v.x / 30, y: v.y / 30)
                }
                panDown = nil
                panActive = controller.panBegan(at: p, moving: gone)
            case .changed:
                if panActive { controller.panMoved(to: p) }
            case .ended, .cancelled, .failed:
                if panActive {
                    // A drag the system broke off was no flick: the page goes to whichever side it is nearer to.
                    controller.panEnded(velocity: g.state == .ended ? g.velocity(in: view) : .zero)
                }
                panActive = false
            default:
                break
            }
        }

        /// Spreading two fingers on a page opens it in the zoom viewer (same as a double tap); closing them steps back
        /// and shows all pages.
        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            guard let view else { return }
            switch g.state {
            case .began:
                pinchFired = false
                if panActive {
                    controller.panEnded(velocity: .zero)
                    panActive = false
                }
            case .changed:
                if !pinchFired, g.scale > 1.12 {
                    pinchFired = true
                    controller.doubleTap(at: g.location(in: view))
                } else if !pinchFired, g.scale < 0.8 {
                    pinchFired = true
                    controller.onPinchIn?()
                }
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let view else { return true }
            let p = g.location(in: view)
            if g is UITapGestureRecognizer { return (controller.turnDirection(forTapAt: p) != nil) == (g === edge) }
            // A finger resting on the outer margin is about to turn the page.
            if g is UILongPressGestureRecognizer { return controller.canPress(at: p) }
            return true
        }

        /// The double tap in the middle must not hold back a tap on the edge, so it does not even look at touches there.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let view else { return true }
            // The first finger of what may become a drag: where it is set down is kept for `pan`.
            if g is UIPanGestureRecognizer, g.numberOfTouches == 0 { panDown = touch.location(in: view) }
            guard g is UITapGestureRecognizer else { return true }
            return (controller.turnDirection(forTapAt: touch.location(in: view)) != nil) == (g === edge)
        }

        @objc func longPress(_ g: UILongPressGestureRecognizer) {
            guard let view else { return }
            let p = g.location(in: view)
            switch g.state {
            case .began: controller.pressBegan(at: p)
            case .changed: controller.pressMoved(to: p)
            case .ended, .cancelled, .failed: controller.pressEnded()
            default: break
            }
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            g is UIPinchGestureRecognizer || other is UIPinchGestureRecognizer
        }

        @objc func singleTap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            controller.tap(at: g.location(in: view))
        }

        @objc func edgeTap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            controller.tapEdge(at: g.location(in: view))
        }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            controller.doubleTap(at: g.location(in: view))
        }
    }
}

/// What a hardware keyboard can ask of the reader besides turning pages.
enum ReaderCommand: String, CaseIterable {
    case close, contents, search, bookmark, larger, smaller, back

    var title: String {
        switch self {
        case .close: return L10n.back
        case .contents: return L10n.chapters
        case .search: return L10n.search
        case .bookmark: return L10n.t("しおりを挟む・外す", "Toggle bookmark")
        case .larger: return L10n.t("文字を大きく", "Larger text")
        case .smaller: return L10n.t("文字を小さく", "Smaller text")
        case .back: return L10n.t("元のページに戻る", "Return to previous page")
        }
    }

    var key: (input: String, modifiers: UIKeyModifierFlags) {
        switch self {
        case .close: return (UIKeyCommand.inputEscape, [])
        case .contents: return ("t", .command)
        case .search: return ("f", .command)
        case .bookmark: return ("d", .command)
        case .larger: return ("+", .command)
        case .smaller: return ("-", .command)
        case .back: return ("[", .command)
        }
    }
}

/// MTKView that reports layout changes so the book can be re-fitted when the window resizes or folds.
/// It also takes arrow keys / space from a hardware keyboard and VoiceOver's adjust gesture.
final class CurlMTKView: MTKView {
    /// +1 turns forward in reading order, -1 back.
    var onStep: ((Int) -> Void)?
    var onActivate: (() -> Void)?
    var onCommand: ((ReaderCommand) -> Void)?
    /// In a right-to-left book the left arrow key moves forward.
    var rightToLeft = false

    override func layoutSubviews() {
        super.layoutSubviews()
        setNeedsDisplay()
    }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { true }

    private var watchingForKeyboards = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, !watchingForKeyboards {
            watchingForKeyboards = true
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(keyboardsChanged(_:)), name: .GCKeyboardDidConnect, object: nil)
            center.addObserver(self, selector: #selector(keyboardsChanged(_:)), name: .GCKeyboardDidDisconnect, object: nil)
        }
        takeKeyboardFocusIfFree()
    }

    /// Whether a keyboard with keys is attached, as GameController tells it.
    private var keysAreAttached: Bool {
        #if DEBUG
        // A simulator always has one. A test that wants the page as it is on a telephone held in the hand says so.
        if UserDefaults.standard.object(forKey: "keyboardAttached") != nil { return UserDefaults.standard.bool(forKey: "keyboardAttached") }
        #endif
        return GCKeyboard.coalesced != nil
    }

    /// Becomes first responder unless a sheet is up (its text field must keep the keyboard), and only while a keyboard
    /// with keys is attached: without one there is nothing to listen for.
    ///
    /// The page used to hold this place always. Then a menu that opened over the reader brought the keyboard of the
    /// screen up with it, over the menu's lower end and the controls: when a menu comes, iOS 26 shows the keyboard
    /// again for whatever holds the keys, and gives one to a page that takes no letters all the same. With nothing
    /// holding the keys the menu comes alone; and where keys of a keyboard are in use, the system keeps the keyboard
    /// of the screen away by itself (both seen in the tests that tap through the app: testWithAKeyboard).
    func takeKeyboardFocusIfFree() {
        guard window != nil, !isFirstResponder, keysAreAttached else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window, !self.isFirstResponder, self.keysAreAttached,
                  window.rootViewController?.presentedViewController == nil else { return }
            self.becomeFirstResponder()
        }
    }

    /// A keyboard was attached or taken away while the book lay open.
    @objc private func keyboardsChanged(_ note: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.keysAreAttached {
                self.takeKeyboardFocusIfFree()
            } else if self.isFirstResponder {
                self.resignFirstResponder()
            }
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        let left = UIKeyCommand(title: rightToLeft ? L10n.nextPage : L10n.previousPage, action: #selector(keyLeft),
                                input: UIKeyCommand.inputLeftArrow)
        let right = UIKeyCommand(title: rightToLeft ? L10n.previousPage : L10n.nextPage, action: #selector(keyRight),
                                 input: UIKeyCommand.inputRightArrow)
        let commands = [
            left, right,
            UIKeyCommand(action: #selector(keyForward), input: " "),
            UIKeyCommand(action: #selector(keyBackward), input: " ", modifierFlags: .shift),
            UIKeyCommand(action: #selector(keyForward), input: UIKeyCommand.inputPageDown),
            UIKeyCommand(action: #selector(keyBackward), input: UIKeyCommand.inputPageUp),
            UIKeyCommand(action: #selector(keyForward), input: UIKeyCommand.inputDownArrow),
            UIKeyCommand(action: #selector(keyBackward), input: UIKeyCommand.inputUpArrow),
        ]
        for c in commands { c.wantsPriorityOverSystemBehavior = true }
        return commands + ReaderCommand.allCases.map { c in
            UIKeyCommand(title: c.title, action: #selector(runCommand(_:)), input: c.key.input, modifierFlags: c.key.modifiers,
                         propertyList: c.rawValue)
        }
    }

    @objc private func runCommand(_ sender: UIKeyCommand) {
        guard let name = sender.propertyList as? String, let command = ReaderCommand(rawValue: name) else { return }
        onCommand?(command)
    }

    @objc private func keyLeft() { onStep?(rightToLeft ? 1 : -1) }
    @objc private func keyRight() { onStep?(rightToLeft ? -1 : 1) }
    @objc private func keyForward() { onStep?(1) }
    @objc private func keyBackward() { onStep?(-1) }

    // MARK: VoiceOver

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }
    override func accessibilityActivate() -> Bool {
        onActivate?()
        return true
    }
}
