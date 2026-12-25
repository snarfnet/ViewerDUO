package com.tokyonasu.viewerduo.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * The state machine behind page turning. Pure geometry; nothing of Android.
 *
 * It is the iPhone app's CurlEngine, line for line: the paper must behave alike on both, and the tests hold this
 * class to numbers that one has written down. Times are seconds on any clock that only goes forward.
 */
class CurlEngine {
    data class Turn(
        /** +1 forward, -1 backward. */
        val direction: Int,
        /** Local space is mirrored relative to the layout. */
        val mirrored: Boolean,
        /** The page on the front of the moving leaf. */
        val leaf: Int,
        /** The page on the back of the leaf; null: a ghost of the front shows through. */
        val back: Int?,
        /** The page revealed beneath the leaf. */
        val under: Int,
        /** The other page of two. */
        val stationary: Int?,
        /** Where the free edge was picked up (leaf-local). */
        val grab: Point,
        /** Where the grabbed point is now. */
        val finger: Point,
        /** The rest position where the turn began. */
        val start: Point,
        /** The rest position that completes the turn. */
        val target: Point,
        val anim: Animation?,
        val isAuto: Boolean,
        /**
         * For a page that was called from the other half of the screen ([directionForDrag]): where the finger was, in
         * the page's own measure, when it called. Such a page does not lie under the finger; it comes over as far as
         * the finger has gone on ([called]). null for a page taken on its own side.
         */
        val came: Point? = null,
    )

    data class Animation(val from: Point, val to: Point, val startTime: Double, val duration: Double, val arc: Double, val completes: Boolean)

    /** The roll the paper goes round: a cylinder lying on the page. */
    data class Curl(val axisPoint: Point, val axisNormal: Point, val radius: Double, val progress: Double)

    var layout = BookLayout()
    var pageCount = 1
    var page = 0
    var coverAlone = true

    /** 0…1: larger values make a rounder, softer curl. */
    var softness = 0.5
    var turn: Turn? = null
        private set

    var onPageChanged: ((Int) -> Unit)? = null
    var onTurnCommitted: (() -> Unit)? = null

    // Page bookkeeping

    val slots: SpreadSlots get() = slots(page)

    fun slots(forPage: Int): SpreadSlots {
        if (!layout.spread) return SpreadSlots(forPage - 1, forPage)
        val k = if (coverAlone) (forPage + 1) / 2 else forPage / 2
        val first = if (coverAlone) 2 * k - 1 else 2 * k
        return SpreadSlots(first, first + 1)
    }

    fun isValid(index: Int) = index in 0 until pageCount

    val canGoForward: Boolean get() = if (layout.spread) slots.second + 1 < pageCount else page + 1 < pageCount
    val canGoBackward: Boolean get() = if (layout.spread) slots.first > 0 else page > 0
    val isTurning: Boolean get() = turn != null
    val isAnimating: Boolean get() = turn?.anim != null

    /** Pages whose pictures should be ready around the current position, the most urgent first. */
    val neededPages: List<Int>
        get() {
            val s = slots
            val around = if (layout.spread) {
                listOf(s.first, s.second, s.second + 1, s.second + 2, s.first - 1, s.first - 2, s.second + 3, s.second + 4)
            } else {
                listOf(page, page + 1, page - 1, page + 2, page - 2, page + 3)
            }
            val moving = turn?.let { listOf(it.leaf, it.under, it.back ?: -1, it.stationary ?: -1) } ?: emptyList()
            return (moving + around).filter(::isValid).distinct()
        }

    // Starting a turn

    val flipX: Double get() = layout.baseFlip * (if (turn?.mirrored == true) -1 else 1)

    /** Decides whether a touch at `screen` should start a turn, and in which direction. */
    fun directionForTouch(screen: Point): Int? {
        val p = layout.local(screen, layout.baseFlip)
        val pw = layout.pageSize.width
        if (layout.spread) {
            if (p.x >= 0) return if (canGoForward) 1 else null
            return if (canGoBackward) -1 else null
        }
        if (p.x > pw * 0.5) return if (canGoForward) 1 else null
        return if (canGoBackward) -1 else null
    }

    /**
     * The way a finger that has begun to move turns the page. One that clearly goes sideways turns the way it goes,
     * wherever on the page it was set down: towards the spine is forward, away from it is back. (By the side it was set
     * down on alone, a flick in the reading direction that began on the other half of the page turned nothing: the
     * thumb of the hand that holds the telephone often begins there.) One that goes up or down has taken a page by its
     * edge, and then the side tells.
     */
    fun directionForDrag(screen: Point, moving: Point): Int? {
        val along = moving.x * layout.baseFlip
        if (abs(along) < 4 || abs(along) <= abs(moving.y) * 0.6) return directionForTouch(screen)
        if (along < 0) return if (canGoForward) 1 else null
        return if (canGoBackward) -1 else null
    }

    /** The side of the book a point is on: the pages there turn forward (+1) or back (-1) when taken by the finger. */
    private fun side(screen: Point): Int {
        val p = layout.local(screen, layout.baseFlip)
        if (layout.spread) return if (p.x >= 0) 1 else -1
        return if (p.x > layout.pageSize.width * 0.5) 1 else -1
    }

    /** Begins a turn following the finger. False if nothing can turn that way. */
    fun beginTurn(direction: Int, screen: Point, auto: Boolean = false): Boolean {
        if (turn != null) return false
        val pw = layout.pageSize.width
        val ph = layout.pageSize.height
        val s = slots
        val zero = Point.Zero
        var t = if (layout.spread) {
            if (direction > 0) {
                if (!canGoForward) return false
                Turn(1, false, s.second, s.second + 1, s.second + 2, s.first, zero, zero, zero, zero, null, auto)
            } else {
                if (!canGoBackward) return false
                Turn(-1, true, s.first, s.first - 1, s.first - 2, s.second, zero, zero, zero, zero, null, auto)
            }
        } else {
            if (direction > 0) {
                if (!canGoForward) return false
                Turn(1, false, page, null, page + 1, null, zero, zero, zero, zero, null, auto)
            } else {
                if (!canGoBackward) return false
                Turn(-1, false, page - 1, null, page, null, zero, zero, zero, zero, null, auto)
            }
        }
        val flip = layout.baseFlip * (if (t.mirrored) -1 else 1)
        val local = layout.local(screen, flip)
        var gy = min(max(0.0, local.y), ph)
        if (auto) {
            gy = ph
        } else if (gy < ph * 0.28) {
            gy = 0.0
        } else if (gy > ph * 0.72) {
            gy = ph
        }
        val grab = Point(pw, gy)
        val turned = Point(-pw, gy)
        val singleBackward = !layout.spread && direction < 0
        val start = if (singleBackward) turned else grab
        t = t.copy(grab = grab, start = start, target = if (singleBackward) grab else turned, finger = start)
        turn = t
        if (!auto) {
            // A page taken on its own side lies under the finger from now on. One called from the other half lies flat
            // still and comes as the finger goes on: under the finger it would have to be half turned at once.
            if (side(screen) != direction) turn = t.copy(came = reach(screen, t))
            update(screen)
        }
        return true
    }

    /** Moves the grabbed corner to follow the finger. */
    fun update(screen: Point) {
        val t = turn ?: return
        if (t.anim != null) return
        var f = reach(screen, t)
        if (t.came != null) f = called(f, t.came, t)
        turn = t.copy(finger = tether(f, t.grab.y))
    }

    /** Where a finger on the screen holds the corner of the turning page, in the page's own measure. */
    private fun reach(screen: Point, t: Turn): Point {
        val flip = layout.baseFlip * (if (t.mirrored) -1 else 1)
        val local = layout.local(screen, flip)
        val pw = layout.pageSize.width
        val ph = layout.pageSize.height
        var fx = local.x
        // A single page only shows its own width, so the drag is amplified to reach the far rest position.
        if (!layout.spread) fx = 2 * local.x - pw
        fx = min(fx, pw)
        val fy = min(max(local.y, -ph * 0.6), ph * 1.6)
        return Point(fx, fy)
    }

    /**
     * The corner of a page called from the other half of the screen. It starts where it lay and has gone all the way
     * over when the finger has reached the edge of the page it was set down on: half of that way and the page is half
     * over. A corner of the page rises in an arc as it does when the page turns by itself.
     */
    private fun called(f: Point, came: Point, t: Turn): Point {
        val pw = layout.pageSize.width
        val ph = layout.pageSize.height
        val room = max(abs(t.target.x - came.x), pw * 0.16)
        val x = min(max(t.start.x + (f.x - came.x) * (2 * pw / room), -pw), pw)
        val over = abs(x - t.start.x) / (2 * pw)
        var y = t.grab.y + (f.y - came.y)
        if (t.grab.y <= 0) y += ph * 0.22 * sin(PI * over) else if (t.grab.y >= ph) y -= ph * 0.22 * sin(PI * over)
        return Point(x, min(max(y, -ph * 0.6), ph * 1.6))
    }

    /** Paper cannot stretch: the free corner stays within reach of its hinge point on the spine. */
    private fun tether(f: Point, gy: Double): Point {
        val pw = layout.pageSize.width
        val dx = f.x
        val dy = f.y - gy
        val dist = sqrt(dx * dx + dy * dy)
        val limit = pw * 0.995
        if (dist <= limit || dist == 0.0) return f
        return Point(dx / dist * limit, gy + dy / dist * limit)
    }

    /** Finger lifted: settle to whichever rest position is closer, biased by velocity (points a second). */
    fun endTurn(velocity: Point, now: Double) {
        val t = turn ?: return
        if (t.anim != null) return
        val flip = layout.baseFlip * (if (t.mirrored) -1 else 1)
        val vx = velocity.x * flip * (if (layout.spread) 1 else 2)
        var goTarget = t.finger.x < 0
        // A single page turned back rests on the right.
        if (t.target.x > 0) goTarget = t.finger.x > 0
        if (abs(vx) > 350) goTarget = if (t.target.x < 0) vx < 0 else vx > 0
        val dest = if (goTarget) t.target else t.start
        val dist = hypot(dest.x - t.finger.x, dest.y - t.finger.y)
        val dur = min(0.55, max(0.18, dist / (layout.pageSize.width * 2) * 0.5 + 0.12))
        turn = t.copy(anim = Animation(t.finger, dest, now, dur, 0.0, goTarget))
    }

    /** A whole turn by itself: a tap on an edge, a key, the voice that reads. */
    fun autoTurn(direction: Int, duration: Double = AUTO_TURN, now: Double): Boolean {
        val pw = layout.pageSize.width
        val ph = layout.pageSize.height
        // A screen point on the right side, so that beginTurn works out the geometry.
        val flip = layout.baseFlip
        val sx = layout.spineX + (if (direction > 0) pw * 0.9 else -pw * 0.9) * flip
        val x = if (layout.spread) sx else layout.spineX + (if (direction > 0) pw * 0.9 else pw * 0.1) * flip
        if (!beginTurn(direction, Point(x, layout.top + ph * 0.92), auto = true)) return false
        val t = turn ?: return false
        turn = t.copy(anim = Animation(t.start, t.target, now, duration, ph * 0.22, true))
        return true
    }

    /** The next page is already waiting: whatever is left of this turn takes no longer than a blink. */
    fun hurry(rest: Double = 0.1, now: Double) {
        val t = turn ?: return
        val a = t.anim ?: return
        if (a.startTime + a.duration - now <= rest) return
        turn = t.copy(anim = Animation(t.finger, a.to, now, rest, 0.0, a.completes))
    }

    /** Advances animations. True while something is still moving. */
    fun tick(now: Double): Boolean {
        val t = turn ?: return false
        val a = t.anim ?: return false
        val raw = min(1.0, max(0.0, (now - a.startTime) / a.duration))
        val e = 1 - (1 - raw).pow(3)   // ease-out cubic
        var py = a.from.y + (a.to.y - a.from.y) * e
        if (a.arc != 0.0) py -= sin(e * PI) * a.arc
        turn = t.copy(finger = tether(Point(a.from.x + (a.to.x - a.from.x) * e, py), t.grab.y))
        if (raw >= 1) {
            finish(a.completes)
            return false
        }
        return true
    }

    private fun finish(completed: Boolean) {
        val t = turn ?: return
        turn = null
        if (completed) {
            val s = slots
            page = if (layout.spread) {
                if (t.direction > 0) s.second + 1 else max(0, s.first - 1)
            } else {
                if (t.direction > 0) page + 1 else page - 1
            }
            page = min(max(0, page), pageCount - 1)
            onPageChanged?.invoke(page)
            onTurnCommitted?.invoke()
        }
    }

    fun cancelTurn() {
        turn = null
    }

    /** The page shown after moving one step forward (+1) or back (-1). */
    fun neighbourPage(direction: Int): Int {
        val s = slots
        val p = if (layout.spread) (if (direction > 0) s.second + 1 else max(0, s.first - 1)) else page + direction
        return min(max(0, p), pageCount - 1)
    }

    /** Jumps one step without a curl. */
    fun step(direction: Int) {
        turn = null
        page = neighbourPage(direction)
        onPageChanged?.invoke(page)
        onTurnCommitted?.invoke()
    }

    /** The roll for the finger as it is now, or null when no leaf is in the air. */
    fun curl(): Curl? {
        val t = turn ?: return null
        val g = t.grab
        val f = t.finger
        val dx = g.x - f.x
        val dy = g.y - f.y
        val len = sqrt(dx * dx + dy * dy)
        val pw = layout.pageSize.width
        if (len < 0.5) return Curl(Point(pw + 1000, 0.0), Point(1.0, 0.0), 1.0, 0.0)
        val n = Point(dx / len, dy / len)
        val progress = min(1.0, max(0.0, len / (2 * pw)))
        val rMax = min(pw * (0.07 + 0.08 * softness), 30 + 40 * softness)
        val rMin = pw * 0.012
        val fade = 1 - smoothstep((progress - 0.86) / 0.14)
        val r = max(rMax * sin(progress * PI) + rMin * fade, 0.3)
        val dG = (len + PI * r) / 2
        return Curl(Point(g.x - n.x * dG, g.y - n.y * dG), n, r, progress)
    }

    companion object {
        /** Seconds a page takes to turn by itself. */
        const val AUTO_TURN = 0.62
    }
}
