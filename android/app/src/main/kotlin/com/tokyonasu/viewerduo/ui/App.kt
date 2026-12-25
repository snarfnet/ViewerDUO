package com.tokyonasu.viewerduo.ui

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.tokyonasu.viewerduo.core.Book
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.data.Library
import com.tokyonasu.viewerduo.data.Prefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * What a picture of the app should show, when one is being taken: asked for with the app's start, never by a reader.
 * [shot]: at the shelf "shelf" or "settings"; in a book "reader", "curl", "hand", "auto", "look", "controls", "running"
 * or "zoom".
 */
data class Demo(val shot: String, val book: String, val page: Int) {
    /** The picture is one of the shelf: no book is opened for it. */
    val atShelf: Boolean get() = shot == "shelf" || shot == "settings"

    companion object {
        fun from(shot: String?, book: String?, page: Int): Demo? = if (shot == null) null else Demo(shot, book ?: "guide", page)
    }
}

/** The kinds of file the picker offers. A comic's ZIP often calls itself nothing in particular. */
private val READABLE = arrayOf(
    "text/plain", "application/pdf", "application/zip", "application/x-cbz", "application/vnd.comicbook+zip", "application/octet-stream",
)

@Composable
fun App(
    library: Library, prefs: Prefs, resumed: Boolean, hingeX: Double?, hingeGap: Double, demo: Demo?, incoming: Uri?, onIncomingTaken: () -> Unit,
    showBars: (Boolean) -> Unit, lightDesk: (Boolean) -> Unit, keys: (((Int, android.view.KeyEvent) -> Boolean)?) -> Unit,
) {
    // The book that lies open, by its name on the shelf. Kept when the system puts the app away to make room: a
    // reader who comes back finds the book open, not the shelf.
    var openId by rememberSaveable { mutableStateOf(demo?.takeIf { !it.atShelf }?.let { "sample-" + it.book }) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val desk = prefs.choices.desk

    fun bring(files: List<Uri>) {
        if (files.isEmpty()) return
        scope.launch {
            busy = true
            var last: Book? = null
            var refused = 0
            for (file in files) {
                val book = withContext(Dispatchers.IO) { library.bring(file) }
                if (book != null) {
                    // A file that stands on the shelf already comes back as the book it is: nothing to add.
                    if (library.shelf[book.id] == null) library.add(book)
                    last = book
                } else {
                    refused++
                }
            }
            busy = false
            if (refused > 0) {
                problem = L10n.t(
                    "読めないファイルがありました。読めるのは、テキスト（TXT）、PDF、画像のZIP・CBZです。",
                    "Some files could not be read. Viewer DUO reads plain text (TXT), PDF, and pictures in a ZIP or CBZ.",
                )
            }
            // One book brought in is a book the reader wants to open.
            if (files.size == 1 && last != null) openId = last.id
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { bring(it) }
    LaunchedEffect(incoming) {
        if (incoming != null) {
            onIncomingTaken()
            bring(listOf(incoming))
        }
    }
    LaunchedEffect(desk) { lightDesk(desk.isLight) }
    LaunchedEffect(openId == null) { if (openId == null) showBars(true) }
    BackHandler(enabled = problem != null) { problem = null }

    Crossfade(openId, animationSpec = tween(260), label = "book") { id ->
        // The book as it stood when it was opened: what changes while it is read (the place, the day) does not make
        // another book of it.
        val book = remember(id) { id?.let { library.shelf[it] } }
        if (book == null) {
            // A book that was open when the app was put away may be gone from the shelf since.
            if (id != null) LaunchedEffect(id) { if (openId == id) openId = null }
            ShelfScreen(
                library = library, prefs = prefs, busy = busy, problem = problem, demo = demo, onProblemSeen = { problem = null },
                onOpen = { openId = it.id }, onAdd = { picker.launch(READABLE) },
            )
        } else {
            ReaderScreen(
                book = book, library = library, prefs = prefs, resumed = resumed, hingeX = hingeX, hingeGap = hingeGap,
                demo = demo?.takeIf { "sample-" + it.book == book.id }, showBars = showBars, keys = keys, onClose = { openId = null },
            )
        }
    }
}
