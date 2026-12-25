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

    testDrags()
}

/// The finger turns the page the way it goes, wherever on the page it was set down.
private func testDrags() {
    for rtl in [false, true] {
        let way: CGFloat = rtl ? -1 : 1      // on the screen, forward is to the left in a book read from left to right
        let e = bound(9, rtl: rtl, at: 4)
        let l = e.layout
        let pw = l.pageSize.width
        func at(_ part: CGFloat) -> CGPoint { CGPoint(x: l.spineX + pw * part * way, y: l.top + 300) }
        let onward = CGPoint(x: -12 * way, y: 2), backward = CGPoint(x: 12 * way, y: -3)
        let name = rtl ? "right to left" : "left to right"

        // On its own side nothing has changed.
        equal(e.directionForDrag(at: at(0.8), moving: onward), 1, "\(name): onward from the outer half")
        equal(e.directionForDrag(at: at(0.2), moving: backward), -1, "\(name): back from the inner half")
        // On the other side the way the finger goes tells; set down in the very middle as well.
        equal(e.directionForDrag(at: at(0.2), moving: onward), 1, "\(name): onward from the inner half")
        equal(e.directionForDrag(at: at(0.5), moving: onward), 1, "\(name): onward from the middle")
        equal(e.directionForDrag(at: at(0.8), moving: backward), -1, "\(name): back from the outer half")
        // A finger that goes up or down, or has hardly moved, has taken the page where it lies.
        equal(e.directionForDrag(at: at(0.2), moving: CGPoint(x: -5 * way, y: 14)), -1, "\(name): downwards, the side tells")
        equal(e.directionForDrag(at: at(0.8), moving: CGPoint(x: 3 * way, y: 0)), 1, "\(name): hardly moved, the side tells")
        equal(e.directionForDrag(at: at(0.2), moving: .zero), -1, "\(name): not moved at all, the side tells")

        // A flick onward that began on the inner half turns the page.
        check(e.beginTurn(direction: 1, at: at(0.3)), "\(name): the page is called from the inner half")
        check(e.turn?.came != nil, "\(name): and knows that it was called from there")
        // It does not leap under the finger: it lies flat still, and comes as the finger goes on.
        let lay = e.turn!.finger
        check(lay.x > pw * 0.99 && lay.y == e.turn!.start.y, "\(name): called, the page lies where it lay: \(lay.x / pw)")
        e.update(finger: at(0.3))
        equal(e.turn?.finger, lay, "\(name): and stays there while the finger stays")
        e.update(finger: at(0.26))
        let little = e.turn!.finger.x
        check(little < pw && little > pw * 0.6, "\(name): a little way on, the page has come a little way: \(little / pw)")
        e.endTurn(velocity: CGPoint(x: -700 * way, y: 0), now: 0)
        run(e, from: 0)
        equal(e.page, 5, "\(name): a flick onward from the inner half")

        // Taken a little way and let go at rest, it falls back.
        check(e.beginTurn(direction: 1, at: at(0.3)), "\(name): again")
        e.update(finger: at(0.27))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 5, "\(name): let go after a finger's breadth, the page stays")

        // Half the way to the edge and the page is half over; a little more and it goes over when let go.
        check(e.beginTurn(direction: 1, at: at(0.3)), "\(name): once more")
        e.update(finger: at(0.15))
        check(abs(e.turn!.finger.x) < pw * 0.02, "\(name): half the way to the edge, the page is half over: \(e.turn!.finger.x / pw)")
        e.update(finger: at(0.12))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 6, "\(name): taken past the half and let go, it turns")

        // The finger at the edge, and the page is over; a finger gone the other way leaves it flat.
        check(e.beginTurn(direction: 1, at: at(0.3)), "\(name): a third time")
        e.update(finger: at(0.45))
        equal(e.turn?.finger, lay, "\(name): the other way, the page lies flat")
        e.update(finger: at(0.004))
        check(e.turn!.finger.x < -pw * 0.9, "\(name): at the edge the page is over: \(e.turn!.finger.x / pw)")
        e.update(finger: at(0.3))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 6, "\(name): brought back and let go, it stays")

        // And back, from the outer half: a flick, a short pull, a long pull.
        check(e.beginTurn(direction: -1, at: at(0.7)), "\(name): the page before comes to the finger")
        e.update(finger: at(0.74))
        e.endTurn(velocity: CGPoint(x: 700 * way, y: 0), now: 0)
        run(e, from: 0)
        equal(e.page, 5, "\(name): a flick back from the outer half")
        check(e.beginTurn(direction: -1, at: at(0.7)), "\(name): back again")
        e.update(finger: at(0.73))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 5, "\(name): a short pull back and the page stays")
        check(e.beginTurn(direction: -1, at: at(0.7)), "\(name): and again")
        e.update(finger: at(0.88))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 4, "\(name): a long pull back turns it")

        // A page taken on its own side is let go as it always was: past the middle it goes over.
        check(e.beginTurn(direction: 1, at: at(0.9)), "\(name): the outer edge")
        check(e.turn?.came == nil, "\(name): on its own side")
        e.update(finger: at(0.4))
        e.endTurn(velocity: .zero, now: 0)
        run(e, from: 0)
        equal(e.page, 5, "\(name): past the middle and let go")

        // Where the book ends, the way that is closed stays closed.
        let first = bound(9, rtl: rtl, at: 0), last = bound(9, rtl: rtl, at: 8)
        equal(first.directionForDrag(at: at(0.8), moving: backward), nil, "\(name): nothing before the first page")
        equal(first.directionForDrag(at: at(0.2), moving: onward), 1, "\(name): but onward from anywhere")
        equal(last.directionForDrag(at: at(0.2), moving: onward), nil, "\(name): nothing after the last page")
        equal(last.directionForDrag(at: at(0.8), moving: backward), -1, "\(name): but back from anywhere")

        // Two pages side by side: a flick onward on the inner page turns the outer one.
        let b = bound(12, spread: true, rtl: rtl, at: 4)
        let bl = b.layout
        let before = [b.slots.first, b.slots.second]
        let inner = CGPoint(x: bl.spineX - bl.pageSize.width * 0.5 * way, y: bl.top + 200)
        equal(b.directionForTouch(at: inner), -1, "\(name), two pages: by its side the inner page goes back")
        equal(b.directionForDrag(at: inner, moving: onward), 1, "\(name), two pages: by the finger's way it goes onward")
        check(b.beginTurn(direction: 1, at: inner), "\(name), two pages: the outer page comes over")
        b.endTurn(velocity: CGPoint(x: -800 * way, y: 0), now: 0)
        run(b, from: 0)
        equal([b.slots.first, b.slots.second], [before[0] + 2, before[1] + 2], "\(name), two pages: and is turned")
    }
}
