package com.tokyonasu.viewerduo.core

/**
 * How long a page stays before it turns by itself: any time the reader chooses, from two seconds to ten minutes.
 * (The iPhone app's AutoPace: both step alike.)
 */
object AutoPace {
    const val SHORTEST = 2
    const val LONGEST = 600
    const val STANDARD = 20

    /** The paces most readers want, one tap away. */
    val usual = listOf(5, 10, 20, 30, 60)

    fun clamped(seconds: Int) = seconds.coerceIn(SHORTEST, LONGEST)

    /**
     * One step shorter (-1) or longer (+1): by the second where a second matters, by more where it does not. The
     * result lies on the grid of its step, so that 62 and one step longer is 70, not 72.
     */
    fun step(from: Int, by: Int): Int {
        val s = clamped(from)
        if (by > 0) {
            val unit = if (s < 20) 1 else if (s < 60) 5 else if (s < 180) 10 else 30
            return clamped((s / unit + 1) * unit)
        }
        val unit = if (s <= 20) 1 else if (s <= 60) 5 else if (s <= 180) 10 else 30
        return clamped(((s + unit - 1) / unit - 1) * unit)
    }

    /** "45秒", "1分30秒", "2分". */
    fun words(seconds: Int): String {
        val minutes = seconds / 60
        val rest = seconds % 60
        if (minutes == 0) return L10n.t("${rest}秒", if (rest == 1) "1 second" else "$rest seconds")
        if (rest == 0) return L10n.t("${minutes}分", if (minutes == 1) "1 minute" else "$minutes minutes")
        return L10n.t("${minutes}分${rest}秒", "$minutes min $rest s")
    }

    /** "45秒ごと": what the small sign on the page says while the book turns its own pages. */
    fun every(seconds: Int): String = L10n.t("${words(seconds)}ごと", "Every ${words(seconds)}")
}
