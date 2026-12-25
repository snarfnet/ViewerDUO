package com.tokyonasu.viewerduo.data

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.tokyonasu.viewerduo.book.Look
import com.tokyonasu.viewerduo.core.AutoPace
import com.tokyonasu.viewerduo.core.Book
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.core.TypeStyle

/** What the reader has chosen, as it is. A new choice is a new object. */
data class Choices(
    val paper: Paper = Paper.CREAM,
    val desk: Desk = Desk.WALNUT,
    val fontSize: Double = 17.0,
    val lineSpacing: Double = 1.7,
    val margin: Double = 1.0,
    /** Columns from right to left, for books that do not say themselves how they are written. */
    val vertical: Boolean = false,
    /** A hand turns the page when the reader does not. */
    val hand: Boolean = true,
    /** The thickness of the book shows at its edges. */
    val stack: Boolean = true,
    /** Seconds a page stays when the book turns its own pages. */
    val autoSeconds: Int = AutoPace.STANDARD,
    /** The buttons for the volume turn the pages while a book is open. */
    val volumeKeys: Boolean = false,
) {
    /** How this book is to look: the choices, and what the book itself says about its direction. */
    fun look(book: Book?): Look = Look(
        paper, desk, TypeStyle(fontSize, lineSpacing, margin, book?.vertical ?: vertical), stack, hand, book?.rtl ?: false,
    )
}

/** Keeps the choices between visits. */
class Prefs(context: Context) {
    private val store = context.getSharedPreferences("choices", Context.MODE_PRIVATE)

    var choices by mutableStateOf(
        Choices(
            Paper.of(store.getString("paper", null)), Desk.of(store.getString("desk", null)),
            store.getFloat("fontSize", 17f).toDouble().coerceIn(SIZES), store.getFloat("lineSpacing", 1.7f).toDouble().coerceIn(SPACINGS),
            store.getFloat("margin", 1f).toDouble().coerceIn(MARGINS), store.getBoolean("vertical", false), store.getBoolean("hand", true),
            store.getBoolean("stack", true), AutoPace.clamped(store.getInt("autoSeconds", AutoPace.STANDARD)),
            store.getBoolean("volumeKeys", false),
        ),
    )
        private set

    fun change(how: (Choices) -> Choices) {
        val c = how(choices)
        if (c == choices) return
        choices = c
        store.edit()
            .putString("paper", c.paper.id).putString("desk", c.desk.id)
            .putFloat("fontSize", c.fontSize.toFloat()).putFloat("lineSpacing", c.lineSpacing.toFloat()).putFloat("margin", c.margin.toFloat())
            .putBoolean("vertical", c.vertical).putBoolean("hand", c.hand).putBoolean("stack", c.stack).putInt("autoSeconds", c.autoSeconds)
            .putBoolean("volumeKeys", c.volumeKeys)
            .apply()
    }

    companion object {
        /** The same ranges as on the iPhone. */
        val SIZES = 11.0..34.0
        val SPACINGS = 1.3..2.4
        val MARGINS = 0.5..1.8
    }
}
