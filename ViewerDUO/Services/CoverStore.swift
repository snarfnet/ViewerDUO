import CoreImage
import UIKit

/// The covers: drawn or taken from the book once, kept on disk, and held in memory while there is room.
final class CoverStore {
    static let shared = CoverStore()
    /// Raised when covers of our own making change, so those made by an older version are bound again.
    static let edition = 2

    private let queue = DispatchQueue(label: "duo.covers", qos: .utility)
    private let memory = NSCache<NSUUID, UIImage>()

    private init() {
        // About sixty covers; a library of hundreds must not stay in memory as a whole.
        memory.totalCostLimit = 80 << 20
    }

    /// The cover if it is at hand. Never touches the disk.
    func cached(_ id: UUID) -> UIImage? { memory.object(forKey: id as NSUUID) }

    /// The cover, read from disk on first use.
    func image(for id: UUID) -> UIImage? {
        if let m = cached(id) { return m }
        guard let file = UIImage(contentsOfFile: Library.coverURL(for: id).path) else { return nil }
        // Decode here; a lazily decoded JPEG would be decoded on the main thread when the shelf is drawn.
        let image = file.preparingForDisplay() ?? file
        keep(image, for: id)
        return image
    }

    /// The cover, read away from the main thread so that a shelf can be scrolled while it fills.
    func load(_ id: UUID) async -> UIImage? {
        if let m = cached(id) { return m }
        return await Task.detached(priority: .userInitiated) { self.image(for: id) }.value
    }

    private func keep(_ image: UIImage, for id: UUID) {
        let pixels = image.size.width * image.scale * image.size.height * image.scale
        memory.setObject(image, forKey: id as NSUUID, cost: Int(pixels) * 4)
    }

    func forget(_ id: UUID) { memory.removeObject(forKey: id as NSUUID) }

    func generate(for book: Book, fileURL: URL, completion: @escaping () -> Void) {
        queue.async {
            var image: UIImage?
            switch book.dress {
            // The reader's own picture cannot be made again, only left as it is.
            case .picture where FileManager.default.fileExists(atPath: Library.coverURL(for: book.id).path): break
            case .bound: image = CoverArt(book).image()
            default: image = Self.own(book, fileURL: fileURL) ?? (book.format.isReflowable ? CoverArt(title: book.title, author: book.author).image() : nil)
            }
            if let image { self.write(image, for: book.id) }
            DispatchQueue.main.async(execute: completion)
        }
    }

    /// Puts a picture on a book. It shows at once, the file follows.
    func put(_ picture: UIImage, on id: UUID) {
        keep(picture, for: id)
        queue.async { self.write(picture, for: id) }
    }

    private func write(_ image: UIImage, for id: UUID) {
        guard let data = image.jpegData(compressionQuality: 0.88) else { return }
        try? data.write(to: Library.coverURL(for: id), options: .atomic)
        keep(image, for: id)
    }

    /// The cover a book brings along, if it does.
    static func own(_ book: Book, fileURL: URL) -> UIImage? {
        switch book.format {
        case .pdf:
            return PDFSource(url: fileURL).flatMap { firstPage(of: $0) }
        case .zip, .rar, .images:
            let pages = book.format == .images ? ArchiveExtractor.listImages(in: fileURL)
                : ((try? ArchiveExtractor.imagePages(fileURL: fileURL, format: book.format, bookID: book.id)) ?? [])
            return pages.first.flatMap { firstPage(of: ImageSource(urls: [$0])) }
        case .epub:
            return (try? EPUBParser.open(fileURL: fileURL, bookID: book.id))?.coverImage.flatMap { firstPage(of: ImageSource(urls: [$0])) }
        case .txt:
            return nil
        }
    }

    /// A picture cut to the shape of a cover, from its middle.
    static func cut(_ picture: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let room = CoverArt.size, k = max(room.width / max(1, picture.size.width), room.height / max(1, picture.size.height))
        let size = CGSize(width: picture.size.width * k, height: picture.size.height * k)
        return UIGraphicsImageRenderer(size: room, format: format).image { _ in
            picture.draw(in: CGRect(x: (room.width - size.width) / 2, y: (room.height - size.height) / 2, width: size.width, height: size.height))
        }
    }

    private static func firstPage(of source: PageSource) -> UIImage? {
        let width: CGFloat = 240
        let style = TextStyle(paper: PaperStyle.named("white"), font: .serif, fontSize: 14, lineSpacing: 1.6, margin: 1, vertical: false, tintsPictures: false)
        return source.render(page: 0, size: CGSize(width: width, height: min(width * source.aspect, 480)), scale: 2, style: style).map { UIImage(cgImage: $0) }
    }
}

extension CoverStore {
    /// A few soft patches of a cover's colours. Blurred once at this tiny size, it costs nothing to draw behind a card.
    static func dissolve(_ image: UIImage) -> UIImage? {
        guard let source = image.cgImage else { return nil }
        let size = CGSize(width: 40, height: 56)
        let small = CIImage(cgImage: source).transformed(by: CGAffineTransform(scaleX: size.width / CGFloat(source.width), y: size.height / CGFloat(source.height)))
        let soft = small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 6])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25])
        guard let out = CIContext(options: [.useSoftwareRenderer: false]).createCGImage(soft, from: CGRect(origin: .zero, size: size)) else { return nil }
        return UIImage(cgImage: out)
    }
}
