import UIKit

/// The pictures of the hand: on the paper and lifted from it, the forearm behind it, and the shadow it throws in either
/// case. They are large, so they are read when a reader first asks for them, away from the main thread, and given back
/// when memory runs short or the last book that shows the hand is closed.
final class HandArt {
    struct Pictures {
        /// On the paper, lifted: as far as a little above the wrist.
        let hand: [CGImage]
        /// The forearm. It is the same behind either hand.
        let arm: CGImage
        /// The shadows of the right hand, and those of the left one: it is drawn as a mirror image, under a light that
        /// is not mirrored.
        let shadowRight: [CGImage], shadowLeft: [CGImage]
    }

    /// What a picture of the hand shows, in metres, and where in it the tip of the forefinger touches the paper.
    static let size = CGSize(width: 0.17, height: 0.28)
    static let tip = CGPoint(x: 0.065 / 0.17, y: 0.03 / 0.28)
    /// The forearm's picture begins a fifth of a metre below the fingertip, so the fingertip lies above it. Behind the
    /// lifted hand the arm lies a little further down: a picture hangs by its fingertip, and that one has moved.
    static let armSize = CGSize(width: 0.17, height: 0.22)
    static let armTip = [CGPoint(x: 0.065 / 0.17, y: -0.20 / 0.22), CGPoint(x: (0.065 - 0.00033) / 0.17, y: (-0.20 - 0.0056) / 0.22)]
    /// A shadow falls beside the hand, and its picture reaches further on that side; and it shows the arm's as well.
    static let shadowSize = CGSize(width: 0.26, height: 0.45)
    static let shadowTip = CGPoint(x: 0.155 / 0.26, y: 0.03 / 0.45)

    static let shared = HandArt()
    /// One set at a time: as they are, or as they look by the light of a dark page.
    private var held: (dim: Bool, pictures: Pictures)?
    private var reading = false
    /// The readers that show the hand. When the last of them has gone the pictures go too: on the shelf they are
    /// some megabytes of nothing.
    private var readers = 0

    private init() {
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.held = nil
        }
    }

    func enter() { readers += 1 }

    func leave() {
        readers = max(0, readers - 1)
        if readers == 0 { held = nil }
    }

    /// The pictures if they have been read. `dim`: for a dark page, where a brightly lit hand would glare.
    func pictures(dim: Bool) -> Pictures? { held?.dim == dim ? held?.pictures : nil }

    /// Reads the pictures unless that has been done.
    func prepare(dim: Bool) {
        guard pictures(dim: dim) == nil, !reading else { return }
        reading = true
        // Made darker from the ones that are there; the other way they have to be read again.
        let bright = held?.dim == false ? held?.pictures : nil
        DispatchQueue.global(qos: .utility).async {
            let lit = bright ?? Self.read()
            let wanted: Pictures? = !dim ? lit : lit.map { p in
                Pictures(hand: p.hand.map { Self.darker($0) ?? $0 }, arm: Self.darker(p.arm) ?? p.arm, shadowRight: p.shadowRight, shadowLeft: p.shadowLeft)
            }
            DispatchQueue.main.async {
                self.reading = false
                // Nobody may want them any more by the time they are there.
                if let wanted, self.readers > 0 { self.held = (dim, wanted) }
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
        let all = ["hand_touch", "hand_lifted", "hand_arm", "hand_touch_shadow_r", "hand_lifted_shadow_r", "hand_touch_shadow_l", "hand_lifted_shadow_l"].compactMap(picture)
        guard all.count == 7 else { return nil }
        return Pictures(hand: [all[0], all[1]], arm: all[2], shadowRight: [all[3], all[4]], shadowLeft: [all[5], all[6]])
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
    /// From below: the shadows, the forearm, the hand; each as it is on the paper and as it is lifted.
    private let shadows = [CALayer(), CALayer()], arms = [CALayer(), CALayer()], hands = [CALayer(), CALayer()]
    private var shown: (left: Bool, dim: Bool)?
    /// How far beyond the page's view the hand is seen: to the left, below and to the right.
    private var reach = UIEdgeInsets.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        isHidden = true
        backgroundColor = .clear
        for i in 0..<2 {
            shadows[i].anchorPoint = HandArt.shadowTip
            arms[i].anchorPoint = HandArt.armTip[i]
            hands[i].anchorPoint = HandArt.tip
        }
        for l in shadows + arms + hands {
            l.contentsGravity = .resize
            l.minificationFilter = .trilinear
            layer.addSublayer(l)
        }
        // The pictures are given back when memory runs short; the copies held here must go with them.
        NotificationCenter.default.addObserver(self, selector: #selector(forget), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc private func forget() {
        shown = nil
        for l in shadows + arms + hands { l.contents = nil }
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The page's view stops a little short of the screen: there is a margin around it, and room is kept free at the
    /// foot. A hand cut off there would end in the air; it is seen as far as the edge of the screen where that is
    /// near. Where something else lies beyond the page, the lower half of a folded telephone for one, it ends with
    /// the view.
    private func stretch() {
        guard let page = superview, let window else { return }
        let inWindow = page.convert(page.bounds, to: window), all = window.bounds
        func near(_ gap: CGFloat) -> CGFloat { gap > 0.5 && gap <= TurningHand.beyond ? gap : 0 }
        reach = UIEdgeInsets(top: 0, left: near(inWindow.minX - all.minX), bottom: near(all.maxY - inWindow.maxY), right: near(all.maxX - inWindow.maxX))
        let wanted = page.bounds.inset(by: UIEdgeInsets(top: 0, left: -reach.left, bottom: -reach.bottom, right: -reach.right))
        if frame != wanted { frame = wanted }
    }

    /// Puts the hand where it is now, or takes it away.
    func show(_ pose: HandPose?) {
        guard let pose else {
            if !isHidden { isHidden = true }
            // The pictures have been given back, or exchanged for darker ones: then the copies held here go as well.
            if let shown, HandArt.shared.pictures(dim: shown.dim) == nil { forget() }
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
                arms[i].contents = art.arm
                shadows[i].contents = (pose.left ? art.shadowLeft : art.shadowRight)[i]
            }
        }
        if isHidden {
            stretch()
            isHidden = false
        }
        alpha = pose.opacity
        // Mirrored first, then turned the way the arm lies.
        var turned = CGAffineTransform(rotationAngle: pose.angle)
        if pose.left { turned = turned.scaledBy(x: -1, y: 1) }
        for (layers, size) in [(shadows, HandArt.shadowSize), (arms, HandArt.armSize), (hands, HandArt.size)] {
            for l in layers {
                l.bounds = CGRect(x: 0, y: 0, width: size.width * pose.scale, height: size.height * pose.scale)
                // The view begins further to the left than the page's does.
                l.position = CGPoint(x: pose.tip.x + reach.left, y: pose.tip.y)
                l.setAffineTransform(turned)
            }
        }
        // The lifted hand comes in over the one on the paper, which goes once it is covered: quickly, for while both
        // are there the hand has too many fingers.
        let lift = Float(pose.lift)
        func step(_ from: Float, _ to: Float) -> Float {
            let t = max(0, min(1, (lift - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        hands[0].opacity = 1 - step(0.5, 0.7)
        hands[1].opacity = step(0.3, 0.5)
        // Each hand has its arm behind it.
        for i in 0..<2 { arms[i].opacity = hands[i].opacity }
        // On a dark page there is little light to throw a shadow.
        let depth: Float = dim ? 0.35 : 0.8
        shadows[0].opacity = (1 - lift) * depth
        shadows[1].opacity = lift * depth
        CATransaction.commit()
    }
}
