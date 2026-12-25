import Foundation
import UIKit
import CoreText
import ImageIO

/// Reflowable text (TXT / EPUB) laid out with CoreText into fixed pages.
final class TextSource: PageSource {
    private struct PageRef {
        let chapter: Int
        let range: CFRange
        /// Set for a page that shows one illustration on its own (vertical text cannot hold pictures inline).
        var image: URL? = nil
        /// The page that names the book and its author.
        var isTitle = false
    }

    private let chapterTexts: [ChapterText]
    private let chapterOffsets: [Int]          // global character offset where each chapter starts
    private let bookTitle: String
    private var styled: [NSAttributedString] = []
    private var framesetters: [CTFramesetter] = []
    private var pages: [PageRef] = []
    private var chapterStartPage: [Int] = []
    private var laidOutSize: CGSize = .zero
    private var laidOutStyle: TextStyle?
    private var imageCache: [URL: CGImage] = [:]
    private let lock = NSRecursiveLock()
    private(set) var chapters: [Chapter] = []

    let aspect: CGFloat = 1.45
    var isReflowable: Bool { true }
    var supportsSearch: Bool { true }
    var supportsSpeech: Bool { true }
    /// Read from the main thread while the render queue may be re-paginating, so it goes through the lock.
    var pageCount: Int {
        lock.lock(); defer { lock.unlock() }
        return max(1, pages.count)
    }
    var totalCharacters: Int { chapterOffsets.last ?? 0 }

    init(chapters: [ChapterText], title: String) {
        chapterTexts = chapters.isEmpty ? [ChapterText(title: title, rich: NSAttributedString(string: " "))] : chapters
        bookTitle = title
        var offs: [Int] = [0]
        for c in chapterTexts { offs.append(offs.last! + c.rich.length) }
        chapterOffsets = offs
    }

    convenience init(plainTextURL url: URL, title: String) {
        let text = TextMarkup.decode((try? Data(contentsOf: url)) ?? Data())
        self.init(chapters: RichText.fromPlainText(text, fallbackTitle: title), title: title)
    }

    convenience init(epub pkg: EPUBPackage, title: String) {
        var list: [ChapterText] = []
        for (i, u) in pkg.spine.enumerated() {
            let t = i < pkg.chapterTitles.count ? pkg.chapterTitles[i] : String(format: L10n.chapterN, i + 1)
            let ch = RichText.fromXHTML(url: u, title: t)
            if ch.rich.length > 0 { list.append(ch) }
        }
        self.init(chapters: list, title: title)
    }

    // MARK: - Offsets

    func offset(forPage page: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        guard !pages.isEmpty else { return 0 }
        let p = pages[min(max(0, page), pages.count - 1)]
        return chapterOffsets[p.chapter] + p.range.location
    }

    func page(forOffset offset: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        guard !pages.isEmpty else { return 0 }
        var lo = 0, hi = pages.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if self.offset(forPage: mid) <= offset { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    func text(forPage page: Int) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard page >= 0, page < pages.count else { return nil }
        let ref = pages[page]
        if ref.image != nil { return "" }
        let s = chapterTexts[ref.chapter].rich.string as NSString
        let loc = min(max(0, ref.range.location), s.length)
        let len = min(max(0, ref.range.length), s.length - loc)
        return s.substring(with: NSRange(location: loc, length: len))
            // Same length, so a position in these words is still a position in the book.
            .replacingOccurrences(of: RichText.objectReplacement, with: " ")
    }

    // MARK: - Layout

    private struct Metrics {
        let textRect: CGRect      // in points, top-left origin
        let footerY: CGFloat
        let headerY: CGFloat
    }

    private func metrics(for size: CGSize, style: TextStyle) -> Metrics {
        let m = style.margin
        let side = max(14, size.width * 0.075 * m)
        let top = max(22, size.height * 0.075 * m)
        let bottom = max(26, size.height * 0.085 * m)
        let rect = CGRect(x: side, y: top, width: max(20, size.width - side * 2), height: max(20, size.height - top - bottom))
        return Metrics(textRect: rect, footerY: size.height - bottom * 0.5, headerY: top * 0.45)
    }

    func prepare(pageSize: CGSize, style: TextStyle) {
        guard pageSize.width > 40, pageSize.height > 40 else { return }
        if laidOutSize == pageSize, let s = laidOutStyle, s == style { return }
        laidOutSize = pageSize
        laidOutStyle = style
        let met = metrics(for: pageSize, style: style)
        styled = chapterTexts.map { Self.applyStyle($0.rich, style: style, textRect: met.textRect) }
        framesetters = styled.map { CTFramesetterCreateWithAttributedString($0 as CFAttributedString) }
        var refs: [PageRef] = []
        var starts: [Int] = []
        let path = CGPath(rect: CGRect(origin: .zero, size: met.textRect.size), transform: nil)
        let frameAttrs = Self.frameAttributes(vertical: style.vertical)
        for (ci, fs) in framesetters.enumerated() {
            starts.append(refs.count)
            let str = styled[ci]
            let len = str.length
            let plain = str.string as NSString
            var pictures: [(Int, URL)] = []
            if style.vertical {
                str.enumerateAttribute(.duoImage, in: NSRange(location: 0, length: len), options: []) { v, r, _ in
                    if let u = v as? URL { pictures.append((r.location, u)) }
                }
            }
            var cuts = chapterTexts[ci].cuts[...]
            let titleLength = chapterTexts[ci].titleLength
            var next = 0
            var start = 0
            var guardCount = 0
            while start < len && guardCount < 20_000 {
                guardCount += 1
                if let c = cuts.first, start >= c.from {
                    start = max(start, c.to)
                    cuts.removeFirst()
                    continue
                }
                if next < pictures.count, start == pictures[next].0 {
                    refs.append(PageRef(chapter: ci, range: CFRange(location: start, length: 1), image: pictures[next].1))
                    start += 1
                    next += 1
                    continue
                }
                // Text runs up to the next picture or cut; a gap of nothing but line breaks gets no page.
                let end = min(next < pictures.count ? pictures[next].0 : len, cuts.first?.from ?? len)
                // Look for the first visible character instead of copying the rest of the chapter on every page:
                // the copy made pagination quadratic and a long TXT without headings took minutes.
                if plain.rangeOfCharacter(from: Self.inkCharacters, options: [], range: NSRange(location: start, length: end - start)).location == NSNotFound {
                    start = end
                    continue
                }
                let frame = CTFramesetterCreateFrame(fs, CFRange(location: start, length: end - start), path, frameAttrs)
                let visible = CTFrameGetVisibleStringRange(frame)
                if visible.length <= 0 {
                    // Nothing fits (e.g. an oversized image); skip a character rather than loop forever.
                    refs.append(PageRef(chapter: ci, range: CFRange(location: start, length: 1)))
                    start += 1
                    continue
                }
                refs.append(PageRef(chapter: ci, range: visible, isTitle: start < titleLength))
                start += visible.length
            }
            // Every chapter needs at least one page so the contents list can point at it.
            if refs.count == starts[starts.count - 1] { refs.append(PageRef(chapter: ci, range: CFRange(location: 0, length: 0))) }
        }
        lock.lock()
        pages = refs
        chapterStartPage = starts
        lock.unlock()
        chapters = chapterTexts.enumerated().compactMap { i, c in
            chapterTexts.count > 1 ? Chapter(title: c.title, page: starts[i], offset: chapterOffsets[i]) : nil
        }
    }

    private static let inkCharacters = CharacterSet.whitespacesAndNewlines.inverted

    private static func frameAttributes(vertical: Bool) -> CFDictionary? {
        guard vertical else { return nil }
        let d: [CFString: Any] = [kCTFrameProgressionAttributeName: NSNumber(value: CTFrameProgression.rightToLeft.rawValue)]
        return d as CFDictionary
    }

    // MARK: - Styling

    private final class ImageBox {
        let ascent: CGFloat
        let descent: CGFloat
        let width: CGFloat
        init(ascent: CGFloat, descent: CGFloat, width: CGFloat) {
            self.ascent = ascent
            self.descent = descent
            self.width = width
        }
    }

    private static func runDelegate(ascent: CGFloat, descent: CGFloat, width: CGFloat) -> CTRunDelegate? {
        var callbacks = CTRunDelegateCallbacks(
            version: kCTRunDelegateCurrentVersion,
            dealloc: { ptr in Unmanaged<ImageBox>.fromOpaque(ptr).release() },
            getAscent: { ptr in Unmanaged<ImageBox>.fromOpaque(ptr).takeUnretainedValue().ascent },
            getDescent: { ptr in Unmanaged<ImageBox>.fromOpaque(ptr).takeUnretainedValue().descent },
            getWidth: { ptr in Unmanaged<ImageBox>.fromOpaque(ptr).takeUnretainedValue().width })
        let box = ImageBox(ascent: ascent, descent: descent, width: width)
        return CTRunDelegateCreate(&callbacks, Unmanaged.passRetained(box).toOpaque())
    }

    private static func paragraphStyle(alignment: CTTextAlignment, lineHeight: CGFloat, spacing: CGFloat = 0, before: CGFloat = 0,
                                       headIndent: CGFloat = 0, firstIndent: CGFloat = 0, tailIndent: CGFloat = 0) -> CTParagraphStyle {
        let numbers: [(CTParagraphStyleSpecifier, CGFloat)] = [
            (.minimumLineHeight, lineHeight), (.maximumLineHeight, lineHeight), (.paragraphSpacing, spacing), (.paragraphSpacingBefore, before),
            (.headIndent, headIndent), (.firstLineHeadIndent, firstIndent), (.tailIndent, tailIndent),
        ]
        // The style copies what the pointers show it, so they need to live no longer than the call.
        return withUnsafePointer(to: alignment) { align in
            numbers.map(\.1).withUnsafeBufferPointer { values in
                var settings = [CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: align)]
                for (i, n) in numbers.enumerated() {
                    settings.append(CTParagraphStyleSetting(spec: n.0, valueSize: MemoryLayout<CGFloat>.size, value: values.baseAddress! + i))
                }
                return CTParagraphStyleCreate(settings, settings.count)
            }
        }
    }

    private static func imageSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
              w > 0, h > 0 else { return nil }
        return CGSize(width: w, height: h)
    }

    /// Applies fonts, colours and paragraph styles to a semantic chapter string.
    private static func applyStyle(_ rich: NSAttributedString, style: TextStyle, textRect: CGRect) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: rich)
        let full = NSRange(location: 0, length: out.length)
        let fs = style.fontSize
        let baseFont = style.font.uiFont(size: fs)
        // Furigana needs room between the lines.
        var hasRuby = false
        rich.enumerateAttribute(.duoRuby, in: full, options: [.longestEffectiveRangeNotRequired]) { v, _, stop in
            if v != nil { hasRuby = true; stop.pointee = true }
        }
        let lineH = fs * (hasRuby ? max(style.lineSpacing, 1.65) : style.lineSpacing)
        let paraSpace = fs * 0.45
        let fg = style.paper.text.cgColor
        let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        let paraKey = NSAttributedString.Key(kCTParagraphStyleAttributeName as String)
        let vertKey = NSAttributedString.Key(kCTVerticalFormsAttributeName as String)
        // Alphabetic text is indented as in a novel. Without hyphenation, even right edges tear holes into short lines.
        let sample = rich.string.unicodeScalars.prefix(400)
        let alphabetic = !style.vertical && sample.filter { $0.value > 0x2E7F }.count * 5 < sample.count
        let firstIndent: CGFloat = alphabetic ? fs * 1.2 : 0
        let sides: CTTextAlignment = style.vertical ? .natural : alphabetic && textRect.width < fs * 23 ? .left : .justified
        let lineLength = style.vertical ? textRect.height : textRect.width

        out.addAttribute(fontKey, value: baseFont, range: full)
        out.addAttribute(colorKey, value: fg, range: full)
        if style.vertical { out.addAttribute(vertKey, value: true, range: full) }
        out.addAttribute(paraKey, value: paragraphStyle(alignment: sides, lineHeight: lineH, spacing: paraSpace, firstIndent: firstIndent), range: full)

        // Paragraph-level attributes are applied per paragraph so headings/quotes get their own spacing.
        let ns = out.string as NSString
        var pos = 0
        /// The paragraph a chapter opens with, or the first below a heading, is not indented.
        var opening = true
        while pos < ns.length {
            let pr = ns.paragraphRange(for: NSRange(location: pos, length: 0))
            if pr.length == 0 { break }
            let attrs = out.attributes(at: pr.location, effectiveRange: nil)
            let heading = attrs[.duoHeading] as? Int ?? 0
            let center = attrs[.duoCenter] as? Bool ?? false
            let quote = attrs[.duoQuote] as? Bool ?? false
            let pre = attrs[.duoPre] as? Bool ?? false
            defer { pos = pr.location + pr.length }
            if let role = (attrs[.duoTitle] as? Int).flatMap(TitleLine.init) {
                styleTitle(role, in: out, at: pr, style: style, length: lineLength)
                continue
            }
            if pr.length == 1, ns.character(at: pr.location) == 10, alphabetic {
                // Paragraphs that are indented need only a hint of the empty line between them.
                out.addAttribute(paraKey, value: paragraphStyle(alignment: sides, lineHeight: lineH * 0.42), range: pr)
                continue
            }
            let atOpening = opening
            opening = heading > 0
            // Notes in the text move a line in, or to the far end; on a narrow page not as far as on the paper they were made for.
            let indent = heading > 0 ? nil : attrs[.duoIndent] as? Int
            if indent != nil || attrs[.duoEnd] != nil, heading == 0 {
                func inset(_ characters: Int) -> CGFloat { min(CGFloat(characters) * fs, lineLength * 0.36) }
                let up = attrs[.duoEnd] as? Int
                out.addAttribute(paraKey, value: paragraphStyle(alignment: up != nil ? .right : sides, lineHeight: lineH, spacing: paraSpace,
                                                                headIndent: inset((indent ?? 0) % 100), firstIndent: inset((indent ?? 0) / 100),
                                                                tailIndent: -inset(up ?? 0)), range: pr)
                continue
            }
            if atOpening, alphabetic, heading == 0, !center, !quote, !pre, attrs[.duoImage] == nil {
                out.addAttribute(paraKey, value: paragraphStyle(alignment: sides, lineHeight: lineH, spacing: paraSpace), range: pr)
            }
            if heading > 0 || center || quote || pre || attrs[.duoImage] != nil {
                let scale: CGFloat = heading == 1 ? 1.55 : heading == 2 ? 1.35 : heading == 3 ? 1.2 : heading > 0 ? 1.08 : 1
                let lh = heading > 0 ? fs * scale * max(1.25, style.lineSpacing * 0.9) : lineH
                let ps = paragraphStyle(alignment: (center || heading > 0 && heading <= 2) ? .center : (pre ? .left : sides),
                                        lineHeight: lh,
                                        spacing: heading > 0 ? fs * 0.9 : paraSpace,
                                        before: heading > 0 ? fs * 1.0 : 0,
                                        headIndent: quote ? fs * 1.5 : 0,
                                        firstIndent: quote ? fs * 1.5 : (center || heading > 0 || pre) ? 0 : firstIndent)
                out.addAttribute(paraKey, value: ps, range: pr)
                if heading > 0 {
                    out.addAttribute(colorKey, value: style.paper.heading.cgColor, range: pr)
                }
            }
        }

        // Inline fonts.
        out.enumerateAttributes(in: full, options: []) { attrs, range, _ in
            let bold = attrs[.duoBold] as? Bool ?? false
            let italic = attrs[.duoItalic] as? Bool ?? false
            let heading = attrs[.duoHeading] as? Int ?? 0
            let pre = attrs[.duoPre] as? Bool ?? false
            guard bold || italic || heading > 0 || pre else { return }
            let scale: CGFloat = heading == 1 ? 1.55 : heading == 2 ? 1.35 : heading == 3 ? 1.2 : heading > 0 ? 1.08 : 1
            var font: UIFont
            if pre {
                font = UIFont.monospacedSystemFont(ofSize: fs * 0.88, weight: bold ? .semibold : .regular)
            } else {
                font = style.font.uiFont(size: fs * scale, bold: bold || heading > 0)
            }
            if italic, let d = font.fontDescriptor.withSymbolicTraits(font.fontDescriptor.symbolicTraits.union(.traitItalic)) {
                font = UIFont(descriptor: d, size: fs * scale)
            }
            out.addAttribute(fontKey, value: font, range: range)
        }

        applyNotes(to: out, style: style, baseLineHeight: lineH)

        // Images become run delegates that reserve space; the bitmap is drawn after the frame.
        var imageRanges: [(NSRange, URL)] = []
        out.enumerateAttribute(.duoImage, in: full, options: []) { value, range, _ in
            if let u = value as? URL { imageRanges.append((range, u)) }
        }
        for (range, url) in imageRanges.reversed() {
            // Vertical text keeps the marker; pagination turns each picture into a page of its own.
            if style.vertical { continue }
            guard let natural = imageSize(url) else {
                // Keep the length: page ranges index this string while offsets, bookmarks and search use the
                // unstyled text, so deleting characters here shifted every saved position after the picture.
                out.removeAttribute(.duoImage, range: range)
                out.replaceCharacters(in: NSRange(location: range.location, length: 1), with: " ")
                continue
            }
            let maxW = textRect.width
            let maxH = textRect.height * 0.82
            var w = min(natural.width * 0.5, maxW)
            var h = natural.height * (w / natural.width)
            if h > maxH { h = maxH; w = natural.width * (h / natural.height) }
            if let d = runDelegate(ascent: h, descent: 0, width: w) {
                out.addAttribute(NSAttributedString.Key(kCTRunDelegateAttributeName as String), value: d, range: range)
            }
        }
        return out
    }

    /// The name of the book in large letters, its author smaller and, down the page, further down.
    private static func styleTitle(_ role: TitleLine, in out: NSMutableAttributedString, at range: NSRange, style: TextStyle, length: CGFloat) {
        let size = style.fontSize * (role == .title ? 1.8 : role == .name ? 1.12 : 0.92)
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        // Long titles are lettered a little smaller rather than broken with a character or two left over. They are
        // measured in the letters they will be set in: capitals are far wider than a guess by the count would have them.
        var fits = size, inset: CGFloat = 0
        if role == .title {
            let words = (out.string as NSString).substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [fontKey: style.font.uiFont(size: size, bold: true)]) as CFAttributedString)
            let wide = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            if wide > length * 0.96 {
                fits = max(style.fontSize * 1.25, size * length * 0.96 / wide)
                // Too long for one line even so, on a narrow page: then it stands on two or more of about the same
                // length. Set to the full measure, it would fill one line and leave a single character for the next.
                let still = wide * fits / size
                if still > length * 0.96 {
                    let lines = (still / (length * 0.96)).rounded(.up)
                    inset = max(0, (length - (still / lines + fits * 1.6)) / 2)
                }
            }
        }
        let color = role == .title ? style.paper.heading : role == .name ? style.paper.text : style.paper.muted
        out.addAttribute(fontKey, value: style.font.uiFont(size: fits, bold: role == .title), range: range)
        out.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), value: color.cgColor, range: range)
        let down = style.vertical && role == .name
        out.addAttribute(NSAttributedString.Key(kCTParagraphStyleAttributeName as String),
                         value: paragraphStyle(alignment: down ? .right : .center, lineHeight: fits * 1.45, spacing: style.fontSize * (role == .title ? 1.1 : 0.5),
                                               before: role == .name ? style.fontSize * 1.3 : 0, headIndent: inset, firstIndent: inset,
                                               tailIndent: down ? -style.fontSize * 1.6 : -inset), range: range)
    }

    /// Furigana, emphasis dots, upright numbers in vertical writing and the small print of a file's own notes.
    private static func applyNotes(to out: NSMutableAttributedString, style: TextStyle, baseLineHeight: CGFloat) {
        let full = NSRange(location: 0, length: out.length)
        let rubyKey = NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)
        let fontKey = NSAttributedString.Key(kCTFontAttributeName as String)
        let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
        let paraKey = NSAttributedString.Key(kCTParagraphStyleAttributeName as String)

        func annotation(_ text: String) -> CTRubyAnnotation {
            let attributes: [CFString: Any] = [kCTRubyAnnotationSizeFactorAttributeName: 0.5]
            return CTRubyAnnotationCreateWithAttributes(.auto, .auto, .before, text as CFString, attributes as CFDictionary)
        }

        out.enumerateAttribute(.duoSmall, in: full, options: []) { value, range, _ in
            guard value != nil else { return }
            out.addAttribute(fontKey, value: style.font.uiFont(size: style.fontSize * 0.72), range: range)
            out.addAttribute(colorKey, value: style.paper.muted.cgColor, range: range)
            out.addAttribute(paraKey, value: paragraphStyle(alignment: .left, lineHeight: baseLineHeight * 0.74), range: range)
        }
        var readings: [(NSRange, String)] = []
        out.enumerateAttribute(.duoRuby, in: full, options: []) { value, range, _ in
            if let r = value as? RubyReading { readings.append((range, r.text)) }
        }
        for (range, text) in readings { out.addAttribute(rubyKey, value: annotation(text), range: range) }

        let ns = out.string as NSString
        let dot = annotation(style.vertical ? "﹅" : "・")
        var dotted: [NSRange] = []
        out.enumerateAttribute(.duoDots, in: full, options: []) { value, range, _ in
            if value != nil { dotted.append(range) }
        }
        for range in dotted {
            var i = range.location
            while i < range.location + range.length {
                let r = ns.rangeOfComposedCharacterSequence(at: i)
                i = r.location + max(1, r.length)
                // A word that already carries a reading keeps the reading.
                if out.attribute(rubyKey, at: r.location, effectiveRange: nil) == nil { out.addAttribute(rubyKey, value: dot, range: r) }
            }
        }

        guard style.vertical else { return }
        let upright = TextMarkup.upright(out.string)
        let replaced = upright.text as NSString
        for i in upright.changed {
            out.mutableString.replaceCharacters(in: NSRange(location: i, length: 1), with: replaced.substring(with: NSRange(location: i, length: 1)))
        }
        let combineKey = NSAttributedString.Key(kCTHorizontalInVerticalFormsAttributeName as String)
        for r in upright.combined { out.addAttribute(combineKey, value: NSNumber(value: r.length), range: r) }
    }

    // MARK: - Rendering

    func render(page: Int, size: CGSize, scale: CGFloat, style: TextStyle) -> CGImage? {
        prepare(pageSize: size, style: style)
        guard page >= 0, page < pages.count else { return nil }
        let ref = pages[page]
        let met = metrics(for: size, style: style)
        let W = Int(size.width * scale), H = Int(size.height * scale)
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        ctx.setFillColor(style.paper.background.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        drawPaperTexture(ctx, size: size, style: style)

        // CoreText draws with a y-up origin; the text rect is expressed top-left so convert.
        let tr = met.textRect
        let rectCT = CGRect(x: tr.minX, y: size.height - tr.maxY, width: tr.width, height: tr.height)
        if let url = ref.image {
            if let img = image(for: url, maxPixel: max(tr.width, tr.height) * scale) {
                let iw = CGFloat(img.width), ih = CGFloat(img.height)
                let s = min(rectCT.width / iw, rectCT.height / ih)
                let w = iw * s, h = ih * s
                ctx.interpolationQuality = .high
                ctx.draw(img, in: CGRect(x: rectCT.midX - w / 2, y: rectCT.midY - h / 2, width: w, height: h))
            }
        } else {
            let frame = makeFrame(ref, in: rectCT, vertical: style.vertical)
            if ref.isTitle { drawTitleFrame(around: frame, chapter: ref.chapter, margin: tr.minX, size: size, style: style, ctx: ctx) }
            ctx.textMatrix = .identity
            CTFrameDraw(frame, ctx)
            if !style.vertical { drawImages(in: frame, ctx: ctx) }
        }
        // A title page carries nothing else.
        if ref.isTitle { return ctx.makeImage() }

        // Running head and folio.
        let muted = style.paper.muted
        let small = style.font.uiFont(size: max(9, style.fontSize * 0.62))
        let chapterTitle = chapterTexts[ref.chapter].title
        let head = chapterTexts.count > 1 && chapterTitle != bookTitle ? chapterTitle : bookTitle
        drawLine(head, font: small, color: muted, ctx: ctx, at: CGPoint(x: tr.minX, y: size.height - met.headerY - small.ascender * 0.5), maxWidth: tr.width, align: .left)
        drawLine("\(page + 1)", font: small, color: muted, ctx: ctx, at: CGPoint(x: size.width / 2, y: size.height - met.footerY - small.ascender * 0.5), maxWidth: 80, align: .center)
        return ctx.makeImage()
    }

    private func makeFrame(_ ref: PageRef, in rect: CGRect, vertical: Bool) -> CTFrame {
        func frame(_ r: CGRect) -> CTFrame {
            CTFramesetterCreateFrame(framesetters[ref.chapter], ref.range, CGPath(rect: r, transform: nil), Self.frameAttributes(vertical: vertical))
        }
        let whole = frame(rect)
        guard ref.isTitle else { return whole }
        // The lines of a title page stand in the middle of it, a little above when they run across.
        let places = Self.visibleOrigins(whole)
        guard let first = places.first, let last = places.last else { return whole }
        if vertical { return frame(rect.offsetBy(dx: rect.width / 2 - (first.x + last.x) / 2, dy: 0)) }
        return frame(rect.offsetBy(dx: 0, dy: -max(0, rect.height * 0.45 - (rect.height - last.y) / 2)))
    }

    /// Where the lines with words begin, seen from the corner of the frame.
    private static func visibleOrigins(_ frame: CTFrame) -> [CGPoint] {
        let lines = CTFrameGetLines(frame) as! [CTLine]
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        return zip(lines, origins).filter { CTLineGetStringRange($0.0).length > 1 }.map(\.1)
    }

    /// Fine lines around the title page, and a small ornament above the author.
    private func drawTitleFrame(around frame: CTFrame, chapter: Int, margin: CGFloat, size: CGSize, style: TextStyle, ctx: CGContext) {
        let ink = style.paper.muted
        let outer = CGRect(origin: .zero, size: size).insetBy(dx: margin * 0.62, dy: margin * 0.62)
        ctx.setStrokeColor(ink.withAlphaComponent(0.62).cgColor)
        ctx.setLineWidth(1.1)
        ctx.stroke(outer)
        ctx.setLineWidth(0.5)
        ctx.stroke(outer.insetBy(dx: 3.4, dy: 3.4))

        guard !style.vertical else { return }
        let rich = chapterTexts[chapter].rich
        let lines = CTFrameGetLines(frame) as! [CTLine]
        func role(_ line: CTLine) -> Int? {
            let at = CTLineGetStringRange(line)
            return at.length > 1 && at.location < rich.length ? rich.attribute(.duoTitle, at: at.location, effectiveRange: nil) as? Int : nil
        }
        guard let name = lines.firstIndex(where: { role($0) == TitleLine.name.rawValue }), let above = lines[..<name].lastIndex(where: { role($0) != nil }) else { return }
        var origins = [CGPoint](repeating: .zero, count: name + 1)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: name + 1), &origins)
        var descent: CGFloat = 0
        _ = CTLineGetTypographicBounds(lines[above], nil, &descent, nil)
        // Halfway between the foot of the title and the head of the name.
        let c = CGPoint(x: size.width / 2, y: CTFrameGetPath(frame).boundingBox.minY + (origins[above].y - descent + origins[name].y + style.fontSize) / 2)
        ctx.setFillColor(ink.cgColor)
        ctx.setLineWidth(0.7)
        for side in [CGFloat(-1), 1] {
            ctx.move(to: CGPoint(x: c.x + side * 9, y: c.y))
            ctx.addLine(to: CGPoint(x: c.x + side * 44, y: c.y))
        }
        ctx.strokePath()
        ctx.addLines(between: [CGPoint(x: c.x, y: c.y - 3.4), CGPoint(x: c.x + 3.4, y: c.y), CGPoint(x: c.x, y: c.y + 3.4), CGPoint(x: c.x - 3.4, y: c.y)])
        ctx.closePath()
        ctx.fillPath()
    }

    func textMap(page: Int, size: CGSize, style: TextStyle) -> PageTextMap? {
        prepare(pageSize: size, style: style)
        guard page >= 0, page < pages.count else { return nil }
        let ref = pages[page]
        guard ref.image == nil, ref.range.length > 0 else { return nil }
        let tr = metrics(for: size, style: style).textRect
        let rectCT = CGRect(x: tr.minX, y: size.height - tr.maxY, width: tr.width, height: tr.height)
        let frame = makeFrame(ref, in: rectCT, vertical: style.vertical)
        let ctLines = CTFrameGetLines(frame) as! [CTLine]
        guard !ctLines.isEmpty else { return nil }
        var origins = [CGPoint](repeating: .zero, count: ctLines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        let base = chapterOffsets[ref.chapter]
        // On a title page the frame has been moved.
        let corner = CTFrameGetPath(frame).boundingBox
        var lines: [PageTextMap.Line] = []
        for (i, line) in ctLines.enumerated() {
            let r = CTLineGetStringRange(line)
            guard r.length > 0 else { continue }
            let font = Self.font(of: line) ?? style.font.uiFont(size: style.fontSize)
            let along = (0...r.length).map { CTLineGetOffsetForStringIndex(line, r.location + $0, nil) }
            let range = NSRange(location: base + r.location, length: r.length)
            if style.vertical {
                // Columns run down from their origin, with the characters centred on it.
                let x = corner.minX + origins[i].x
                let top = size.height - (corner.minY + origins[i].y)
                let half = font.pointSize * 0.62
                lines.append(.init(range: range, rect: CGRect(x: x - half, y: top + along[0], width: half * 2, height: max(0, along[r.length] - along[0])),
                                   edges: along.map { top + $0 }))
            } else {
                let x = corner.minX + origins[i].x
                let baseline = size.height - (corner.minY + origins[i].y)
                // The Japanese faces reach a little less high than the Latin ones; both look right with this box.
                let up = min(font.ascender, font.pointSize * 0.92), down = min(-font.descender, font.pointSize * 0.24)
                lines.append(.init(range: range, rect: CGRect(x: x + along[0], y: baseline - up, width: max(0, along[r.length] - along[0]), height: up + down),
                                   edges: along.map { x + $0 }))
            }
        }
        let plain = chapterTexts[ref.chapter].rich.string as NSString
        let length = min(ref.range.length, plain.length - ref.range.location)
        guard length > 0 else { return nil }
        return PageTextMap(page: page, vertical: style.vertical, text: plain.substring(with: NSRange(location: ref.range.location, length: length)),
                           base: base + ref.range.location, lines: lines)
    }

    /// The typeface a line starts with.
    private static func font(of line: CTLine) -> UIFont? {
        guard let run = (CTLineGetGlyphRuns(line) as! [CTRun]).first else { return nil }
        let attributes = CTRunGetAttributes(run) as NSDictionary
        return attributes[kCTFontAttributeName as String] as? UIFont
    }

    private func drawPaperTexture(_ ctx: CGContext, size: CGSize, style: TextStyle) {
        let v = style.paper.vignette
        guard v > 0 else { return }
        let cs = CGColorSpaceCreateDeviceRGB()
        let colors = [UIColor.clear.cgColor, UIColor(red: 0.35, green: 0.22, blue: 0.08, alpha: v).cgColor] as CFArray
        guard let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0.45, 1.0]) else { return }
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: max(size.width, size.height) * 0.75, options: [.drawsAfterEndLocation])
    }

    private func drawLine(_ text: String, font: UIFont, color: UIColor, ctx: CGContext, at: CGPoint, maxWidth: CGFloat, align: CTTextAlignment) {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        let s = NSAttributedString(string: text, attributes: attrs)
        var line = CTLineCreateWithAttributedString(s as CFAttributedString)
        if let truncated = CTLineCreateTruncatedLine(line, Double(maxWidth), .end, nil) { line = truncated }
        let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        var x = at.x
        if align == .center { x -= w / 2 }
        ctx.textPosition = CGPoint(x: x, y: at.y)
        CTLineDraw(line, ctx)
    }

    private func drawImages(in frame: CTFrame, ctx: CGContext) {
        let lines = CTFrameGetLines(frame) as! [CTLine]
        guard !lines.isEmpty else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(location: 0, length: 0), &origins)
        let path = CTFrameGetPath(frame)
        let box = path.boundingBox
        for (i, line) in lines.enumerated() {
            let runs = CTLineGetGlyphRuns(line) as! [CTRun]
            for run in runs {
                let attrs = CTRunGetAttributes(run) as NSDictionary
                guard let url = attrs[NSAttributedString.Key.duoImage.rawValue] as? URL else { continue }
                var ascent: CGFloat = 0, descent: CGFloat = 0
                let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), &ascent, &descent, nil))
                var pos = CGPoint.zero
                CTRunGetPositions(run, CFRange(location: 0, length: 1), &pos)
                let rect = CGRect(x: box.minX + origins[i].x + pos.x, y: box.minY + origins[i].y - descent, width: width, height: ascent + descent)
                if let img = image(for: url, maxPixel: max(rect.width, rect.height) * 3) {
                    ctx.saveGState()
                    ctx.interpolationQuality = .high
                    ctx.draw(img, in: rect)
                    ctx.restoreGState()
                }
            }
        }
    }

    private func image(for url: URL, maxPixel: CGFloat) -> CGImage? {
        if let c = imageCache[url] { return c }
        let img = ImageLoader.downsampled(url, maxPixel: min(2400, maxPixel))?.cgImage
        if let img { imageCache[url] = img }
        if imageCache.count > 24 { imageCache.removeAll() }
        return img
    }

    // MARK: - Search

    func search(_ query: String) -> [SearchHit] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !pages.isEmpty else { return [] }
        var hits: [SearchHit] = []
        for (ci, ch) in chapterTexts.enumerated() {
            let s = ch.plain as NSString
            var searchRange = NSRange(location: 0, length: s.length)
            while searchRange.location < s.length {
                let r = s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange)
                if r.location == NSNotFound { break }
                if let hidden = ch.cuts.first(where: { r.location >= $0.from && r.location < $0.to }) {
                    searchRange = NSRange(location: hidden.to, length: s.length - hidden.to)
                    continue
                }
                let global = chapterOffsets[ci] + r.location
                let pg = page(forOffset: global)
                let a = max(0, r.location - 24)
                let b = min(s.length, r.location + r.length + 40)
                let snippet = s.substring(with: NSRange(location: a, length: b - a))
                    .replacingOccurrences(of: "\n", with: " ")
                hits.append(SearchHit(page: pg, snippet: (a > 0 ? "…" : "") + snippet + (b < s.length ? "…" : ""),
                                      range: NSRange(location: global, length: r.length)))
                if hits.count >= 300 { return hits }
                searchRange = NSRange(location: r.location + max(1, r.length), length: s.length - (r.location + max(1, r.length)))
            }
        }
        return hits
    }
}
