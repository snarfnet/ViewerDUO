package com.tokyonasu.viewerduo.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.Rgb
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

fun Rgb.color(alpha: Float = 1f) = Color(r.toFloat(), g.toFloat(), b.toFloat(), alpha)

val Desk.inkColor: Color get() = ink.color()
val Desk.accentColor: Color get() = accent.color()

/** What controls are made of: the desk's own colour, a little lighter, so that they belong to it. */
val Desk.glass: Color
    get() {
        fun mix(a: Double, b: Double) = (a * 0.62 + b * 0.38).toFloat()
        return Color(mix(base.r, highlight.r), mix(base.g, highlight.g), mix(base.b, highlight.b), 0.95f)
    }

/** A sheet of choices lies over the page and lets nothing of it through: letters behind letters cannot be read. */
val Desk.sheet: Color get() = glass.copy(alpha = 1f)

/** The small pictures on buttons. Drawn here rather than borrowed, so that they are all of one hand. */
enum class Glyph { BACK, LIST, TIMER, PLUS, MINUS, PLAY, PAUSE, STOP, CLOSE, TRASH, INFO, LENS, GEAR }

private fun DrawScope.glyph(g: Glyph, color: Color) {
    val s = size.minDimension / 24f
    val pen = 2f * s
    fun line(x1: Float, y1: Float, x2: Float, y2: Float) = drawLine(color, Offset(x1 * s, y1 * s), Offset(x2 * s, y2 * s), pen, StrokeCap.Round)
    when (g) {
        Glyph.BACK -> { line(14.5f, 5f, 8f, 12f); line(8f, 12f, 14.5f, 19f) }
        Glyph.LIST -> {
            for (y in listOf(6.5f, 12f, 17.5f)) {
                line(9f, y, 20f, y)
                drawCircle(color, 1.2f * s, Offset(4.6f * s, y * s))
            }
        }
        Glyph.TIMER -> {
            drawCircle(color, 7.4f * s, Offset(12f * s, 13.6f * s), style = Stroke(pen))
            line(12f, 13.6f, 12f, 9.6f)
            line(12f, 13.6f, 14.8f, 15.2f)
            line(9.8f, 3.4f, 14.2f, 3.4f)
        }
        Glyph.PLUS -> { line(12f, 5.5f, 12f, 18.5f); line(5.5f, 12f, 18.5f, 12f) }
        Glyph.MINUS -> line(5.5f, 12f, 18.5f, 12f)
        Glyph.PLAY -> {
            val p = Path()
            p.moveTo(8.5f * s, 5.5f * s)
            p.lineTo(19f * s, 12f * s)
            p.lineTo(8.5f * s, 18.5f * s)
            p.close()
            drawPath(p, color)
        }
        Glyph.PAUSE -> {
            val r = CornerRadius(1.2f * s)
            drawRoundRect(color, Offset(7f * s, 5.5f * s), androidx.compose.ui.geometry.Size(3.6f * s, 13f * s), r)
            drawRoundRect(color, Offset(13.4f * s, 5.5f * s), androidx.compose.ui.geometry.Size(3.6f * s, 13f * s), r)
        }
        Glyph.STOP -> drawRoundRect(color, Offset(6.5f * s, 6.5f * s), androidx.compose.ui.geometry.Size(11f * s, 11f * s), CornerRadius(1.6f * s))
        Glyph.CLOSE -> { line(6.5f, 6.5f, 17.5f, 17.5f); line(17.5f, 6.5f, 6.5f, 17.5f) }
        Glyph.TRASH -> {
            line(5f, 7f, 19f, 7f)
            line(9.5f, 7f, 10.2f, 4.5f); line(10.2f, 4.5f, 13.8f, 4.5f); line(13.8f, 4.5f, 14.5f, 7f)
            line(7f, 7f, 8f, 19.5f); line(8f, 19.5f, 16f, 19.5f); line(16f, 19.5f, 17f, 7f)
        }
        Glyph.INFO -> {
            drawCircle(color, 8.2f * s, Offset(12f * s, 12f * s), style = Stroke(pen))
            line(12f, 11f, 12f, 16.4f)
            drawCircle(color, 1.25f * s, Offset(12f * s, 7.8f * s))
        }
        Glyph.LENS -> {
            drawCircle(color, 6.2f * s, Offset(10.4f * s, 10.4f * s), style = Stroke(pen))
            line(15f, 15f, 19.8f, 19.8f)
            line(7.8f, 10.4f, 13f, 10.4f)
            line(10.4f, 7.8f, 10.4f, 13f)
        }
        Glyph.GEAR -> {
            // A wheel with eight teeth, cut square: round ones would make a sun of it.
            drawCircle(color, 5.4f * s, Offset(12f * s, 12f * s), style = Stroke(2.2f * s))
            for (tooth in 0 until 8) {
                val a = tooth * PI / 4
                val x = cos(a).toFloat()
                val y = sin(a).toFloat()
                drawLine(color, Offset((12f + x * 6.3f) * s, (12f + y * 6.3f) * s), Offset((12f + x * 9.5f) * s, (12f + y * 9.5f) * s), 2.6f * s, StrokeCap.Butt)
            }
        }
    }
}

@Composable
fun GlyphIcon(glyph: Glyph, color: Color, size: Dp = 20.dp, modifier: Modifier = Modifier) {
    Canvas(modifier.size(size)) { glyph(glyph, color) }
}

/** A round button with a small picture, or a letter, on it. */
@Composable
fun GlyphButton(
    desk: Desk, label: String, glyph: Glyph? = null, letter: String? = null, size: Dp = 44.dp, active: Boolean = false, filled: Boolean = true,
    enabled: Boolean = true, onClick: () -> Unit,
) {
    val ink = if (active) desk.onAccent.color() else desk.inkColor.copy(alpha = if (enabled) 0.95f else 0.3f)
    Box(
        Modifier.size(size).clip(CircleShape)
            .background(if (active) desk.accentColor else if (filled) desk.inkColor.copy(alpha = 0.09f) else Color.Transparent)
            .clickable(enabled = enabled, onClickLabel = label, role = Role.Button, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        if (glyph != null) GlyphIcon(glyph, ink, size * 0.46f)
        if (letter != null) Text(letter, color = ink, fontSize = (size.value * 0.4f).sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Serif)
    }
}

/** A round button that goes on counting while it is held down. */
@Composable
fun RepeatButton(desk: Desk, label: String, glyph: Glyph, size: Dp = 42.dp, enabled: Boolean = true, onStep: () -> Unit) {
    val step = rememberUpdatedState(onStep)
    val can = rememberUpdatedState(enabled)
    val scope = rememberCoroutineScope()
    Box(
        Modifier.size(size).clip(CircleShape).background(desk.inkColor.copy(alpha = 0.09f))
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown()
                    if (can.value) step.value()
                    val more = scope.launch {
                        delay(420)
                        while (can.value) {
                            step.value()
                            delay(85)
                        }
                    }
                    waitForUpOrCancellation()
                    more.cancel()
                }
            }
            .semantics {
                contentDescription = label
                role = Role.Button
                onClick { if (can.value) step.value(); true }
            },
        contentAlignment = Alignment.Center,
    ) { GlyphIcon(glyph, desk.inkColor.copy(alpha = if (enabled) 0.95f else 0.3f), size * 0.46f) }
}

/** A pill that is either chosen or not. */
@Composable
fun Chip(desk: Desk, title: String, selected: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.height(34.dp).clip(CircleShape).background(if (selected) desk.accentColor else desk.inkColor.copy(alpha = 0.09f))
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(title, color = if (selected) desk.onAccent.color() else desk.inkColor.copy(alpha = 0.88f), fontSize = 13.sp, fontWeight = FontWeight.Medium, maxLines = 1)
    }
}

/** A bar of controls lying on the desk. */
@Composable
fun Pill(desk: Desk, modifier: Modifier = Modifier, content: @Composable RowScope.() -> Unit) {
    Row(
        modifier.clip(RoundedCornerShape(26.dp)).background(desk.glass).border(0.6.dp, desk.inkColor.copy(alpha = 0.12f), RoundedCornerShape(26.dp)).padding(6.dp),
        verticalAlignment = Alignment.CenterVertically, content = content,
    )
}

@Composable
fun Label(text: String, desk: Desk, size: Int = 15, alpha: Float = 0.95f, weight: FontWeight = FontWeight.Normal, modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE) {
    Text(text, modifier, color = desk.inkColor.copy(alpha = alpha), fontSize = size.sp, fontWeight = weight, maxLines = lines, overflow = TextOverflow.Ellipsis, lineHeight = (size * 1.45f).sp)
}

/** A group inside a panel, with its name above. */
@Composable
fun Group(desk: Desk, title: String?, content: @Composable ColumnScope.() -> Unit) {
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(desk.inkColor.copy(alpha = 0.06f)).padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (title != null) Label(title, desk, 13, 0.6f, FontWeight.Medium)
        content()
    }
}

/**
 * A switch with what it does written beside it. The whole line is the switch: a tap on the words turns it as well, and
 * a reader who has the screen read out hears the words, what they mean and how the switch stands as one thing.
 */
@Composable
fun Toggle(desk: Desk, title: String, hint: String? = null, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.clip(RoundedCornerShape(12.dp)).toggleable(checked, role = Role.Switch, onValueChange = onChange).heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(end = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Label(title, desk, 15)
            if (hint != null) Label(hint, desk, 12, 0.6f)
        }
        Switch(
            checked, null,
            colors = SwitchDefaults.colors(
                checkedThumbColor = desk.onAccent.color(), checkedTrackColor = desk.accentColor, uncheckedThumbColor = desk.inkColor.copy(alpha = 0.7f),
                uncheckedTrackColor = desk.inkColor.copy(alpha = 0.12f), uncheckedBorderColor = desk.inkColor.copy(alpha = 0.3f),
            ),
        )
    }
}

/**
 * A sheet that comes up from below over a darkened page, as wide as a hand's reach on a large screen. A tap beside it
 * sends it away. What is given as its [head] stays where it is while the rest is drawn up beneath it.
 */
@Composable
fun BoxScope.Sheet(
    desk: Desk, visible: Boolean, onClose: () -> Unit, head: (@Composable ColumnScope.() -> Unit)? = null, content: @Composable ColumnScope.() -> Unit,
) {
    AnimatedVisibility(visible, Modifier.fillMaxSize(), enter = fadeIn(tween(160)), exit = fadeOut(tween(200))) {
        Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.28f)).clickable(remember { MutableInteractionSource() }, null, onClick = onClose))
    }
    AnimatedVisibility(
        visible, Modifier.align(Alignment.BottomCenter),
        enter = slideInVertically(tween(260)) { it } + fadeIn(tween(160)), exit = slideOutVertically(tween(220)) { it } + fadeOut(tween(200)),
    ) {
        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing).padding(10.dp), contentAlignment = Alignment.BottomCenter) {
            Column(
                Modifier.widthIn(max = 520.dp).fillMaxWidth().fillMaxHeight(0.78f).padding(top = 30.dp),
                verticalArrangement = Arrangement.Bottom,
            ) {
                val sheet = Modifier.clip(RoundedCornerShape(28.dp)).background(desk.sheet).border(0.6.dp, desk.inkColor.copy(alpha = 0.12f), RoundedCornerShape(28.dp))
                    // Taps on the sheet itself are the sheet's own.
                    .clickable(remember { MutableInteractionSource() }, null) {}
                val grip = Modifier.width(38.dp).height(4.dp).clip(CircleShape).background(desk.inkColor.copy(alpha = 0.25f))
                if (head == null) {
                    Column(sheet.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        Box(grip.align(Alignment.CenterHorizontally))
                        content()
                    }
                } else {
                    Column(sheet) {
                        Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            Box(grip.align(Alignment.CenterHorizontally))
                            head()
                        }
                        // As tall as what is in it, and no taller than the room the head leaves. What is drawn up
                        // goes out of sight below the head softly, not cut off along a ruler.
                        Box(Modifier.weight(1f, fill = false)) {
                            Column(
                                Modifier.verticalScroll(rememberScrollState()).padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 16.dp),
                                verticalArrangement = Arrangement.spacedBy(14.dp), content = content,
                            )
                            Box(Modifier.fillMaxWidth().height(12.dp).background(Brush.verticalGradient(listOf(desk.sheet, desk.sheet.copy(alpha = 0f)))))
                        }
                    }
                }
            }
        }
    }
}

/**
 * A thin track with a round knob: for the place in the book and for the measures of a page. [onChange] while the
 * finger moves, [onDone] when it lets go. [mirrored]: the track begins at the right, as a book read from right to
 * left does.
 */
@Composable
fun Track(
    desk: Desk, label: String, value: Float, range: ClosedFloatingPointRange<Float>, modifier: Modifier = Modifier, mirrored: Boolean = false,
    enabled: Boolean = true, onChange: (Float) -> Unit, onDone: () -> Unit,
) {
    val change = rememberUpdatedState(onChange)
    val done = rememberUpdatedState(onDone)
    val limits = rememberUpdatedState(range)
    val turned = rememberUpdatedState(mirrored)
    val span = (range.endInclusive - range.start).takeIf { it > 0f } ?: 1f
    val part = ((value - range.start) / span).coerceIn(0f, 1f)
    Canvas(
        modifier.height(40.dp)
            .semantics {
                contentDescription = label
                progressBarRangeInfo = ProgressBarRangeInfo(value, range)
                if (enabled) {
                    setProgress { wanted ->
                        change.value(wanted.coerceIn(range))
                        done.value()
                        true
                    }
                }
            }
            .pointerInput(enabled) {
                if (!enabled) return@pointerInput
                val inset = 11.dp.toPx()
                fun at(x: Float): Float {
                    val r = limits.value
                    var t = ((x - inset) / (size.width - inset * 2).coerceAtLeast(1f)).coerceIn(0f, 1f)
                    if (turned.value) t = 1f - t
                    return r.start + (r.endInclusive - r.start) * t
                }
                awaitEachGesture {
                    val down = awaitFirstDown()
                    down.consume()
                    change.value(at(down.position.x))
                    // The finger keeps the track: the sheet beneath does not scroll away with it.
                    drag(down.id) {
                        it.consume()
                        change.value(at(it.position.x))
                    }
                    done.value()
                }
            },
    ) {
        val inset = 11.dp.toPx()
        val y = size.height / 2
        val left = inset
        val right = size.width - inset
        val knob = if (mirrored) right - (right - left) * part else left + (right - left) * part
        val faint = desk.inkColor.copy(alpha = if (enabled) 0.20f else 0.10f)
        drawLine(faint, Offset(left, y), Offset(right, y), 3.dp.toPx(), StrokeCap.Round)
        if (enabled) {
            drawLine(desk.accentColor, Offset(if (mirrored) right else left, y), Offset(knob, y), 3.dp.toPx(), StrokeCap.Round)
            drawCircle(Color.Black.copy(alpha = 0.22f), 10.dp.toPx(), Offset(knob, y + 1.dp.toPx()))
            drawCircle(desk.accentColor, 9.dp.toPx(), Offset(knob, y))
            drawCircle(desk.onAccent.color(0.28f), 3.dp.toPx(), Offset(knob, y))
        }
    }
}

@Composable
fun Gap(width: Dp = 0.dp, height: Dp = 0.dp) = Spacer(Modifier.width(width).height(height))
