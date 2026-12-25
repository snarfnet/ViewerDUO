import Foundation

/// Where the hand that turns the page is at one moment, in the coordinates of the page view.
struct HandPose: Equatable {
    /// Where the tip of the forefinger touches the paper.
    var tip: CGPoint
    /// Which way the fingers point: 0 is straight up, more leans to the right (radians).
    var angle: CGFloat
    /// Points on the screen for a metre of hand.
    var scale: CGFloat
    /// 0 with the finger on the paper, 1 lifted clear of it.
    var lift: CGFloat
    var opacity: CGFloat
    /// The left hand, which comes from the left: the mirror image of the right one.
    var left: Bool
}

/// The way of a hand through one turn of a page: it comes in with the corner, takes the paper across, lets go and
/// draws back. The paper does exactly what it does without a hand; the hand only goes where the paper is.
struct TurningHand {
    /// Across the knuckles, in metres. The pictures are to scale.
    static let width: CGFloat = 0.085
    /// From the fingertip to the elbow, which stays where it is while the hand reaches in.
    static let reach: CGFloat = 0.45
    /// Seconds the hand takes to leave once it has let go, and when it is waved away.
    static let leaving = 0.36, waved = 0.14
    /// The page's view ends a little short of the screen's edges. Where an edge is no further away than this, in
    /// points, the hand is seen as far as that edge: an arm must not end in the air just above it.
    static let beyond: CGFloat = 72

    private let layout: BookLayout
    private let flip: CGFloat
    private let left: Bool
    private let scale: CGFloat
    private let elbow: CGPoint
    private let began: CFTimeInterval
    /// How much of its way the page has gone when the finger lets go of it.
    private let letsGoAt: CGFloat
    private var last: (tip: CGPoint, time: CFTimeInterval, opacity: CGFloat)?
    private var speed = CGPoint.zero
    private var gone: (time: CFTimeInterval, tip: CGPoint, speed: CGPoint, opacity: CGFloat, waved: Bool)?

    /// Still on the paper.
    var isHolding: Bool { gone == nil }

    init(turn: CurlEngine.Turn, layout: BookLayout, now: CFTimeInterval) {
        self.layout = layout
        flip = layout.baseFlip * (turn.mirrored ? -1 : 1)
        began = now
        let pw = layout.pageSize.width
        // On a single page the paper slides away under the finger, which need not follow it to the edge; a page that
        // comes back has its fold further behind and is taken a little longer.
        letsGoAt = layout.spread ? 0.62 : turn.start.x > 0 ? 0.56 : 0.70
        // Half a page wide on a telephone; on a large page a hand of its own size would be a giant's.
        scale = min(pw * 0.5, 250) / Self.width
        let rest = CurlEngine.Curl(axisPoint: CGPoint(x: pw + 1000, y: 0), axisNormal: CGPoint(x: 1, y: 0), radius: 1, progress: 0)
        var from = turn, to = turn
        from.finger = turn.start
        to.finger = turn.target
        let first = Self.touch(from, curl: turn.start.x > 0 ? rest : nil, layout: layout, flip: flip)
        let end = Self.touch(to, curl: turn.target.x > 0 ? rest : nil, layout: layout, flip: flip)
        // The hand that is nearer: the right one for a page that leaves to the left.
        left = end.x > first.x
        let lean = 35 * CGFloat.pi / 180, arm = Self.reach * scale
        elbow = CGPoint(x: first.x + (left ? -1 : 1) * sin(lean) * arm, y: first.y + cos(lean) * arm)
    }

    /// The hand at this moment, or nil once it has gone. `turn` and `curl`: the page as it is now, nil when it has come
    /// to rest or was taken away.
    mutating func pose(turn: CurlEngine.Turn?, curl: CurlEngine.Curl?, now: CFTimeInterval) -> HandPose? {
        if gone == nil {
            if let t = turn, let c = curl {
                let tip = Self.touch(t, curl: c, layout: layout, flip: flip)
                if let l = last, now > l.time {
                    speed = CGPoint(x: (tip.x - l.tip.x) / CGFloat(now - l.time), y: (tip.y - l.tip.y) / CGFloat(now - l.time))
                }
                let opacity = CGFloat(min(1, max(0, (now - began) / 0.05)))
                last = (tip, now, opacity)
                let done = abs(t.finger.x - t.start.x) / (2 * layout.pageSize.width)
                if done < letsGoAt {
                    return HandPose(tip: tip, angle: angle(to: tip), scale: scale, lift: 0, opacity: opacity, left: left)
                }
                gone = (now, tip, speed, opacity, false)
            } else {
                guard let l = last else { return nil }
                gone = (now, l.tip, .zero, l.opacity, true)
            }
        }
        guard let g = gone else { return nil }
        let t = now - g.time
        let u = CGFloat(t / (g.waved ? Self.waved : Self.leaving))
        guard u < 1 else { return nil }
        // Carried on by its own speed for a moment, then drawn back the way the arm lies.
        let coast = CGFloat(0.04 * (1 - exp(-t / 0.04)))
        var on = CGPoint(x: g.speed.x * coast, y: g.speed.y * coast)
        let far = hypot(on.x, on.y), most = layout.pageSize.width * 0.12
        if far > most { on = CGPoint(x: on.x / far * most, y: on.y / far * most) }
        let back = (g.waved ? 0.12 : 0.5) * Self.ease(u)
        let tip = CGPoint(x: g.tip.x + on.x + (elbow.x - g.tip.x) * back, y: g.tip.y + on.y + (elbow.y - g.tip.y) * back)
        let fading = g.waved ? u : (u - 0.5) / 0.5
        return HandPose(tip: tip, angle: angle(to: tip), scale: scale, lift: Self.ease(CGFloat(t / 0.14)),
                        opacity: g.opacity * (1 - Self.ease(fading)), left: left)
    }

    /// The reader is in a hurry, or the page has been taken away: the hand makes room at once.
    mutating func letGo(now: CFTimeInterval) {
        guard gone == nil else { return }
        gone = (now, last?.tip ?? .zero, speed, last?.opacity ?? 0, true)
    }

    private func angle(to tip: CGPoint) -> CGFloat {
        atan2(tip.x - elbow.x, elbow.y - tip.y)
    }

    private static func ease(_ x: CGFloat) -> CGFloat {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    /// Where a fingertip holds the paper, in the view: a little way in from the corner that is picked up. On a single
    /// page, where the turned leaf runs off the screen, it stays just behind the fold and lets the paper slide through.
    static func touch(_ t: CurlEngine.Turn, curl: CurlEngine.Curl?, layout: BookLayout, flip: CGFloat) -> CGPoint {
        let pw = layout.pageSize.width, ph = layout.pageSize.height
        var q = CGPoint(x: pw * 0.93, y: t.grab.y > ph / 2 ? ph * 0.955 : ph * 0.045)
        var p = q
        if let c = curl {
            let n = c.axisNormal, r = c.radius
            if !layout.spread, n.x > 0.2 {
                let behind = .pi * r + pw * 0.05
                q.x = min(q.x, c.axisPoint.x + (behind - (q.y - c.axisPoint.y) * n.y) / n.x)
                p = q
            }
            // The same way round the roll as the paper itself goes (CurlRenderer and the shader bend it like this).
            let d = (q.x - c.axisPoint.x) * n.x + (q.y - c.axisPoint.y) * n.y
            if d > 0 {
                let back = d < .pi * r ? d - r * sin(d / r) : 2 * d - .pi * r
                p = CGPoint(x: q.x - n.x * back, y: q.y - n.y * back)
            }
        } else {
            // Lying flat on the other side.
            p.x = layout.spread ? -q.x : 0
        }
        return CGPoint(x: layout.spineX + p.x * flip, y: layout.top + p.y)
    }
}
