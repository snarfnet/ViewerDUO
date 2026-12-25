import Foundation
import SwiftUI
import MetalKit
import UIKit

/// Bridges the SwiftUI reader, the page source and the Metal curl engine. Main thread only.
final class CurlController: ObservableObject {
    @Published private(set) var page = 0
    @Published private(set) var pageCount = 1
    @Published private(set) var chapters: [Chapter] = []
    @Published private(set) var isLoading = true
    @Published private(set) var failed = false
    @Published private(set) var spread = false
    @Published private(set) var isTurning = false
    /// Where the reader was before the last jump, while it is still worth offering a way back.
    @Published private(set) var returnPoint: ReturnPoint?

    struct ReturnPoint: Equatable {
        let page: Int
        let offset: Int
    }

    let engine = CurlEngine()
    let renderQueue = DispatchQueue(label: "duo.render", qos: .userInitiated)
    /// Selection, spoken words, search hits: everything shown above the page while it lies still.
    let ink = PageInk()
    /// Marker and ribbons, drawn into the page itself.
    let decor = PageDecor()
    private(set) lazy var thumbs = ThumbnailStore(queue: renderQueue, decor: decor)
    private(set) var source: PageSource?
    private(set) var renderer: CurlRenderer?
    private(set) var store: PageTextureStore?
    weak var view: MTKView?

    // Environment fed from SwiftUI.
    var layoutMode: LayoutMode = .auto
    var rightToLeft = false
    var style = TextStyle(paper: PaperStyle.named("cream"), font: .serif, fontSize: 17, lineSpacing: 1.7, margin: 1, vertical: false)
    var coverAlone = true
    var showStack = true
    var softness: CGFloat = 0.5
    /// Two pages side by side; a swipe slides both away together instead of curling a leaf.
    private(set) var slideMode = false
    private var slideOffset: CGFloat = 0
    private var slideStartX: CGFloat = 0
    /// Where the pages were when the finger caught them.
    private var slideBase: CGFloat = 0
    private var slideDragging = false
    private var slideAnim: (from: CGFloat, to: CGFloat, start: CFTimeInterval, duration: CFTimeInterval, step: Int)?
    /// Screen x of the fold on iPhone Duo (reserved division region). Nil = centre of the view.
    var hingeX: CGFloat?
    var hingeGap: CGFloat = 0
    private var viewSize: CGSize = .zero
    private var regularWidth = false
    private var displayScale: CGFloat = 2
    private var loadToken = 0

    var onCenterTap: (() -> Void)?
    var onDoubleTap: ((Int) -> Void)?
    var onTurnBegan: (() -> Void)?
    var onTurnCommitted: (() -> Void)?
    var onBlocked: (() -> Void)?
    /// A turn past the last page was tried.
    var onPastEnd: (() -> Void)?
    /// A marked passage was tapped.
    var onMarkTapped: ((UUID) -> Void)?
    var onCommand: ((ReaderCommand) -> Void)?
    var tapMode: TapMode = .sides

    /// Word positions of the pages on screen, dropped whenever the book is laid out again.
    var textMaps: [Int: PageTextMap] = [:]
    /// What the long press under way is doing.
    var press: Press = .none
    /// The page being drawn large for the magnifying glass.
    var lensPage: Int?

    /// Counts up each time the book has been divided into pages again.
    private(set) var layoutCount = 0
    /// A page was turned by hand, by a tap or by the clock; jumps do not count.
    var onPageTurned: ((_ from: Int, _ to: Int) -> Void)?
    /// Two fingers closed over the page.
    var onPinchIn: (() -> Void)?
    /// A page is being turned by touching it, as opposed to a button or the clock.
    var onTouchTurn: (() -> Void)?

    /// The reader turned a page here or went somewhere else, for a second book that is to come along.
    var onMoved: ((Move) -> Void)?

    enum Move {
        case turn(Int, pace: CFTimeInterval? = nil)
        case jump(pages: Int)
    }

    /// A hand comes and turns the page whenever the app turns it by itself: after a tap on the edge, on a timer, while
    /// reading aloud. Never while the reader's own finger has the page.
    var showsHand = false {
        didSet {
            guard showsHand != oldValue else { return }
            if showsHand {
                HandArt.shared.enter()
                readyHand()
            } else {
                hand = nil
                HandArt.shared.leave()
                // Said even if no hand is to be seen: the view lets go of the pictures at this.
                onHand?(nil)
            }
        }
    }
    /// Draws the hand; nil takes it away. Set by the view the pages are drawn in.
    var onHand: ((HandPose?) -> Void)?
    private var hand: TurningHand?

    /// A second tap during a turn is not lost; the next page follows at once.
    private var queuedTurn: (direction: Int, following: Bool)?
    /// The turn being begun was asked for while the page before it was still going over.
    private var hasty = false
    /// Nor is a swipe that begins while the last page is still going over: it takes hold of its own page once that one lies flat.
    private var waitingPan: (start: CGPoint, now: CGPoint, velocity: CGPoint?, moving: CGPoint)?

    /// Pages running on by themselves because the finger stayed down after turning one.
    private struct Riffle {
        let id = UUID()
        let direction: Int
        let start: ReturnPoint
        var count = 0
        /// The next pages have not been printed yet.
        var waiting = false
    }
    private var riffle: Riffle? { didSet { if riffling != (riffle != nil) { riffling = riffle != nil } } }
    @Published private(set) var riffling = false
    /// Where the finger lies still, with its page turned over.
    private var rest: (point: CGPoint, work: DispatchWorkItem)?

    /// The open page was not turned to; the reader leapt here or let the pages run.
    private(set) var leapt = false
    private var lastOfRiffle = false

    private var turnsSinceJump = 0
    /// A jump asked for while the text was being laid out; carried out as soon as the pages are known.
    private var queuedOffset: Int?
    /// The source whose empty border has been measured.
    private weak var measuredSource: AnyObject?

    init() {
        engine.onPageChanged = { [weak self] p in
            guard let self else { return }
            let from = self.page
            self.leapt = self.riffle != nil || self.lastOfRiffle
            self.lastOfRiffle = false
            self.page = p
            self.prefetch()
            self.onPageTurned?(from, p)
        }
        engine.onTurnCommitted = { [weak self] in
            guard let self else { return }
            self.isTurning = false
            self.turnsSinceJump += 1
            // Whoever reads on from the new place no longer needs the way back.
            if self.turnsSinceJump > 7, self.returnPoint != nil { self.returnPoint = nil }
            self.onTurnCommitted?()
        }
    }

    deinit {
        // The display link retains its target, not the controller; without this it kept firing after the reader closed.
        link?.invalidate()
        // A reader that went without closing must not keep the hand's pictures in memory for good.
        if showsHand { DispatchQueue.main.async { HandArt.shared.leave() } }
    }

    var currentOffset: Int { source?.offset(forPage: page) ?? page }

    // MARK: - Loading

    func open(book: Book, url: URL, startPage: Int, startOffset: Int) {
        loadToken += 1
        let token = loadToken
        isLoading = true
        failed = false
        source = nil
        queuedOffset = nil
        returnPoint = nil
        dropPageState()
        engine.cancelTurn()
        dropHand()
        let format = book.format
        let id = book.id
        let title = book.title
        let dividing = book.dividing
        renderQueue.async { [weak self] in
            var src: PageSource?
            switch format {
            case .pdf:
                src = PDFSource(url: url)
            case .zip, .rar:
                if let pages = try? ArchiveExtractor.imagePages(fileURL: url, format: format, bookID: id), !pages.isEmpty {
                    src = ImageSource(urls: pages, dividing: dividing)
                }
            case .images:
                let pages = ArchiveExtractor.listImages(in: url)
                if !pages.isEmpty { src = ImageSource(urls: pages, dividing: dividing) }
            case .txt:
                src = TextSource(plainTextURL: url, title: title)
            case .epub:
                if let pkg = try? EPUBParser.open(fileURL: url, bookID: id) {
                    if let pics = pkg.imagePages, !pics.isEmpty {
                        // Fixed-layout comics: one picture per page, chapters mapped onto picture indices.
                        var chapters: [Chapter] = []
                        var pageOfSpine: [Int: Int] = [:]
                        var k = 0
                        for (i, doc) in pkg.spine.enumerated() where EPUBParser.singlePicture(in: doc) != nil {
                            pageOfSpine[i] = k
                            k += 1
                        }
                        for (i, label) in pkg.labeledSpine.sorted(by: { $0.key < $1.key }) {
                            if let p = pageOfSpine[i] { chapters.append(Chapter(title: label, page: p)) }
                        }
                        src = ImageSource(urls: pics, chapters: chapters, dividing: dividing)
                    } else {
                        src = TextSource(epub: pkg, title: title)
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self, token == self.loadToken else { return }
                guard let src else {
                    self.failed = true
                    self.isLoading = false
                    return
                }
                self.source = src
                self.pageCount = src.pageCount
                self.chapters = src.chapters
                self.engine.pageCount = src.pageCount
                self.pendingStart = src.isReflowable ? (startOffset, true) : nil
                self.isLoading = src.isReflowable
                if !src.isReflowable {
                    self.page = min(max(0, startPage), src.pageCount - 1)
                    self.engine.page = self.page
                }
                self.relayout(force: true)
            }
        }
    }

    // MARK: - Spreads in one picture

    var canDivide: Bool { (source as? ImageSource)?.canDivide ?? false }
    var isDivided: Bool { (source as? ImageSource)?.isDivided ?? false }

    /// Shows pictures of two facing pages as two pages, or as one again, and tells where each page went.
    func divide(_ on: Bool) -> ((Int) -> Int)? {
        guard !isLoading, let old = source as? ImageSource, old.canDivide, old.isDivided != on else { return nil }
        let (new, move) = old.divided(on)
        let place = move(page)
        returnPoint = nil
        source = new
        chapters = new.chapters
        engine.cancelTurn()
        dropHand()
        engine.pageCount = new.pageCount
        engine.page = place
        page = place
        pageCount = new.pageCount
        relayout(force: true)
        return move
    }

    /// Position to restore once a reflowable source has been paginated for the first time.
    private var pendingStart: (Int, Bool)?

    func attach(renderer: CurlRenderer, view: MTKView) {
        self.renderer = renderer
        self.view = view
        let s = PageTextureStore(renderer: renderer, queue: renderQueue, decor: decor)
        s.onReady = { [weak self] in
            guard let self else { return }
            self.requestDraw()
            if self.riffle?.waiting == true { _ = self.runOn() }
        }
        s.ribbonOnLeft = { [weak self] in self?.isLeftPage($0) ?? false }
        store = s
        relayout(force: true)
    }

    // MARK: - Layout

    func updateEnvironment(viewSize: CGSize, regularWidth: Bool, displayScale: CGFloat, hingeX: CGFloat? = nil, hingeGap: CGFloat = 0) {
        var changed = false
        if hingeX != self.hingeX || hingeGap != self.hingeGap {
            self.hingeX = hingeX
            self.hingeGap = hingeGap
            changed = true
        }
        if viewSize != self.viewSize { self.viewSize = viewSize; changed = true }
        if regularWidth != self.regularWidth { self.regularWidth = regularWidth; changed = true }
        let sc = min(displayScale, 2)
        if sc != self.displayScale { self.displayScale = sc; changed = true }
        if changed { relayout(force: false) }
    }

    func applySettings(layoutMode: LayoutMode, rightToLeft: Bool, style: TextStyle, coverAlone: Bool, showStack: Bool, softness: CGFloat,
                       slide: Bool = false) {
        var changed = false
        if slide != slideMode { slideMode = slide; changed = true }
        if layoutMode != self.layoutMode { self.layoutMode = layoutMode; changed = true }
        if rightToLeft != self.rightToLeft { self.rightToLeft = rightToLeft; changed = true }
        if style != self.style { self.style = style; changed = true; readyHand() }
        if coverAlone != self.coverAlone { self.coverAlone = coverAlone; engine.coverAlone = coverAlone; changed = true }
        if showStack != self.showStack { self.showStack = showStack; changed = true }
        engine.softness = softness
        if changed { relayout(force: true) }
        else { requestDraw() }
    }

    private var effectiveSpread: Bool {
        switch layoutMode {
        case _ where slideMode: return viewSize.width > 200
        case .single: return false
        case .spread: return viewSize.width > 320
        // An unfolded iPhone Duo already looks like an open book, so the fold always means a spread.
        case .auto: return hingeX != nil || (regularWidth && viewSize.width >= 600)
        }
    }

    private var lastLayoutKey = ""

    /// Text can be printed on paper of any shape: a slim paperback on a phone, a squarer page in an open spread.
    /// Pictures and PDFs bring their own shape.
    private func pageAspect(spread: Bool) -> CGFloat {
        guard let source else { return 1.45 }
        guard source.isReflowable else { return source.aspect(for: style) }
        let w = spread ? (viewSize.width - hingeGap) / 2 - 14 : viewSize.width - 28
        return min(max((viewSize.height - 28) / max(1, w), 1.36), 1.64)
    }

    /// Forgets everything that depends on where the words are on the page.
    private func dropPageState() {
        textMaps.removeAll()
        press = .none
        forgetWaiting()
        ink.clear()
    }

    private func forgetWaiting() {
        queuedTurn = nil
        waitingPan = nil
        rest?.work.cancel()
        rest = nil
        riffle = nil
    }

    /// Cutting the empty border needs a look at the pages first. The book stays readable meanwhile and settles once it is done.
    private func measureMarginsIfNeeded(_ source: PageSource) {
        guard style.trimMargins, !source.isReflowable, measuredSource !== source else { return }
        let token = loadToken
        renderQueue.async { [weak self] in
            source.measureMargins()
            DispatchQueue.main.async {
                guard let self, token == self.loadToken, self.measuredSource !== source else { return }
                self.measuredSource = source
                self.store?.invalidate()
                self.relayout(force: true)
            }
        }
    }

    private func relayout(force: Bool) {
        guard viewSize.width > 10, viewSize.height > 10 else { return }
        let sp = effectiveSpread
        let aspect = pageAspect(spread: sp)
        let layout = BookLayout.make(viewSize: viewSize, spread: sp, rtl: rightToLeft, aspect: aspect, hingeX: sp ? hingeX : nil, hingeGap: sp ? hingeGap : 0)
        let key = "\(layout.pageSize)-\(sp)-\(rightToLeft)-\(style.fontSize)-\(style.font)-\(style.lineSpacing)-\(style.margin)-\(style.vertical)-\(style.paper.id)-\(style.trimMargins)-\(displayScale)-\(coverAlone)-\(slideMode)"
        guard force || key != lastLayoutKey || layout != engine.layout else { return }
        // Ribbons hang on the outer edge, so they change sides with the binding.
        let sidesChanged = sp != engine.layout.spread || rightToLeft != engine.layout.rtl || coverAlone != engine.coverAlone
        lastLayoutKey = key
        dropPageState()
        engine.cancelTurn()
        dropHand()
        resetSlide()
        isTurning = false
        engine.layout = layout
        engine.coverAlone = coverAlone
        spread = sp
        guard let source else {
            requestDraw()
            return
        }
        if sidesChanged { store?.invalidate() }
        measureMarginsIfNeeded(source)
        if source.isReflowable {
            let pending = pendingStart?.0
            let currentPage = page
            let size = layout.pageSize
            let st = style
            let token = loadToken
            isLoading = true
            store?.suspend()
            renderQueue.async { [weak self] in
                let offset = pending ?? source.offset(forPage: currentPage)
                source.prepare(pageSize: size, style: st)
                let count = source.pageCount
                let newPage = source.page(forOffset: offset)
                let chapters = source.chapters
                DispatchQueue.main.async {
                    guard let self, token == self.loadToken else { return }
                    self.pendingStart = nil
                    let target = self.queuedOffset.map { source.page(forOffset: $0) } ?? newPage
                    self.queuedOffset = nil
                    self.layoutCount += 1
                    self.pageCount = count
                    self.chapters = chapters
                    self.engine.pageCount = count
                    self.page = min(max(0, target), count - 1)
                    self.engine.page = self.page
                    self.store?.configure(source: source, pageSize: size, scale: self.displayScale, style: st)
                    self.thumbs.configure(source: source, pageSize: size, style: st)
                    self.isLoading = false
                    self.prefetch()
                    self.requestDraw()
                }
            }
        } else {
            store?.configure(source: source, pageSize: layout.pageSize, scale: displayScale, style: style)
            thumbs.configure(source: source, pageSize: layout.pageSize, style: style)
            isLoading = false
            prefetch()
            requestDraw()
        }
    }

    private func prefetch() {
        store?.prefetch(engine.neededPages)
    }

    /// The GPU is off limits while the app is in the background, and reading aloud goes on there.
    func setForeground(_ active: Bool) {
        store?.paused = !active
        if active {
            prefetch()
            requestDraw()
        }
    }

    func requestDraw() {
        view?.setNeedsDisplay()
    }

    // MARK: - Navigation

    func goTo(page target: Int) {
        guard !isLoading else {
            // The text is being laid out again and page numbers are about to change; keep the place, not the number.
            if let source, source.isReflowable { queuedOffset = source.offset(forPage: target) }
            return
        }
        let p = min(max(0, target), pageCount - 1)
        ink.clear()
        forgetWaiting()
        engine.cancelTurn()
        dropHand()
        resetSlide()
        isTurning = false
        engine.page = p
        page = p
        prefetch()
        requestDraw()
    }

    func goTo(offset: Int) {
        guard let source, source.isReflowable else { goTo(page: offset); return }
        guard !isLoading else { queuedOffset = offset; return }
        goTo(page: source.page(forOffset: offset))
    }

    /// Moves to another part of the book and remembers the way back.
    func jump(page target: Int, offset: Int? = nil) {
        let from = page
        if !isLoading { returnPoint = ReturnPoint(page: from, offset: currentOffset) }
        turnsSinceJump = 0
        leapt = true
        if let offset, sourceIsReflowable { goTo(offset: offset) } else { goTo(page: target) }
        if !isLoading, abs(page - from) < 2 { returnPoint = nil }
        if page != from { onMoved?(.jump(pages: page - from)) }
    }

    func returnFromJump() {
        guard let r = returnPoint else { return }
        let from = page
        returnPoint = nil
        leapt = true
        if sourceIsReflowable { goTo(offset: r.offset) } else { goTo(page: r.page) }
        if page != from { onMoved?(.jump(pages: page - from)) }
    }

    /// Does what the book beside this one just did.
    func follow(_ move: Move) {
        switch move {
        case .turn(let direction, let pace):
            onTouchTurn?()
            _ = turn(direction: direction, following: true, pace: pace)
        case .jump(let pages):
            leapt = true
            goTo(page: page + pages)
        }
    }

    func forgetReturnPoint() {
        if returnPoint != nil { returnPoint = nil }
    }

    /// Animated turn in the reading direction (+1) or back (-1). `following`: another book was turned, this one goes along
    /// without passing the move on or complaining at its last page. `pace`: seconds it may take, if not the usual time.
    func turn(direction: Int, following: Bool = false, pace: CFTimeInterval? = nil) -> Bool {
        guard !isLoading else { return false }
        if engine.isAnimating || slideAnim != nil {
            queuedTurn = (direction, following)
            hurry()
            return true
        }
        guard !engine.isTurning else { return false }
        ink.clear()
        if slideMode {
            guard !slideDragging else { return false }
            guard direction > 0 ? engine.canGoForward : engine.canGoBackward else {
                if !following { blocked(direction) }
                return false
            }
            isTurning = true
            began(direction, following: following, pace: pace)
            animateSlide(step: direction, pace: pace)
            return true
        }
        if pace.map({ engine.autoTurn(direction: direction, duration: $0) }) ?? engine.autoTurn(direction: direction) {
            isTurning = true
            bringHand(following: following, pace: pace)
            began(direction, following: following, pace: pace)
            startAnimating()
            return true
        }
        if !following { blocked(direction) }
        return false
    }

    private func began(_ direction: Int, following: Bool, pace: CFTimeInterval? = nil) {
        guard !following else { return }
        if riffle == nil { onTurnBegan?() }
        onMoved?(.turn(direction, pace: pace))
    }

    private func blocked(_ direction: Int) {
        onBlocked?()
        if direction > 0 { onPastEnd?() }
    }

    /// Whoever leafs quickly should not have to wait for each page to come to rest.
    private func hurry() {
        engine.hurry()
        hand?.letGo(now: CACurrentMediaTime())
        let now = CACurrentMediaTime(), rest = 0.1
        if let a = slideAnim, a.start + a.duration - now > rest { slideAnim = (slideOffset, a.to, now, rest, a.step) }
    }

    /// What was asked for during the last turn. True if there is something to animate again.
    private func goOn() -> Bool {
        if riffle != nil { return runOn() }
        if turnQueued() {
            if waitingPan != nil { hurry() }
            return true
        }
        guard let pan = waitingPan else { return false }
        waitingPan = nil
        // The way the finger has gone since it was set down, the stretch before the drag was noticed included.
        let gone = CGPoint(x: pan.moving.x + pan.now.x - pan.start.x, y: pan.moving.y + pan.now.y - pan.start.y)
        guard panBegan(at: pan.start, moving: gone) else { return false }
        panMoved(to: pan.now)
        guard let velocity = pan.velocity else { return false }
        panEnded(velocity: velocity)
        return true
    }

    private func turnQueued() -> Bool {
        guard let (direction, following) = queuedTurn else { return false }
        queuedTurn = nil
        guard direction > 0 ? engine.canGoForward : engine.canGoBackward else { return false }
        hasty = true
        defer { hasty = false }
        return turn(direction: direction, following: following)
    }

    // MARK: - The hand

    /// A hand for the turn that has just begun, unless the reader is leafing fast, another book leads, or movement is unwelcome.
    private func bringHand(following: Bool, pace: CFTimeInterval?) {
        guard showsHand, onHand != nil, hand == nil, !following, !hasty, riffle == nil, (pace ?? 1) >= 0.4,
              !UIAccessibility.isReduceMotionEnabled, let t = engine.turn else { return }
        hand = TurningHand(turn: t, layout: engine.layout, now: CACurrentMediaTime())
    }

    /// Puts the hand where the page is now. True while there is a hand to be seen.
    private func moveHand() -> Bool {
        guard var h = hand else { return false }
        let pose = h.pose(turn: engine.turn, curl: engine.curl(), now: CACurrentMediaTime())
        hand = pose == nil ? nil : h
        onHand?(pose)
        return pose != nil
    }

    /// Its pictures are large; they are read before the first page is turned, not while it turns.
    private func readyHand() {
        if showsHand { HandArt.shared.prepare(dim: style.paper.isDark) }
    }

    private func dropHand() {
        guard hand != nil else { return }
        hand = nil
        onHand?(nil)
    }

    // MARK: - Riffling

    /// Called while a page follows the finger. When it has gone over and the finger stays where it is, more pages follow.
    private func watchForRest(at screen: CGPoint) {
        var direction = 1, over = false
        if slideDragging {
            direction = slideOffset < 0 ? 1 : -1
            over = abs(slideOffset) > slideSpan * 0.45
        } else if let t = engine.turn, t.anim == nil {
            direction = t.direction
            over = (t.target.x < 0 ? -t.finger.x : t.finger.x) > engine.layout.pageSize.width * 0.5
        }
        if let r = rest, over, hypot(screen.x - r.point.x, screen.y - r.point.y) < 10 { return }
        rest?.work.cancel()
        rest = nil
        guard over else { return }
        let way = direction
        let work = DispatchWorkItem { [weak self] in self?.startRiffling(way) }
        rest = (screen, work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
    }

    private func startRiffling(_ direction: Int) {
        rest = nil
        guard !isLoading, direction > 0 ? engine.canGoForward : engine.canGoBackward else { return }
        riffle = Riffle(direction: direction, start: ReturnPoint(page: page, offset: currentOffset))
        if slideDragging {
            slideDragging = false
            began(direction, following: false)
            animateSlide(step: direction)
        } else {
            settle(velocity: .zero)
        }
    }

    /// Turns the next page of a riffle, each a little faster than the one before.
    private func runOn() -> Bool {
        guard let r = riffle else { return false }
        guard r.direction > 0 ? engine.canGoForward : engine.canGoBackward else {
            onBlocked?()
            stopRiffling()
            return false
        }
        guard r.count > 0 else {
            // One more moment to lift the finger for whoever wanted to turn a single page.
            riffle?.count = 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                if self?.riffle?.id == r.id { _ = self?.runOn() }
            }
            return false
        }
        let p = engine.neighbourPage(r.direction), s = engine.slots(forPage: p)
        let next = (engine.layout.spread ? [s.first, s.second] : [p]).filter { engine.isValid($0) }
        // Leafing through blank paper is no use.
        if let store, next.contains(where: { store.texture(for: $0) == nil }) {
            riffle?.waiting = true
            return false
        }
        riffle?.waiting = false
        riffle?.count += 1
        return turn(direction: r.direction, pace: max(0.09, 0.36 * pow(0.84, Double(r.count))))
    }

    private func stopRiffling() {
        guard let r = riffle else { return }
        riffle = nil
        lastOfRiffle = engine.isAnimating || slideAnim != nil
        // Far from where the reading stopped, the way back is offered as after a jump.
        if abs(page - r.start.page) > 3 {
            returnPoint = r.start
            turnsSinceJump = 0
        }
    }

    func nextPageAvailable() -> Bool { engine.canGoForward }
    func previousPageAvailable() -> Bool { engine.canGoBackward }

    // MARK: - Gestures (called by the view coordinator)

    /// `moving`: the way the finger has gone so far. A finger that goes sideways turns the page the way it goes.
    func panBegan(at screen: CGPoint, moving: CGPoint = .zero) -> Bool {
        if ink.selection != nil {
            // The first touch outside a selection only lets go of it.
            ink.clear()
            return false
        }
        ink.clear()
        if slideMode {
            guard !isLoading else { return false }
            if let a = slideAnim {
                // The finger catches the pages on their way. Those that were leaving have left.
                stopAnimating()
                slideAnim = nil
                queuedTurn = nil
                if a.step != 0 {
                    slideOffset += CGFloat(a.step) * slideSpan
                    engine.step(a.step)
                }
            }
            slideDragging = true
            slideStartX = screen.x
            slideBase = slideOffset
            isTurning = true
            onTouchTurn?()
            return true
        }
        if !isLoading, engine.isAnimating {
            waitingPan = (screen, screen, nil, moving)
            hurry()
            return true
        }
        guard !isLoading, !engine.isTurning, let dir = engine.directionForDrag(at: screen, moving: moving) else {
            // Whichever way is still open was not the one asked for.
            if !isLoading && !engine.isTurning { blocked(engine.canGoForward ? -1 : 1) }
            return false
        }
        if engine.beginTurn(direction: dir, at: screen) {
            isTurning = true
            onTouchTurn?()
            onTurnBegan?()
            requestDraw()
            return true
        }
        return false
    }

    func panMoved(to screen: CGPoint) {
        if riffle != nil { return }
        if waitingPan != nil {
            waitingPan?.now = screen
            return
        }
        if slideDragging {
            var dx = slideBase + (screen.x - slideStartX) * engine.layout.baseFlip
            // Nothing beyond the first or last spread: let the pages stretch a little and spring back.
            if (dx < 0 && !engine.canGoForward) || (dx > 0 && !engine.canGoBackward) { dx *= 0.28 }
            slideOffset = dx
            watchForRest(at: screen)
            requestDraw()
            return
        }
        engine.update(finger: screen)
        watchForRest(at: screen)
        requestDraw()
    }

    func panEnded(velocity: CGPoint) {
        rest?.work.cancel()
        rest = nil
        if riffle != nil {
            stopRiffling()
            return
        }
        if waitingPan != nil {
            waitingPan?.velocity = velocity
            return
        }
        if slideDragging {
            slideDragging = false
            let vx = velocity.x * engine.layout.baseFlip
            let span = slideSpan
            var step = 0
            if vx < -380 || (vx < 380 && slideOffset < -span * 0.22) { step = 1 }
            if vx > 380 || (vx > -380 && slideOffset > span * 0.22) { step = -1 }
            if step > 0 && !engine.canGoForward { step = 0; blocked(1) }
            if step < 0 && !engine.canGoBackward { step = 0; blocked(-1) }
            if step != 0 { began(step, following: false) }
            animateSlide(step: step)
            return
        }
        settle(velocity: velocity)
    }

    private func settle(velocity: CGPoint) {
        engine.endTurn(velocity: velocity)
        // Only now is it certain that the page goes over and does not fall back.
        if let t = engine.turn, t.anim?.completes == true { onMoved?(.turn(t.direction)) }
        startAnimating()
    }

    /// The direction a tap at this point turns the page, or nil where taps mean something else.
    func turnDirection(forTapAt screen: CGPoint) -> Int? {
        guard !isLoading, tapMode != .controls, ink.selection == nil else { return nil }
        let back = tapMode == .forward ? 1 : -1
        let layout = engine.layout
        let p = layout.local(from: screen, flip: layout.baseFlip)
        let pw = layout.pageSize.width
        var direction: Int?
        if layout.spread {
            if p.x > pw * 0.72 { direction = 1 }
            if p.x < -pw * 0.72 { direction = back }
        } else {
            if p.x > pw * 0.78 { direction = 1 }
            if p.x < pw * 0.22 { direction = back }
        }
        // Marked words answer to a tap wherever they are.
        guard direction != nil, engine.isAnimating || mark(at: screen) == nil else { return nil }
        return direction
    }

    func tapEdge(at screen: CGPoint) {
        guard let direction = turnDirection(forTapAt: screen) else { return }
        onTouchTurn?()
        _ = turn(direction: direction)
    }

    func tap(at screen: CGPoint) {
        guard !isLoading else { return }
        if ink.selection != nil {
            ink.clear()
            return
        }
        if let id = mark(at: screen) {
            onMarkTapped?(id)
            return
        }
        onCenterTap?()
    }

    func doubleTap(at screen: CGPoint) {
        guard !isLoading else { return }
        let layout = engine.layout
        let p = layout.local(from: screen, flip: layout.baseFlip)
        let s = engine.slots
        var target = page
        if layout.spread { target = p.x >= 0 ? s.second : s.first }
        guard engine.isValid(target) else { return }
        onDoubleTap?(target)
    }

    /// Advances animation; returns true while still moving.
    func tick() -> Bool {
        if let a = slideAnim {
            let raw = min(1, max(0, (CACurrentMediaTime() - a.start) / a.duration))
            let e = 1 - pow(1 - raw, 3)
            slideOffset = a.from + (a.to - a.from) * CGFloat(e)
            if raw >= 1 {
                slideAnim = nil
                slideOffset = 0
                isTurning = false
                if a.step != 0 { engine.step(a.step) }
                _ = goOn()
            }
            requestDraw()
            return slideAnim != nil
        }
        let paper = engine.turn != nil
        let moving = engine.tick()
        // Once the page lies flat, a hand still on its way out is all that moves.
        if paper || hand == nil { requestDraw() }
        let leaving = moveHand()
        if !moving && engine.turn == nil {
            if isTurning { isTurning = false }
            return goOn() || leaving
        }
        return moving || leaving
    }

    // MARK: - Slide mode

    /// Distance between neighbouring spreads: at least the whole view, so the next pair starts off screen.
    private var slideSpan: CGFloat {
        max(engine.layout.pageSize.width * 2 + 24, viewSize.width)
    }

    private func animateSlide(step: Int, pace: CFTimeInterval? = nil) {
        let to = -CGFloat(step) * slideSpan
        let dist = abs(to - slideOffset)
        let dur = min(pace ?? 0.38, max(0.16, Double(dist / max(1, slideSpan)) * 0.36))
        slideAnim = (slideOffset, to, CACurrentMediaTime(), dur, step)
        startAnimating()
    }

    private func resetSlide() {
        slideAnim = nil
        slideDragging = false
        slideOffset = 0
        slideBase = 0
    }

    // MARK: - Display link

    private final class LinkTarget: NSObject {
        let handler: () -> Void
        init(_ handler: @escaping () -> Void) { self.handler = handler }
        @objc func fire() { handler() }
    }

    private var link: CADisplayLink?
    private var linkTarget: LinkTarget?

    func startAnimating() {
        guard link == nil else { return }
        let target = LinkTarget { [weak self] in
            guard let self else { return }
            if !self.tick() { self.stopAnimating() }
        }
        linkTarget = target
        let l = CADisplayLink(target: target, selector: #selector(LinkTarget.fire))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func stopAnimating() {
        link?.invalidate()
        link = nil
        linkTarget = nil
        dropHand()
    }

    /// The reader is closing. Its closures hold on to the view and the view to this object, so without letting go of
    /// them every book ever opened stayed in memory with all its page pictures.
    func close() {
        loadToken += 1
        stopAnimating()
        showsHand = false
        onHand = nil
        onCenterTap = nil
        onDoubleTap = nil
        onTurnBegan = nil
        onTurnCommitted = nil
        onBlocked = nil
        onPastEnd = nil
        onMarkTapped = nil
        onCommand = nil
        onPageTurned = nil
        onPinchIn = nil
        onTouchTurn = nil
        onMoved = nil
        dropPageState()
    }

    // MARK: - Scene

    func buildScene() -> CurlScene {
        var scene = CurlScene()
        scene.viewSize = viewSize
        scene.scale = displayScale
        scene.origin = engine.layout.origin
        scene.flipX = Float(engine.flipX)
        scene.paper = style.paper.background
        guard let store else { return scene }
        let pw = engine.layout.pageSize.width, ph = engine.layout.pageSize.height
        let size = engine.layout.pageSize
        let s = engine.slots
        let flip = engine.flipX

        func tex(_ i: Int) -> MTLTexture? {
            engine.isValid(i) ? store.texture(for: i) : nil
        }

        if slideMode && engine.layout.spread {
            // Current spread follows the finger; the neighbour waits one span away on the side it comes from.
            func addSpread(_ sl: SpreadSlots, dx: CGFloat) {
                for (index, x) in [(sl.first, -pw), (sl.second, CGFloat(0))] where engine.isValid(index) {
                    scene.quads.append(QuadSpec(origin: CGPoint(x: x + dx, y: 0), size: size, front: store.texture(for: index), zBase: -2))
                }
            }
            let span = slideSpan
            addSpread(s, dx: slideOffset)
            if slideOffset < 0, engine.canGoForward {
                addSpread(engine.slots(forPage: engine.neighbourPage(1)), dx: slideOffset + span)
            }
            if slideOffset > 0, engine.canGoBackward {
                addSpread(engine.slots(forPage: engine.neighbourPage(-1)), dx: slideOffset - span)
            }
            return scene
        }

        // Page stacks (thickness) on the physical left/right of the book.
        if showStack {
            let after = max(0, pageCount - 1 - (engine.layout.spread ? s.second : page))
            let before = max(0, engine.layout.spread ? s.first : page)
            let denom = CGFloat(max(1, pageCount - 1))
            func strips(_ n: Int) -> Int { n <= 0 ? 0 : min(7, max(1, Int((CGFloat(n) / denom * 7).rounded(.up)))) }
            let screenRight = rightToLeft ? strips(before) : strips(after)
            let screenLeft = rightToLeft ? strips(after) : strips(before)
            let localRight = flip > 0 ? screenRight : screenLeft
            let localLeft = flip > 0 ? screenLeft : screenRight
            for i in stride(from: localRight, through: 1, by: -1) {
                let fi = CGFloat(i)
                scene.quads.append(QuadSpec(origin: CGPoint(x: 0, y: 0.7 * fi), size: CGSize(width: pw + 1.5 * fi, height: ph - 0.4 * fi),
                                            zBase: Float(-3 - i), tint: Float(0.97 - 0.035 * Double(i))))
            }
            if engine.layout.spread {
                for i in stride(from: localLeft, through: 1, by: -1) {
                    let fi = CGFloat(i)
                    scene.quads.append(QuadSpec(origin: CGPoint(x: -(pw + 1.5 * fi), y: 0.7 * fi), size: CGSize(width: pw + 1.5 * fi, height: ph - 0.4 * fi),
                                                zBase: Float(-3 - i), tint: Float(0.97 - 0.035 * Double(i))))
                }
            }
        }

        if let t = engine.turn, let c = engine.curl() {
            scene.axisPoint = c.axisPoint
            scene.axisNormal = c.axisNormal
            scene.radius = c.radius
            let shadow: Float = 0.42
            if engine.layout.spread, let st = t.stationary {
                scene.quads.append(QuadSpec(origin: CGPoint(x: -pw, y: 0), size: size, front: tex(st), shadow: shadow, zBase: -2, spineSide: 2))
            }
            scene.quads.append(QuadSpec(origin: .zero, size: size, front: tex(t.under), shadow: shadow, zBase: -2, spineSide: 1))
            var leaf = QuadSpec(origin: .zero, size: size, front: tex(t.leaf), mode: 1, zBase: 0, spineSide: 1)
            if let b = t.back {
                if engine.isValid(b) {
                    leaf.back = tex(b)
                    leaf.backMode = leaf.back == nil ? 2 : 0
                } else {
                    leaf.backMode = 2
                }
            } else {
                leaf.backMode = 1
            }
            scene.quads.append(leaf)
        } else if engine.layout.spread {
            scene.quads.append(QuadSpec(origin: CGPoint(x: -pw, y: 0), size: size, front: tex(s.first), zBase: -2, spineSide: 2))
            scene.quads.append(QuadSpec(origin: .zero, size: size, front: tex(s.second), zBase: -2, spineSide: 1))
        } else {
            scene.quads.append(QuadSpec(origin: .zero, size: size, front: tex(page), zBase: -2, spineSide: 1))
        }
        return scene
    }

    // MARK: - Screenshot support

    /// Freezes a half-turned page so App Store screenshots show the curl.
    func freezeDemoCurl() {
        guard !isLoading, !slideMode, engine.canGoForward else { return }
        let layout = engine.layout
        let pw = layout.pageSize.width, ph = layout.pageSize.height
        let flip = layout.baseFlip
        let grabScreen = CGPoint(x: layout.spineX + pw * 0.95 * flip, y: layout.top + ph * 0.9)
        guard engine.beginTurn(direction: 1, at: grabScreen) else { return }
        let localX: CGFloat = layout.spread ? pw * 0.12 : pw * 0.56
        let fingerScreen = CGPoint(x: layout.spineX + localX * flip, y: layout.top + ph * 0.58)
        engine.update(finger: fingerScreen)
        isTurning = true
        requestDraw()
    }

    /// Screenshot mode: the hand with the page it is turning, as they are a moment into the turn.
    func freezeDemoHand() {
        guard !isLoading, !slideMode, engine.canGoForward, engine.autoTurn(direction: 1, now: 0), let turn = engine.turn else { return }
        // A sixth of the time, and the page is nearly half way: it sets out fast. Never as far as the end of the turn,
        // which is not for this to finish.
        let moment = min(ScreenshotMode.moment ?? 0.62 * 0.16, 0.58)
        // Gone through as the screen would show it, a hundred and twenty looks a second: the hand is where it would be.
        var hand = TurningHand(turn: turn, layout: engine.layout, now: 0)
        var now = 0.0, pose: HandPose?
        while now < moment {
            now = min(moment, now + 1.0 / 120)
            engine.tick(now: now)
            pose = hand.pose(turn: engine.turn, curl: engine.curl(), now: now)
        }
        isTurning = true
        requestDraw()
        showDemoHand(pose, attempt: 0)
    }

    private func showDemoHand(_ pose: HandPose?, attempt: Int) {
        let dim = style.paper.isDark
        guard HandArt.shared.pictures(dim: dim) != nil else {
            // Its pictures are still being read.
            HandArt.shared.prepare(dim: dim)
            if attempt < 24 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.showDemoHand(pose, attempt: attempt + 1) } }
            return
        }
        onHand?(pose)
    }

    /// Screenshot mode: a page in the air, on its way through the book.
    func freezeDemoRiffle() {
        freezeDemoCurl()
        riffle = Riffle(direction: 1, start: ReturnPoint(page: 0, offset: 0))
    }

    /// Screenshot mode: hold the slide halfway so both the current and the next pair are visible.
    func freezeDemoSlide() {
        guard !isLoading, slideMode, engine.canGoForward else { return }
        slideOffset = -slideSpan * 0.42
        requestDraw()
    }

    /// Screenshot mode: a sentence in the middle of the page, selected or being read aloud.
    private func withDemoSentence(_ use: @escaping (NSRange, PageTextMap) -> Void) {
        let p = visiblePages.lowerBound
        textMap(of: p) { map in
            guard let map else { return }
            let text = map.text as NSString
            let middle = PageTextMap.sentence(in: text, at: text.length / 3)
            use(NSRange(location: map.base + middle.location, length: middle.length), map)
        }
    }

    func selectForDemo() {
        withDemoSentence { [weak self] range, map in
            guard let self else { return }
            self.ink.selection = self.passage(range, on: map.page, map: map)
            self.ink.settled = true
        }
    }

    func speakForDemo() {
        withDemoSentence { [weak self] range, map in self?.showSpoken(range, page: map.page) }
    }

    // MARK: - Search & zoom

    func search(_ query: String, completion: @escaping ([SearchHit]) -> Void) {
        guard let source, source.supportsSearch else { completion([]); return }
        renderQueue.async {
            let hits = source.search(query)
            DispatchQueue.main.async { completion(hits) }
        }
    }

    func renderForZoom(page: Int, completion: @escaping (UIImage?) -> Void) {
        guard let source else { completion(nil); return }
        let size = engine.layout.pageSize
        let st = style
        let decor = decor, left = isLeftPage(page)
        renderQueue.async {
            // Of a divided picture both halves are shown: that is what one wants to look at closely.
            let img = source.undivided(page: page, size: size, scale: 2.5, style: st).map { UIImage(cgImage: $0) }
                ?? source.render(page: page, size: size, scale: 3, style: st).map {
                    ThumbnailStore.decorated($0, page: page, source: source, decor: decor, size: size, style: st, ribbonLeft: left)
                }
            DispatchQueue.main.async { completion(img) }
        }
    }

    var supportsSearch: Bool { source?.supportsSearch ?? false }

    // MARK: - Reading aloud

    var supportsSpeech: Bool { source?.supportsSpeech ?? false }

    /// Pages on screen right now, in reading order.
    var visiblePages: ClosedRange<Int> {
        let last = max(0, pageCount - 1)
        guard engine.layout.spread else { return min(page, last)...min(page, last) }
        let s = engine.slots
        let lo = min(max(0, s.first), last)
        let hi = max(lo, min(last, s.second))
        return lo...hi
    }

    /// The words of a page and the number of its first character in the book's own counting.
    struct PageText {
        let page: Int
        let base: Int
        let text: String
    }

    /// Text of up to `count` pages from `page`, fetched on the render queue (the page table lives there).
    func pageTexts(from page: Int, count: Int, completion: @escaping ([PageText]) -> Void) {
        guard let source, source.supportsSpeech else { completion([]); return }
        renderQueue.async {
            var out: [PageText] = []
            var p = max(0, page)
            let total = source.pageCount
            while p < total, out.count < count {
                out.append(PageText(page: p, base: source.isReflowable ? source.offset(forPage: p) : 0, text: source.text(forPage: p) ?? ""))
                p += 1
            }
            DispatchQueue.main.async { completion(out) }
        }
    }

    /// The last `limit` characters or so before the open page, starting with a whole sentence.
    func recentText(limit: Int, completion: @escaping (String) -> Void) {
        guard let source, source.supportsSpeech, page > 0 else { completion(""); return }
        let last = visiblePages.lowerBound - 1
        let separator = source.isReflowable ? "" : "\n"
        renderQueue.async {
            var parts: [String] = []
            var length = 0
            var p = min(last, source.pageCount - 1)
            while p >= 0, length < limit {
                let t = source.text(forPage: p) ?? ""
                parts.append(t)
                length += t.count
                p -= 1
            }
            var text = parts.reversed().joined(separator: separator)
            if p >= 0, let end = text.firstIndex(where: { "。．！？.!?\n".contains($0) }) {
                text = String(text[text.index(after: end)...])
            }
            DispatchQueue.main.async { completion(text) }
        }
    }

    func page(forOffset offset: Int) -> Int { source?.page(forOffset: offset) ?? 0 }
    func offset(forPage page: Int) -> Int { source?.offset(forPage: page) ?? page }

    var sourceIsReflowable: Bool { source?.isReflowable ?? false }
}
