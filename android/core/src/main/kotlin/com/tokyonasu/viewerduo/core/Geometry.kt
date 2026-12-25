package com.tokyonasu.viewerduo.core

import kotlin.math.hypot

/** A place in a view, or a direction: x to the right, y downwards, in the view's own points (dp). */
data class Point(val x: Double, val y: Double) {
    operator fun plus(o: Point) = Point(x + o.x, y + o.y)
    operator fun minus(o: Point) = Point(x - o.x, y - o.y)
    operator fun times(k: Double) = Point(x * k, y * k)
    val length: Double get() = hypot(x, y)

    companion object {
        val Zero = Point(0.0, 0.0)
    }
}

data class Size(val width: Double, val height: Double) {
    companion object {
        val Zero = Size(0.0, 0.0)
    }
}

internal fun smoothstep(x: Double): Double {
    val t = x.coerceIn(0.0, 1.0)
    return t * t * (3 - 2 * t)
}
