import SwiftUI
import UIKit

/// Binds a book that has no cover of its own. Colour and binding come from the title, so a book always looks the same
/// and the volumes of a series match.
struct CoverArt {
    enum Binding: Int, CaseIterable { case pattern, paperback, moon, cloth }

    struct Dye {
        let base, deep, light, trim: UIColor
    }

    static let size = CGSize(width: 240, height: 340)

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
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
    let binding: Binding
    let dye: Dye
    private let seed: UInt64
    /// Titles with Japanese in them are lettered down the cover.
    private let vertical: Bool

    init(title: String, author: String) {
        // "Vol. 2" is one word on a cover.
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "([Vv]ol\\.?|[Nn]o\\.?|[Pp]art|[Bb]ook) (?=[0-9IVX]+$)", with: "$1\u{00A0}", options: .regularExpression)
        self.author = author
        seed = Self.hash(SeriesName.parse(title)?.key ?? title)
        binding = Binding(rawValue: Int(seed % 4)) ?? .cloth
        dye = Self.dyes[Int(seed / 7 % UInt64(Self.dyes.count))]
        vertical = title.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
    }

    /// The same for the same title on every device and in every version (Swift's own hash is not).
    private static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xE50FB0BAE1C81475
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001B3 }
        return h ^ (h >> 29)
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
        switch seed / 11 % 5 {
        case 0: waves(cg)
        case 1: hemp(cg)
        case 2: rings(cg)
        case 3: arrows(cg)
        default: stripes(cg)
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
