import Foundation

/// Books on one board with their backs to the room: how broad and how high each one is, and where it stands.
struct SpineRow: Identifiable {
    struct Place: Identifiable {
        let book: Book
        /// Distance of its foot from the left end of the board.
        var x: CGFloat
        let size: CGSize
        /// Degrees by which it leans on the books to its left.
        var lean = 0.0
        var id: UUID { book.id }
    }

    let id: Int
    var places: [Place]

    /// Between two books that stand together.
    static let gap: CGFloat = 1

    /// A thick book has a broad back, but a thousand pages are not ten times as broad as a hundred.
    static func breadth(_ pages: Int) -> CGFloat {
        CGFloat(min(46, max(20, (11 + 1.15 * Double(pages > 0 ? pages : 160).squareRoot()).rounded())))
    }

    /// Books are of different heights, the volumes of a series of the same one.
    static func height(_ title: String, in room: CGFloat) -> CGFloat {
        let seed = (SeriesName.parse(title)?.key ?? title).seed
        return (room * (0.87 + 0.01 * CGFloat(seed >> 9 % 14))).rounded()
    }

    /// Puts books on boards of the given width, as many as fit on each. The very last one leans if there is room for it.
    static func fill(_ books: [Book], width: CGFloat, room: CGFloat) -> [SpineRow] {
        var rows: [SpineRow] = [], places: [Place] = [], x: CGFloat = 0
        for b in books {
            let size = CGSize(width: breadth(b.pageCount), height: height(b.title, in: room))
            if x + size.width > width, !places.isEmpty {
                rows.append(SpineRow(id: rows.count, places: places))
                places = []
                x = 0
            }
            places.append(Place(book: b, x: x, size: size))
            x += size.width + gap
        }
        guard var last = places.last else { return rows }
        if places.count > 2 {
            let angle = 7.0 * .pi / 180, by = places[places.count - 2]
            // Its upper edge touches the neighbour, or the neighbour's upper edge touches it.
            let foot = by.x + by.size.width + gap + min(by.size.height, last.size.height * cos(angle)) * tan(angle)
            if foot + last.size.width * cos(angle) + 24 <= width {
                last.x = foot
                last.lean = 7
                places[places.count - 1] = last
            }
        }
        rows.append(SpineRow(id: rows.count, places: places))
        return rows
    }
}

extension String {
    /// A number that is the same for the same words on every device and in every version (Swift's own hash is not).
    var seed: UInt64 {
        var h: UInt64 = 0xE50FB0BAE1C81475
        for b in utf8 { h = (h ^ UInt64(b)) &* 0x100000001B3 }
        return h ^ (h >> 29)
    }
}
