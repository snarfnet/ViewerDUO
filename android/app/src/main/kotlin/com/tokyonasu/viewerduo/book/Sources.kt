package com.tokyonasu.viewerduo.book

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.os.Build
import android.os.ParcelFileDescriptor
import com.tokyonasu.viewerduo.core.ChapterText
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.core.Rgb
import com.tokyonasu.viewerduo.core.Size
import com.tokyonasu.viewerduo.core.TextPages
import com.tokyonasu.viewerduo.core.TypeStyle
import java.io.File
import java.nio.charset.Charset
import java.util.zip.ZipFile
import kotlin.math.max
import kotlin.math.min

/** How the reader wants the book to look. Never changed once made: a new look is a new object. */
data class Look(
    val paper: Paper = Paper.CREAM,
    val desk: Desk = Desk.WALNUT,
    val style: TypeStyle = TypeStyle(),
    /** The thickness of the pages shows at the edges of the book. */
    val showStack: Boolean = true,
    /** A hand comes and turns the page when the reader does not do it with a finger. */
    val showHand: Boolean = true,
    /** Pages of pictures follow from right to left. A text decides this by the way it is written. */
    val rtl: Boolean = false,
)

/** A book as a row of pages that can be printed onto bitmaps. Everything but the fields is called on the worker thread. */
interface PageSource {
    /** A text, which is set anew for every size of page. Other books bring their own pages. */
    val isReflowable: Boolean

    /** The height of a page for a width of one, for books that bring their own shape. */
    val aspect: Double
    val pageCount: Int

    /** Gets ready for pages of this size (in points). May take a while for a long text. */
    fun prepare(pageSize: Size, look: Look) {}

    /** The page as a picture of exactly this many pixels, or null if there is no such page. */
    fun render(page: Int, width: Int, height: Int, look: Look): Bitmap?

    /** Chapters: their names and first pages. */
    fun contents(): List<Pair<String, Int>> = emptyList()

    /** A place that still means the same after the book was set anew: a character for a text, the page otherwise. */
    fun place(page: Int): Int = page

    fun page(place: Int): Int = place

    fun close() {}
}

/** A plain text, set by the typesetter both apps share. */
class TextSource(private val title: String, private val chapters: List<ChapterText>) : PageSource {
    /** Kana or kanji among the first letters: then the book is printed in Mincho. */
    val isJapanese: Boolean = run {
        val sample = chapters.asSequence().flatMap { it.text.asSequence() }.take(3000).toList()
        sample.count { it in '\u3040'..'\u30ff' || it in '\u4e00'..'\u9fff' } * 20 > max(1, sample.size)
    }
    private val typeface = if (isJapanese) Fonts.mincho else Fonts.serif
    private val measurer = PaintMeasurer(typeface)
    private val drawer = PageDrawer(typeface)

    @Volatile
    private var pages: TextPages? = null
    private var setFor: Pair<Size, TypeStyle>? = null

    override val isReflowable get() = true
    override val aspect get() = 1.45
    override val pageCount: Int get() = pages?.pageCount ?: 1

    override fun prepare(pageSize: Size, look: Look) {
        val wanted = pageSize to look.style
        if (wanted == setFor && pages != null) return
        pages = TextPages(title, chapters, measurer, look.style, pageSize)
        setFor = wanted
    }

    override fun render(page: Int, width: Int, height: Int, look: Look): Bitmap? {
        val p = pages ?: return null
        if (page !in 0 until p.pageCount) return null
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.scale((width / p.pageSize.width).toFloat(), (height / p.pageSize.height).toFloat())
        drawer.draw(canvas, p.layout(page), look.paper)
        return bitmap
    }

    /**
     * The head of a page: as much of it as a picture of this many pixels holds, the page as wide as the picture. For
     * a sample of the letters where no book lies open.
     */
    fun head(page: Int, width: Int, height: Int, look: Look): Bitmap? {
        val p = pages ?: return null
        if (page !in 0 until p.pageCount) return null
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val dots = (width / p.pageSize.width).toFloat()
        canvas.scale(dots, dots)
        drawer.draw(canvas, p.layout(page), look.paper)
        return bitmap
    }

    override fun contents(): List<Pair<String, Int>> = pages?.contents ?: emptyList()

    override fun place(page: Int): Int = pages?.offset(page) ?: 0

    override fun page(place: Int): Int = pages?.page(place) ?: 0
}

/** Lays a picture of a page onto paper of the wanted size, as large as it fits, and gives it the paper's tone. */
private fun onPaper(width: Int, height: Int, look: Look, paint: (Canvas, RectF) -> Unit, pictureWidth: Int, pictureHeight: Int): Bitmap {
    val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    canvas.drawColor(Paper.WHITE.background.argb())
    val scale = min(width.toFloat() / max(1, pictureWidth), height.toFloat() / max(1, pictureHeight))
    val w = pictureWidth * scale
    val h = pictureHeight * scale
    paint(canvas, RectF((width - w) / 2, (height - h) / 2, (width + w) / 2, (height + h) / 2))
    // White paper leaves the page as it was made; any other paper lays its colour over it, as tinted glass would.
    val tone = if (look.paper.isDark) Rgb(0.62, 0.60, 0.56) else look.paper.background
    if (look.paper != Paper.WHITE) canvas.drawColor(tone.argb(), PorterDuff.Mode.MULTIPLY)
    return bitmap
}

class PdfSource(file: File) : PageSource {
    private val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)

    // A file that is no PDF, or one behind a password, is refused here: it is not left open for that.
    private val pdf = try {
        PdfRenderer(descriptor)
    } catch (e: Exception) {
        runCatching { descriptor.close() }
        throw e
    }

    override val isReflowable get() = false
    override val pageCount: Int = pdf.pageCount
    override val aspect: Double = if (pdf.pageCount == 0) 1.45 else pdf.openPage(0).use { (it.height.toDouble() / max(1, it.width)).coerceIn(0.5, 2.4) }

    override fun render(page: Int, width: Int, height: Int, look: Look): Bitmap? {
        if (page !in 0 until pageCount) return null
        return synchronized(pdf) {
            pdf.openPage(page).use { p ->
                onPaper(width, height, look, { canvas, where ->
                    val w = max(1, where.width().toInt())
                    val h = max(1, where.height().toInt())
                    val sheet = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                    sheet.eraseColor(0xFFFFFFFF.toInt())
                    p.render(sheet, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    canvas.drawBitmap(sheet, where.left, where.top, null)
                    sheet.recycle()
                }, p.width, p.height)
            }
        }
    }

    override fun close() {
        synchronized(pdf) {
            runCatching { pdf.close() }
            runCatching { descriptor.close() }
        }
    }
}

/** A ZIP of pictures: a comic, a photo book. The pictures are the pages, in the order of their names. */
class PictureSource(file: File) : PageSource {
    private val zip: ZipFile
    private val names: List<String>

    init {
        val (archive, pictures) = open(file)
        zip = archive
        names = pictures
    }

    override val isReflowable get() = false
    override val pageCount: Int get() = names.size
    override val aspect: Double = run {
        val size = names.firstOrNull()?.let(::bounds)
        if (size == null || size.first <= 0) 1.45 else (size.second.toDouble() / size.first).coerceIn(0.5, 2.4)
    }

    /** Width and height of a picture as it stands upright. */
    private fun bounds(name: String): Pair<Int, Int>? = try {
        val o = BitmapFactory.Options()
        o.inJustDecodeBounds = true
        zip.getInputStream(zip.getEntry(name)).use { BitmapFactory.decodeStream(it, null, o) }
        if (lies(held(name))) o.outHeight to o.outWidth else o.outWidth to o.outHeight
    } catch (e: Exception) {
        null
    }

    /**
     * How the camera held the picture, as a photograph says of itself: a camera stores what its sensor saw, lying on
     * its side if the telephone was held upright, and notes beside it which way is up. Whoever shows the picture
     * has to turn it; left alone, every photograph taken upright lies on its side in the book.
     */
    private fun held(name: String): Int {
        // Only photographs carry such a note; a drawn page is not read a second time to look for one.
        if (name.substringAfterLast('.', "").lowercase() !in setOf("jpg", "jpeg", "webp")) return ExifInterface.ORIENTATION_NORMAL
        return try {
            zip.getInputStream(zip.getEntry(name)).use {
                ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
            }
        } catch (e: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
    }

    /** Stored lying on its side: width and height change places when it is stood up. */
    private fun lies(held: Int) = held == ExifInterface.ORIENTATION_ROTATE_90 || held == ExifInterface.ORIENTATION_ROTATE_270 ||
        held == ExifInterface.ORIENTATION_TRANSPOSE || held == ExifInterface.ORIENTATION_TRANSVERSE

    /** The picture stood upright; the one handed in is given back if it stands already, and is used up otherwise. */
    private fun upright(stored: Bitmap, held: Int): Bitmap {
        val turn = Matrix()
        when (held) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> turn.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> turn.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> turn.setScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> { turn.setRotate(90f); turn.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_90 -> turn.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> { turn.setRotate(-90f); turn.postScale(-1f, 1f) }
            ExifInterface.ORIENTATION_ROTATE_270 -> turn.setRotate(-90f)
            else -> return stored
        }
        val standing = Bitmap.createBitmap(stored, 0, 0, stored.width, stored.height, turn, true)
        if (standing !== stored) stored.recycle()
        return standing
    }

    override fun render(page: Int, width: Int, height: Int, look: Look): Bitmap? {
        val name = names.getOrNull(page) ?: return null
        return try {
            val size = bounds(name) ?: return null
            val o = BitmapFactory.Options()
            // Half and half again while the picture still has more dots than the page.
            var sample = 1
            while (size.first / (sample * 2) >= width && size.second / (sample * 2) >= height) sample *= 2
            o.inSampleSize = sample
            val stored = zip.getInputStream(zip.getEntry(name)).use { BitmapFactory.decodeStream(it, null, o) } ?: return null
            val picture = upright(stored, held(name))
            val smooth = Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG)
            val out = onPaper(width, height, look, { canvas, where -> canvas.drawBitmap(picture, null, where, smooth) }, picture.width, picture.height)
            picture.recycle()
            out
        } catch (e: Exception) {
            null
        }
    }

    override fun close() {
        runCatching { zip.close() }
    }

    companion object {
        /**
         * The letters the names in an archive may be written in, in the order they are tried. An archive packed on a
         * Japanese Windows has its names in Shift_JIS and says so nowhere; asked for UTF-8, Java refuses such an archive
         * as a whole ("bad entry name"), and a comic with a chapter's name on its folders would be no book at all.
         * Latin-1 reads any name, wrongly perhaps, but the figures in it still put the pages in their order.
         */
        private val alphabets: List<Charset> = listOfNotNull(
            Charsets.UTF_8,
            runCatching { Charset.forName("windows-31j") }.getOrNull() ?: runCatching { Charset.forName("Shift_JIS") }.getOrNull(),
            Charsets.ISO_8859_1,
        )

        /**
         * Newer systems refuse an archive in which a name begins with "/" or climbs out of its folder with "..": such
         * names are dangerous to whoever unpacks an archive into files. Nothing is unpacked here (the pictures are
         * read into memory, their names only put them in order), so the refusal would only keep a comic off the shelf.
         */
        init {
            if (Build.VERSION.SDK_INT >= 34) runCatching { dalvik.system.ZipPathValidator.clearCallback() }
        }

        /** The archive and the names of its pictures in the order of the pages. Throws what the last try threw. */
        private fun open(file: File): Pair<ZipFile, List<String>> {
            var refused: Exception? = null
            for (alphabet in alphabets) {
                var zip: ZipFile? = null
                try {
                    zip = ZipFile(file, alphabet)
                    val names = zip.entries().asSequence()
                        .filter { !it.isDirectory && isPicture(it.name) }
                        .map { it.name }
                        .sortedWith(::natural)
                        .toList()
                    return zip to names
                } catch (e: Exception) {
                    // Refused at the door on newer systems, while the names are read on older ones.
                    refused = e
                    runCatching { zip?.close() }
                }
            }
            throw refused ?: IllegalStateException("no archive")
        }

        fun isPicture(name: String): Boolean {
            val base = name.substringAfterLast('/')
            if (base.startsWith(".") || name.startsWith("__MACOSX/")) return false
            return base.substringAfterLast('.', "").lowercase() in setOf("jpg", "jpeg", "png", "webp", "gif", "bmp")
        }

        /** "page2" before "page10": runs of digits are compared as numbers. */
        fun natural(a: String, b: String): Int {
            var i = 0
            var j = 0
            while (i < a.length && j < b.length) {
                if (a[i].isDigit() && b[j].isDigit()) {
                    var x = i
                    while (x < a.length && a[x].isDigit()) x++
                    var y = j
                    while (y < b.length && b[y].isDigit()) y++
                    val na = a.substring(i, x).trimStart('0')
                    val nb = b.substring(j, y).trimStart('0')
                    if (na.length != nb.length) return na.length - nb.length
                    val c = na.compareTo(nb)
                    if (c != 0) return c
                    i = x
                    j = y
                } else {
                    val c = a[i].lowercaseChar().compareTo(b[j].lowercaseChar())
                    if (c != 0) return c
                    i++
                    j++
                }
            }
            return (a.length - i) - (b.length - j)
        }
    }
}
