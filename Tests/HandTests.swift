import Foundation

/// The hand's way through one turn, a hundred and twenty looks a second. `hurryAt`: when the reader loses patience.
private func way(spread: Bool, rtl: Bool, direction: Int, hurryAt: Double? = nil, view: CGSize? = nil, aspect: CGFloat = 1.45)
    -> (poses: [(time: Double, pose: HandPose)], engine: CurlEngine, rest: Double) {
    let e = CurlEngine()
    e.layout = BookLayout.make(viewSize: view ?? (spread ? CGSize(width: 1024, height: 740) : CGSize(width: 393, height: 760)), spread: spread, rtl: rtl,
                               aspect: aspect, hingeX: nil, hingeGap: 0)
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

/// Where the hand's pictures end: so far below the fingertip, and what shows there lies between `from` and `to`.
/// (HandView.swift has the pictures' sizes; it needs UIKit and cannot be asked here.)
private enum HandEnd {
    static let below: CGFloat = 0.42, from: CGFloat = -0.13, to: CGFloat = 0.08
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

    // The pictures end 0.42 m below the fingertip, near the elbow. Where they end must never be seen: not the arm's
    // cut, and not the end of its shadow, on any screen and whatever shape the book has.
    let screens: [(String, CGSize, Bool)] = [
        ("iPhone", CGSize(width: 402, height: 874), false), ("iPhone on its side", CGSize(width: 874, height: 402), true),
        ("iPhone on its side, one page", CGSize(width: 874, height: 402), false), ("small iPhone", CGSize(width: 375, height: 667), false),
        ("iPad", CGSize(width: 820, height: 1180), false), ("iPad, two pages", CGSize(width: 820, height: 1180), true),
        ("iPad on its side", CGSize(width: 1366, height: 1024), true), ("iPad on its side, one page", CGSize(width: 1366, height: 1024), false),
        ("Duo unfolded", CGSize(width: 780, height: 874), true), ("a window beside another", CGSize(width: 507, height: 1024), false)]
    for (screen, size, spread) in screens {
        for aspect: CGFloat in [1.3, 1.45, 0.75, 0.45, 2.2] {
            for (rtl, direction) in [(false, 1), (false, -1), (true, 1), (true, -1)] {
                let (poses, _, _) = way(spread: spread, rtl: rtl, direction: direction, view: size, aspect: aspect)
                var seen = 0.0, worst = ""
                for (time, pose) in poses where pose.opacity > 0.02 {
                    // Across the pictures' lower edge, as far as the arm and its shadows reach there: in metres from the
                    // fingertip, to the right hand's right.
                    let side: CGFloat = pose.left ? -1 : 1
                    for i in 0...16 {
                        let u = (HandEnd.from + (HandEnd.to - HandEnd.from) * CGFloat(i) / 16) * pose.scale * side, v = HandEnd.below * pose.scale
                        let x = pose.tip.x + u * cos(pose.angle) - v * sin(pose.angle), y = pose.tip.y + u * sin(pose.angle) + v * cos(pose.angle)
                        // The hand is seen a little beyond the view, as far as the edges of the screen.
                        let more = TurningHand.beyond
                        if x > -more, x < size.width + more, y > 0, y < size.height + more {
                            let inside = Double(min(min(x + more, size.width + more - x), min(y, size.height + more - y)))
                            if inside > seen { seen = inside; worst = "at \(time), \(Int(x)) \(Int(y))" }
                        }
                    }
                }
                check(seen == 0, "\(screen) \(aspect) \(rtl ? "rtl" : "ltr") \(direction): the end of the arm shows, \(seen) points inside \(worst)")
            }
        }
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
