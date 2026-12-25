package com.tokyonasu.viewerduo.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sin

/** Where the hand that turns the page is at one moment, in the coordinates of the page view. */
data class HandPose(
    /** Where the tip of the forefinger touches the paper. */
    val tip: Point,
    /** Which way the fingers point: 0 is straight up, more leans to the right (radians). */
    val angle: Double,
    /** Points on the screen for a metre of hand. */
    val scale: Double,
    /** 0 with the finger on the paper, 1 lifted clear of it. */
    val lift: Double,
    val opacity: Double,
    /** The left hand, which comes from the left: the mirror image of the right one. */
    val left: Boolean,
)

/**
 * The way of a hand through one turn of a page: it comes in with the corner, takes the paper across, lets go and
 * draws back. The paper does exactly what it does without a hand; the hand only goes where the paper is.
 * (The iPhone app's TurningHand, line for line.)
 */
class TurningHand(turn: CurlEngine.Turn, private val layout: BookLayout, now: Double) {
    private val flip = layout.baseFlip * (if (turn.mirrored) -1 else 1)
    private val left: Boolean
    private val scale: Double
    private val elbow: Point
    private val began = now

    /** How much of its way the page has gone when the finger lets go of it. */
    private val letsGoAt: Double

    private class Seen(val tip: Point, val time: Double, val opacity: Double)
    private class Gone(val time: Double, val tip: Point, val speed: Point, val opacity: Double, val waved: Boolean)

    private var last: Seen? = null
    private var speed = Point.Zero
    private var gone: Gone? = null

    /** Still on the paper. */
    val isHolding: Boolean get() = gone == null

    init {
        val pw = layout.pageSize.width
        // On a single page the paper slides away under the finger, which need not follow it to the edge; a page that
        // comes back has its fold further behind and is taken a little longer.
        letsGoAt = if (layout.spread) 0.62 else if (turn.start.x > 0) 0.56 else 0.70
        // Half a page wide on a telephone; on a large page a hand of its own size would be a giant's.
        scale = min(pw * 0.5, 250.0) / WIDTH
        val rest = CurlEngine.Curl(Point(pw + 1000, 0.0), Point(1.0, 0.0), 1.0, 0.0)
        val first = touch(turn.copy(finger = turn.start), if (turn.start.x > 0) rest else null, layout, flip)
        val end = touch(turn.copy(finger = turn.target), if (turn.target.x > 0) rest else null, layout, flip)
        // The hand that is nearer: the right one for a page that leaves to the left.
        left = end.x > first.x
        val lean = 35 * PI / 180
        val arm = REACH * scale
        elbow = Point(first.x + (if (left) -1 else 1) * sin(lean) * arm, first.y + cos(lean) * arm)
    }

    /**
     * The hand at this moment, or null once it has gone. `turn` and `curl`: the page as it is now, null when it has
     * come to rest or was taken away.
     */
    fun pose(turn: CurlEngine.Turn?, curl: CurlEngine.Curl?, now: Double): HandPose? {
        if (gone == null) {
            if (turn != null && curl != null) {
                val tip = touch(turn, curl, layout, flip)
                last?.let { l ->
                    if (now > l.time) speed = Point((tip.x - l.tip.x) / (now - l.time), (tip.y - l.tip.y) / (now - l.time))
                }
                val opacity = ((now - began) / 0.05).coerceIn(0.0, 1.0)
                last = Seen(tip, now, opacity)
                val done = abs(turn.finger.x - turn.start.x) / (2 * layout.pageSize.width)
                if (done < letsGoAt) return HandPose(tip, angle(tip), scale, 0.0, opacity, left)
                gone = Gone(now, tip, speed, opacity, false)
            } else {
                val l = last ?: return null
                gone = Gone(now, l.tip, Point.Zero, l.opacity, true)
            }
        }
        val g = gone ?: return null
        val t = now - g.time
        val u = t / (if (g.waved) WAVED else LEAVING)
        if (u >= 1) return null
        // Carried on by its own speed for a moment, then drawn back the way the arm lies.
        val coast = 0.04 * (1 - exp(-t / 0.04))
        var on = Point(g.speed.x * coast, g.speed.y * coast)
        val far = hypot(on.x, on.y)
        val most = layout.pageSize.width * 0.12
        if (far > most) on = Point(on.x / far * most, on.y / far * most)
        val back = (if (g.waved) 0.12 else 0.5) * smoothstep(u)
        val tip = Point(g.tip.x + on.x + (elbow.x - g.tip.x) * back, g.tip.y + on.y + (elbow.y - g.tip.y) * back)
        val fading = if (g.waved) u else (u - 0.5) / 0.5
        return HandPose(tip, angle(tip), scale, smoothstep(t / 0.14), g.opacity * (1 - smoothstep(fading)), left)
    }

    /** The reader is in a hurry, or the page has been taken away: the hand makes room at once. */
    fun letGo(now: Double) {
        if (gone != null) return
        gone = Gone(now, last?.tip ?: Point.Zero, speed, last?.opacity ?: 0.0, true)
    }

    private fun angle(tip: Point) = atan2(tip.x - elbow.x, elbow.y - tip.y)

    companion object {
        /** Across the knuckles, in metres. The pictures are to scale. */
        const val WIDTH = 0.085

        /** From the fingertip to the elbow, which stays where it is while the hand reaches in. */
        const val REACH = 0.45

        /** Seconds the hand takes to leave once it has let go, and when it is waved away. */
        const val LEAVING = 0.36
        const val WAVED = 0.14

        /**
         * The page's view may end a little short of the screen's edges. Where an edge is no further away than this,
         * in points, the hand is seen as far as that edge: an arm must not end in the air just above it.
         */
        const val BEYOND = 72.0

        /**
         * Where a fingertip holds the paper, in the view: a little way in from the corner that is picked up. On a
         * single page, where the turned leaf runs off the screen, it stays just behind the fold and lets the paper
         * slide through.
         */
        fun touch(t: CurlEngine.Turn, curl: CurlEngine.Curl?, layout: BookLayout, flip: Double): Point {
            val pw = layout.pageSize.width
            val ph = layout.pageSize.height
            var qx = pw * 0.93
            val qy = if (t.grab.y > ph / 2) ph * 0.955 else ph * 0.045
            var px = qx
            var py = qy
            if (curl != null) {
                val n = curl.axisNormal
                val r = curl.radius
                if (!layout.spread && n.x > 0.2) {
                    val behind = PI * r + pw * 0.05
                    qx = min(qx, curl.axisPoint.x + (behind - (qy - curl.axisPoint.y) * n.y) / n.x)
                    px = qx
                }
                // The same way round the roll as the paper itself goes (the shader bends it like this).
                val d = (qx - curl.axisPoint.x) * n.x + (qy - curl.axisPoint.y) * n.y
                if (d > 0) {
                    val back = if (d < PI * r) d - r * sin(d / r) else 2 * d - PI * r
                    px = qx - n.x * back
                    py = qy - n.y * back
                }
            } else {
                // Lying flat on the other side.
                px = if (layout.spread) -qx else 0.0
            }
            return Point(layout.spineX + px * flip, layout.top + py)
        }
    }
}
