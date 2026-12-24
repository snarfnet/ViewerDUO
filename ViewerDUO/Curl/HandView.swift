import UIKit

/// The pictures of the hand: on the paper and lifted from it, and the shadow it throws in either case.
/// They are large, so they are read when a reader first asks for them, away from the main thread, and given back when
/// memory runs short.
final class HandArt {
    struct Pictures {
        /// On the paper, lifted.
        let hand: [CGImage]
        /// The shadows of the right hand, and those of the left one: it is drawn as a mirror image, under a light that
        /// is not mirrored.
        let shadowRight: [CGImage], shadowLeft: [CGImage]
    }

    /// What every picture shows, in metres, and where in it the tip of the forefinger touches the paper.
    static let size = CGSize(width: 0.17, height: 0.28)
    static let tip = CGPoint(x: 0.065 / 0.17, y: 0.03 / 0.28)

    static let shared = HandArt()
    private var lit: Pictures?, dimmed: Pictures?
    private var reading = false

    private init() {
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.lit = nil
            self?.dimmed = nil
        }
    }

    /// The pictures if they have been read. `dim`: for a dark page, where a brightly lit hand would glare.
    func pictures(dim: Bool) -> Pictures? { dim ? dimmed : lit }

    /// Reads the pictures unless that has been done.
    func prepare(dim: Bool) {
        guard pictures(dim: dim) == nil, !reading else { return }
        reading = true
        let have = lit
        DispatchQueue.global(qos: .utility).async {
            let bright = have ?? Self.read()
            let dark = dim ? bright.map { Pictures(hand: $0.hand.map { Self.darker($0) ?? $0 }, shadowRight: $0.shadowRight, shadowLeft: $0.shadowLeft) } : nil
            DispatchQueue.main.async {
                self.reading = false
                self.lit = bright
                if dim { self.dimmed = dark }
            }
        }
    }

    private static func read() -> Pictures? {
        func picture(_ name: String) -> CGImage? {
            guard let url = Bundle.main.url(forResource: name, withExtension: "webp") ?? Bundle.main.url(forResource: name, withExtension: "png"),
                  let image = UIImage(contentsOfFile: url.path) else { return nil }
            // Unpacked here and now, not when the hand first comes into view.
            return (image.preparingForDisplay() ?? image).cgImage
        }
        let all = ["hand_touch", "hand_lifted", "hand_touch_shadow_r", "hand_lifted_shadow_r", "hand_touch_shadow_l", "hand_lifted_shadow_l"].compactMap(picture)
        guard all.count == 6 else { return nil }
        return Pictures(hand: [all[0], all[1]], shadowRight: [all[2], all[3]], shadowLeft: [all[4], all[5]])
    }

    /// The hand as it looks by the light of a dark page.
    private static func darker(_ image: CGImage) -> CGImage? {
        let w = image.width, h = image.height
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: w, height: h)
        c.draw(image, in: all)
        c.setBlendMode(.sourceAtop)
        c.setFillColor(CGColor(red: 0.04, green: 0.03, blue: 0.06, alpha: 0.52))
        c.fill(all)
        return c.makeImage()
    }
}

/// The hand above the page. It lies over the paper and under everything else, and takes no touches.
final class HandView: UIView {
    /// The page is dark.
    var dim = false
    private let shadows = [CALayer(), CALayer()], hands = [CALayer(), CALayer()]
    private var shown: (left: Bool, dim: Bool)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        isHidden = true
        backgroundColor = .clear
        for l in shadows + hands {
            l.anchorPoint = HandArt.tip
            l.contentsGravity = .resize
            l.minificationFilter = .trilinear
            layer.addSublayer(l)
        }
        // The pictures are given back when memory runs short; the copies held here must go with them.
        NotificationCenter.default.addObserver(self, selector: #selector(forget), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc private func forget() {
        shown = nil
        for l in shadows + hands { l.contents = nil }
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts the hand where it is now, or takes it away.
    func show(_ pose: HandPose?) {
        guard let pose else {
            if !isHidden { isHidden = true }
            return
        }
        guard let art = HandArt.shared.pictures(dim: dim) else {
            // The first page may be turned before the pictures are there; that one turns without a hand.
            HandArt.shared.prepare(dim: dim)
            shown = nil
            if !isHidden { isHidden = true }
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if shown?.left != pose.left || shown?.dim != dim {
            shown = (pose.left, dim)
            for i in 0..<2 {
                hands[i].contents = art.hand[i]
                shadows[i].contents = (pose.left ? art.shadowLeft : art.shadowRight)[i]
            }
        }
        if isHidden { isHidden = false }
        alpha = pose.opacity
        let size = CGRect(x: 0, y: 0, width: HandArt.size.width * pose.scale, height: HandArt.size.height * pose.scale)
        // Mirrored first, then turned the way the arm lies.
        var turned = CGAffineTransform(rotationAngle: pose.angle)
        if pose.left { turned = turned.scaledBy(x: -1, y: 1) }
        for l in shadows + hands {
            l.bounds = size
            l.position = pose.tip
            l.setAffineTransform(turned)
        }
        // The lifted hand comes in over the one on the paper, which goes once it is covered: quickly, for while both
        // are there the hand has too many fingers.
        let lift = Float(pose.lift)
        func step(_ from: Float, _ to: Float) -> Float {
            let t = max(0, min(1, (lift - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        hands[0].opacity = 1 - step(0.55, 0.8)
        hands[1].opacity = step(0.2, 0.55)
        // On a dark page there is little light to throw a shadow.
        let depth: Float = dim ? 0.35 : 0.8
        shadows[0].opacity = (1 - lift) * depth
        shadows[1].opacity = lift * depth
        CATransaction.commit()
    }
}
