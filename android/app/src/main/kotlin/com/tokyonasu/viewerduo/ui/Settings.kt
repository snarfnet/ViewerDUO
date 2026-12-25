package com.tokyonasu.viewerduo.ui

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tokyonasu.viewerduo.book.Look
import com.tokyonasu.viewerduo.book.TextSource
import com.tokyonasu.viewerduo.core.AutoPace
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.core.PlainText
import com.tokyonasu.viewerduo.core.Size
import com.tokyonasu.viewerduo.data.Choices
import com.tokyonasu.viewerduo.data.Prefs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

// What a reader chooses once for every book. The same lines stand in the sheet a book brings up over its page and in
// the one the shelf brings up while no book lies open.

/** The paper the books are printed on. */
@Composable
fun PaperGroup(desk: Desk, prefs: Prefs) {
    val c = prefs.choices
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
}

/**
 * The size of the letters and the room around them. [direction]: the line that says which way the lines run, for the
 * one book that lies open or for all that have not been told.
 */
@Composable
fun LettersGroup(desk: Desk, prefs: Prefs, direction: @Composable () -> Unit) {
    val c = prefs.choices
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
        direction()
    }
}

/** How the pages are turned. */
@Composable
fun TurningGroup(desk: Desk, prefs: Prefs) {
    val c = prefs.choices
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
}

/** Shorter and longer, for the time a page stays when the book turns its own pages. */
@Composable
fun PaceSteps(desk: Desk, prefs: Prefs) {
    val seconds = prefs.choices.autoSeconds
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        RepeatButton(desk, L10n.t("短くする", "Shorter"), Glyph.MINUS, enabled = seconds > AutoPace.SHORTEST) {
            prefs.change { it.copy(autoSeconds = AutoPace.step(it.autoSeconds, -1)) }
        }
        RepeatButton(desk, L10n.t("長くする", "Longer"), Glyph.PLUS, enabled = seconds < AutoPace.LONGEST) {
            prefs.change { it.copy(autoSeconds = AutoPace.step(it.autoSeconds, 1)) }
        }
    }
}

/**
 * Everything that is chosen once for all books, for the shelf, where no book lies open. No page is to be seen there,
 * so a sample of one shows what the choices make of it: [withSample] where the sheet has not put it at its head.
 */
@Composable
fun SettingsPanel(desk: Desk, prefs: Prefs, withSample: Boolean) {
    val c = prefs.choices
    if (withSample) SamplePage(desk, c, 116.dp)
    PaperGroup(desk, prefs)
    LettersGroup(desk, prefs) {
        Toggle(
            desk, L10n.t("縦書きを標準にする", "Vertical writing by default"),
            L10n.t(
                "向きを決めていない本を、右から左へ進む縦の行で組みます。本を開けば、その本だけ変えられます。",
                "Books whose direction you have not chosen are set in columns that run from right to left. Open a book to change it for that book alone.",
            ),
            c.vertical,
        ) { on -> prefs.change { it.copy(vertical = on) } }
    }
    TurningGroup(desk, prefs)
    Group(desk, L10n.t("自動でめくる", "Turn pages automatically")) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).padding(end = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Label(AutoPace.every(c.autoSeconds), desk, 18, weight = FontWeight.SemiBold)
                Label(
                    L10n.t("1ページにかける時間。本を開いて、時計のボタンから始めます。", "The time each page stays. Open a book and start with the clock button."),
                    desk, 12, 0.6f,
                )
            }
            PaceSteps(desk, prefs)
        }
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            for (s in AutoPace.usual) Chip(desk, L10n.t("${s}秒", "${s}s"), c.autoSeconds == s) { prefs.change { it.copy(autoSeconds = s) } }
        }
    }
    Group(desk, L10n.t("机", "Desk")) { Row(Modifier.horizontalScroll(rememberScrollState())) { DeskChoice(desk, prefs) } }
}

/** A track that sets the pages anew only when the finger lets go: a long book is not set thirty times a second. */
@Composable
fun Dial(desk: Desk, title: String, value: Double, range: ClosedFloatingPointRange<Double>, set: (Double) -> Unit) {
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

/**
 * The head of a page as the choices make it: the paper, the letters at the size they have in a book, the room around
 * them, the way the lines run. Printed by the typesetter and the press that print the books, so that what is seen
 * here is what a book will look like.
 */
@Composable
fun SamplePage(desk: Desk, choices: Choices, height: Dp) {
    val look = choices.look(null)
    val words = L10n.t("見本", "Sample page")
    val shape = RoundedCornerShape(7.dp)
    BoxWithConstraints(
        Modifier.fillMaxWidth().height(height).clip(shape).background(look.paper.background.color())
            .border(0.6.dp, desk.inkColor.copy(alpha = 0.22f), shape).semantics { contentDescription = words },
    ) {
        val density = LocalDensity.current.density
        val w = constraints.maxWidth
        val h = constraints.maxHeight
        val japanese = L10n.isJa
        // Printed away from the main thread. Until the new sheet is dry the one before it stays.
        val picture by produceState<ImageBitmap?>(null, look.paper, look.style, w, h, japanese) {
            value = withContext(Dispatchers.Default) { SamplePrint.head(look, japanese, w, h, density) }?.asImageBitmap() ?: value
        }
        // Dot for dot, from its head: a sheet printed for another size (the telephone was turned) is cut off at the edge.
        Box(Modifier.fillMaxSize().drawBehind { picture?.let { drawImage(it) } })
        // The page goes on below: the line the sample ends in goes out of sight softly, not cut through.
        val paper = look.paper.background.color()
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(26.dp).background(Brush.verticalGradient(listOf(paper.copy(alpha = 0f), paper))))
    }
}

/** Prints the sample. One at a time: the choices may change again while a sheet is still being printed. */
private object SamplePrint {
    private var source: TextSource? = null
    private var inJapanese: Boolean? = null

    @Synchronized
    fun head(look: Look, japanese: Boolean, width: Int, height: Int, density: Float): Bitmap? {
        if (width <= 0 || height <= 0) return null
        return try {
            val text = source?.takeIf { inJapanese == japanese } ?: TextSource("", PlainText.chapters(if (japanese) JA else EN, "")).also {
                source = it
                inJapanese = japanese
            }
            // A page as wide as the sample and of a book's shape, of which the head is shown.
            val across = width / density.toDouble()
            text.prepare(Size(across, across * text.aspect), look)
            text.head(0, width, height, look)
        } catch (e: Exception) {
            null
        }
    }

    // The first lines of the two stories that stand on a new shelf.
    private const val JA = "　二人の若い紳士《しんし》が、すっかりイギリスの兵隊のかたちをして、ぴかぴかする鉄砲《てっぽう》をかついで、" +
        "白熊《しろくま》のような犬を二｜疋《ひき》つれて、だいぶ山奥《やまおく》の、木の葉のかさかさしたとこを、こんなことを云《い》いながら、あるいておりました。\n" +
        "「ぜんたい、ここらの山は怪《け》しからんね。鳥も獣《けもの》も一疋も居やがらん。なんでも構わないから、早くタンタアーンと、やって見たいもんだなあ。」\n" +
        "「鹿《しか》の黄いろな横っ腹なんぞに、二三発お見舞《みまい》もうしたら、ずいぶん痛快だろうねえ。くるくるまわって、それからどたっと倒《たお》れるだろうねえ。」\n"
    private const val EN = "Every afternoon, as they were coming from school, the children used to go and play in the Giant’s garden.\n\n" +
        "It was a large lovely garden, with soft green grass. Here and there over the grass stood beautiful flowers like stars, and there were " +
        "twelve peach-trees that in the spring-time broke out into delicate blossoms of pink and pearl, and in the autumn bore rich fruit. " +
        "The birds sat on the trees and sang so sweetly that the children used to stop their games in order to listen to them.\n"
}
