package com.tokyonasu.viewerduo.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** What kind of file a book is. */
enum class BookKind(val id: String) {
    TEXT("text"), PDF("pdf"), PICTURES("pictures");

    companion object {
        fun of(id: String) = entries.firstOrNull { it.id == id } ?: TEXT

        /** By the end of a file's name; null for what the app cannot read. */
        fun forFile(name: String): BookKind? = when (name.substringAfterLast('.', "").lowercase()) {
            "txt", "text" -> TEXT
            "pdf" -> PDF
            "zip", "cbz" -> PICTURES
            else -> null
        }
    }
}

/** One book on the shelf, as it is written down between two visits. */
@Serializable
data class Book(
    val id: String,
    val title: String,
    val author: String = "",
    val kind: String = "text",
    /** The file's name in the folder of books; for a book that came with the app, "asset:" and its name there. */
    val file: String,
    val added: Long = 0,
    /** When it was last read; 0: never opened. */
    val opened: Long = 0,
    /** Where the reader is: for a text the character the page begins with, for other books the page. */
    val place: Int = 0,
    /** How much has been read, 0 to 1. */
    val progress: Double = 0.0,
    /** Columns from right to left for this book, whatever the setting says; null: as the setting says. */
    val vertical: Boolean? = null,
    /** Pages of pictures follow from right to left. */
    val rtl: Boolean = false,
) {
    val isSample: Boolean get() = file.startsWith(ASSET)
    val bookKind: BookKind get() = BookKind.of(kind)

    companion object {
        const val ASSET = "asset:"
    }
}

/** All the books, and what of the samples has been put out already. */
@Serializable
data class Shelf(
    val version: Int = 1,
    val books: List<Book> = emptyList(),
    /** Samples once put on the shelf are not put there again after the reader removed them. */
    val samples: List<String> = emptyList(),
) {
    /** Last read first; books never opened follow, the newest first. */
    val sorted: List<Book> get() = books.sortedWith(compareByDescending<Book> { it.opened }.thenByDescending { it.added })

    /** The book to go on with: the one read last, unless it is finished or was never begun. */
    val current: Book? get() = books.filter { it.opened > 0 && it.progress < 0.995 }.maxByOrNull { it.opened }

    operator fun get(id: String): Book? = books.firstOrNull { it.id == id }

    fun with(book: Book): Shelf = copy(books = if (books.any { it.id == book.id }) books.map { if (it.id == book.id) book else it } else books + book)

    fun without(id: String): Shelf = copy(books = books.filter { it.id != id })

    fun changed(id: String, change: (Book) -> Book): Shelf = copy(books = books.map { if (it.id == id) change(it) else it })

    fun encoded(): String = json.encodeToString(serializer(), this)

    companion object {
        private val json = Json { ignoreUnknownKeys = true; encodeDefaults = false; prettyPrint = false }

        /** A list that cannot be read is an empty shelf, not a crash: the books themselves are still in their folder. */
        fun decoded(text: String?): Shelf = try {
            if (text.isNullOrBlank()) Shelf() else json.decodeFromString(serializer(), text)
        } catch (e: Exception) {
            Shelf()
        }
    }
}

/** The name of the book and of its author, where a text begins with them (as the files of Aozora Bunko do). */
fun bookNames(chapters: List<ChapterText>): Pair<String, String>? {
    val first = chapters.firstOrNull() ?: return null
    var title: String? = null
    var author = ""
    for (run in first.titles.all) {
        val words = PlainText.trimSpaces(first.text.substring(run.start, minOf(run.end, first.text.length)).trim('\n'))
        if (words.isEmpty()) continue
        when (TitleLine.of(run.value)) {
            TitleLine.TITLE -> if (title == null) title = words
            TitleLine.NAME -> if (author.isEmpty()) author = words
            else -> {}
        }
    }
    return title?.let { it to author }
}
