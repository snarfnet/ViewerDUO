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
 * [shot]: "shelf", "reader", "curl", "hand", "auto" or "look".
 */
data class Demo(val shot: String, val book: String, val page: Int) {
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
    showBars: (Boolean) -> Unit, lightDesk: (Boolean) -> Unit,
) {
    var open by remember { mutableStateOf(demo?.takeIf { it.shot != "shelf" }?.let { library.shelf["sample-" + it.book] }) }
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
                    library.add(book)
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
            if (files.size == 1 && last != null) open = last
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
    LaunchedEffect(open == null) { if (open == null) showBars(true) }
    BackHandler(enabled = problem != null) { problem = null }

    Crossfade(open, animationSpec = tween(260), label = "book") { book ->
        if (book == null) {
            ShelfScreen(
                library = library, prefs = prefs, busy = busy, problem = problem, onProblemSeen = { problem = null },
                onOpen = { open = it }, onAdd = { picker.launch(READABLE) },
            )
        } else {
            ReaderScreen(
                book = book, library = library, prefs = prefs, resumed = resumed, hingeX = hingeX, hingeGap = hingeGap,
                demo = demo?.takeIf { "sample-" + it.book == book.id }, showBars = showBars, onClose = { open = null },
            )
        }
    }
}
