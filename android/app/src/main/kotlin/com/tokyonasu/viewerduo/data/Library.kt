package com.tokyonasu.viewerduo.data

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.tokyonasu.viewerduo.book.PageSource
import com.tokyonasu.viewerduo.book.PdfSource
import com.tokyonasu.viewerduo.book.PictureSource
import com.tokyonasu.viewerduo.book.TextSource
import com.tokyonasu.viewerduo.core.Book
import com.tokyonasu.viewerduo.core.BookKind
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.core.PlainText
import com.tokyonasu.viewerduo.core.Shelf
import com.tokyonasu.viewerduo.core.TextMarkup
import com.tokyonasu.viewerduo.core.bookNames
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicReference

/** The books of this device: their files in a folder of the app, and a list of them written beside it. */
class Library(private val context: Context) {
    private val folder = File(context.filesDir, "books").also { it.mkdirs() }
    private val list = File(context.filesDir, "shelf.json")
    private val writer = Executors.newSingleThreadExecutor()

    /** The list as it is to be written next. Pages turned quickly change it faster than it is written: only the last counts. */
    private val unwritten = AtomicReference<String?>(null)

    /** What the screens show. Changed on the main thread only. */
    var shelf by mutableStateOf(Shelf())
        private set

    init {
        // Rare characters of old texts are looked up in the table both apps share.
        TextMarkup.rareTable = { runCatching { context.assets.open("gaiji.txt").use { it.readBytes().toString(Charsets.UTF_8) } }.getOrNull() }
        shelf = Shelf.decoded(if (list.exists()) runCatching { list.readText() }.getOrNull() else null)
        putOutSamples()
    }

    /** A new shelf is not empty: a guide to the app and a story to try it on. Removed, they stay away. */
    private fun putOutSamples() {
        val now = System.currentTimeMillis()
        var s = shelf
        if ("story" !in s.samples) {
            val story = if (L10n.isJa) {
                Book("sample-story", "注文の多い料理店", "宮沢賢治", file = Book.ASSET + "restaurant_ja.txt", added = now - 1, vertical = true)
            } else {
                Book("sample-story", "The Selfish Giant", "Oscar Wilde", file = Book.ASSET + "giant_en.txt", added = now - 1)
            }
            s = s.with(story).copy(samples = s.samples + "story")
        }
        if ("guide" !in s.samples) {
            val guide = Book(
                "sample-guide", L10n.t("Viewer DUO の使い方", "Welcome to Viewer DUO"), L10n.t("サンプル", "Sample"),
                file = Book.ASSET + L10n.t("guide_ja.txt", "guide_en.txt"), added = now,
            )
            s = s.with(guide).copy(samples = s.samples + "guide")
        }
        if (s != shelf) set(s)
    }

    private fun set(new: Shelf) {
        shelf = new
        unwritten.set(new.encoded())
        writer.execute {
            val text = unwritten.getAndSet(null) ?: return@execute
            // Written beside the list and then put in its place, so that half a list is never found.
            runCatching {
                val fresh = File(list.parentFile, list.name + ".new")
                fresh.writeText(text)
                if (!fresh.renameTo(list)) {
                    list.writeText(text)
                    fresh.delete()
                }
            }
        }
    }

    fun change(id: String, how: (Book) -> Book) {
        val changed = shelf.changed(id, how)
        if (changed != shelf) set(changed)
    }

    fun remove(book: Book) {
        set(shelf.without(book.id))
        if (!book.isSample && book.file.isNotEmpty()) {
            val file = File(folder, book.file)
            // Only ever a file of this book; never the folder all books are in.
            if (file.isFile && file.parentFile == folder) file.delete()
        }
    }

    private fun bytes(book: Book): ByteArray =
        if (book.isSample) context.assets.open(book.file.removePrefix(Book.ASSET)).use { it.readBytes() } else File(folder, book.file).readBytes()

    /** Opens the book for reading. Reads the whole of a text: not for the main thread. */
    fun open(book: Book): PageSource? = runCatching {
        when (book.bookKind) {
            BookKind.TEXT -> TextSource(book.title, PlainText.chapters(TextMarkup.decode(bytes(book)), book.title))
            BookKind.PDF -> PdfSource(File(folder, book.file)).orNothing()
            BookKind.PICTURES -> PictureSource(File(folder, book.file)).orNothing()
        }
    }.getOrNull()

    /** A book without a page is no book; its file is not left open. */
    private fun PageSource.orNothing(): PageSource? = if (pageCount > 0) this else null.also { close() }

    /**
     * Takes a file the reader chose into the folder of books. Not for the main thread; the book it returns is put on
     * the shelf with [add]. Null: not a book this app can read.
     */
    fun bring(uri: Uri): Book? = runCatching {
        val resolver = context.contentResolver
        var name = uri.lastPathSegment?.substringAfterLast('/') ?: "book"
        resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst() && !c.isNull(0)) name = c.getString(0)
        }
        val kind = BookKind.forFile(name) ?: when (resolver.getType(uri)) {
            "text/plain" -> BookKind.TEXT
            "application/pdf" -> BookKind.PDF
            "application/zip", "application/x-cbz", "application/vnd.comicbook+zip" -> BookKind.PICTURES
            else -> null
        } ?: return@runCatching null
        val id = UUID.randomUUID().toString()
        val file = File(folder, id + "." + kind.id)
        try {
            resolver.openInputStream(uri)?.use { input -> file.outputStream().use { input.copyTo(it) } } ?: return@runCatching null
            // A file that stands on the shelf already is that book: opened from another app a second time, it does
            // not stand there twice.
            twin(file)?.let { same ->
                file.delete()
                return@runCatching same
            }
        } catch (e: Exception) {
            file.delete()
            throw e
        }
        var title = name.substringBeforeLast('.').ifBlank { name }
        var author = ""
        var vertical: Boolean? = null
        // A file that is not what its name says makes its reader throw: not a book either, and nothing of it is kept.
        val readable = runCatching {
            when (kind) {
                BookKind.TEXT -> {
                    val chapters = PlainText.chapters(TextMarkup.decode(file.readBytes()), title)
                    bookNames(chapters)?.let { (t, a) -> title = t; author = a }
                    // What comes from Aozora Bunko is a Japanese book, and those are read in columns.
                    if (author.isNotEmpty() && TextSource(title, chapters).isJapanese) vertical = true
                    chapters.any { it.text.isNotBlank() }
                }
                BookKind.PDF -> PdfSource(file).let { s -> (s.pageCount > 0).also { s.close() } }
                BookKind.PICTURES -> PictureSource(file).let { s -> (s.pageCount > 0).also { s.close() } }
            }
        }.getOrDefault(false)
        if (!readable) {
            file.delete()
            return@runCatching null
        }
        Book(id, title, author, kind.id, file.name, added = System.currentTimeMillis(), vertical = vertical)
    }.getOrNull()

    /** The book on the shelf whose file holds exactly what [file] holds, if there is one. */
    private fun twin(file: File): Book? = runCatching {
        val size = file.length()
        val alike = shelf.books.filter { book ->
            !book.isSample && book.file != file.name && book.file.substringAfterLast('.') == file.extension &&
                File(folder, book.file).let { it.isFile && it.length() == size }
        }
        if (alike.isEmpty()) return@runCatching null
        val print = fingerprint(file)
        alike.firstOrNull { fingerprint(File(folder, it.file)).contentEquals(print) }
    }.getOrNull()

    private fun fingerprint(file: File): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val part = ByteArray(1 shl 16)
            while (true) {
                val read = input.read(part)
                if (read < 0) break
                digest.update(part, 0, read)
            }
        }
        return digest.digest()
    }

    fun add(book: Book) = set(shelf.with(book))
}
