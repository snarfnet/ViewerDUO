package com.tokyonasu.viewerduo.core

import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** One sheet of paper to be drawn, in leaf-local points: the spine at x = 0, the top of the page at y = 0. */
data class Quad(
    val x: Double,
    val y: Double,
    val width: Double,
    val height: Double,
    /** The page printed on the front. Null, or a number no page has: plain paper. */
    val front: Int? = null,
    /** The page printed on the back, where [backMode] is 0. */
    val back: Int? = null,
    /** 1: the sheet is bent round the roll. */
    val mode: Int = 0,
    /** What the back shows: 0 another page, 1 the front shining through, 2 plain paper. */
    val backMode: Int = 2,
    /** How dark the shadow of the turning leaf falls on this sheet. */
    val shadow: Double = 0.0,
    val zBase: Double = 0.0,
    val tint: Double = 1.0,
    /** Where the spine is, for its soft shade: 1 at the sheet's left edge, 2 at its right, 0 nowhere. */
    val spineSide: Int = 0,
)

/** Everything that is drawn of the book at one moment. */
data class Scene(
    /** Where leaf-local space begins in the view. */
    val origin: Point,
    /** -1: local space is mirrored (a page that turns from the left). */
    val flipX: Double,
    val axisPoint: Point,
    val axisNormal: Point,
    val radius: Double,
    /** From the lowest sheet to the highest. */
    val quads: List<Quad>,
)

/** What the iPhone app's CurlController.buildScene does: the sheets of the open book, with the one that is turning. */
object SceneBuilder {
    const val SHADOW = 0.42

    fun build(engine: CurlEngine, showStack: Boolean): Scene {
        val layout = engine.layout
        val pw = layout.pageSize.width
        val ph = layout.pageSize.height
        val flip = engine.flipX
        val s = engine.slots
        val quads = ArrayList<Quad>()

        // The thickness of the pages already read and of those to come, at the physical left and right of the book.
        if (showStack) {
            val after = max(0, engine.pageCount - 1 - (if (layout.spread) s.second else engine.page))
            val before = max(0, if (layout.spread) s.first else engine.page)
            val all = max(1, engine.pageCount - 1).toDouble()
            fun strips(n: Int) = if (n <= 0) 0 else min(7, max(1, ceil(n / all * 7).toInt()))
            val screenRight = if (layout.rtl) strips(before) else strips(after)
            val screenLeft = if (layout.rtl) strips(after) else strips(before)
            val localRight = if (flip > 0) screenRight else screenLeft
            val localLeft = if (flip > 0) screenLeft else screenRight
            for (i in localRight downTo 1) {
                quads += Quad(0.0, 0.7 * i, pw + 1.5 * i, ph - 0.4 * i, zBase = (-3 - i).toDouble(), tint = 0.97 - 0.035 * i)
            }
            if (layout.spread) {
                for (i in localLeft downTo 1) {
                    quads += Quad(-(pw + 1.5 * i), 0.7 * i, pw + 1.5 * i, ph - 0.4 * i, zBase = (-3 - i).toDouble(), tint = 0.97 - 0.035 * i)
                }
            }
        }

        val t = engine.turn
        val c = if (t != null) engine.curl() else null
        if (t != null && c != null) {
            if (layout.spread && t.stationary != null) {
                quads += Quad(-pw, 0.0, pw, ph, front = t.stationary, shadow = SHADOW, zBase = -2.0, spineSide = 2)
            }
            quads += Quad(0.0, 0.0, pw, ph, front = t.under, shadow = SHADOW, zBase = -2.0, spineSide = 1)
            val back = t.back
            quads += Quad(
                0.0, 0.0, pw, ph, front = t.leaf, back = if (back != null && engine.isValid(back)) back else null, mode = 1,
                backMode = if (back == null) 1 else if (engine.isValid(back)) 0 else 2, zBase = 0.0, spineSide = 1,
            )
            return Scene(layout.origin, flip, c.axisPoint, c.axisNormal, c.radius, quads)
        }
        if (layout.spread) {
            quads += Quad(-pw, 0.0, pw, ph, front = s.first, zBase = -2.0, spineSide = 2)
            quads += Quad(0.0, 0.0, pw, ph, front = s.second, zBase = -2.0, spineSide = 1)
        } else {
            quads += Quad(0.0, 0.0, pw, ph, front = engine.page, zBase = -2.0, spineSide = 1)
        }
        return Scene(layout.origin, flip, Point.Zero, Point(1.0, 0.0), 1.0, quads)
    }

    /** The pages a scene shows or may show in a moment: these are worth having ready. */
    fun wanted(engine: CurlEngine): List<Int> {
        val out = LinkedHashSet<Int>()
        fun add(i: Int?) { if (i != null && engine.isValid(i)) out += i }
        engine.turn?.let { add(it.leaf); add(it.back); add(it.under); add(it.stationary) }
        val s = engine.slots
        if (engine.layout.spread) {
            add(s.first); add(s.second)
            for (d in intArrayOf(1, -1)) engine.slots(engine.neighbourPage(d)).let { add(it.first); add(it.second) }
        } else {
            add(engine.page); add(engine.page + 1); add(engine.page - 1); add(engine.page + 2)
        }
        return out.toList()
    }
}
