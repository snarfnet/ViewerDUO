package com.tokyonasu.viewerduo.book

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Rect
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.graphics.fonts.FontFamily
import android.graphics.fonts.SystemFonts
import com.tokyonasu.viewerduo.core.Letters
import com.tokyonasu.viewerduo.core.Measurer
import com.tokyonasu.viewerduo.core.PageLayout
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.core.Piece
import com.tokyonasu.viewerduo.core.Rgb
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** The typefaces books are printed in. */
object Fonts {
    /**
     * For Japanese: the system's Mincho, asked first for every character, so that dashes, dots and brackets come
     * from the same font as the kana around them and have their forms for columns. Then the system's serif.
     */
    val mincho: Typeface by lazy { japanese(listOf("NotoSerifCJK", "NotoSerifJP", "NotoSansCJK", "NotoSansJP")) ?: Typeface.SERIF }

    val serif: Typeface get() = Typeface.SERIF

    private fun speaksJapanese(f: Font) = f.localeList.toLanguageTags().split(',').any { it.startsWith("ja") }

    private fun japanese(names: List<String>): Typeface? = try {
        val all = SystemFonts.getAvailableFonts()
        var made: Typeface? = null
        for (name in names) {
            val named = all.filter { it.file?.name?.contains(name) == true && it.style.slant == 0 }
            // A collection holds one face for each of several languages.
            val ours = named.filter(::speaksJapanese).ifEmpty { named }
            val regular = ours.minByOrNull { abs(it.style.weight - 400) } ?: continue
            val family = FontFamily.Builder(regular)
            ours.filter { it.style.weight >= 600 }.maxByOrNull { it.style.weight }?.let { bold -> runCatching { family.addFont(bold) } }
            made = Typeface.CustomFallbackBuilder(family.build()).setSystemFallback("serif").build()
            break
        }
        made
    } catch (e: Exception) {
        null
    }
}

/** Widths of words as this device's fonts make them, for the typesetter. Sizes are in points of the page. */
class PaintMeasurer(private val regular: Typeface) : Measurer {
    private val bold: Typeface = Typeface.create(regular, Typeface.BOLD)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)

    override fun width(text: String, size: Double, bold: Boolean, italic: Boolean): Double {
        paint.typeface = if (bold) this.bold else regular
        paint.textSize = size.toFloat()
        return paint.measureText(text).toDouble()
    }
}

/** Prints what the typesetter has set onto paper. The canvas is in the points of the page. */
class PageDrawer(private val regular: Typeface) {
    private val bold: Typeface = Typeface.create(regular, Typeface.BOLD)
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG or Paint.LINEAR_TEXT_FLAG)
    private val shape = Paint(Paint.ANTI_ALIAS_FLAG)
    private val path = Path()

    /** The font knows how its punctuation stands in a column. Where it does not, the marks are moved by hand. */
    private val columnForms: Boolean = run {
        val p = Paint()
        p.typeface = regular
        p.textSize = 100f
        val across = Rect()
        val column = Rect()
        p.getTextBounds("。", 0, 1, across)
        p.fontFeatureSettings = VERT
        p.getTextBounds("。", 0, 1, column)
        abs(across.left - column.left) > 8 || abs(across.top - column.top) > 8
    }

    private val known = HashMap<String, Boolean>()
    private val probe = Paint()
    private val across = Rect()
    private val column = Rect()

    /** Whether the font itself turns or moves this mark for a column. Asked once for each mark. */
    private fun hasColumnForm(mark: String): Boolean {
        if (!columnForms) return false
        return known.getOrPut(mark) {
            probe.typeface = regular
            probe.textSize = 100f
            probe.fontFeatureSettings = null
            probe.getTextBounds(mark, 0, mark.length, across)
            probe.fontFeatureSettings = VERT
            probe.getTextBounds(mark, 0, mark.length, column)
            across != column
        }
    }

    fun draw(canvas: Canvas, layout: PageLayout, paper: Paper) {
        val w = layout.size.width.toFloat()
        val h = layout.size.height.toFloat()
        paper(canvas, w, h, paper)
        for (s in layout.strokes) {
            shape.style = Paint.Style.STROKE
            shape.strokeWidth = s.width.toFloat()
            shape.color = paper.ink(s.ink).argb(s.alpha)
            canvas.drawLine(s.x1.toFloat(), s.y1.toFloat(), s.x2.toFloat(), s.y2.toFloat(), shape)
        }
        shape.style = Paint.Style.FILL
        for (f in layout.fills) {
            if (f.points.size < 6) continue
            path.rewind()
            path.moveTo(f.points[0].toFloat(), f.points[1].toFloat())
            for (i in 2 until f.points.size - 1 step 2) path.lineTo(f.points[i].toFloat(), f.points[i + 1].toFloat())
            path.close()
            shape.color = paper.ink(f.ink).argb()
            canvas.drawPath(path, shape)
        }
        for (d in layout.dots) {
            shape.color = paper.ink(d.ink).argb()
            canvas.drawCircle(d.x.toFloat(), d.y.toFloat(), d.radius.toFloat(), shape)
        }
        for (p in layout.pieces) piece(canvas, p, paper)
    }

    private fun piece(canvas: Canvas, p: Piece, paper: Paper) {
        paint.typeface = if (p.bold) bold else regular
        paint.textSize = p.size.toFloat()
        paint.color = paper.ink(p.ink).argb()
        paint.fontFeatureSettings = null
        val size = p.size.toFloat()
        val x = p.x.toFloat()
        val y = p.y.toFloat()
        when (p.mode) {
            Piece.ACROSS -> canvas.drawText(p.text, x, y, paint)
            Piece.UPRIGHT -> {
                val form = Letters.Column.form(p.text.codePointAt(0))
                if (form != Letters.Column.AS_IS && hasColumnForm(p.text)) {
                    paint.fontFeatureSettings = VERT
                    canvas.drawText(p.text, x - paint.measureText(p.text) / 2, y + size * 0.88f, paint)
                    return
                }
                val w = paint.measureText(p.text)
                when (form) {
                    Letters.Column.TURNED -> {
                        canvas.save()
                        canvas.rotate(90f, x, y + size / 2)
                        canvas.drawText(p.text, x - w / 2, y + size / 2 + size * 0.38f, paint)
                        canvas.restore()
                    }
                    Letters.Column.CORNER -> canvas.drawText(p.text, x - w / 2 + size * 0.6f, y + size * 0.88f - size * 0.55f, paint)
                    Letters.Column.SMALL -> canvas.drawText(p.text, x - w / 2 + size * 0.1f, y + size * 0.88f - size * 0.1f, paint)
                    else -> canvas.drawText(p.text, x - w / 2, y + size * 0.88f, paint)
                }
            }
            Piece.SIDEWAYS -> {
                canvas.save()
                canvas.rotate(90f, x, y)
                canvas.drawText(p.text, x, y + size * 0.36f, paint)
                canvas.restore()
            }
            Piece.COMBINED -> {
                val w = paint.measureText(p.text)
                val squeeze = if (w > 0) min(1f, size / w) else 1f
                canvas.save()
                canvas.translate(x - w * squeeze / 2, y + size * 0.86f)
                canvas.scale(squeeze, 1f)
                canvas.drawText(p.text, 0f, 0f, paint)
                canvas.restore()
            }
        }
    }

    companion object {
        private const val VERT = "'vert' 1"

        /** The sheet itself: its colour, and towards the edges the darkening of old paper. */
        fun paper(canvas: Canvas, w: Float, h: Float, paper: Paper) {
            canvas.drawColor(paper.background.argb())
            if (paper.vignette <= 0) return
            val brown = Rgb(0.35, 0.22, 0.08)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.shader = RadialGradient(
                w / 2, h / 2, max(w, h) * 0.75f,
                intArrayOf(brown.argb(0.0), brown.argb(0.0), brown.argb(paper.vignette)), floatArrayOf(0f, 0.45f, 1f), Shader.TileMode.CLAMP,
            )
            canvas.drawRect(0f, 0f, w, h, p)
        }
    }
}
