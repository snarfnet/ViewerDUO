import Foundation
import Metal
import UIKit

/// Renders pages on a background queue and keeps the resulting Metal textures for the pages near the reader.
final class PageTextureStore {
    private let renderer: CurlRenderer
    private let queue: DispatchQueue
    private var textures: [Int: MTLTexture] = [:]
    private var pending: Set<Int> = []
    private var generation = 0
    private(set) var pageSize: CGSize = .zero
    private(set) var scale: CGFloat = 2
    private var style: TextStyle?
    private var source: PageSource?
    /// While a text book is re-paginated the old textures stay on screen but nothing new is rendered;
    /// a render queued with the old page size would make the source lay itself out again for that size.
    private var suspended = false
    /// Set while the app is in the background.
    var paused = false
    /// Called on the main thread whenever a texture becomes available.
    var onReady: (() -> Void)?

    /// Marker, pen lines and ribbons, drawn into the page.
    let decor: PageDecor
    /// Which side of the page the ribbon hangs on; depends on where the spine is.
    var ribbonOnLeft: (Int) -> Bool = { _ in false }
    /// Boxes of the marks on every page rendered so far.
    private(set) var markBoxes: [Int: [PageDecor.Box]] = [:]

    /// Pages still worth rendering. Jumping through a book used to leave a queue of pages nobody was looking at any more.
    private let wantedLock = NSLock()
    private var wanted: Set<Int> = []

    init(renderer: CurlRenderer, queue: DispatchQueue, decor: PageDecor) {
        self.renderer = renderer
        self.queue = queue
        self.decor = decor
    }

    func configure(source: PageSource?, pageSize: CGSize, scale: CGFloat, style: TextStyle) {
        suspended = false
        let changed = source !== self.source || pageSize != self.pageSize || scale != self.scale || style != self.style
        guard changed else { return }
        self.source = source
        self.pageSize = pageSize
        self.scale = scale
        self.style = style
        invalidate()
    }

    func suspend() {
        suspended = true
    }

    func invalidate() {
        generation += 1
        textures.removeAll()
        pending.removeAll()
        markBoxes.removeAll()
    }

    /// Draws the pages in memory again, keeping the old pictures on screen until the new ones are ready.
    func refresh() {
        guard !suspended, !paused else { return }
        for p in textures.keys.sorted() {
            setWanted(p)
            request(p, again: true)
        }
    }

    /// Returns the texture if it is ready; otherwise schedules rendering and returns nil.
    func texture(for page: Int) -> MTLTexture? {
        if let t = textures[page] { return t }
        setWanted(page)
        request(page)
        return nil
    }

    func prefetch(_ pages: [Int]) {
        wantedLock.lock()
        wanted = Set(pages)
        wantedLock.unlock()
        for p in pages where textures[p] == nil { request(p) }
        trim(keeping: pages)
    }

    private func setWanted(_ page: Int) {
        wantedLock.lock()
        wanted.insert(page)
        wantedLock.unlock()
    }

    private func isWanted(_ page: Int) -> Bool {
        wantedLock.lock(); defer { wantedLock.unlock() }
        return wanted.contains(page)
    }

    private func request(_ page: Int, again: Bool = false) {
        guard !suspended, !paused, let source, let style, pageSize.width > 10, again || !pending.contains(page), page >= 0, page < source.pageCount else { return }
        pending.insert(page)
        let gen = generation
        let size = pageSize, sc = scale, left = ribbonOnLeft(page)
        queue.async { [weak self] in
            guard let self else { return }
            var boxes: [PageDecor.Box] = []
            var tex: MTLTexture?
            let skipped = !self.isWanted(page)
            if !skipped {
                // Large PDF pages leave autoreleased bitmaps behind; drain them per page.
                autoreleasepool {
                    guard let image = source.render(page: page, size: size, scale: sc, style: style) else { return }
                    guard !self.decor.isEmpty(page: page, in: source) else {
                        tex = self.renderer.makeTexture(from: image)
                        return
                    }
                    tex = self.renderer.makeTexture(from: image) { ctx in
                        boxes = self.decor.draw(in: ctx, width: image.width, height: image.height, page: page, source: source,
                                                size: size, style: style, ribbonLeft: left)
                    }
                }
            }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.pending.remove(page)
                if let tex {
                    self.textures[page] = tex
                    self.markBoxes[page] = boxes
                }
                if !skipped {
                    self.onReady?()
                } else if self.isWanted(page), self.textures[page] == nil {
                    // The reader came back to it in the meantime.
                    self.request(page)
                }
            }
        }
    }

    private func trim(keeping: [Int]) {
        guard textures.count > 12 else { return }
        let keep = Set(keeping)
        let center = keeping.first ?? 0
        let victims = textures.keys.filter { !keep.contains($0) }.sorted { abs($0 - center) > abs($1 - center) }
        for v in victims.prefix(textures.count - 12) {
            textures.removeValue(forKey: v)
            markBoxes.removeValue(forKey: v)
        }
    }
}
