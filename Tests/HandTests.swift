import Foundation

/// The hand's way through one turn, a hundred and twenty looks a second. `hurryAt`: when the reader loses patience.
private func way(spread: Bool, rtl: Bool, direction: Int, hurryAt: Double? = nil) -> (poses: [(time: Double, pose: HandPose)], engine: CurlEngine, rest: Double) {
    let e = CurlEngine()
    e.layout = BookLayout.make(viewSize: spread ? CGSize(width: 1024, height: 740) : CGSize(width: 393, height: 760), spread: spread, rtl: rtl,
                               aspect: 1.45, hingeX: nil, hingeGap: 0)
    e.pageCount = 9
    e.page = 4
    precondition(e.autoTurn(direction: direction, now: 0))
    var hand = TurningHand(turn: e.turn!, layout: e.layout, now: 0)
    var poses: [(Double, HandPose)] = []
    var t = 0.0, rest = 0.0, hurried = false
    while t < 2 {
        if let h = hurryAt, t >= h, !hurried {
            hurried = true
            e.hurry(now: t)
            hand.letGo(now: t)
        }
        if e.turn != nil, !e.tick(now: t) { rest = t }
        if let p = hand.pose(turn: e.turn, curl: e.curl(), now: t) { poses.append((t, p)) } else if e.turn == nil { break }
        t += 1.0 / 120
    }
    return (poses, e, rest)
}

func testHand() {
    for (spread, rtl, direction) in [(false, false, 1), (false, false, -1), (true, false, 1), (true, false, -1), (false, true, 1), (true, true, -1)] {
        let name = "\(spread ? "spread" : "single") \(rtl ? "rtl" : "ltr") \(direction)"
        let (poses, e, rest) = way(spread: spread, rtl: rtl, direction: direction)
        let l = e.layout, pw = l.pageSize.width
        guard let first = poses.first, let last = poses.last else { check(false, "\(name): no hand"); continue }

        // The page leaves towards the spine side it turns to; the hand is the one on the side it comes from.
        let leavesToTheLeft = (direction > 0) != rtl
        equal(first.pose.left, !leavesToTheLeft, "\(name): which hand")
        check(poses.allSatisfy { $0.pose.left == first.pose.left }, "\(name): the same hand all the way")

        // It comes in at the corner the page is taken by, near the lower edge of the paper.
        let outer = l.spineX + pw * (spread ? (leavesToTheLeft ? 1 : -1) : (rtl ? -1 : 1)) * (!spread && direction < 0 ? 0 : 1)
        check(abs(first.pose.tip.x - outer) < pw * 0.12, "\(name): starts at the edge, \(first.pose.tip.x) for \(outer)")
        check(first.pose.tip.y > l.top + l.pageSize.height * 0.9 && first.pose.tip.y < l.top + l.pageSize.height, "\(name): at the foot of the page")
        equal(first.pose.opacity, 0, "\(name): fades in")
        equal(first.pose.lift, 0, "\(name): on the paper")

        // It never jumps, and it has gone before the page lies flat.
        var jump: CGFloat = 0
        for (a, b) in zip(poses, poses.dropFirst()) { jump = max(jump, hypot(b.pose.tip.x - a.pose.tip.x, b.pose.tip.y - a.pose.tip.y)) }
        check(jump < pw * 0.09, "\(name): no jumps, \(jump) of \(pw)")
        check(last.time < rest && rest < 0.64, "\(name): gone at \(last.time), the page rests at \(rest)")
        check(last.pose.opacity < 0.05 && last.pose.lift == 1, "\(name): leaves faded and lifted")
        check(poses.contains { $0.pose.opacity == 1 && $0.pose.lift == 0 }, "\(name): fully there while it holds the paper")

        // While it holds the paper it goes the way the page goes, and stays on this side of the spine on a single page.
        let holding = poses.filter { $0.pose.lift == 0 }
        check(holding.count > 12, "\(name): holds the paper for a while, \(holding.count) looks")
        let travelled = (holding.last!.pose.tip.x - first.pose.tip.x) * (leavesToTheLeft ? -1 : 1)
        check(travelled > pw * 0.5, "\(name): takes the paper along, \(travelled) of \(pw)")
        if !spread { check(holding.allSatisfy { abs($0.pose.tip.x - l.spineX) < pw * 1.02 }, "\(name): stays over its page") }

        // The fingers point up and inwards, never more than half way to lying flat.
        let lean = poses.map { $0.pose.angle * (first.pose.left ? 1 : -1) }
        check(lean.allSatisfy { $0 > 0.4 && $0 < 1.0 }, "\(name): leans \(lean.min()!)...\(lean.max()!)")
        check(first.pose.scale * TurningHand.width <= 250.5 && first.pose.scale * TurningHand.width >= min(250, pw * 0.5) - 0.5, "\(name): size")
    }

    // A reader in a hurry: the hand makes room at once.
    let (hasty, _, _) = way(spread: false, rtl: false, direction: 1, hurryAt: 0.08)
    check((hasty.last?.time ?? 9) < 0.08 + TurningHand.waved + 0.01, "waved away in \(hasty.last?.time ?? 9)")
    check(hasty.contains { $0.time > 0.09 && $0.pose.lift > 0 }, "it lifts while it goes")

    // Asked to go before it was ever seen, it never shows.
    let e = CurlEngine()
    e.layout = BookLayout.make(viewSize: CGSize(width: 393, height: 760), spread: false, rtl: false, aspect: 1.45, hingeX: nil, hingeGap: 0)
    e.pageCount = 3
    precondition(e.autoTurn(direction: 1, now: 0))
    var unseen = TurningHand(turn: e.turn!, layout: e.layout, now: 0)
    unseen.letGo(now: 0)
    check((unseen.pose(turn: e.turn, curl: e.curl(), now: 0.01)?.opacity ?? 0) == 0, "nothing to see of a hand sent away at once")
    check(!unseen.isHolding, "it holds nothing")
    print("The hand that turns the page passed")
}
