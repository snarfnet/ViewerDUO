package com.tokyonasu.viewerduo.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tokyonasu.viewerduo.core.Book
import com.tokyonasu.viewerduo.core.BookKind
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.data.Library
import com.tokyonasu.viewerduo.data.Prefs
import com.tokyonasu.viewerduo.gl.DeskArt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** The desk, painted once for each size and kept as a picture. Until it is painted, its colour alone. */
@Composable
fun DeskBackground(desk: Desk) {
    BoxWithConstraints(Modifier.fillMaxSize().background(desk.base.color())) {
        val density = LocalDensity.current.density
        val w = constraints.maxWidth
        val h = constraints.maxHeight
        // Painted away from the main thread: the grain of a desk is thousands of strokes.
        val picture by produceState<ImageBitmap?>(null, desk, w, h) {
            value = withContext(Dispatchers.Default) {
                // Half the dots are plenty for something this soft.
                val k = min(1f, 1600f / max(1, max(w, h)))
                DeskArt.bitmap(desk, (w * k).toInt(), (h * k).toInt(), density * k).asImageBitmap()
            }
        }
        Box(Modifier.fillMaxSize().drawBehind { picture?.let { drawImage(it, dstSize = IntSize(size.width.toInt(), size.height.toInt())) } })
    }
}

private class Cloth(val dark: Color, val base: Color, val light: Color)

private val CLOTHS = listOf(
    Cloth(Color(0xFF6E2318), Color(0xFF9A3524), Color(0xFFB04A33)),
    Cloth(Color(0xFF3F4A26), Color(0xFF5C6A3A), Color(0xFF74834C)),
    Cloth(Color(0xFF2A2F5E), Color(0xFF3D4585), Color(0xFF525B9E)),
    Cloth(Color(0xFF4B2A5E), Color(0xFF6A3F82), Color(0xFF82569A)),
    Cloth(Color(0xFF7A5514), Color(0xFFA6781F), Color(0xFFC0923A)),
    Cloth(Color(0xFF1F4F52), Color(0xFF2F7074), Color(0xFF45898D)),
    Cloth(Color(0xFF1F3554), Color(0xFF2E4D78), Color(0xFF446592)),
    Cloth(Color(0xFF4A3524), Color(0xFF6B4E36), Color(0xFF85664B)),
)

private fun clothOf(book: Book): Cloth = when (book.id) {
    "sample-story" -> CLOTHS[0]
    "sample-guide" -> CLOTHS[1]
    else -> CLOTHS[2 + abs(book.id.hashCode() % (CLOTHS.size - 2))]
}

/** A name wholly in kana and kanji stands in a column on its cover, as on a Japanese book. Any other lies across. */
private fun standsInColumn(name: String): Boolean {
    val letters = name.filter { !it.isWhitespace() }
    return letters.isNotEmpty() && letters.length <= 12 && letters.all { it.code >= 0x2E80 }
}

/** Marks that lie down in a column. */
private const val LYING = "ー―—…‥〜～（）「」『』【】〈〉《》-–"

/**
 * A book in cloth, with its name on a paper label: in a column for a Japanese name, across for any other. Everything
 * on it is measured in hundredths of the cover's width, so that a small cover is a large one seen from further away.
 */
@Composable
fun Cover(book: Book, modifier: Modifier = Modifier) {
    val cloth = clothOf(book)
    val shape = RoundedCornerShape(topStart = 2.dp, bottomStart = 2.dp, topEnd = 5.dp, bottomEnd = 5.dp)
    BoxWithConstraints(
        modifier.aspectRatio(COVER).shadow(7.dp, shape).clip(shape)
            // Cloth that is darker towards the spine and lighter towards the fore edge, even between. Laid on in two
            // layers of one step each, which looks the same as one layer of three steps and is not the same to
            // draw: for more than two steps the system's drawing library takes its colours out of lists, and the
            // emulator of the Android tools, drawing without a graphics chip, has gone astray in exactly that and
            // fallen over, the whole telephone with it.
            .background(Brush.horizontalGradient(0f to cloth.dark, 1f / 3 to cloth.base))
            .background(Brush.horizontalGradient(2f / 3 to cloth.light.copy(alpha = 0f), 1f to cloth.light)),
    ) {
        val u = maxWidth / 100
        val density = LocalDensity.current
        fun size(hundredths: Float) = with(density) { (u * hundredths).toSp() }
        // Where the board is hinged to the spine.
        Box(Modifier.fillMaxHeight().width(u * 7).background(Brush.horizontalGradient(listOf(Color.Black.copy(alpha = 0.30f), Color.Black.copy(alpha = 0.04f)))))
        Box(Modifier.fillMaxSize().padding(start = u * 11, end = u * 5, top = u * 5, bottom = u * 5).border(0.6.dp, GILT.copy(alpha = 0.55f), RoundedCornerShape(2.dp)))
        val paper = Color(0xFFF7F0DF)
        val ink = Color(0xFF2A2018)
        if (standsInColumn(book.title)) {
            val letters = book.title.filter { !it.isWhitespace() }
            // The label may be as tall as two thirds of the cover; long names are set smaller to fit.
            val letter = min(13.5f, (100 / COVER * 0.66f - 10) / (letters.length * 1.14f))
            Column(
                Modifier.align(Alignment.TopCenter).padding(top = u * 13, start = u * 6).clip(RoundedCornerShape(1.5.dp)).background(paper)
                    .padding(horizontal = u * 4.5f, vertical = u * 5),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                for (c in letters) {
                    Text(
                        c.toString(), Modifier.height(u * (letter * 1.14f)).rotate(if (c in LYING) 90f else 0f), color = ink, fontSize = size(letter),
                        fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold, lineHeight = size(letter * 1.14f),
                    )
                }
            }
        } else {
            Text(
                book.title,
                Modifier.align(Alignment.TopCenter).padding(top = u * 17, start = u * 15, end = u * 9).clip(RoundedCornerShape(1.5.dp)).background(paper)
                    .padding(horizontal = u * 5, vertical = u * 6),
                color = ink, fontSize = size(if (book.title.length > 28) 9.5f else 11f), fontFamily = FontFamily.Serif, fontWeight = FontWeight.SemiBold,
                textAlign = TextAlign.Center, lineHeight = size(if (book.title.length > 28) 12.5f else 14.5f), maxLines = 5, overflow = TextOverflow.Ellipsis,
            )
        }
        if (book.author.isNotEmpty()) {
            Text(
                book.author, Modifier.align(Alignment.BottomCenter).padding(bottom = u * 9, start = u * 13, end = u * 7), color = GILT.copy(alpha = 0.92f),
                fontSize = size(8.5f), fontFamily = FontFamily.Serif, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/** A cover's width for a height of one. */
private const val COVER = 0.69f
private val GILT = Color(0xFFE9D9A8)

private fun kindName(book: Book): String = when (book.bookKind) {
    BookKind.TEXT -> "TEXT"
    BookKind.PDF -> "PDF"
    BookKind.PICTURES -> L10n.t("画像", "PICTURES")
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ShelfScreen(
    library: Library, prefs: Prefs, busy: Boolean, problem: String?, demo: Demo?, onProblemSeen: () -> Unit, onOpen: (Book) -> Unit, onAdd: () -> Unit,
) {
    val desk = prefs.choices.desk
    val shelf = library.shelf
    var leaving by remember { mutableStateOf<Book?>(null) }
    var about by remember { mutableStateOf(false) }
    var settings by remember { mutableStateOf(demo?.shot == "settings") }
    BackHandler(enabled = leaving != null || about || settings) {
        leaving = null
        about = false
        settings = false
    }
    Box(Modifier.fillMaxSize()) {
        DeskBackground(desk)
        val safe = WindowInsets.safeDrawing.asPaddingValues()
        LazyVerticalGrid(
            columns = GridCells.Adaptive(104.dp), modifier = Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing),
            contentPadding = PaddingValues(start = 18.dp, end = 18.dp, top = 14.dp, bottom = 104.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp), verticalArrangement = Arrangement.spacedBy(22.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f)) {
                        Text("Viewer DUO", color = desk.inkColor, fontSize = 30.sp, fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold)
                        Label(L10n.t("${shelf.books.size}冊の本棚", if (shelf.books.size == 1) "1 book on the shelf" else "${shelf.books.size} books on the shelf"), desk, 13, 0.65f)
                    }
                    // What is chosen once for every book is chosen here as well as inside a book: no book has to
                    // be opened for it.
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        GlyphButton(desk, L10n.t("設定", "Settings"), Glyph.GEAR) { settings = true }
                        GlyphButton(desk, L10n.t("このアプリについて", "About this app"), Glyph.INFO) { about = true }
                    }
                }
            }
            shelf.current?.let { book ->
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp))
                            .background(Brush.linearGradient(listOf(desk.accentColor.copy(alpha = 0.30f), desk.inkColor.copy(alpha = 0.07f))))
                            .border(0.6.dp, desk.inkColor.copy(alpha = 0.14f), RoundedCornerShape(24.dp))
                            .clickable(role = Role.Button) { onOpen(book) }.padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Cover(book, Modifier.width(78.dp))
                        Column(Modifier.padding(start = 16.dp).weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Label(L10n.t("続きから読む", "Continue reading"), desk, 12, 0.7f, FontWeight.Medium)
                            Text(book.title, color = desk.inkColor, fontSize = 19.sp, fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            if (book.author.isNotEmpty()) Label(book.author, desk, 13, 0.7f, lines = 1)
                            Gap(height = 6.dp)
                            Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(desk.inkColor.copy(alpha = 0.16f))) {
                                Box(Modifier.fillMaxHeight().fillMaxWidth(book.progress.toFloat().coerceIn(0.02f, 1f)).clip(CircleShape).background(desk.accentColor))
                            }
                            Label("${(book.progress * 100).toInt()}%", desk, 12, 0.7f)
                        }
                    }
                }
            }
            items(shelf.sorted, key = { it.id }) { book ->
                Column(
                    Modifier.clip(RoundedCornerShape(8.dp))
                        .combinedClickable(onClickLabel = L10n.t("開く", "Open"), onLongClickLabel = L10n.t("本棚から下ろす", "Take down"), onLongClick = { leaving = book }) { onOpen(book) }
                        .semantics { contentDescription = book.title },
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Cover(book, Modifier.fillMaxWidth().padding(horizontal = 4.dp))
                    Gap(height = 9.dp)
                    Label(book.title, desk, 12, 0.95f, FontWeight.Medium, lines = 2)
                    Label(kindName(book), desk, 9, 0.5f)
                }
            }
        }

        // What a thumb reaches first: a new book.
        Box(Modifier.align(Alignment.BottomCenter).padding(safe).padding(bottom = 20.dp)) {
            Row(
                Modifier.shadow(10.dp, CircleShape).clip(CircleShape).background(desk.accentColor).clickable(enabled = !busy, role = Role.Button, onClick = onAdd)
                    .padding(horizontal = 22.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                GlyphIcon(Glyph.PLUS, desk.onAccent.color(), 18.dp)
                Gap(width = 8.dp)
                Text(if (busy) L10n.t("読み込んでいます…", "Reading…") else L10n.t("本を追加", "Add a book"), color = desk.onAccent.color(), fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }

        Sheet(desk, leaving != null, { leaving = null }) {
            val book = leaving
            if (book != null) {
                Label(L10n.t("「${book.title}」を本棚から下ろしますか？", "Take “${book.title}” down from the shelf?"), desk, 17, weight = FontWeight.SemiBold)
                Label(
                    if (book.isSample) L10n.t("サンプルの本です。下ろすと、この端末には戻りません。", "This is a sample. Once taken down it does not come back on this device.")
                    else L10n.t("アプリの中の写しを消します。元のファイルはそのまま残ります。", "The copy inside the app is deleted. Your original file stays where it is."),
                    desk, 13, 0.7f,
                )
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Chip(desk, L10n.t("下ろす", "Take it down"), true) {
                        library.remove(book)
                        leaving = null
                    }
                    Chip(desk, L10n.t("やめる", "Keep it"), false) { leaving = null }
                }
            }
        }
        Sheet(desk, problem != null, onProblemSeen) {
            Label(problem ?: "", desk, 15)
            Chip(desk, L10n.t("わかりました", "All right"), true, onProblemSeen)
        }
        Sheet(desk, about, { about = false }) { About(desk) }
        // No page is to be seen from the shelf, so a sample of one stands at the head of the choices and stays there
        // while they are drawn up beneath it. On a screen too low for that (a telephone held sideways) it goes up
        // with them.
        val tall = LocalConfiguration.current.screenHeightDp >= 600
        Sheet(
            desk, settings, { settings = false },
            head = {
                Label(L10n.t("設定", "Settings"), desk, 17, weight = FontWeight.SemiBold)
                if (tall) SamplePage(desk, prefs.choices, 150.dp)
            },
        ) { SettingsPanel(desk, prefs, withSample = !tall) }
    }
}

/** What the app is, and whose work is in it. */
@Composable
private fun About(desk: Desk) {
    Text("Viewer DUO", color = desk.inkColor, fontSize = 22.sp, fontFamily = FontFamily.Serif, fontWeight = FontWeight.Bold)
    // Which build this is: whoever fetched a newer one can tell here that it went on.
    val context = LocalContext.current
    val version = remember { runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty() }
    if (version.isNotEmpty()) Label(L10n.t("バージョン $version", "Version $version"), desk, 12, 0.6f)
    Label(
        L10n.t(
            "紙の本をめくる感触をそのまま画面に持ち込んだ書籍ビューアです。本はすべて端末内に保存され、外部へ送信されません。",
            "A book viewer that brings the feel of turning real paper to the screen. Your books stay on this device; nothing is sent anywhere.",
        ),
        desk, 13, 0.75f,
    )
    Group(desk, L10n.t("ライセンス", "Licences")) {
        Label(
            L10n.t("ページをめくる手は、次の3Dモデルから描いたものです。", "The hand that turns the pages was drawn from this 3D model:") +
                "\nWebXR Input Profiles “generic-hand” — MIT License, Copyright (c) 2019 Amazon\n\n" + MIT,
            desk, 11, 0.6f,
        )
        Label(
            L10n.t(
                "サンプルの『注文の多い料理店』（宮沢賢治）は青空文庫のテキストによります。“The Selfish Giant”（Oscar Wilde）はパブリックドメインです。",
                "The sample “The Selfish Giant” by Oscar Wilde is in the public domain. The Japanese sample by Kenji Miyazawa comes from Aozora Bunko.",
            ),
            desk, 11, 0.6f,
        )
    }
}

/** The six desks, each shown in its own colours. */
@Composable
fun DeskChoice(desk: Desk, prefs: Prefs) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        for (d in Desk.entries) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Box(
                    Modifier.size(40.dp).clip(CircleShape).background(Brush.linearGradient(listOf(d.highlight.color(), d.base.color(), d.shadow.color())))
                        .border(if (d == desk) 2.4.dp else 0.6.dp, if (d == desk) desk.accentColor else desk.inkColor.copy(alpha = 0.3f), CircleShape)
                        .clickable(role = Role.RadioButton) { prefs.change { it.copy(desk = d) } }.semantics { contentDescription = d.title },
                )
                Label(d.title, desk, 10, if (d == desk) 0.95f else 0.6f, lines = 1)
            }
        }
    }
}

private const val MIT = "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation " +
    "files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, " +
    "publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, " +
    "subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all copies or substantial " +
    "portions of the Software.\n\nTHE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO " +
    "THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE " +
    "LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION " +
    "WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."
