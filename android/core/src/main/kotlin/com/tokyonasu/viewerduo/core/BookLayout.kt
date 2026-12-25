package com.tokyonasu.viewerduo.core

import kotlin.math.max
import kotlin.math.min

/** Geometry of the open book inside the view. The same on every platform: the iPhone app has it as BookLayout. */
data class BookLayout(
    val viewSize: Size = Size.Zero,
    val spread: Boolean = false,
    val rtl: Boolean = false,
    val pageSize: Size = Size(100.0, 145.0),
    /** Screen x of the spine. With a single page this is the page edge that stays attached. */
    val spineX: Double = 0.0,
    val top: Double = 0.0,
) {
    val baseFlip: Double get() = if (rtl) -1.0 else 1.0

    /** Screen origin of leaf-local space: the spine at the top of the page. */
    val origin: Point get() = Point(spineX, top)

    /** Converts a screen point into leaf-local coordinates for the given mirror state. */
    fun local(screen: Point, flip: Double) = Point((screen.x - spineX) * flip, screen.y - top)

    companion object {
        /**
         * `aspect`: height of a page for a width of one. `hingeX`: where a folding screen folds, if the spine should
         * lie there; `hingeGap`: what the fold hides, kept free on both sides of it.
         */
        fun make(viewSize: Size, spread: Boolean, rtl: Boolean, aspect: Double, hingeX: Double?, hingeGap: Double): BookLayout {
            val margin = 14.0
            val availH = max(40.0, viewSize.height - margin * 2)
            if (spread) {
                val center = hingeX ?: (viewSize.width / 2)
                val halfLeft = center - margin - hingeGap / 2
                val halfRight = viewSize.width - center - margin - hingeGap / 2
                val availW = max(40.0, min(halfLeft, halfRight))
                val pw = min(availW, availH / aspect)
                val page = Size(pw, pw * aspect)
                return BookLayout(viewSize, true, rtl, page, center, (viewSize.height - page.height) / 2)
            }
            val availW = max(40.0, viewSize.width - margin * 2)
            val pw = min(availW, availH / aspect)
            val page = Size(pw, pw * aspect)
            val left = (viewSize.width - pw) / 2
            return BookLayout(viewSize, false, rtl, page, if (rtl) left + pw else left, (viewSize.height - page.height) / 2)
        }
    }
}

/** Which pages are shown where. Indices outside 0 until count are blank paper. */
data class SpreadSlots(
    /** The page on the spine-left side in local space (two pages only). */
    val first: Int,
    /** The page on the local-right side: the leaf that turns forward. */
    val second: Int,
)
