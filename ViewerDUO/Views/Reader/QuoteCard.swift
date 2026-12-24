import CoreText
import SwiftUI
import UIKit

/// The looks a quote card can have.
enum CardLook: String, CaseIterable, Identifiable {
    case cream, parchment, night, indigo, blossom, moss
    var id: String { rawValue }

    var name: String {
        switch self {
        case .cream: return L10n.t("生成り", "Cream")
        case .parchment: return L10n.t("羊皮紙", "Parchment")
        case .night: return L10n.t("夜", "Night")
        case .indigo: return L10n.t("藍", "Indigo")
        case .blossom: return L10n.t("桜", "Blossom")
        case .moss: return L10n.t("苔", "Moss")
        }
    }

    private func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

    var colors: (top: UIColor, bottom: UIColor, ink: UIColor, accent: UIColor) {
        switch self {
        case .cream: return (rgb(0.99, 0.97, 0.92), rgb(0.95, 0.91, 0.82), rgb(0.17, 0.14, 0.11), rgb(0.66, 0.50, 0.24))
        case .parchment: return (rgb(0.93, 0.87, 0.73), rgb(0.84, 0.75, 0.56), rgb(0.24, 0.15, 0.08), rgb(0.55, 0.26, 0.14))
        case .night: return (rgb(0.10, 0.12, 0.20), rgb(0.04, 0.05, 0.09), rgb(0.93, 0.91, 0.86), rgb(0.88, 0.76, 0.48))
        case .indigo: return (rgb(0.17, 0.25, 0.44), rgb(0.09, 0.14, 0.28), rgb(0.94, 0.94, 0.92), rgb(0.85, 0.72, 0.44))
        case .blossom: return (rgb(0.995, 0.94, 0.94), rgb(0.97, 0.84, 0.86), rgb(0.29, 0.14, 0.18), rgb(0.80, 0.38, 0.47))
        case .moss: return (rgb(0.90, 0.93, 0.85), rgb(0.76, 0.83, 0.70), rgb(0.13, 0.19, 0.12), rgb(0.35, 0.48, 0.25))
        }
    }
}

/// Draws a passage as a picture worth keeping: set like a page, across or down.
enum QuoteCardRenderer {
    static let size = CGSize(width: 360, height: 450)

    static func image(text: String, title: String, author: String, look: CardLook, vertical: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            draw(text: text, title: title, author: author, look: look, vertical: vertical, in: ctx.cgContext)
        }
    }

    private static func draw(text: String, title: String, author: String, look: CardLook, vertical: Bool, in cg: CGContext) {
        let c = look.colors
        paint(look, in: cg)

        // A double rule frames the page.
        let frame = CGRect(origin: .zero, size: size).insetBy(dx: 16, dy: 16)
        cg.setStrokeColor(c.accent.withAlphaComponent(0.55).cgColor)
        cg.setLineWidth(1)
        cg.stroke(frame)
        cg.setLineWidth(0.4)
        cg.stroke(frame.insetBy(dx: 4, dy: 4))

        let box = CGRect(x: 44, y: 62, width: size.width - 88, height: size.height - 62 - 104)
        drawText(text, in: box, ink: c.ink, vertical: vertical, cg: cg)

        // Ornament and source.
        let mid = size.width / 2, y = size.height - 80
        cg.setStrokeColor(c.accent.withAlphaComponent(0.8).cgColor)
        cg.setLineWidth(0.8)
        for (a, b) in [(mid - 46, mid - 8), (mid + 8, mid + 46)] {
            cg.move(to: CGPoint(x: a, y: y))
            cg.addLine(to: CGPoint(x: b, y: y))
        }
        cg.strokePath()
        cg.setFillColor(c.accent.cgColor)
        cg.move(to: CGPoint(x: mid, y: y - 3.4))
        cg.addLine(to: CGPoint(x: mid + 3.4, y: y))
        cg.addLine(to: CGPoint(x: mid, y: y + 3.4))
        cg.addLine(to: CGPoint(x: mid - 3.4, y: y))
        cg.closePath()
        cg.fillPath()
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        para.lineBreakMode = .byTruncatingTail
        (title as NSString).draw(in: CGRect(x: 40, y: y + 11, width: size.width - 80, height: 20),
                                 withAttributes: [.font: font(13, bold: true), .foregroundColor: c.ink, .paragraphStyle: para])
        if !author.isEmpty {
            (author as NSString).draw(in: CGRect(x: 40, y: y + 30, width: size.width - 80, height: 16),
                                      withAttributes: [.font: font(10.5), .foregroundColor: c.ink.withAlphaComponent(0.7), .paragraphStyle: para])
        }
    }

    private static func font(_ size: CGFloat, bold: Bool = false) -> UIFont {
        (L10n.isJa ? FontChoice.mincho : FontChoice.serif).uiFont(size: size, bold: bold)
    }

    private static func paint(_ look: CardLook, in cg: CGContext) {
        let c = look.colors
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [c.top.cgColor, c.bottom.cgColor] as CFArray, locations: [0, 1]) {
            cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: size.width * 0.35, y: size.height), options: [.drawsAfterEndLocation])
        }
        var rng = SeededRandom(seed: 23)
        switch look {
        case .indigo:
            // Woven cloth.
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.045).cgColor)
            cg.setLineWidth(0.6)
            for x in stride(from: CGFloat(0), to: size.width, by: 2.4) { cg.move(to: CGPoint(x: x, y: 0)); cg.addLine(to: CGPoint(x: x, y: size.height)) }
            for y in stride(from: CGFloat(0), to: size.height, by: 2.4) { cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: size.width, y: y)) }
            cg.strokePath()
        case .night:
            for _ in 0..<130 {
                let r = CGFloat(rng.range(0.3, 1.2))
                cg.setFillColor(UIColor.white.withAlphaComponent(CGFloat(rng.range(0.10, 0.55))).cgColor)
                cg.fillEllipse(in: CGRect(x: CGFloat(rng.next()) * size.width, y: CGFloat(rng.next()) * size.height, width: r, height: r))
            }
        case .blossom:
            for _ in 0..<22 {
                let r = CGFloat(rng.range(5, 13))
                cg.saveGState()
                cg.translateBy(x: CGFloat(rng.next()) * size.width, y: CGFloat(rng.next()) * size.height)
                cg.rotate(by: CGFloat(rng.range(0, 6.28)))
                cg.setFillColor(c.accent.withAlphaComponent(CGFloat(rng.range(0.06, 0.20))).cgColor)
                cg.move(to: CGPoint(x: 0, y: -r * 0.75))
                cg.addQuadCurve(to: CGPoint(x: 0, y: r), control: CGPoint(x: r, y: -r * 0.2))
                cg.addQuadCurve(to: CGPoint(x: 0, y: -r * 0.75), control: CGPoint(x: -r, y: -r * 0.2))
                cg.fillPath()
                cg.restoreGState()
            }
        default:
            // Fibres in handmade paper.
            cg.setLineWidth(0.5)
            for _ in 0..<170 {
                let p = CGPoint(x: CGFloat(rng.next()) * size.width, y: CGFloat(rng.next()) * size.height)
                cg.setStrokeColor(c.ink.withAlphaComponent(CGFloat(rng.range(0.02, 0.07))).cgColor)
                cg.move(to: p)
                cg.addQuadCurve(to: CGPoint(x: p.x + CGFloat(rng.range(-16, 16)), y: p.y + CGFloat(rng.range(-8, 8))),
                                control: CGPoint(x: p.x + CGFloat(rng.range(-9, 9)), y: p.y + CGFloat(rng.range(-9, 9))))
                cg.strokePath()
            }
        }
    }

    /// Sets the words as large as they fit and centres them in `box`.
    private static func drawText(_ text: String, in box: CGRect, ink: UIColor, vertical: Bool, cg: CGContext) {
        let upright = vertical ? TextMarkup.upright(text) : nil
        let words = upright?.text ?? text
        let frameAttributes: CFDictionary? = vertical
            ? [kCTFrameProgressionAttributeName: NSNumber(value: CTFrameProgression.rightToLeft.rawValue)] as CFDictionary : nil
        for points in stride(from: CGFloat(25), through: 9, by: -1) {
            let para = NSMutableParagraphStyle()
            let height = points * 1.75
            para.minimumLineHeight = height
            para.maximumLineHeight = height
            // Short lines look best in the middle; longer passages read best from the edge.
            para.alignment = !vertical && words.count < 60 ? .center : .natural
            let s = NSMutableAttributedString(string: words, attributes: [.font: font(points), .foregroundColor: ink, .paragraphStyle: para])
            if vertical {
                s.addAttribute(NSAttributedString.Key(kCTVerticalFormsAttributeName as String), value: true, range: NSRange(location: 0, length: s.length))
                for r in upright?.combined ?? [] {
                    s.addAttribute(NSAttributedString.Key(kCTHorizontalInVerticalFormsAttributeName as String), value: NSNumber(value: r.length), range: r)
                }
            }
            let setter = CTFramesetterCreateWithAttributedString(s as CFAttributedString)
            var fits = CFRange()
            let room = vertical ? CGSize(width: CGFloat.greatestFiniteMagnitude, height: box.height) : CGSize(width: box.width, height: .greatestFiniteMagnitude)
            let need = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), frameAttributes, room, &fits)
            guard need.width <= box.width + 1, need.height <= box.height + 1 || points <= 9 else { continue }
            var place = box
            if vertical {
                place.size.width = min(box.width, need.width.rounded(.up) + 1)
                place.origin.x = box.midX - place.width / 2
                // A few characters should not hang from the top edge.
                if need.height < box.height { place.size.height = need.height.rounded(.up) + 1; place.origin.y = box.midY - place.height / 2 }
            } else {
                place.size.height = min(box.height, need.height.rounded(.up) + 1)
                place.origin.y = box.midY - place.height / 2
            }
            cg.saveGState()
            cg.translateBy(x: 0, y: size.height)
            cg.scaleBy(x: 1, y: -1)
            cg.textMatrix = .identity
            let flipped = CGRect(x: place.minX, y: size.height - place.maxY, width: place.width, height: place.height)
            CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: flipped, transform: nil), frameAttributes), cg)
            cg.restoreGState()
            return
        }
    }
}

struct QuoteCardSheet: View {
    @EnvironmentObject var settings: DuoSettings
    @Environment(\.dismiss) private var dismiss
    let text: String
    let title: String
    let author: String
    @State var vertical: Bool
    @State private var look: CardLook = .cream
    @State private var image: UIImage?

    /// A card is for a few sentences, not for a chapter.
    private var words: String { text.count > 420 ? String(text.prefix(420)) + "…" : text }

    var body: some View {
        let desk = settings.desk
        NavigationStack {
            VStack(spacing: 18) {
                Group {
                    if let image {
                        Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                            .accessibilityLabel(words)
                    } else {
                        Color.clear.aspectRatio(0.8, contentMode: .fit)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
                .padding(.horizontal, 26)
                HStack(spacing: 12) {
                    ForEach(CardLook.allCases) { l in
                        Button { settings.tap(); look = l } label: {
                            Circle()
                                .fill(LinearGradient(colors: [Color(l.colors.top), Color(l.colors.bottom)], startPoint: .top, endPoint: .bottom))
                                .frame(width: 34, height: 34)
                                .overlay(Circle().stroke(Color(l.colors.accent), lineWidth: 1))
                                .padding(4)
                                .overlay(Circle().stroke(desk.accent, lineWidth: l == look ? 2.5 : 0))
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(l.name)
                        .accessibilityAddTraits(l == look ? .isSelected : [])
                    }
                }
                Picker("", selection: $vertical) {
                    Text(L10n.t("縦書き", "Vertical")).tag(true)
                    Text(L10n.t("横書き", "Horizontal")).tag(false)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 260)
                if let image {
                    ShareLink(item: Image(uiImage: image), preview: SharePreview(title, image: Image(uiImage: image))) {
                        Label(L10n.t("カードを共有・保存", "Share or save"), systemImage: "square.and.arrow.up")
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(desk.onAccent)
                            .padding(.horizontal, 26).frame(height: 48)
                            .background(Capsule().fill(desk.accent))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)
            .onDesk(desk)
            .navigationTitle(L10n.t("一節カード", "Quote card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.done) { dismiss() } } }
        }
        .tint(desk.accent)
        .preferredColorScheme(desk.isDark ? .dark : .light)
        .onAppear(perform: draw)
        .onChange(of: look) { _, _ in draw() }
        .onChange(of: vertical) { _, _ in draw() }
    }

    private func draw() {
        image = QuoteCardRenderer.image(text: words, title: title, author: author, look: look, vertical: vertical)
    }
}
