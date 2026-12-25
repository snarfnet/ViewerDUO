import Foundation

// What the page and the hand do, step by step: a line is something done, then " | " and what came of it.
// The Kotlin test does the same and compares (android/core/src/test/resources/curl_golden.txt).

var out = ""
// What goes in is written so that it reads back as exactly the same number: a page that comes to rest within a hair of
// a frame's time must do so on both sides. What comes out is compared to seven places.
func f(_ v: CGFloat) -> String { "\(Double(v))" }
func f(_ v: Double) -> String { "\(v)" }
func o(_ v: CGFloat) -> String { String(format: "%.7f", Double(v)) }
func line(_ done: String, _ came: [String] = []) { out += done + (came.isEmpty ? "" : " | " + came.joined(separator: " ")) + "\n" }

struct Dice {
    var s: UInt64
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double(s >> 11) / Double(UInt64(1) << 53)
    }
    mutating func between(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

final class Play {
    let e = CurlEngine()
    var hand: TurningHand?

    init(view: CGSize, spread: Bool, rtl: Bool, aspect: CGFloat, hinge: CGFloat?, gap: CGFloat, count: Int, page: Int, cover: Bool, soft: CGFloat) {
        e.layout = BookLayout.make(viewSize: view, spread: spread, rtl: rtl, aspect: aspect, hingeX: hinge, hingeGap: gap)
        e.pageCount = count
        e.page = page
        e.coverAlone = cover
        e.softness = soft
        let l = e.layout
        line("L \(f(view.width)) \(f(view.height)) \(spread ? 1 : 0) \(rtl ? 1 : 0) \(f(aspect)) \(hinge.map { f($0) } ?? "-") \(f(gap)) \(count) \(page) \(cover ? 1 : 0) \(f(soft))",
             [o(l.pageSize.width), o(l.pageSize.height), o(l.spineX), o(l.top)])
        ask()
    }

    func ask() {
        let s = e.slots
        line("Q", ["\(e.canGoForward ? 1 : 0)", "\(e.canGoBackward ? 1 : 0)", "\(s.first)", "\(s.second)", e.neededPages.map(String.init).joined(separator: ",")])
    }

    func state() {
        var a = ["\(e.page)", e.turn == nil ? "0" : "1"]
        if let t = e.turn, let c = e.curl() {
            a += [o(t.finger.x), o(t.finger.y), o(c.axisPoint.x), o(c.axisPoint.y), o(c.axisNormal.x), o(c.axisNormal.y), o(c.radius), o(c.progress),
                  "\(t.leaf)", "\(t.back ?? -9)", "\(t.under)", "\(t.stationary ?? -9)", t.mirrored ? "1" : "0", o(e.flipX)]
        }
        line("S", a)
    }

    func auto(_ direction: Int, duration: Double = 0.62, now: Double) -> Bool {
        let ok = e.autoTurn(direction: direction, duration: duration, now: now)
        line("A \(direction) \(f(duration)) \(f(now))", [ok ? "1" : "0"])
        return ok
    }

    func touch(_ p: CGPoint) { line("D \(f(p.x)) \(f(p.y))", ["\(e.directionForTouch(at: p) ?? 0)"]) }
    func way(_ p: CGPoint, _ m: CGPoint) { line("W \(f(p.x)) \(f(p.y)) \(f(m.x)) \(f(m.y))", ["\(e.directionForDrag(at: p, moving: m) ?? 0)"]) }

    func begin(_ direction: Int, at p: CGPoint) -> Bool {
        let ok = e.beginTurn(direction: direction, at: p)
        line("B \(direction) \(f(p.x)) \(f(p.y))", [ok ? "1" : "0"])
        return ok
    }

    func update(_ p: CGPoint) { e.update(finger: p); line("U \(f(p.x)) \(f(p.y))") }
    func end(_ v: CGPoint, now: Double) { e.endTurn(velocity: v, now: now); line("E \(f(v.x)) \(f(v.y)) \(f(now))") }
    func hurry(rest: Double, now: Double) { e.hurry(rest: rest, now: now); line("H \(f(rest)) \(f(now))") }
    func tick(_ now: Double) -> Bool { let m = e.tick(now: now); line("T \(f(now))", [m ? "1" : "0"]); return m }

    func newHand(now: Double) {
        guard let t = e.turn else { return }
        hand = TurningHand(turn: t, layout: e.layout, now: now)
        line("N \(f(now))")
    }

    func pose(now: Double) {
        guard hand != nil else { return }
        if let p = hand!.pose(turn: e.turn, curl: e.curl(), now: now) {
            line("P \(f(now))", [o(p.tip.x), o(p.tip.y), o(p.angle), o(p.scale), o(p.lift), o(p.opacity), p.left ? "1" : "0", hand!.isHolding ? "1" : "0"])
        } else {
            line("P \(f(now))", ["-"])
        }
    }

    func letGo(now: Double) { hand?.letGo(now: now); line("G \(f(now))") }
}

func goldenCurl() -> String {
    out = ""
    var dice = Dice(s: 20261225)
    let views: [(CGSize, Bool)] = [(CGSize(width: 402, height: 760), false), (CGSize(width: 874, height: 380), true), (CGSize(width: 820, height: 1100), true),
                                  (CGSize(width: 1366, height: 980), true), (CGSize(width: 360, height: 640), false), (CGSize(width: 780, height: 820), true),
                                  (CGSize(width: 412, height: 915), false), (CGSize(width: 673, height: 841), false)]

    // Pages that turn by themselves, with the hand that turns them; some in a hurry.
    for (n, (view, spread)) in views.enumerated() {
        for rtl in [false, true] {
            for direction in [1, -1] {
                let aspect = CGFloat([1.45, 1.3, 0.75, 2.1][(n + (rtl ? 1 : 0)) % 4])
                let hinge: CGFloat? = spread && n % 2 == 1 ? view.width * 0.5 + CGFloat(n) : nil
                let p = Play(view: view, spread: spread, rtl: rtl, aspect: aspect, hinge: hinge, gap: hinge == nil ? 0 : 18, count: 9, page: direction > 0 ? 2 : 5,
                             cover: n % 3 != 0, soft: CGFloat(dice.between(0, 1)))
                var now = dice.between(0, 1000)
                guard p.auto(direction, now: now) else { continue }
                p.newHand(now: now)
                let hurryAt = (n + direction + (rtl ? 1 : 0)) % 3 == 0 ? now + dice.between(0.05, 0.4) : nil
                var hurried = false, moving = true, steps = 0
                while (moving || steps < 70) && steps < 200 {
                    now += [1.0 / 60, 1.0 / 120, 1.0 / 90][steps % 3]
                    steps += 1
                    if let h = hurryAt, !hurried, now >= h {
                        hurried = true
                        p.hurry(rest: 0.1, now: now)
                        p.letGo(now: now)
                    }
                    if moving { moving = p.tick(now) }
                    p.state()
                    p.pose(now: now)
                }
                p.ask()
            }
        }
    }

    // Pages dragged by a finger that wanders, then let go with some speed.
    for round in 0..<40 {
        let (view, spread) = views[round % views.count]
        let rtl = round % 2 == 1
        let p = Play(view: view, spread: spread, rtl: rtl, aspect: CGFloat(dice.between(0.7, 2.0)), hinge: nil, gap: 0, count: 12, page: Int(dice.between(1, 10)),
                     cover: round % 4 < 2, soft: CGFloat(dice.between(0, 1)))
        let start = CGPoint(x: dice.between(0, Double(view.width)), y: dice.between(0, Double(view.height)))
        p.touch(start)
        guard let direction = p.e.directionForTouch(at: start), p.begin(direction, at: start) else { continue }
        p.state()
        var at = start
        for _ in 0..<Int(dice.between(4, 30)) {
            at = CGPoint(x: at.x + CGFloat(dice.between(-60, 60)), y: at.y + CGFloat(dice.between(-40, 40)))
            p.update(at)
            p.state()
        }
        var now = dice.between(0, 50)
        p.end(CGPoint(x: dice.between(-900, 900), y: dice.between(-300, 300)), now: now)
        var moving = true, steps = 0
        while moving && steps < 200 {
            now += 1.0 / 60
            steps += 1
            moving = p.tick(now)
            p.state()
        }
        p.ask()
    }

    // Pages turned the way the finger goes, wherever it was set down: flicks, slow drags that are let go, fingers that
    // go up or down, first and last pages.
    for round in 0..<64 {
        let (view, spread) = views[round % views.count]
        let rtl = round % 3 == 1
        let count = 12
        let page = round % 9 == 0 ? 0 : (round % 9 == 4 ? count - 1 : Int(dice.between(1, 10)))
        let p = Play(view: view, spread: spread, rtl: rtl, aspect: CGFloat(dice.between(0.7, 2.0)), hinge: nil, gap: 0, count: count, page: page,
                     cover: round % 4 < 2, soft: CGFloat(dice.between(0, 1)))
        let start = CGPoint(x: dice.between(0, Double(view.width)), y: dice.between(0, Double(view.height)))
        let steep = round % 5 == 3
        let moving = CGPoint(x: dice.between(-1, 1) * (steep ? 6 : 30), y: dice.between(-1, 1) * (steep ? 30 : 8))
        p.way(start, moving)
        guard let direction = p.e.directionForDrag(at: start, moving: moving), p.begin(direction, at: start) else { continue }
        p.state()
        // The finger goes on the way it began, a little or a lot.
        let far = dice.between(0, 1) < 0.5 ? dice.between(0, 3) : dice.between(3, 14)
        var at = start
        for _ in 0..<Int(dice.between(1, 8)) {
            at = CGPoint(x: at.x + moving.x * CGFloat(far) / 4, y: at.y + moving.y * CGFloat(far) / 4 + CGFloat(dice.between(-6, 6)))
            p.update(at)
            p.state()
        }
        var now = dice.between(0, 50)
        // Let go at rest, or with the speed of a flick the way it went (now and then the other way).
        let speed = round % 3 == 0 ? 0.0 : dice.between(200, 1400) * (moving.x < 0 ? -1 : 1) * (round % 7 == 5 ? -1 : 1)
        p.end(CGPoint(x: speed, y: dice.between(-200, 200)), now: now)
        var going = true, steps = 0
        while going && steps < 200 {
            now += 1.0 / 60
            steps += 1
            going = p.tick(now)
            p.state()
        }
        p.ask()
    }
    return out
}
