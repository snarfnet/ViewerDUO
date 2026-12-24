import Foundation

private func bound(_ pages: Int, spread: Bool = false, rtl: Bool = false, at page: Int = 0) -> CurlEngine {
    let e = CurlEngine()
    e.layout = BookLayout.make(viewSize: spread ? CGSize(width: 900, height: 660) : CGSize(width: 390, height: 640), spread: spread, rtl: rtl,
                               aspect: 1.45, hingeX: nil, hingeGap: 0)
    e.pageCount = pages
    e.page = page
    return e
}

/// Lets the clock run in steps of a sixtieth of a second and tells when the page lay flat.
@discardableResult
private func run(_ e: CurlEngine, from start: Double) -> Double {
    var t = start
    while e.tick(now: t), t < start + 5 { t += 1.0 / 60 }
    return t
}

func testTurns() {
    // A tap turns one page on, another one back.
    let e = bound(5)
    check(e.autoTurn(direction: 1, now: 0), "a page can be turned")
    check(!e.autoTurn(direction: 1, now: 0), "but not two at a time")
    let whole = run(e, from: 0)
    equal(e.page, 1, "one page on")
    check(whole > 0.6 && whole < 0.66, "a turn takes its time: \(whole)")
    check(e.autoTurn(direction: -1, now: 0), "back again")
    run(e, from: 0)
    equal(e.page, 0, "one page back")
    check(!e.autoTurn(direction: -1, now: 0) && !e.isTurning, "nothing before the first page")

    check(e.autoTurn(direction: 1, duration: 0.1, now: 0) && run(e, from: 0) < 0.14, "a turn can be made in a tenth of a second")
    check(e.autoTurn(direction: -1, duration: 0.1, now: 0) && run(e, from: 0) < 0.14, "and undone")
    equal(e.page, 0, "at the first page again")

    // The next page is asked for early: the rest goes quickly, from exactly where the paper was.
    check(e.autoTurn(direction: 1, now: 0), "a turn to be hurried")
    for i in 0...12 { e.tick(now: Double(i) / 60) }
    let before = e.turn!.finger
    e.hurry(now: 0.2)
    equal(e.turn!.finger, before, "hurrying does not make the paper jump")
    e.tick(now: 0.2)
    check(abs(e.turn!.finger.x - before.x) < 0.01 && abs(e.turn!.finger.y - before.y) < 0.01, "nor does the moment after")
    var last = before.x
    for i in 1...5 {
        e.tick(now: 0.2 + Double(i) / 60)
        guard let t = e.turn else { break }
        check(t.finger.x <= last, "it goes on in the same direction")
        last = t.finger.x
    }
    let end = run(e, from: 0.29)
    check(end < 0.32, "over in a blink: \(end)")
    equal(e.page, 1, "and counts like any other turn")

    // A turn that is nearly done is left alone, and one that falls back still falls back.
    check(e.autoTurn(direction: 1, now: 0), "a third turn")
    for i in 0...33 { e.tick(now: Double(i) / 60) }
    e.hurry(now: 0.56)
    check(run(e, from: 0.56) < 0.64, "the end is not put off")
    equal(e.page, 2, "page after the third turn")
    let right = CGPoint(x: e.layout.spineX + e.layout.pageSize.width * 0.95, y: e.layout.top + 300)
    check(e.beginTurn(direction: 1, at: right), "the finger lifts the edge")
    e.update(finger: CGPoint(x: right.x - 20, y: right.y))
    e.hurry(now: 0)
    check(e.isTurning && !e.isAnimating, "a page in the hand is not hurried")
    e.endTurn(velocity: .zero, now: 0)
    e.hurry(now: 0.01)
    run(e, from: 0.01)
    equal(e.page, 2, "let go too early, the page falls back")

    // Two pages at a time, with the cover on its own, bound on either side.
    for rtl in [false, true] {
        let b = bound(6, spread: true, rtl: rtl)
        equal([b.slots.first, b.slots.second], [-1, 0], "the cover alone")
        check(b.autoTurn(direction: 1, now: 0), "open the cover")
        b.hurry(now: 0)
        run(b, from: 0)
        equal([b.slots.first, b.slots.second], [1, 2], "the first two pages")
        let outer = CGPoint(x: b.layout.spineX + b.layout.pageSize.width * 0.9 * (rtl ? -1 : 1), y: b.layout.top + 200)
        equal(b.directionForTouch(at: outer), 1, "reading on")
        equal(b.directionForTouch(at: CGPoint(x: b.layout.viewSize.width - outer.x, y: outer.y)), -1, "going back")
        check(b.beginTurn(direction: 1, at: outer), "with the finger")
        b.endTurn(velocity: CGPoint(x: rtl ? 900 : -900, y: 0), now: 0)
        run(b, from: 0)
        equal([b.slots.first, b.slots.second], [3, 4], "a flick is enough")
    }
}
