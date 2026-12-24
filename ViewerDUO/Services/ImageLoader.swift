import UIKit
import ImageIO

enum ImageLoader {
    /// Width and height as the picture is shown, read from the head of the file.
    static func size(of url: URL) -> CGSize {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts), let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat else { return .zero }
        // Orientations 5 to 8 lie on their side.
        let turned = (props[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return turned ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
    }

    /// Decode an image downsampled to at most `maxPixel` on its longest side (memory friendly for large scans).
    static func downsampled(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary).flatMap { downsampled($0, maxPixel: maxPixel) }
    }

    static func downsampled(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary).flatMap { downsampled($0, maxPixel: maxPixel) }
    }

    private static func downsampled(_ src: CGImageSource, maxPixel: CGFloat) -> UIImage? {
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel)
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
