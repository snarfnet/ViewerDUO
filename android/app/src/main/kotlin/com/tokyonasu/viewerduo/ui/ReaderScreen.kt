package com.tokyonasu.viewerduo.ui

import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.tokyonasu.viewerduo.book.PageSource
import com.tokyonasu.viewerduo.core.AutoPace
import com.tokyonasu.viewerduo.core.Book
import com.tokyonasu.viewerduo.core.BookKind
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.data.Library
import com.tokyonasu.viewerduo.data.Prefs
import com.tokyonasu.viewerduo.gl.CurlView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt

private enum class Panel { NONE, CONTENTS, LOOK, AUTO }

/** A book lying open on the desk, and everything around it. */
@Composable
fun ReaderScreen(
    book: Book, library: Library, prefs: Prefs, resumed: Boolean, hingeX: Double?, hingeGap: Double, demo: Demo?, showBars: (Boolean) -> Unit,
    keys: (((Int, KeyEvent) -> Boolean)?) -> Unit, onClose: () -> Unit,
) {
    val choices = prefs.choices
    val desk = choices.desk
    // The book as the shelf has it now: its direction can be changed while it is read.
    val live = library.shelf[book.id] ?: book
    val look = choices.look(live)

    var source by remember { mutableStateOf<PageSource?>(null) }
    var failed by remember { mutableStateOf(false) }
    var view by remember { mutableStateOf<CurlView?>(null) }
    var page by remember { mutableIntStateOf(0) }
    var count by remember { mutableIntStateOf(0) }
    var chrome by remember { mutableStateOf(demo == null || demo.shot == "auto" || demo.shot == "look" || demo.shot == "controls" || demo.shot == "zoom") }
    var panel by remember { mutableStateOf(if (demo?.shot == "auto") Panel.AUTO else if (demo?.shot == "look") Panel.LOOK else Panel.NONE) }
    var turning by remember { mutableStateOf(demo?.shot == "running") }
    var paused by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var scrub by remember { mutableStateOf<Float?>(null) }
    var staged by remember { mutableStateOf(false) }
    // How many times its size the page is looked at, and whether that has just changed.
    var zoom by remember { mutableDoubleStateOf(1.0) }
    var zoomSeen by remember { mutableStateOf(false) }

    // The file is read away from the main thread; a long text takes a moment. A reader who has left before it was
    // read leaves nobody to close it: whichever comes later, the reading or the leaving, closes it then.
    val unclaimed = remember { AtomicReference<PageSource?>(null) }
    val left = remember { AtomicBoolean(false) }
    LaunchedEffect(book.id) {
        val opened = withContext(Dispatchers.IO) {
            library.open(book).also { s ->
                unclaimed.set(s)
                if (left.get()) unclaimed.getAndSet(null)?.close()
            }
        }
        if (opened == null) failed = true else source = opened
    }
    LaunchedEffect(source, view) {
        val s = source
        val v = view
        if (s != null && v != null) {
            // From here on the page view closes the book, when it is put away itself.
            unclaimed.set(null)
            v.open(s, live.place, look)
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            left.set(true)
            unclaimed.getAndSet(null)?.let { s -> Thread { s.close() }.start() }
        }
    }
    LaunchedEffect(resumed, view) { if (resumed) view?.onResume() else view?.onPause() }
    LaunchedEffect(chrome, panel) { showBars(chrome || panel != Panel.NONE) }
    LaunchedEffect(notice) {
        if (notice != null) {
            delay(2200)
            notice = null
        }
    }

    // Pages that turn themselves: every page gets its whole time, also after the reader turned one by hand.
    LaunchedEffect(turning, paused, choices.autoSeconds, page, resumed) {
        if (!turning || paused || !resumed) return@LaunchedEffect
        delay(choices.autoSeconds * 1000L)
        // Not out of the reader's fingers, and not while a text is being set: the page turns when it is free.
        var v = view
        while (v != null && (v.isLoading || v.isBusy)) {
            delay(250)
            v = view
        }
        // No page left to turn: the book has been read.
        if (v == null || !v.turn(1)) turning = false
    }
    // A page that is to turn by itself must not find the screen gone dark.
    LaunchedEffect(turning, paused, view) { view?.keepScreenOn = turning && !paused }

    // How close the reader has come is said for a moment whenever it changes, and stays while the controls are out.
    LaunchedEffect(zoom) {
        if (zoom > 1.0) {
            zoomSeen = true
            delay(1800)
        }
        zoomSeen = false
    }

    // A keyboard's keys are the page's while no sheet lies over it: the first arrow pressed turns a page already.
    LaunchedEffect(view, panel == Panel.NONE) { if (panel == Panel.NONE) view?.requestFocus() }

    // Keys nothing on the screen wanted: the arrows turn the pages, the keys for larger and smaller look closer, and
    // the buttons for the volume turn the pages if the reader chose that.
    DisposableEffect(view, choices.volumeKeys, panel == Panel.NONE) {
        val v = view
        if (v != null && panel == Panel.NONE) {
            keys { code, event ->
                when (code) {
                    KeyEvent.KEYCODE_VOLUME_DOWN -> choices.volumeKeys && run { v.turn(1); true }
                    KeyEvent.KEYCODE_VOLUME_UP -> choices.volumeKeys && run { v.turn(-1); true }
                    else -> v.key(code, event.isCtrlPressed)
                }
            }
        } else {
            keys(null)
        }
        onDispose { keys(null) }
    }

    // For pictures of the app: the page as it should be seen, once the book has been set.
    LaunchedEffect(count, view) {
        val v = view
        if (demo != null && !staged && v != null && count > 1 && !v.isLoading) {
            staged = true
            if (demo.page >= 0) v.jump(demo.page)
            delay(600)
            when (demo.shot) {
                "curl" -> v.holdHalfTurned()
                "hand" -> v.holdHandTurning()
                "zoom" -> v.holdCloseUp(2.4, 0.42, 0.3)
            }
        }
    }

    BackHandler {
        if (panel != Panel.NONE) panel = Panel.NONE else onClose()
    }
    DisposableEffect(Unit) { onDispose { showBars(true) } }

    // The page says which one it is, for a reader who listens and for the tests that walk through the app.
    val pageWords = L10n.t("本のページ", "Book page") + " ${page + 1} / $count" +
        if (zoom > 1.0) L10n.t("、${times(zoom)}倍に拡大", ", enlarged ${times(zoom)} times") else ""
    Box(Modifier.fillMaxSize()) {
        AndroidView(
            factory = { context ->
                CurlView(context).also { v ->
                    v.onPage = { p, c ->
                        page = p
                        count = c
                        if (!v.isLoading && c > 0) {
                            val place = v.currentPlace()
                            val read = if (c <= 1) 1.0 else p.toDouble() / (c - 1)
                            library.change(book.id) { it.copy(place = place, progress = read, opened = System.currentTimeMillis()) }
                        }
                    }
                    v.onTap = { if (panel != Panel.NONE) panel = Panel.NONE else chrome = !chrome }
                    v.onTurnBegan = { chrome = false }
                    v.onBlocked = { way -> notice = if (way > 0) L10n.t("最後のページです", "This is the last page") else L10n.t("最初のページです", "This is the first page") }
                    v.onZoom = { zoom = it }
                    view = v
                }
            },
            modifier = Modifier.fillMaxSize().semantics { contentDescription = pageWords },
            onRelease = { it.release() },
            update = { v ->
                // The view itself says it too: what stands in for a view of the system is asked there, not here.
                v.contentDescription = pageWords
                v.setLook(look)
                v.setHinge(hingeX, hingeGap)
            },
        )

        if (failed) {
            Column(Modifier.align(Alignment.Center).padding(30.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Label(L10n.t("この本を開けませんでした。", "This book could not be opened."), desk, 16)
                Chip(desk, L10n.t("本棚へ戻る", "Back to the shelf"), true, onClose)
            }
        }

        // Above the page: the way back, and the name of the book.
        AnimatedVisibility(
            chrome, Modifier.align(Alignment.TopStart).windowInsetsPadding(WindowInsets.safeDrawing).padding(10.dp),
            enter = fadeIn(tween(160)) + slideInVertically(tween(200)) { -it / 2 }, exit = fadeOut(tween(160)) + slideOutVertically(tween(200)) { -it / 2 },
        ) {
            Pill(desk) {
                GlyphButton(desk, L10n.t("ライブラリへ戻る", "Back to the shelf"), Glyph.BACK, filled = false, onClick = onClose)
                Column(Modifier.padding(start = 2.dp, end = 16.dp).widthIn(max = 230.dp)) {
                    Text(live.title, color = desk.inkColor, fontSize = 15.sp, fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (live.author.isNotEmpty()) Label(live.author, desk, 11, 0.65f, lines = 1)
                }
            }
        }

        // Below it: where the reader is, and the three things to do.
        Column(
            Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing).padding(10.dp).widthIn(max = 560.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            AnimatedVisibility(notice != null, enter = fadeIn(), exit = fadeOut()) {
                Pill(desk) { Label(notice ?: "", desk, 13, modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) }
            }
            // Looked at closely: how close, and the way back to the whole page.
            AnimatedVisibility(zoom > 1.0 && (chrome || zoomSeen), enter = fadeIn(), exit = fadeOut()) {
                Pill(desk) {
                    Gap(width = 12.dp)
                    GlyphIcon(Glyph.LENS, desk.inkColor.copy(alpha = 0.9f), 17.dp)
                    Label("×${times(zoom)}", desk, 13, weight = FontWeight.Medium, modifier = Modifier.padding(start = 7.dp, end = 4.dp))
                    GlyphButton(desk, L10n.t("ページ全体に戻す", "Back to the whole page"), Glyph.CLOSE, size = 38.dp, filled = false) { view?.wholePage() }
                }
            }
            // While the book turns its own pages a small sign stays, also when everything else is put away.
            AnimatedVisibility(turning, enter = fadeIn(), exit = fadeOut()) {
                Pill(desk) {
                    Gap(width = 10.dp)
                    GlyphIcon(Glyph.TIMER, desk.inkColor.copy(alpha = 0.9f), 16.dp)
                    Label(AutoPace.every(choices.autoSeconds), desk, 13, modifier = Modifier.padding(horizontal = 8.dp))
                    GlyphButton(desk, if (paused) L10n.t("再開", "Resume") else L10n.t("一時停止", "Pause"), if (paused) Glyph.PLAY else Glyph.PAUSE, size = 38.dp, filled = false) { paused = !paused }
                    GlyphButton(desk, L10n.t("自動めくりを止める", "Stop turning pages"), Glyph.CLOSE, size = 38.dp, filled = false) { turning = false }
                }
            }
            AnimatedVisibility(
                chrome, enter = fadeIn(tween(160)) + slideInVertically(tween(200)) { it / 2 }, exit = fadeOut(tween(160)) + slideOutVertically(tween(200)) { it / 2 },
            ) {
                Column(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(desk.glass).border(0.6.dp, desk.inkColor.copy(alpha = 0.12f), RoundedCornerShape(26.dp))
                        .padding(start = 14.dp, end = 10.dp, top = 4.dp, bottom = 8.dp),
                ) {
                    val last = (count - 1).coerceAtLeast(1)
                    val shown = scrub?.roundToInt() ?: page
                    Track(
                        desk, L10n.t("ページ", "Page"), (scrub ?: page.toFloat()).coerceIn(0f, last.toFloat()), 0f..last.toFloat(), Modifier.fillMaxWidth(),
                        // A book read from right to left also runs from right to left here.
                        mirrored = look.style.vertical && live.bookKind == BookKind.TEXT || look.rtl && live.bookKind != BookKind.TEXT,
                        enabled = count > 1, onChange = { scrub = it },
                        onDone = {
                            scrub?.let { view?.jump(it.roundToInt()) }
                            scrub = null
                        },
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Label(if (count > 0) "${shown + 1} / $count" else "…", desk, 13, 0.85f, FontWeight.Medium, Modifier.weight(1f))
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            GlyphButton(desk, L10n.t("目次", "Contents"), Glyph.LIST) { panel = Panel.CONTENTS }
                            GlyphButton(desk, L10n.t("自動でめくる", "Turn pages automatically"), Glyph.TIMER, active = turning) { panel = Panel.AUTO }
                            GlyphButton(desk, L10n.t("表示と設定", "Look and settings"), letter = L10n.t("あ", "Aa")) { panel = Panel.LOOK }
                        }
                    }
                }
            }
        }

        Sheet(desk, panel == Panel.AUTO, { panel = Panel.NONE }) {
            AutoPanel(desk, prefs, turning, start = { seconds ->
                prefs.change { it.copy(autoSeconds = seconds) }
                paused = false
                turning = true
                panel = Panel.NONE
                chrome = false
            }, stop = { turning = false })
        }
        Sheet(desk, panel == Panel.LOOK, { panel = Panel.NONE }) { LookPanel(desk, prefs, live, library) }
        Sheet(desk, panel == Panel.CONTENTS, { panel = Panel.NONE }) {
            val chapters = remember(source, count) { source?.contents() ?: emptyList() }
            Label(L10n.t("目次", "Contents"), desk, 17, weight = FontWeight.SemiBold)
            if (chapters.isEmpty()) Label(L10n.t("この本には章の見出しがありません。", "This book has no chapter headings."), desk, 13, 0.65f)
            for ((title, first) in chapters) {
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) {
                        view?.jump(first)
                        panel = Panel.NONE
                    }.padding(horizontal = 10.dp, vertical = 11.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Label(title, desk, 15, modifier = Modifier.weight(1f), lines = 2)
                    Label("${first + 1}", desk, 13, 0.55f)
                }
            }
        }
    }
}

/** How many times its size, with one place after the point where there is one: 2, 2.5. */
private fun times(zoom: Double): String = if (zoom == Math.rint(zoom)) zoom.toInt().toString() else ((zoom * 10).roundToInt() / 10.0).toString()

/**
 * Pages that turn themselves. The reader says how long a page stays: a few usual times to tap, and any other by the
 * second. Whether a hand turns them is chosen here as well: the pages turn either way.
 */
@Composable
private fun AutoPanel(desk: Desk, prefs: Prefs, turning: Boolean, start: (Int) -> Unit, stop: () -> Unit) {
    val seconds = prefs.choices.autoSeconds
    Label(L10n.t("自動でめくる", "Turn pages automatically"), desk, 17, weight = FontWeight.SemiBold)
    Group(desk, null) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            GlyphButton(
                desk, if (turning) L10n.t("自動めくりを止める", "Stop turning pages") else L10n.t("自動めくりを始める", "Start turning pages"),
                if (turning) Glyph.STOP else Glyph.PLAY, size = 50.dp, active = true,
            ) { if (turning) stop() else start(seconds) }
            Column(Modifier.weight(1f).padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Label(AutoPace.every(seconds), desk, 18, weight = FontWeight.SemiBold)
                Label(L10n.t("1ページにかける時間。＋と－で好きな長さに。", "The time each page stays. Set any length with + and −."), desk, 12, 0.6f)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                RepeatButton(desk, L10n.t("短くする", "Shorter"), Glyph.MINUS, enabled = seconds > AutoPace.SHORTEST) {
                    prefs.change { it.copy(autoSeconds = AutoPace.step(it.autoSeconds, -1)) }
                }
                RepeatButton(desk, L10n.t("長くする", "Longer"), Glyph.PLUS, enabled = seconds < AutoPace.LONGEST) {
                    prefs.change { it.copy(autoSeconds = AutoPace.step(it.autoSeconds, 1)) }
                }
            }
        }
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            for (s in AutoPace.usual) {
                val on = turning && seconds == s
                Chip(desk, L10n.t("${s}秒", "${s}s"), on) { if (on) stop() else start(s) }
            }
        }
        Toggle(
            desk, L10n.t("手でめくる", "A hand turns the page"),
            L10n.t("オンでは手があらわれてめくります。オフにすると、手は出ずにページだけがめくれます。", "On, a hand comes and turns each page. Off, the pages turn without it."),
            prefs.choices.hand,
        ) { on -> prefs.change { it.copy(hand = on) } }
    }
}

/** Paper, letters, the direction of writing, the desk: chosen while the page is looked at. */
@Composable
private fun LookPanel(desk: Desk, prefs: Prefs, book: Book, library: Library) {
    val c = prefs.choices
    val isText = book.bookKind == BookKind.TEXT
    Label(L10n.t("表示と設定", "Look and settings"), desk, 17, weight = FontWeight.SemiBold)
    Group(desk, L10n.t("紙", "Paper")) {
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            for (p in Paper.entries) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Box(
                        Modifier.size(42.dp).clip(CircleShape).background(p.background.color())
                            .border(if (p == c.paper) 2.4.dp else 0.6.dp, if (p == c.paper) desk.accentColor else desk.inkColor.copy(alpha = 0.3f), CircleShape)
                            .clickable(role = Role.RadioButton) { prefs.change { it.copy(paper = p) } }.semantics { contentDescription = p.title },
                        contentAlignment = Alignment.Center,
                    ) { Text(L10n.t("あ", "A"), color = p.text.color(), fontSize = 16.sp, fontFamily = FontFamily.Serif) }
                    Label(p.title, desk, 10, if (p == c.paper) 0.95f else 0.6f, lines = 1)
                }
            }
        }
    }
    if (isText) {
        Group(desk, L10n.t("文字", "Letters")) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Label(L10n.t("文字の大きさ", "Size"), desk, 15, modifier = Modifier.weight(1f))
                RepeatButton(desk, L10n.t("文字を小さく", "Smaller letters"), Glyph.MINUS, enabled = c.fontSize > Prefs.SIZES.start) {
                    prefs.change { it.copy(fontSize = (it.fontSize - 1).coerceIn(Prefs.SIZES)) }
                }
                Label("${c.fontSize.roundToInt()}", desk, 17, weight = FontWeight.SemiBold, modifier = Modifier.padding(horizontal = 14.dp))
                RepeatButton(desk, L10n.t("文字を大きく", "Larger letters"), Glyph.PLUS, enabled = c.fontSize < Prefs.SIZES.endInclusive) {
                    prefs.change { it.copy(fontSize = (it.fontSize + 1).coerceIn(Prefs.SIZES)) }
                }
            }
            Dial(desk, L10n.t("行間", "Line spacing"), c.lineSpacing, Prefs.SPACINGS) { v -> prefs.change { it.copy(lineSpacing = v) } }
            Dial(desk, L10n.t("余白", "Margins"), c.margin, Prefs.MARGINS) { v -> prefs.change { it.copy(margin = v) } }
            Toggle(
                desk, L10n.t("縦書き", "Vertical writing"), L10n.t("この本を、右から左へ進む縦の行で組みます。", "Sets this book in columns that run from right to left."),
                book.vertical ?: c.vertical,
            ) { on -> library.change(book.id) { it.copy(vertical = on) } }
        }
    } else {
        Group(desk, L10n.t("めくる向き", "Direction")) {
            Toggle(desk, L10n.t("右から左へ読む", "Read from right to left"), L10n.t("日本の漫画のように、右のページから読みます。", "Like manga: the right page comes first."), book.rtl) { on ->
                library.change(book.id) { it.copy(rtl = on) }
            }
        }
    }
    Group(desk, L10n.t("めくり", "Turning")) {
        Toggle(
            desk, L10n.t("手でめくる", "A hand turns the page"),
            L10n.t("端をたたいたときと自動めくりのときに、手があらわれてページをめくります。", "When you tap an edge, and when pages turn themselves, a hand comes and turns the page."),
            c.hand,
        ) { on -> prefs.change { it.copy(hand = on) } }
        Toggle(desk, L10n.t("ページの厚み", "Thickness of the book"), null, c.stack) { on -> prefs.change { it.copy(stack = on) } }
        Toggle(
            desk, L10n.t("音量ボタンでめくる", "Volume buttons turn pages"),
            L10n.t("本を開いている間、音量を下げるボタンで次のページへ、上げるボタンで前のページへ進みます。", "While a book is open, volume down goes to the next page and volume up to the one before."),
            c.volumeKeys,
        ) { on -> prefs.change { it.copy(volumeKeys = on) } }
    }
    Group(desk, L10n.t("机", "Desk")) { Row(Modifier.horizontalScroll(rememberScrollState())) { DeskChoice(desk, prefs) } }
}

/** A track that sets the pages anew only when the finger lets go: a long book is not set thirty times a second. */
@Composable
private fun Dial(desk: Desk, title: String, value: Double, range: ClosedFloatingPointRange<Double>, set: (Double) -> Unit) {
    var moving by remember { mutableStateOf<Float?>(null) }
    Row(verticalAlignment = Alignment.CenterVertically) {
        Label(title, desk, 15, modifier = Modifier.width(108.dp), lines = 1)
        Track(
            desk, title, moving ?: value.toFloat(), range.start.toFloat()..range.endInclusive.toFloat(), Modifier.weight(1f),
            onChange = { moving = it },
            onDone = {
                moving?.let { set((it * 20).roundToInt() / 20.0) }
                moving = null
            },
        )
    }
}
