import UIKit

/// Made for the screenshots: a little picture book of one evening, with a picture across two pages in the middle, and a PDF.
enum DemoPictures {
    static func write(to folder: URL) -> [URL] {
        let page = CGSize(width: 800, height: 1140)
        var files: [URL] = []
        for i in 0..<9 {
            let size = i == 3 ? CGSize(width: page.width * 2, height: page.height) : page
            let file = folder.appendingPathComponent(String(format: "page_%02d.jpg", i))
            guard let data = evening(size, hour: CGFloat(i) / 8, seed: UInt64(i + 3)).jpegData(compressionQuality: 0.9) else { continue }
            try? data.write(to: file)
            files.append(file)
        }
        return files
    }

    /// `hour` runs from sunset (0) to deep night (1).
    private static func evening(_ size: CGSize, hour: CGFloat, seed: UInt64) -> UIImage {
        func mix(_ a: (CGFloat, CGFloat, CGFloat), _ b: (CGFloat, CGFloat, CGFloat), _ t: CGFloat) -> UIColor {
            UIColor(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t, alpha: 1)
        }
        let w = size.width, h = size.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext, space = CGColorSpaceCreateDeviceRGB()
            var rng = SeededRandom(seed: seed)
            func roll(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat(rng.range(Double(a), Double(b))) }
            let sky = [mix((0.27, 0.33, 0.58), (0.05, 0.08, 0.21), hour), mix((0.78, 0.50, 0.52), (0.13, 0.18, 0.38), hour), mix((0.98, 0.76, 0.52), (0.30, 0.34, 0.56), hour)]
            if let g = CGGradient(colorsSpace: space, colors: sky.map(\.cgColor) as CFArray, locations: [0, 0.55, 0.85]) {
                cg.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: h), options: [.drawsAfterEndLocation])
            }
            for _ in 0..<Int(hour * 90 * w / 800) {
                let r = roll(1.2, 4.4)
                cg.setFillColor(UIColor(white: 1, alpha: roll(0.3, 0.95)).cgColor)
                cg.fillEllipse(in: CGRect(x: roll(0, w), y: roll(0, h * 0.55), width: r, height: r))
            }
            // The moon climbs from page to page and hangs right over the fold of the wide picture.
            let moon = CGPoint(x: w / 2, y: h * (0.62 - 0.72 * hour + 0.36 * hour * hour)), radius = h * 0.105
            if let glow = CGGradient(colorsSpace: space, colors: [UIColor(red: 1, green: 0.95, blue: 0.80, alpha: 0.55).cgColor, UIColor(red: 1, green: 0.95, blue: 0.80, alpha: 0).cgColor] as CFArray, locations: [0, 1]) {
                cg.drawRadialGradient(glow, startCenter: moon, startRadius: radius * 0.8, endCenter: moon, endRadius: radius * 3.2, options: [])
            }
            cg.setFillColor(UIColor(red: 1, green: 0.96, blue: 0.84, alpha: 1).cgColor)
            cg.fillEllipse(in: CGRect(x: moon.x - radius, y: moon.y - radius, width: radius * 2, height: radius * 2))
            for layer in 0..<3 {
                let depth = CGFloat(layer) / 2, base = h * (0.66 + 0.12 * CGFloat(layer)), swing = h * (0.055 - 0.012 * CGFloat(layer))
                let phase = roll(0, 6)
                func ridge(_ x: CGFloat) -> CGFloat { base + sin(x / 190 + phase) * swing + sin(x / 71 + phase * 2) * swing * 0.35 }
                cg.move(to: CGPoint(x: 0, y: h))
                for x in stride(from: CGFloat(0), through: w + 8, by: 8) { cg.addLine(to: CGPoint(x: x, y: ridge(x))) }
                cg.addLine(to: CGPoint(x: w + 8, y: h))
                cg.closePath()
                cg.setFillColor(mix((0.44, 0.38, 0.52), (0.05, 0.08, 0.15), min(1, 0.35 + depth * 0.5 + hour * 0.25)).cgColor)
                cg.fillPath()
                guard layer == 1 else { continue }
                // A few houses with light in their windows.
                for n in 0..<Int(w / 260) {
                    let x = (CGFloat(n) + roll(0.3, 0.7)) * 260, y = ridge(x) - 26
                    cg.setFillColor(UIColor(red: 0.09, green: 0.09, blue: 0.15, alpha: 1).cgColor)
                    cg.fill(CGRect(x: x, y: y, width: 58, height: 50))
                    cg.move(to: CGPoint(x: x - 9, y: y))
                    cg.addLine(to: CGPoint(x: x + 29, y: y - 32))
                    cg.addLine(to: CGPoint(x: x + 67, y: y))
                    cg.fillPath()
                    cg.setFillColor(UIColor(red: 1, green: 0.80, blue: 0.42, alpha: 1).cgColor)
                    for dx in [CGFloat(13), 35] { cg.fill(CGRect(x: x + dx, y: y + 13, width: 11, height: 14)) }
                }
            }
        }
    }

    static func report(to file: URL) {
        let page = CGRect(x: 0, y: 0, width: 420, height: 595), text = page.insetBy(dx: 44, dy: 52)
        try? UIGraphicsPDFRenderer(bounds: page).writePDF(to: file) { ctx in
            let para = NSMutableParagraphStyle()
            para.lineSpacing = 5
            para.paragraphSpacing = 9
            let words = L10n.t("紙の本は、部屋の明かりの色をしています。昼の窓辺では青く、夜の電球の下ではあたたかく見えます。画面の白は、いつでも同じ白のままです。\nそこで、PDFにも選んだ紙の色をのせることにしました。クリームや羊皮紙を選ぶと、白い余白がその色に染まります。",
                               "A paper book has the colour of the light in the room: bluish by the window at noon, warm under a lamp at night. The white of a screen is always the same white.\nThat is why a PDF now takes on the paper you choose. With cream or parchment, its white margins turn that colour.")
            for n in 1...4 {
                ctx.beginPage()
                (L10n.t("第\(n)章　紙と光", "\(n). Paper and Light") as NSString).draw(at: text.origin, withAttributes: [.font: UIFont.systemFont(ofSize: 19, weight: .bold)])
                (words as NSString).draw(in: text.offsetBy(dx: 0, dy: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 13), .paragraphStyle: para])
                let colors: [UIColor] = [.systemRed, .systemOrange, .systemGreen, .systemBlue, .systemPurple]
                for (i, c) in colors.enumerated() {
                    c.setFill()
                    let height = CGFloat(40 + (i * 37 + n * 23) % 90)
                    ctx.fill(CGRect(x: text.minX + CGFloat(i) * 68, y: text.maxY - height, width: 48, height: height))
                }
            }
        }
    }
}
