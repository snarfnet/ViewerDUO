package com.tokyonasu.viewerduo

import androidx.window.layout.FoldingFeature
import androidx.window.layout.WindowLayoutInfo

/** Where a folding screen folds: points from the left edge of the window, and how many of them the fold hides. */
data class Fold(val x: Double, val gap: Double)

/** The fold that can be the spine of an open book: one that runs from top to bottom. */
fun foldOf(info: WindowLayoutInfo, density: Float): Fold? {
    val fold = info.displayFeatures.filterIsInstance<FoldingFeature>().firstOrNull() ?: return null
    if (fold.orientation != FoldingFeature.Orientation.VERTICAL) return null
    return Fold((fold.bounds.exactCenterX() / density).toDouble(), (fold.bounds.width() / density).toDouble())
}
