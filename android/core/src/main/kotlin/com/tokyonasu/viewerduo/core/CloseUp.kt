package com.tokyonasu.viewerduo.core

import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/**
 * The book looked at more closely. A point p of the view is shown at p * [zoom] + [shift]. However the reader moves
 * it, the enlarged view covers the whole screen: nothing from beyond the desk is dragged in. Never changed once made.
 */
data class CloseUp(val zoom: Double = 1.0, val shift: Point = Point.Zero) {
    val isClose: Boolean get() = zoom > 1.0005

    /** The point of the view that is shown at this place of the screen. */
    fun under(screen: Point) = Point((screen.x - shift.x) / zoom, (screen.y - shift.y) / zoom)

    /**
     * Fingers that lay about [from] lie about [to] now, [factor] times as far apart: what was under them stays under
     * them, as far as the edges of the desk allow.
     */
    fun pinched(from: Point, to: Point, factor: Double, view: Size): CloseUp {
        val z = (zoom * factor).coerceIn(1.0, MOST)
        val held = under(from)
        return CloseUp(z, Point(to.x - held.x * z, to.y - held.y * z)).within(view)
    }

    /** Pushed along by a finger. */
    fun moved(by: Point, view: Size) = CloseUp(zoom, shift + by).within(view)

    /** [z] times the size, with what is shown at [about] staying where it is. */
    fun scaled(z: Double, about: Point, view: Size) = pinched(about, about, z / zoom, view)

    /** The same, kept to what there is to see. */
    fun within(view: Size): CloseUp {
        val z = zoom.coerceIn(1.0, MOST)
        if (z <= 1.0) return None
        return CloseUp(z, Point(shift.x.coerceIn(min(0.0, view.width * (1 - z)), 0.0), shift.y.coerceIn(min(0.0, view.height * (1 - z)), 0.0)))
    }

    /** Part of the way from here to [other]: 0 here, 1 there. */
    fun toward(other: CloseUp, part: Double): CloseUp {
        val t = part.coerceIn(0.0, 1.0)
        return CloseUp(zoom + (other.zoom - zoom) * t, shift + (other.shift - shift) * t)
    }

    companion object {
        /** Closer than this nothing gets clearer. */
        const val MOST = 5.0

        /** Two quick taps bring the page this close. */
        const val TWO_TAPS = 2.5

        val None = CloseUp()

        /**
         * How many dots a point of a page is printed with when the page is looked at [zoom] times its size: as many
         * as are seen, but no page larger than [side] dots along its longer side or than [dots] dots in all. [usual]:
         * the dots a point gets when the book lies there as it is.
         */
        fun sharpness(usual: Double, zoom: Double, page: Size, side: Double, dots: Double): Double {
            val bySide = side / max(1.0, max(page.width, page.height))
            val byDots = sqrt(dots / max(1.0, page.width * page.height))
            return max(usual, min(usual * max(1.0, zoom), min(bySide, byDots)))
        }
    }
}
