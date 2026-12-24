import SwiftUI
import UIKit

/// How taps on the sides of the page are understood.
enum TapMode: String, CaseIterable, Identifiable {
    /// The outer edges turn forward and back.
    case sides
    /// Either edge turns forward: one thumb is enough, whichever hand holds the phone.
    case forward
    /// Taps only show and hide the controls; pages turn by dragging.
    case controls
    var id: String { rawValue }

    var name: String {
        switch self {
        case .sides: return L10n.t("左右で前後", "Sides: back / forward")
        case .forward: return L10n.t("片手（どちらも進む）", "One hand (both forward)")
        case .controls: return L10n.t("めくらない", "Off")
        }
    }
}

/// What lies above the still page: the selection, the sentence being read aloud, a search hit, the magnifying glass.
/// It has its own object so that following a finger does not rebuild the whole reader.
final class PageInk: ObservableObject {
    /// Some words on one page, with their boxes in the coordinates of the page view.
    struct Passage: Equatable {
        var page: Int
        var range: NSRange
        var rects: [CGRect]
        var vertical: Bool
        var text = ""
    }

    struct Lens: Equatable {
        var page: Int
        /// Finger position in the page view.
        var point: CGPoint
        /// The page as it lies on the screen.
        var frame: CGRect
        var image: UIImage?
    }

    @Published var selection: Passage?
    /// The finger is up: time for the handles and the menu.
    @Published var settled = false
    @Published var spoken: Passage?
    @Published var found: Passage?
    @Published var lens: Lens?

    func clear() {
        if selection != nil { selection = nil }
        if settled { settled = false }
        if spoken != nil { spoken = nil }
        if found != nil { found = nil }
        if lens != nil { lens = nil }
    }
}

extension CurlController {
    enum Press: Equatable {
        case none
        /// Waiting for the word positions of the page under the finger.
        case waiting
        case words(page: Int, anchor: NSRange)
        case lens
    }

    // MARK: - Where pages lie on the screen

    /// The page's rectangle in the page view, or nil when it is not open.
    func frame(ofPage p: Int) -> CGRect? {
        let l = engine.layout
        let w = l.pageSize.width
        func rect(localX: CGFloat) -> CGRect {
            let x = l.baseFlip > 0 ? l.spineX + localX : l.spineX - localX - w
            return CGRect(x: x, y: l.top, width: w, height: l.pageSize.height)
        }
        guard engine.isValid(p) else { return nil }
        if l.spread {
            let s = engine.slots
            if p == s.first { return rect(localX: -w) }
            if p == s.second { return rect(localX: 0) }
            return nil
        }
        return p == page ? rect(localX: 0) : nil
    }

    /// The open page under a point of the page view, and the point on that page.
    func pageLocation(at screen: CGPoint) -> (page: Int, point: CGPoint)? {
        let s = engine.slots
        for p in engine.layout.spread ? [s.first, s.second] : [page] {
            if let f = frame(ofPage: p), f.contains(screen) { return (p, CGPoint(x: screen.x - f.minX, y: screen.y - f.minY)) }
        }
        return nil
    }

    /// Whether a page lies on the left, that is, has its outer edge there.
    func isLeftPage(_ p: Int) -> Bool {
        guard engine.layout.spread else { return engine.layout.rtl }
        let first = engine.slots(forPage: p).first == p
        return first != engine.layout.rtl
    }

    // MARK: - Words

    /// Word positions of a page, fetched on the render queue because the layout lives there.
    func textMap(of page: Int, completion: @escaping (PageTextMap?) -> Void) {
        if let m = textMaps[page] { completion(m); return }
        guard let source, !isLoading else { completion(nil); return }
        let size = engine.layout.pageSize, st = style
        renderQueue.async { [weak self] in
            let map = source.textMap(page: page, size: size, style: st)
            DispatchQueue.main.async {
                // A new layout in the meantime makes these positions worthless.
                guard let self, self.source === source, self.engine.layout.pageSize == size, self.style == st, !self.isLoading else {
                    completion(nil)
                    return
                }
                if self.textMaps.count > 8 { self.textMaps.removeAll() }
                self.textMaps[page] = map
                completion(map)
            }
        }
    }

    /// Words of a page as boxes on the screen; nil when the page is not open or the words are elsewhere.
    func passage(_ range: NSRange, on page: Int, map: PageTextMap) -> PageInk.Passage? {
        guard let f = frame(ofPage: page) else { return nil }
        let rects = map.rects(for: range).map { $0.offsetBy(dx: f.minX, dy: f.minY) }
        guard !rects.isEmpty else { return nil }
        return PageInk.Passage(page: page, range: range, rects: rects, vertical: map.vertical, text: map.string(in: range))
    }

    /// The marked passage under a point of the page view.
    func mark(at screen: CGPoint) -> UUID? {
        guard let hit = pageLocation(at: screen), let boxes = store?.markBoxes[hit.page] else { return nil }
        // The last one drawn lies on top.
        return boxes.last { $0.rects.contains { $0.insetBy(dx: -4, dy: -4).contains(hit.point) } }?.id
    }

    // MARK: - Long press

    /// Whether a finger held at this point is on the words or the picture, not on the edge used for turning.
    func canPress(at screen: CGPoint) -> Bool {
        guard !isLoading, !engine.isTurning, let hit = pageLocation(at: screen) else { return false }
        let size = engine.layout.pageSize
        let side = sourceIsReflowable ? max(14, size.width * 0.075 * style.margin) - 6 : size.width * 0.07
        return hit.point.x > side && hit.point.x < size.width - side && hit.point.y > 10 && hit.point.y < size.height - 10
    }

    func pressBegan(at screen: CGPoint) {
        guard !isLoading, !engine.isTurning, let hit = pageLocation(at: screen) else { return }
        ink.clear()
        press = .waiting
        textMap(of: hit.page) { [weak self] map in
            guard let self, self.press == .waiting else { return }
            if let map, let i = map.index(at: hit.point, slop: 22) {
                let word = map.word(at: i)
                self.press = .words(page: hit.page, anchor: word)
                self.select(word, map: map)
            } else if self.sourceIsReflowable {
                self.press = .none
            } else {
                self.press = .lens
                self.moveLens(to: screen)
            }
        }
    }

    func pressMoved(to screen: CGPoint) {
        switch press {
        case .words(let p, let anchor):
            guard let map = textMaps[p], let f = frame(ofPage: p),
                  let i = map.index(at: CGPoint(x: screen.x - f.minX, y: screen.y - f.minY)) else { return }
            let lo = min(anchor.location, i), hi = max(anchor.location + anchor.length, i + 1)
            select(NSRange(location: lo, length: hi - lo), map: map)
        case .lens:
            moveLens(to: screen)
        case .none, .waiting:
            break
        }
    }

    func pressEnded() {
        switch press {
        case .words: ink.settled = ink.selection != nil
        case .lens: ink.lens = nil
        // Lifted before the words were known: the selection still comes, ready with its menu.
        case .waiting, .none: break
        }
        if press == .waiting {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self else { return }
                if case .words = self.press { self.ink.settled = self.ink.selection != nil }
                if self.press == .lens { self.ink.lens = nil }
                self.press = .none
            }
        } else {
            press = .none
        }
    }

    private func select(_ range: NSRange, map: PageTextMap) {
        let r = map.snapped(range)
        guard r.length > 0, ink.selection?.range != r || ink.selection?.page != map.page else { return }
        ink.selection = passage(r, on: map.page, map: map)
    }

    /// One of the two handles was dragged.
    func moveSelection(start: Bool, to screen: CGPoint) {
        guard let s = ink.selection, let map = textMaps[s.page], let f = frame(ofPage: s.page),
              let c = map.caret(at: CGPoint(x: screen.x - f.minX, y: screen.y - f.minY)) else { return }
        var lo = s.range.location, hi = lo + s.range.length
        if start { lo = min(c, hi - 1) } else { hi = max(c, lo + 1) }
        select(NSRange(location: lo, length: hi - lo), map: map)
    }

    // MARK: - Magnifying glass

    private func moveLens(to screen: CGPoint) {
        guard let hit = pageLocation(at: screen), let f = frame(ofPage: hit.page) else {
            // Past the edge: keep showing the edge of the page last looked at.
            guard var l = ink.lens else { return }
            l.point = CGPoint(x: min(max(screen.x, l.frame.minX), l.frame.maxX), y: min(max(screen.y, l.frame.minY), l.frame.maxY))
            ink.lens = l
            return
        }
        let known = ink.lens.flatMap { $0.page == hit.page ? $0.image : nil }
        ink.lens = PageInk.Lens(page: hit.page, point: screen, frame: f, image: known)
        guard known == nil, lensPage != hit.page else { return }
        lensPage = hit.page
        renderForZoom(page: hit.page) { [weak self] image in
            guard let self else { return }
            if self.lensPage == hit.page { self.lensPage = nil }
            if self.ink.lens?.page == hit.page { self.ink.lens?.image = image }
        }
    }

    // MARK: - Lighting up words

    /// Shows where a search hit is, for a few seconds.
    func flash(_ range: NSRange, page p: Int) {
        guard !isLoading else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, !self.isLoading else { return }
                self.flash(range, page: p)
            }
            return
        }
        textMap(of: p) { [weak self] map in
            guard let self, let map, let passage = self.passage(range, on: p, map: map) else { return }
            self.ink.found = passage
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                if self?.ink.found == passage { self?.ink.found = nil }
            }
        }
    }

    /// Marks the sentence being read aloud. `range` counts like `PageTextMap`.
    func showSpoken(_ range: NSRange, page p: Int) {
        if let s = ink.spoken, s.page == p, s.range == range { return }
        guard !isTurning, frame(ofPage: p) != nil else { return }
        textMap(of: p) { [weak self] map in
            guard let self, let map, !self.isTurning else { return }
            self.ink.spoken = self.passage(range, on: p, map: map)
        }
    }

    func clearSpoken() {
        if ink.spoken != nil { ink.spoken = nil }
    }

    // MARK: - Marks and ribbons

    /// Hands the book's marked passages and bookmarks to the pages.
    func showMarks(of book: Book) {
        let marks = (book.highlights ?? []).map {
            PageDecor.Mark(id: $0.id, page: $0.page, range: $0.range, ink: $0.ink, hasNote: !($0.note ?? "").isEmpty)
        }
        let ribbons = book.bookmarks.map { book.format.isReflowable ? $0.offset : $0.page }
        guard decor.update(marks: marks, ribbons: ribbons) else { return }
        store?.refresh()
        thumbs.reset()
        requestDraw()
    }
}
