import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How the pictures of a comic or a scanned book become pages. A picture that shows two facing pages is divided into both,
/// so that it fills an open spread, and is read half by half on a phone held upright.
struct Sheets: Equatable {
    struct Sheet: Equatable {
        let picture: Int
        /// Nil for a whole picture; otherwise 0 for the half that is read first and 1 for the other one.
        let half: Int?
    }

    let all: [Sheet]
    /// Height divided by width of an ordinary page.
    let aspect: CGFloat
    /// Some picture is wide enough to hold two pages.
    let canDivide: Bool
    let isDivided: Bool
    /// Where every picture starts.
    private let starts: [Int]

    /// `dividing` nil leaves the decision to the pictures: only a book of upright pages with some of twice their width in
    /// between is divided, never an album of landscape photographs.
    init(sizes: [CGSize], dividing: Bool?) {
        let ratios = sizes.map { $0.width > 0 && $0.height > 0 ? $0.width / $0.height : 0.7 }
        let upright = ratios.filter { $0 < 1 }.sorted()
        let typical = upright.isEmpty ? nil : upright[upright.count / 2]
        let wide = ratios.map { r -> Bool in
            guard let typical else { return r > 1.1 }
            return r > 1 && r > typical * 1.55 && r < typical * 2.6
        }
        let any = wide.contains(true)
        let on = any && (dividing ?? (upright.count * 2 >= sizes.count))
        var all: [Sheet] = [], starts: [Int] = [], shapes: [CGFloat] = []
        for (i, r) in ratios.enumerated() {
            starts.append(all.count)
            if on, wide[i] {
                all.append(Sheet(picture: i, half: 0))
                all.append(Sheet(picture: i, half: 1))
                shapes += [2 / r, 2 / r]
            } else {
                all.append(Sheet(picture: i, half: nil))
                shapes.append(1 / r)
            }
        }
        shapes.sort()
        self.all = all
        self.starts = starts
        aspect = min(max(shapes.isEmpty ? 1.42 : shapes[shapes.count / 2], 0.6), 2.2)
        canDivide = any
        isDivided = on
    }

    var count: Int { all.count }

    func picture(at page: Int) -> Int { all.isEmpty ? 0 : all[min(max(0, page), all.count - 1)].picture }

    func page(ofPicture picture: Int) -> Int { starts.isEmpty ? 0 : starts[min(max(0, picture), starts.count - 1)] }
}
