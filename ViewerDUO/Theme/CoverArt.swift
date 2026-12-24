import SwiftUI
import UIKit

/// Binds a book that has no cover of its own. Colour and binding come from the title, so a book always looks the same
/// and the volumes of a series match.
struct CoverArt {
    enum Binding: Int, CaseIterable { case pattern, paperback, moon, cloth }

    /// Everything a book can be bound in: patterned paper in five kinds, and the others.
    enum Style: Int, CaseIterable, Identifiable {
        case waves, hemp, rings, arrows, stripes, paperback, moon, cloth
        var id: Int { rawValue }

        var binding: Binding {
            switch self {
            case .paperback: return .paperback
            case .moon: return .moon
            case .cloth: return .cloth
            default: return .pattern
            }
        }

        var name: String {
            switch self {
            case .waves: return L10n.t("青海波", "Waves")
            case .hemp: return L10n.t("麻の葉", "Hemp leaf")
            case .rings: return L10n.t("七宝", "Rings")
            case .arrows: return L10n.t("矢絣", "Arrows")
            case .stripes: return L10n.t("縞", "Stripes")
            case .paperback: return L10n.t("文庫", "Paperback")
            case .moon: return L10n.t("月夜", "Moonlight")
            case .cloth: return L10n.t("布装", "Cloth")
            }
        }
    }

    struct Dye {
        let base, deep, light, trim: UIColor
    }

    static let size = CGSize(width: 240, height: 340)

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }

    /// What the dyes are called, in the same order.
    static var dyeNames: [String] {
        [L10n.t("藍", "Indigo"), L10n.t("臙脂", "Crimson"), L10n.t("松葉", "Pine"), L10n.t("山吹", "Gold"), L10n.t("古代紫", "Purple"),
         L10n.t("柿", "Persimmon"), L10n.t("浅葱", "Turquoise"), L10n.t("鶯", "Warbler"), L10n.t("墨", "Ink"), L10n.t("茶", "Tea")]
    }

    /// Traditional colours: indigo, crimson, pine, gold, purple, persimmon, turquoise, bush warbler, ink, tea.
    static let dyes: [Dye] = [
        Dye(base: rgb(0x27466B), deep: rgb(0x152A45), light: rgb(0x5F86AE), trim: rgb(0xE0C27A)),
        Dye(base: rgb(0x8E2F3C), deep: rgb(0x5E1B28), light: rgb(0xC76B70), trim: rgb(0xE6C98A)),
        Dye(base: rgb(0x2F5D50), deep: rgb(0x183A33), light: rgb(0x6E9C86), trim: rgb(0xDCC184)),
        Dye(base: rgb(0xC98A2B), deep: rgb(0x8F5A14), light: rgb(0xEBC27A), trim: rgb(0x4A2A12)),
        Dye(base: rgb(0x51345F), deep: rgb(0x2F1C3C), light: rgb(0x8D6E9C), trim: rgb(0xE3C88E)),
        Dye(base: rgb(0xB9552F), deep: rgb(0x7E3218), light: rgb(0xE39A72), trim: rgb(0xF2DDB4)),
        Dye(base: rgb(0x2F7F86), deep: rgb(0x17505A), light: rgb(0x7FBBB9), trim: rgb(0xF0DDB0)),
        Dye(base: rgb(0x6B6A35), deep: rgb(0x403F1C), light: rgb(0xA9A76C), trim: rgb(0xEFDDA8)),
        Dye(base: rgb(0x37353A), deep: rgb(0x1C1B1F), light: rgb(0x76727C), trim: rgb(0xD8B878)),
        Dye(base: rgb(0x7A4A33), deep: rgb(0x4A2A1B), light: rgb(0xB78968), trim: rgb(0xEBCF9A)),
    ]

    private static let cream = rgb(0xF6EFDF)
    private static let ink = rgb(0x2A1C12)
    private static let moonlight = rgb(0xF0DCA8)

    let title: String
    let author: String
    let style: Style
    /// Number of the dye.
    let colour: Int
    var binding: Binding { style.binding }
    var dye: Dye { Self.dyes[colour] }
    private let seed: UInt64
    /// Titles with Japanese in them are lettered down the cover.
    private let vertical: Bool

    init(_ book: Book) { self.init(title: book.title, author: book.author, dress: book.dress) }

    init(title: String, author: String, dress: Dress? = nil) {
        // "Vol. 2" is one word on a cover.
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "([Vv]ol\\.?|[Nn]o\\.?|[Pp]art|[Bb]ook) (?=[0-9IVX]+$)", with: "$1\u{00A0}", options: .regularExpression)
        self.author = author
        seed = (SeriesName.parse(title)?.key ?? title).seed
        if case .bound(let style, let dye)? = dress, let chosen = Style(rawValue: style) {
            self.style = chosen
            colour = dye % Self.dyes.count
        } else {
            let binding = Binding(rawValue: Int(seed % 4)) ?? .cloth
            style = binding == .pattern ? Style(rawValue: Int(seed / 11 % 5)) ?? .waves : Style.allCases.first { $0.binding == binding } ?? .cloth
            colour = Int(seed / 7 % UInt64(Self.dyes.count))
        }
        vertical = title.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
    }

    func image(scale: CGFloat = 2) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: Self.size, format: format).image { ctx in
            let cg = ctx.cgContext
            switch binding {
            case .pattern: pattern(cg)
            case .paperback: paperback(cg)
            case .moon: moon(cg)
            case .cloth: cloth(cg)
            }
        }
    }

    // MARK: - Bindings

    private var w: CGFloat { Self.size.width }
    private var h: CGFloat { Self.size.height }

    /// Patterned paper with a title slip, as on Japanese books of old.
    private func pattern(_ cg: CGContext) {
        fill(cg, dye.base, dye.deep, to: CGPoint(x: w * 0.4, y: h))
        switch style {
        case .hemp: hemp(cg)
        case .rings: rings(cg)
        case .arrows: arrows(cg)
        case .stripes: stripes(cg)
        default: waves(cg)
        }
        fill(cg, UIColor(white: 1, alpha: 0.07), UIColor(white: 0, alpha: 0.22), to: CGPoint(x: 0, y: h))
        if vertical {
            let most = CGRect(x: 0, y: 0, width: 96, height: h * 0.66 - 32)
            let words = letters(title, 18...27, ink: Self.ink, lines: 3, leading: 1.25)
            let need = words.measure(most)
            let slip = CGRect(x: w - 24 - need.width - 18, y: 22, width: need.width + 18, height: min(h * 0.66, max(h * 0.46, need.height + 40)))
            paper(cg, slip, framed: true)
            words.draw(in: slip.insetBy(dx: 9, dy: 15), height: h, cg: cg, atStart: true)
            if !author.isEmpty {
                let name = letters(author, 9...13, ink: Self.ink, lines: 1, leading: 1.2, bold: false)
                let n = name.measure(CGRect(x: 0, y: 0, width: 20, height: h * 0.4))
                let tag = CGRect(x: 24, y: h - 22 - n.height - 16, width: 23, height: n.height + 16)
                paper(cg, tag, framed: false)
                name.draw(in: tag.insetBy(dx: 1, dy: 6), height: h, cg: cg)
            }
        } else {
            let slip = CGRect(x: 30, y: 46, width: w - 60, height: h * 0.42)
            paper(cg, slip, framed: true)
            letters(title, 12...23, ink: Self.ink, lines: 4, leading: 1.2).draw(in: CGRect(x: slip.minX + 14, y: slip.minY + 14, width: slip.width - 28, height: slip.height - (author.isEmpty ? 28 : 52)), height: h, cg: cg)
            letters(author, 8...11, ink: Self.ink.withAlphaComponent(0.75), lines: 1, bold: false).draw(in: CGRect(x: slip.minX + 14, y: slip.maxY - 36, width: slip.width - 28, height: 20), height: h, cg: cg)
        }
    }

    /// Cream paper with a coloured band around the foot.
    private func paperback(_ cg: CGContext) {
        fill(cg, Self.rgb(0xFBF6EA), Self.rgb(0xEFE5CF), to: CGPoint(x: w * 0.5, y: h))
        let band = CGRect(x: 0, y: h * 0.73, width: w, height: h * 0.27)
        cg.saveGState()
        cg.clip(to: band)
        fill(cg, dye.base, dye.deep, from: band.origin, to: CGPoint(x: w, y: h))
        cg.restoreGState()
        cg.setFillColor(gilt.withAlphaComponent(0.9).cgColor)
        cg.fill(CGRect(x: 0, y: band.minY, width: w, height: 2.4))
        let frame = CGRect(x: 16, y: 16, width: w - 32, height: band.minY - 32)
        rule(cg, frame, dye.base.withAlphaComponent(0.8), 1.2)
        rule(cg, frame.insetBy(dx: 3.5, dy: 3.5), dye.base.withAlphaComponent(0.8), 0.5)
        letters(title, 14...(vertical ? 35 : 29), ink: Self.ink, lines: vertical ? 3 : 5).draw(in: frame.insetBy(dx: 16, dy: 15), height: h, cg: cg)
        diamond(cg, CGPoint(x: w / 2, y: band.minY + 20), 4, gilt)
        letters(author, 9...16, ink: Self.cream, lines: 2, bold: false, across: true).draw(in: CGRect(x: 18, y: band.minY + 28, width: w - 36, height: band.height - 40), height: h, cg: cg)
    }

    /// The moon over hills.
    private func moon(_ cg: CGContext) {
        var rng = SeededRandom(seed: seed)
        fill(cg, dye.deep, dye.base, to: CGPoint(x: 0, y: h))
        let r = w * 0.2
        let c = CGPoint(x: w * CGFloat(rng.range(0.30, 0.40)), y: h * (vertical ? 0.27 : 0.53))
        let glow = [Self.moonlight.withAlphaComponent(0.45).cgColor, Self.moonlight.withAlphaComponent(0).cgColor]
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glow as CFArray, locations: [0, 1]) {
            cg.drawRadialGradient(g, startCenter: c, startRadius: r * 0.6, endCenter: c, endRadius: r * 2.6, options: [.drawsBeforeStartLocation])
        }
        cg.setFillColor(Self.moonlight.cgColor)
        cg.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        for (i, alpha) in [0.35, 0.75, 0.45, 0.95].enumerated() {
            let y = h * (0.60 + 0.105 * CGFloat(i)), swell = CGFloat(16 - i * 2)
            let pace = CGFloat(rng.range(0.018, 0.024)), phase = CGFloat(rng.range(0, 6))
            cg.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: CGFloat(0), through: w, by: 4) {
                cg.addLine(to: CGPoint(x: x, y: y + sin(x * pace + phase) * swell + sin(x * pace * 2.3 + phase) * swell * 0.35))
            }
            cg.addLine(to: CGPoint(x: w, y: h))
            cg.closePath()
            cg.setFillColor((i % 2 == 0 ? dye.light : dye.deep).withAlphaComponent(CGFloat(alpha)).cgColor)
            cg.fillPath()
        }
        if vertical {
            let words = letters(title, 15...31, ink: Self.cream, lines: 2)
            let need = words.measure(CGRect(x: 0, y: 0, width: 84, height: h * 0.62))
            words.draw(in: CGRect(x: w - 20 - need.width, y: 26, width: need.width, height: h * 0.62), height: h, cg: cg, atStart: true)
        } else {
            letters(title, 13...29, ink: Self.cream, lines: 4, leading: 1.15, centred: false).draw(in: CGRect(x: 22, y: 24, width: w - 44, height: h * 0.32), height: h, cg: cg, atStart: true)
        }
        letters(author, 9...13.5, ink: Self.cream.withAlphaComponent(0.94), lines: 1, bold: false, across: true, centred: false)
            .draw(in: CGRect(x: 22, y: h - 40, width: w - 44, height: 20), height: h, cg: cg)
    }

    /// Woven cloth, lettered and ruled in gilt.
    private func cloth(_ cg: CGContext) {
        fill(cg, dye.base, dye.deep, to: CGPoint(x: w, y: h))
        cg.setLineWidth(0.6)
        cg.setStrokeColor(UIColor(white: 0, alpha: 0.09).cgColor)
        for y in stride(from: CGFloat(0), to: h, by: 2.5) { cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: w, y: y)) }
        cg.strokePath()
        cg.setStrokeColor(UIColor(white: 1, alpha: 0.06).cgColor)
        for x in stride(from: CGFloat(0), to: w, by: 2.5) { cg.move(to: CGPoint(x: x, y: 0)); cg.addLine(to: CGPoint(x: x, y: h)) }
        cg.strokePath()
        let outer = CGRect(x: 15, y: 15, width: w - 30, height: h - 30)
        rule(cg, outer, dye.trim.withAlphaComponent(0.85), 1.6)
        rule(cg, outer.insetBy(dx: 4.5, dy: 4.5), dye.trim.withAlphaComponent(0.85), 0.6)
        cg.setStrokeColor(dye.trim.withAlphaComponent(0.8).cgColor)
        cg.setFillColor(dye.trim.withAlphaComponent(0.8).cgColor)
        cg.setLineWidth(1)
        for (x, y, turn) in [(20, 20, 0), (w - 20, 20, 1), (w - 20, h - 20, 2), (20, h - 20, 3)] as [(CGFloat, CGFloat, CGFloat)] {
            cg.saveGState()
            cg.translateBy(x: x, y: y)
            cg.rotate(by: turn * .pi / 2)
            for r in [CGFloat(20), 15] {
                cg.addArc(center: .zero, radius: r, startAngle: 0, endAngle: .pi / 2, clockwise: false)
                cg.strokePath()
            }
            cg.fillEllipse(in: CGRect(x: 7, y: 7, width: 4, height: 4))
            cg.restoreGState()
        }
        letters(title, 14...(vertical ? 32 : 28), ink: dye.trim, lines: vertical ? 3 : 5).draw(in: CGRect(x: 36, y: 50, width: w - 72, height: h - 50 - 82), height: h, cg: cg)
        letters(author, 9...14, ink: dye.trim.withAlphaComponent(0.95), lines: 1, bold: false, across: true).draw(in: CGRect(x: 32, y: h - 60, width: w - 64, height: 22), height: h, cg: cg)
    }

    // MARK: - Patterns

    private func weaveStroke(_ cg: CGContext, _ alpha: CGFloat, _ width: CGFloat) {
        cg.setStrokeColor(dye.light.withAlphaComponent(alpha).cgColor)
        cg.setLineWidth(width)
    }

    /// Seigaiha: waves of the blue sea.
    private func waves(_ cg: CGContext) {
        let r: CGFloat = 20
        weaveStroke(cg, 0.5, 1.1)
        cg.setFillColor(dye.base.cgColor)
        var row = 0
        for y in stride(from: CGFloat(0), to: h + 2 * r, by: r / 2) {
            for k in -1..<8 {
                let c = CGPoint(x: CGFloat(k) * 2 * r + (row % 2 == 0 ? 0 : r), y: y + r * 0.6)
                cg.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                for q in [CGFloat(0.97), 0.70, 0.43] {
                    cg.addArc(center: c, radius: r * q, startAngle: .pi, endAngle: 2 * .pi, clockwise: false)
                    cg.strokePath()
                }
            }
            row += 1
        }
    }

    /// Asanoha: hemp leaves.
    private func hemp(_ cg: CGContext) {
        let s: CGFloat = 30, t = s * 0.8660254
        weaveStroke(cg, 0.42, 1)
        func leaf(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) {
            let m = CGPoint(x: (a.x + b.x + c.x) / 3, y: (a.y + b.y + c.y) / 3)
            for p in [a, b, c] { cg.move(to: m); cg.addLine(to: p) }
            cg.move(to: a)
            cg.addLine(to: b)
            cg.addLine(to: c)
            cg.closePath()
        }
        for row in -1...Int(h / t) + 1 {
            for k in -1...Int(w / s) + 1 {
                let x = CGFloat(k) * s + (row % 2 == 0 ? 0 : s / 2), y = CGFloat(row) * t
                let a = CGPoint(x: x, y: y), b = CGPoint(x: x + s, y: y), c = CGPoint(x: x + s / 2, y: y + t), d = CGPoint(x: x + s * 1.5, y: y + t)
                leaf(a, b, c)
                leaf(b, c, d)
            }
        }
        cg.strokePath()
    }

    /// Shippo: linked rings.
    private func rings(_ cg: CGContext) {
        let r: CGFloat = 19
        weaveStroke(cg, 0.45, 1.1)
        for row in -1...Int(h / r) + 1 {
            for k in -1...Int(w / (2 * r)) + 1 {
                cg.strokeEllipse(in: CGRect(x: CGFloat(k) * 2 * r + (row % 2 == 0 ? 0 : r) - r, y: CGFloat(row) * r - r, width: 2 * r, height: 2 * r))
            }
        }
    }

    /// Yagasuri: arrow feathers.
    private func arrows(_ cg: CGContext) {
        let a: CGFloat = 24, b: CGFloat = 46
        cg.setFillColor(dye.light.withAlphaComponent(0.34).cgColor)
        for k in 0...Int(w / a) {
            for j in -2...Int(h / b) + 1 {
                let x = CGFloat(k) * a, y = CGFloat(j) * b + (k % 2 == 0 ? 0 : b / 2)
                cg.addLines(between: [CGPoint(x: x, y: y), CGPoint(x: x + a / 2, y: y + b * 0.26), CGPoint(x: x + a, y: y),
                                      CGPoint(x: x + a, y: y + b / 2), CGPoint(x: x + a / 2, y: y + b * 0.76), CGPoint(x: x, y: y + b / 2)])
                cg.closePath()
            }
        }
        cg.fillPath()
    }

    /// Shima: stripes of uneven width.
    private func stripes(_ cg: CGContext) {
        let widths: [CGFloat] = [10, 3, 3, 3, 16, 3, 8, 3]
        cg.setFillColor(dye.light.withAlphaComponent(0.45).cgColor)
        var x: CGFloat = 0, i = 0
        while x < w {
            if i % 2 == 1 { cg.fill(CGRect(x: x, y: 0, width: widths[i % 8], height: h)) }
            x += widths[i % 8]
            i += 1
        }
    }

    // MARK: - Pieces

    /// Gold reads on every dye but gold itself, which has a dark trim; on the band it is always light.
    private var gilt: UIColor { dye.trim == Self.dyes[3].trim ? Self.moonlight : dye.trim }

    private func fill(_ cg: CGContext, _ a: UIColor, _ b: UIColor, from: CGPoint = .zero, to: CGPoint) {
        guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1]) else { return }
        cg.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func rule(_ cg: CGContext, _ r: CGRect, _ color: UIColor, _ width: CGFloat) {
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.stroke(r)
    }

    private func diamond(_ cg: CGContext, _ c: CGPoint, _ r: CGFloat, _ color: UIColor) {
        cg.setFillColor(color.cgColor)
        cg.addLines(between: [CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x + r, y: c.y), CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x - r, y: c.y)])
        cg.closePath()
        cg.fillPath()
    }

    private func paper(_ cg: CGContext, _ r: CGRect, framed: Bool) {
        cg.saveGState()
        cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 7, color: UIColor(white: 0, alpha: 0.4).cgColor)
        cg.setFillColor(Self.cream.cgColor)
        cg.fill(r)
        cg.restoreGState()
        guard framed else { return }
        rule(cg, r.insetBy(dx: 4, dy: 4), dye.deep.withAlphaComponent(0.65), 1.1)
        rule(cg, r.insetBy(dx: 6.5, dy: 6.5), dye.deep.withAlphaComponent(0.65), 0.5)
    }

    private func letters(_ text: String, _ sizes: ClosedRange<CGFloat>, ink: UIColor, lines: Int, leading: CGFloat = 1.3,
                         bold: Bool = true, across: Bool = false, centred: Bool = true) -> Lettering {
        let down = vertical && !across
        let japanese = text.unicodeScalars.contains { $0.value > 0x2E7F }
        return Lettering(text: text, font: { (japanese ? FontChoice.mincho : FontChoice.serif).uiFont(size: $0, bold: bold) }, ink: ink, sizes: sizes,
                         leading: leading, vertical: down, lines: lines, centred: !down && centred)
    }
}

extension CoverArt.Dye {
    var color: Color { Color(base) }
}

// MARK: - The back of the book

extension CoverArt {
    /// The back as it shows on a shelf. A cover that came with the book goes on around the corner.
    func spine(_ size: CGSize, scale: CGFloat, cover: UIImage?, rtl: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext, w = size.width, h = size.height
            // Where title and author go, and in what colour.
            var title = CGRect(x: 2, y: 13, width: w - 4, height: h * 0.64 - 13), name = CGRect(x: 2, y: h * 0.68, width: w - 4, height: h * 0.32 - 23)
            var ink = Self.cream, small = Self.cream.withAlphaComponent(0.94)
            if let around = cover.flatMap({ Self.edge(of: $0, right: rtl) }), !around.isPaper {
                UIImage(cgImage: around.strip, scale: 1, orientation: .upMirrored).draw(in: CGRect(origin: .zero, size: size))
                cg.setFillColor(around.tone.withAlphaComponent(0.64).cgColor)
                cg.fill(CGRect(origin: .zero, size: size))
                if around.isLight { (ink, small) = (Self.ink, Self.ink.withAlphaComponent(0.88)) }
            } else {
                switch cover == nil ? binding : .paperback {
                case .pattern:
                    fill(cg, dye.base, dye.deep, to: CGPoint(x: 0, y: h))
                    let slip = CGRect(x: 3.5, y: 9, width: w - 7, height: h * 0.61)
                    cg.setFillColor(Self.cream.cgColor)
                    cg.fill(slip)
                    rule(cg, slip.insetBy(dx: 1.4, dy: 1.4), dye.deep.withAlphaComponent(0.55), 0.5)
                    title = slip.insetBy(dx: 1, dy: 6)
                    ink = Self.ink
                case .paperback:
                    fill(cg, Self.rgb(0xFBF6EA), Self.rgb(0xEFE5CF), to: CGPoint(x: 0, y: h))
                    cg.saveGState()
                    cg.clip(to: CGRect(x: 0, y: h * 0.68, width: w, height: h * 0.32))
                    fill(cg, dye.base, dye.deep, from: CGPoint(x: 0, y: h * 0.68), to: CGPoint(x: 0, y: h))
                    cg.restoreGState()
                    cg.setFillColor(gilt.cgColor)
                    cg.fill(CGRect(x: 0, y: h * 0.68, width: w, height: 1.2))
                    name = CGRect(x: 2, y: h * 0.68 + 6, width: w - 4, height: h * 0.32 - 28)
                    ink = Self.ink
                case .moon:
                    fill(cg, dye.deep, dye.base, to: CGPoint(x: 0, y: h))
                    let r = min(5.5, w * 0.2)
                    cg.setFillColor(Self.moonlight.cgColor)
                    cg.fillEllipse(in: CGRect(x: w / 2 - r, y: 11, width: r * 2, height: r * 2))
                    title = CGRect(x: 2, y: 17 + r * 2, width: w - 4, height: h * 0.64 - 17 - r * 2)
                case .cloth:
                    fill(cg, dye.base, dye.deep, to: CGPoint(x: 0, y: h))
                    cg.setFillColor(dye.trim.withAlphaComponent(0.85).cgColor)
                    for (y, thick) in [(6, 1.3), (9, 0.5), (h * 0.66, 0.5), (h - 10, 0.5), (h - 7.5, 1.3)] as [(CGFloat, CGFloat)] {
                        cg.fill(CGRect(x: 0, y: y, width: w, height: thick))
                    }
                    title.origin.y += 1.5
                    name = CGRect(x: 2, y: h * 0.66 + 6, width: w - 4, height: h * 0.34 - 30)
                    (ink, small) = (dye.trim, dye.trim)
                }
            }
            down(cg, letters(self.title, 6.5...min(16, w * 0.56), ink: ink, lines: w >= 34 ? 2 : 1, leading: 1.16), in: title, height: h)
            down(cg, letters(author, 5.5...min(10.5, w * 0.42), ink: small, lines: 1, leading: 1.2, bold: false), in: name, height: h)
            diamond(cg, CGPoint(x: w / 2, y: h - 16), 2.6, small)
            bend(cg, size)
        }
    }

    /// Japanese titles run down the back, others lie on their side and are read from the top.
    private func down(_ cg: CGContext, _ words: Lettering, in box: CGRect, height: CGFloat) {
        var words = words
        words.singleLineFrom = 0.45
        guard !vertical else {
            words.draw(in: box, height: height, cg: cg, atStart: true)
            return
        }
        cg.saveGState()
        cg.translateBy(x: box.maxX, y: box.minY)
        cg.rotate(by: .pi / 2)
        words.draw(in: CGRect(x: 0, y: 0, width: box.height, height: box.width), height: box.width, cg: cg)
        cg.restoreGState()
    }

    /// The back is a little round, and the joints on both sides are pressed in.
    private func bend(_ cg: CGContext, _ size: CGSize) {
        let shade: [(CGFloat, CGFloat, CGFloat)] = [(0, 0, 0.42), (0.06, 0, 0.16), (0.10, 0, 0.26), (0.16, 1, 0.10), (0.32, 1, 0.20), (0.55, 1, 0), (0.84, 0, 0.12), (0.90, 0, 0.28), (0.94, 0, 0.18), (1, 0, 0.44)]
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shade.map { UIColor(white: $0.1, alpha: $0.2).cgColor } as CFArray, locations: shade.map(\.0)) {
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
        }
        cg.setFillColor(UIColor(white: 1, alpha: 0.28).cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: size.width, height: 0.7))
        let foot = CGRect(x: 0, y: size.height - 9, width: size.width, height: 9)
        cg.saveGState()
        cg.clip(to: foot)
        fill(cg, UIColor(white: 0, alpha: 0), UIColor(white: 0, alpha: 0.32), from: foot.origin, to: CGPoint(x: 0, y: size.height))
        cg.restoreGState()
    }

    /// The part of a cover beside the back, and its colour on the whole.
    private static func edge(of cover: UIImage, right: Bool) -> (strip: CGImage, tone: UIColor, isLight: Bool, isPaper: Bool)? {
        guard let image = cover.cgImage else { return nil }
        let n = max(2, image.width / 9)
        guard let strip = image.cropping(to: CGRect(x: right ? image.width - n : 0, y: 0, width: n, height: image.height)) else { return nil }
        var dot = [UInt8](repeating: 0, count: 4)
        let drawn = dot.withUnsafeMutableBytes { raw -> Bool in
            guard let c = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(strip, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return nil }
        let r = CGFloat(dot[0]) / 255, g = CGFloat(dot[1]) / 255, b = CGFloat(dot[2]) / 255
        let light = 0.299 * r + 0.587 * g + 0.114 * b
        return (strip, UIColor(red: r, green: g, blue: b, alpha: 1), light > 0.58, light > 0.86)
    }
}
