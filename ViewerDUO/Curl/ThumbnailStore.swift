import UIKit

/// Small pictures of pages for the scrubber and the page overview. The newest request is drawn first, one at a time,
/// so pages being turned never have to wait for a long row of thumbnails.
final class ThumbnailStore: ObservableObject {
    /// Counts up whenever a picture has arrived.
    @Published private(set) var arrivals = 0
    /// Counts up whenever the pictures so far are out of date and have to be asked for again.
    @Published private(set) var revision = 0

    private let queue: DispatchQueue
    private let decor: PageDecor
    private let cache = NSCache<NSNumber, UIImage>()
    private var stack: [Int] = []
    private var busy = false
    private var generation = 0
    private weak var source: PageSource?
    private var pageSize: CGSize = .zero
    private var style: TextStyle?
    /// Width of a thumbnail in pixels.
    private static let width: CGFloat = 300

    init(queue: DispatchQueue, decor: PageDecor) {
        self.queue = queue
        self.decor = decor
        cache.totalCostLimit = 48 * 1024 * 1024
    }

    func configure(source: PageSource, pageSize: CGSize, style: TextStyle) {
        let changed = source !== self.source || pageSize != self.pageSize || style != self.style
        guard changed else { return }
        self.source = source
        self.pageSize = pageSize
        self.style = style
        reset()
    }

    /// Markers or ribbons changed: draw the thumbnails again when they are next needed.
    func reset() {
        generation += 1
        stack.removeAll()
        cache.removeAllObjects()
        revision += 1
    }

    var aspect: CGFloat { pageSize.width > 0 ? pageSize.height / pageSize.width : 1.45 }

    /// The picture if it is there; otherwise it is drawn as soon as possible and `arrivals` changes.
    func image(for page: Int) -> UIImage? { cache.object(forKey: NSNumber(value: page)) }

    func want(_ page: Int) {
        guard image(for: page) == nil, let source, page >= 0, page < source.pageCount else { return }
        stack.removeAll { $0 == page }
        stack.append(page)
        // What scrolled past long ago is not worth drawing any more.
        if stack.count > 36 { stack.removeFirst(stack.count - 36) }
        next()
    }

    private func next() {
        guard !busy, let page = stack.popLast(), let source, let style, pageSize.width > 10 else { return }
        busy = true
        let gen = generation, size = pageSize, decor = decor
        queue.async { [weak self] in
            var image: UIImage?
            autoreleasepool {
                if let cg = source.render(page: page, size: size, scale: Self.width / size.width, style: style) {
                    image = Self.decorated(cg, page: page, source: source, decor: decor, size: size, style: style, ribbonLeft: false)
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                if gen == self.generation, let image, let cg = image.cgImage {
                    self.cache.setObject(image, forKey: NSNumber(value: page), cost: cg.bytesPerRow * cg.height)
                    self.arrivals += 1
                }
                self.next()
            }
        }
    }

    /// A page picture with the reader's markers and ribbon on it.
    static func decorated(_ image: CGImage, page: Int, source: PageSource, decor: PageDecor, size: CGSize, style: TextStyle, ribbonLeft: Bool) -> UIImage {
        guard !decor.isEmpty(page: page, in: source),
              let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            return UIImage(cgImage: image)
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        _ = decor.draw(in: ctx, width: image.width, height: image.height, page: page, source: source, size: size, style: style, ribbonLeft: ribbonLeft)
        return UIImage(cgImage: ctx.makeImage() ?? image)
    }
}
