package com.tokyonasu.viewerduo.core

import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** How wide words are in the letters of the machine that shows them. */
fun interface Measurer {
    /** The width of [text] in one line across, at [size]. */
    fun width(text: String, size: Double, bold: Boolean, italic: Boolean): Double
}

/** How the reader wants a text set. The numbers are the iPhone app's: points, and parts of the letter's size. */
data class TypeStyle(val fontSize: Double = 17.0, val lineSpacing: Double = 1.7, val margin: Double = 1.0, val vertical: Boolean = false)

/** Which of the paper's inks something is printed in. */
enum class Ink { TEXT, HEADING, MUTED }

/** Some letters to draw, in the points of the page. */
class Piece(
    @JvmField val text: String,
    /** Across: where the letters begin. In a column: its middle. */
    @JvmField val x: Double,
    /** Across: the line the letters stand on. In a column: the head of the piece. */
    @JvmField val y: Double,
    @JvmField val size: Double,
    /** How far the piece reaches along its line. */
    @JvmField val advance: Double,
    @JvmField val mode: Int,
    @JvmField val bold: Boolean,
    @JvmField val ink: Ink,
    /** The characters of the chapter it stands for, or -1 for what is not of the text: readings, the page's number. */
    @JvmField val start: Int,
    @JvmField val end: Int,
) {
    companion object {
        /** Letters in a line across the page. */
        const val ACROSS = 0

        /** One character standing upright in a column, in a square of its size. */
        const val UPRIGHT = 1

        /** Latin words in a column: turned a quarter, reading downward. */
        const val SIDEWAYS = 2

        /** Two or three figures side by side in one square of a column. */
        const val COMBINED = 3
    }
}

class Dot(@JvmField val x: Double, @JvmField val y: Double, @JvmField val radius: Double, @JvmField val ink: Ink)

class Stroke(
    @JvmField val x1: Double, @JvmField val y1: Double, @JvmField val x2: Double, @JvmField val y2: Double,
    @JvmField val width: Double, @JvmField val ink: Ink, @JvmField val alpha: Double,
)

/** A filled shape: x and y of every corner in turn. */
class Fill(@JvmField val points: DoubleArray, @JvmField val ink: Ink)

/** All that is printed on one page. */
class PageLayout(
    val size: Size,
    val pieces: List<Piece>,
    val dots: List<Dot>,
    val strokes: List<Stroke>,
    val fills: List<Fill>,
    val isTitle: Boolean,
    val vertical: Boolean,
)

/** One page of a chapter: which characters it holds and where its lines stand. */
class PageRef internal constructor(
    val chapter: Int,
    val start: Int,
    val end: Int,
    /** The page that names the book and its author. */
    val isTitle: Boolean,
    /** For every line: its paragraph, its first character and the one after its last. */
    internal val lines: IntArray,
    /** For every line: how far from the first edge of the text it begins. */
    internal val places: DoubleArray,
    /** How far the lines of a title page are moved to stand in the middle. */
    internal val shift: Double,
) {
    val lineCount: Int get() = places.size
}

/** Which characters are what, to a typesetter. */
object Letters {
    /** Characters that fill a square: kanji, kana, the punctuation that goes with them. */
    fun isWide(cp: Int): Boolean =
        (cp in 0x2E80..0xA4CF && cp != 0x303F) || cp in 0x1100..0x115F || cp in 0xAC00..0xD7A3 || cp in 0xF900..0xFAFF ||
            cp in 0xFE10..0xFE19 || cp in 0xFE30..0xFE6F || cp in 0xFF01..0xFF60 || cp in 0xFFE0..0xFFE6 ||
            cp in 0x1B000..0x1B2FF || cp in 0x20000..0x3FFFD

    /** Marks that stand alone between words of any script: dashes, dots, arrows, stars. */
    fun isSingle(cp: Int): Boolean = cp == 0x2014 || cp == 0x2015 || cp == 0x2025 || cp == 0x2026 || cp == 0x203B || cp in 0x2190..0x2BFF || cp in 0x1F000..0x1FAFF

    fun isSpace(cp: Int): Boolean = cp == 0x20 || cp == 0x09 || cp == 0xA0 || cp == 0x200B

    private const val NOT_FIRST = "、。，．・：；？！゛゜ヽヾゝゞ々ー）〕］｝〉》」』】’”〙〗｠»〵ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶ‐゠–〜～?!,.:;)]}%"
    private const val NOT_LAST = "（〔［｛〈《「『【‘“〘〖｟«([{"
    private const val HANGING = "、。，．"
    private const val PAIRED = "—―…‥"

    /** No line begins with it. */
    fun notFirst(cp: Int) = cp < 0x10000 && NOT_FIRST.indexOf(cp.toChar()) >= 0

    /** No line ends with it. */
    fun notLast(cp: Int) = cp < 0x10000 && NOT_LAST.indexOf(cp.toChar()) >= 0

    /** A comma or full stop that may stand in the margin when the line is full. */
    fun hangs(cp: Int) = cp < 0x10000 && HANGING.indexOf(cp.toChar()) >= 0

    /** Dashes and dots that come in twos and stay together. */
    fun paired(cp: Int) = cp < 0x10000 && PAIRED.indexOf(cp.toChar()) >= 0

    /** What has to be done to a character in a column when the letters at hand have no forms of their own for it. */
    object Column {
        const val AS_IS = 0

        /** Brackets, dashes, the long vowel mark: turned a quarter. */
        const val TURNED = 1

        /** Commas and full stops: in the upper right corner of the square. */
        const val CORNER = 2

        /** Small kana: a little up and to the right. */
        const val SMALL = 3

        private const val TURN = "（）〔〕［］｛｝〈〉《》「」『』【】〘〙〖〗｟｠ー―—…‥〜～：＝－‐–−→←↑↓"
        private const val IN_CORNER = "、。，．"
        private const val LITTLE = "ぁぃぅぇぉっゃゅょゎゕゖァィゥェォッャュョヮヵヶ"

        fun form(cp: Int): Int = when {
            cp >= 0x10000 -> AS_IS
            TURN.indexOf(cp.toChar()) >= 0 -> TURNED
            IN_CORNER.indexOf(cp.toChar()) >= 0 -> CORNER
            LITTLE.indexOf(cp.toChar()) >= 0 -> SMALL
            else -> AS_IS
        }
    }
}

/**
 * Sets a chapter in lines and pages: kanji and kana square by square, Latin words as wide as they are, no comma at the
 * head of a line, readings beside their words, across the page or in columns from the right.
 *
 * It knows nothing of the machine but how wide words are ([Measurer]); what it gives back ([PageLayout]) only has to be
 * drawn. The measures are the ones the iPhone app sets its pages by.
 */
class Typesetter(private val measurer: Measurer, val style: TypeStyle, val page: Size) {
    private val fs = style.fontSize
    private val vertical = style.vertical
    private val side = max(14.0, page.width * 0.075 * style.margin)
    private val top = max(22.0, page.height * 0.075 * style.margin)
    private val bottom = max(26.0, page.height * 0.085 * style.margin)

    val textLeft: Double get() = side
    val textTop: Double get() = top
    val textWidth = max(20.0, page.width - side * 2)
    val textHeight = max(20.0, page.height - top - bottom)
    val footerY = page.height - bottom * 0.5
    val headerY = top * 0.45

    /** How long a line may be, and how far the lines may go on. */
    private val lineLength = if (vertical) textHeight else textWidth
    private val extent = if (vertical) textWidth else textHeight

    private class Para(
        @JvmField val start: Int,
        @JvmField val end: Int,
        @JvmField val size: Double,
        /** For an empty paragraph: all the room it takes. */
        @JvmField val lineHeight: Double,
        @JvmField val before: Double,
        @JvmField val after: Double,
        @JvmField val align: Int,
        @JvmField val first: Double,
        @JvmField val head: Double,
        @JvmField val tail: Double,
        @JvmField val bold: Boolean,
        @JvmField val ink: Ink,
        @JvmField val role: TitleLine?,
        @JvmField val heading: Int,
    ) {
        val blank: Boolean get() = end == start
    }

    private class Setting(val paras: List<Para>, val alphabetic: Boolean, val measure: Double, val inset: Double)

    private val settings = HashMap<ChapterText, Setting>()

    private fun width(text: String, size: Double, bold: Boolean = false): Double = measurer.width(text, size, bold, false)

    /** Kanji and kana by the square, the rest as the machine's letters have it. */
    private fun plainWidth(text: String, size: Double, bold: Boolean): Double {
        var w = 0.0
        var i = 0
        var run = -1
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (Letters.isWide(cp)) {
                if (run >= 0) w += width(text.substring(run, i), size, bold)
                run = -1
                w += size
            } else if (run < 0) {
                run = i
            }
            i += Character.charCount(cp)
        }
        if (run >= 0) w += width(text.substring(run), size, bold)
        return w
    }

    // The paragraphs and what holds for each

    private fun setting(chapter: ChapterText): Setting = settings.getOrPut(chapter) {
        val text = chapter.text
        // Furigana needs room between the lines.
        val lineH = fs * (if (chapter.ruby.isEmpty()) style.lineSpacing else max(style.lineSpacing, 1.65))
        val paraSpace = fs * 0.45
        // Alphabetic text is indented as in a novel.
        var seen = 0
        var wide = 0
        var i = 0
        while (i < text.length && seen < 400) {
            val cp = text.codePointAt(i)
            i += Character.charCount(cp)
            seen++
            if (cp > 0x2E7F) wide++
        }
        val alphabetic = !vertical && wide * 5 < seen
        val firstIndent = if (alphabetic) fs * 1.2 else 0.0
        // Without hyphenation, even right edges tear holes into short lines.
        val sides = if (alphabetic && textWidth < fs * 23) START else JUSTIFY
        // Kanji stand in squares: a line holds a whole number of them, and what is left over is shared by the two margins.
        val measure = if (alphabetic) lineLength else max(fs, floor(lineLength / fs + 1e-6) * fs)
        fun inset(characters: Int) = min(characters * fs, lineLength * 0.36)

        val paras = ArrayList<Para>()
        var pos = 0
        // The paragraph a chapter opens with, or the first below a heading, is not indented.
        var opening = true
        while (pos < text.length) {
            var end = pos
            while (end < text.length && text[end] != '\n' && text[end] != '\u2029') end++
            val start = pos
            pos = min(text.length, end + 1)
            val heading = chapter.headings[start] ?: 0
            val center = chapter.centered[start] == true
            val quote = chapter.quotes[start] == true
            val role = chapter.titles[start]?.let { TitleLine.of(it) }
            if (role != null) {
                paras.add(titleLine(role, chapter, start, end))
                continue
            }
            if (end == start) {
                // Paragraphs that are indented need only a hint of the empty line between them.
                paras.add(Para(start, end, fs, if (alphabetic) lineH * 0.42 else lineH + paraSpace, 0.0, 0.0, START, 0.0, 0.0, 0.0, false, Ink.TEXT, null, 0))
                continue
            }
            val atOpening = opening
            opening = heading > 0
            if (chapter.small[start] == true) {
                // The small print of a file's own notes.
                paras.add(Para(start, end, fs * 0.72, lineH * 0.74, 0.0, 0.0, START, 0.0, 0.0, 0.0, false, Ink.MUTED, null, 0))
                continue
            }
            // Notes in the text move a line in, or to the far end; on a narrow page not as far as on the paper they were made for.
            val indent = if (heading > 0) null else chapter.indents[start]
            val up = if (heading > 0) null else chapter.ends[start]
            if (indent != null || up != null) {
                paras.add(
                    Para(start, end, fs, lineH, 0.0, paraSpace, if (up != null) END else sides, inset((indent ?: 0) / 100), inset((indent ?: 0) % 100), inset(up ?: 0), false, Ink.TEXT, null, 0),
                )
                continue
            }
            if (heading > 0 || center || quote) {
                val scale = when (heading) {
                    0 -> 1.0
                    1 -> 1.55
                    2 -> 1.35
                    3 -> 1.2
                    else -> 1.08
                }
                paras.add(
                    Para(
                        start, end, fs * scale,
                        if (heading > 0) fs * scale * max(1.25, style.lineSpacing * 0.9) else lineH,
                        if (heading > 0) fs else 0.0,
                        if (heading > 0) fs * 0.9 else paraSpace,
                        if (center || heading in 1..2) CENTER else sides,
                        if (quote) fs * 1.5 else if (center || heading > 0) 0.0 else firstIndent,
                        if (quote) fs * 1.5 else 0.0, 0.0,
                        heading > 0, if (heading > 0) Ink.HEADING else Ink.TEXT, null, heading,
                    ),
                )
                continue
            }
            paras.add(Para(start, end, fs, lineH, 0.0, paraSpace, sides, if (atOpening) 0.0 else firstIndent, 0.0, 0.0, false, Ink.TEXT, null, 0))
        }
        Setting(paras, alphabetic, measure, (lineLength - measure) / 2)
    }

    /** The name of the book in large letters, its author smaller and, down the page, further down. */
    private fun titleLine(role: TitleLine, chapter: ChapterText, start: Int, end: Int): Para {
        val size = fs * (if (role == TitleLine.TITLE) 1.8 else if (role == TitleLine.NAME) 1.12 else 0.92)
        // Long titles are lettered a little smaller rather than broken with a character or two left over.
        var fits = size
        var inset = 0.0
        if (role == TitleLine.TITLE) {
            val words = chapter.text.substring(start, end).trim()
            val wide = plainWidth(words, size, true)
            if (wide > lineLength * 0.96) {
                fits = max(fs * 1.25, size * lineLength * 0.96 / wide)
                // Too long for one line even so, on a narrow page: then it stands on two or more of about the same length.
                val still = wide * fits / size
                if (still > lineLength * 0.96) {
                    val lines = ceil(still / (lineLength * 0.96))
                    inset = max(0.0, (lineLength - (still / lines + fits * 1.6)) / 2)
                }
            }
        }
        val down = vertical && role == TitleLine.NAME
        return Para(
            start, end, fits, fits * 1.45,
            if (role == TitleLine.NAME) fs * 1.3 else 0.0,
            fs * (if (role == TitleLine.TITLE) 1.1 else 0.5),
            if (down) END else CENTER, inset, inset, if (down) fs * 1.6 else inset,
            role == TitleLine.TITLE,
            if (role == TitleLine.TITLE) Ink.HEADING else if (role == TitleLine.NAME) Ink.TEXT else Ink.MUTED,
            role, 0,
        )
    }

    // What a line is made of

    private class Atom(
        @JvmField val start: Int,
        @JvmField val end: Int,
        @JvmField val text: String,
        @JvmField val kind: Int,
        @JvmField val width: Double,
        @JvmField val dotted: Boolean,
        @JvmField val reading: String? = null,
        @JvmField val parts: List<Atom>? = null,
        @JvmField val baseWidth: Double = 0.0,
        @JvmField val readingWidth: Double = 0.0,
    ) {
        val first: Int get() = parts?.firstOrNull()?.first ?: if (text.isEmpty()) 0 else text.codePointAt(0)
        val last: Int get() = parts?.lastOrNull()?.last ?: if (text.isEmpty()) 0 else text.codePointBefore(text.length)
    }

    private fun atoms(chapter: ChapterText, p: Para): ArrayList<Atom> {
        val raw = chapter.text.substring(p.start, p.end)
        val up = if (vertical) TextMarkup.upright(raw) else null
        val s = up?.text ?: raw
        val n = s.length
        // Where figures that share one square end, by where they begin.
        val combined = up?.combined?.takeIf { it.isNotEmpty() }?.let { spans -> IntArray(n).also { a -> for (c in spans) a[c.start] = c.end } }
        val dotted = chapter.dots.within(p.start, p.end)
        var dotAt = 0
        fun isDotted(i: Int): Boolean {
            val at = p.start + i
            while (dotAt < dotted.size && dotted[dotAt].end <= at) dotAt++
            return dotAt < dotted.size && dotted[dotAt].start <= at
        }
        val space = if (n > 0 && (s.indexOf(' ') >= 0 || s.indexOf('\t') >= 0 || s.indexOf('\u00A0') >= 0)) width(" ", p.size, p.bold) else 0.0

        fun plain(from: Int, to: Int, into: MutableList<Atom>, marks: Boolean) {
            var i = from
            while (i < to) {
                val together = combined?.get(i) ?: 0
                if (together in (i + 1)..to) {
                    into.add(Atom(p.start + i, p.start + together, s.substring(i, together), COMBINED, p.size, marks && isDotted(i)))
                    i = together
                    continue
                }
                val cp = s.codePointAt(i)
                val count = Character.charCount(cp)
                if (cp == 0x200B) {
                    into.add(Atom(p.start + i, p.start + i + 1, "", SPACE, 0.0, false))
                } else if (Letters.isSpace(cp)) {
                    into.add(Atom(p.start + i, p.start + i + 1, " ", SPACE, space, false))
                } else if (Letters.isWide(cp)) {
                    into.add(Atom(p.start + i, p.start + i + count, s.substring(i, i + count), WIDE, p.size, marks && isDotted(i)))
                } else if (Letters.isSingle(cp)) {
                    val one = s.substring(i, i + count)
                    into.add(Atom(p.start + i, p.start + i + count, one, SINGLE, if (vertical) p.size else width(one, p.size, p.bold), marks && isDotted(i)))
                } else {
                    var j = i + count
                    while (j < to) {
                        val d = s.codePointAt(j)
                        if (Letters.isSpace(d) || Letters.isWide(d) || Letters.isSingle(d) || (combined?.get(j) ?: 0) > j) break
                        j += Character.charCount(d)
                    }
                    // A compound may be broken after its hyphens.
                    var a = i
                    var b = i + count
                    while (b < j) {
                        if (s[b - 1] == '-' && b - 2 >= a && s[b - 2].isLetter() && s[b].isLetter()) {
                            val part = s.substring(a, b)
                            into.add(Atom(p.start + a, p.start + b, part, WORD, width(part, p.size, p.bold), false))
                            a = b
                        }
                        b++
                    }
                    val word = s.substring(a, j)
                    into.add(Atom(p.start + a, p.start + j, word, WORD, width(word, p.size, p.bold), false))
                    i = j
                    continue
                }
                i += count
            }
        }

        val out = ArrayList<Atom>(n)
        var done = 0
        for (r in chapter.ruby.within(p.start, p.end)) {
            val a = r.start - p.start
            val b = r.end - p.start
            if (a < done) continue
            plain(done, a, out, true)
            val parts = ArrayList<Atom>(b - a)
            plain(a, b, parts, false)
            val base = parts.sumOf { it.width }
            val reading = r.value.text
            val readingWidth = plainWidth(reading, p.size * 0.5, false)
            out.add(Atom(r.start, r.end, "", RUBY, max(base, readingWidth), false, reading, parts, base, readingWidth))
            done = b
        }
        plain(done, n, out, true)
        return out
    }

    /** Whether a line may end before the atom at [k]. */
    private fun mayBreak(atoms: List<Atom>, k: Int): Boolean {
        val before = atoms[k - 1]
        val next = atoms[k]
        if (before.kind == SPACE || next.kind == SPACE) return true
        val a = before.last
        val b = next.first
        if (Letters.notFirst(b) || Letters.notLast(a)) return false
        if (a == b && Letters.paired(a)) return false
        // A dash stays with the word it follows.
        if (before.kind == WORD && next.kind == SINGLE && Letters.paired(b)) return false
        return true
    }

    /** A word in single letters, so that it can be broken anywhere. False if it is one letter already. */
    private fun inLetters(atoms: ArrayList<Atom>, k: Int, p: Para): Boolean {
        val word = atoms[k]
        if (word.kind != WORD || word.text.codePointCount(0, word.text.length) < 2) return false
        atoms.removeAt(k)
        var at = k
        var i = 0
        while (i < word.text.length) {
            val n = Character.charCount(word.text.codePointAt(i))
            val letter = word.text.substring(i, i + n)
            atoms.add(at++, Atom(word.start + i, word.start + i + n, letter, WORD, width(letter, p.size, p.bold), false))
            i += n
        }
        return true
    }

    /**
     * Where the lines of a paragraph begin and end, counted in its atoms: begin, end, begin, end. A word for which no
     * line is long enough, an address for one, is taken apart into its letters here.
     */
    private fun breakLines(atoms: ArrayList<Atom>, p: Para, measure: Double): IntArray {
        val out = IntList()
        var a = 0
        var firstLine = true
        while (a < atoms.size) {
            if (!firstLine) while (a < atoms.size && atoms[a].kind == SPACE) a++
            val n = atoms.size
            if (a >= n) break
            val limit = measure - (if (firstLine) p.first else p.head) - p.tail
            if (atoms[a].width > limit + EPS && inLetters(atoms, a, p)) continue
            var w = 0.0
            var b = a
            // Spaces at the end of a line take no room.
            while (b < n && (b == a || atoms[b].kind == SPACE || w + atoms[b].width <= limit + EPS)) w += atoms[b++].width
            if (b < n) {
                // A comma for which there is no room may stand in the margin.
                var cut = if (atoms[b].kind == WIDE && Letters.hangs(atoms[b].first) && w <= limit + EPS) b + 1 else b
                while (cut < n && cut > a + 1 && !mayBreak(atoms, cut)) cut--
                if (cut < n && cut == a + 1 && !mayBreak(atoms, cut)) {
                    // Nowhere to end the line but inside the word that did not fit.
                    if (inLetters(atoms, b, p)) continue
                    cut = b
                }
                b = cut
            }
            out.add(a)
            out.add(b)
            a = b
            firstLine = false
        }
        return out.toArray()
    }

    // Pages

    /** The pages of a chapter. Text between two of [ChapterText.cuts] is on none; what follows a cut begins a page. */
    fun paginate(index: Int, chapter: ChapterText): List<PageRef> {
        val set = setting(chapter)
        val length = chapter.text.length
        val pages = ArrayList<PageRef>()
        var cutAt = 0
        var start = 0
        while (start < length) {
            val cut = chapter.cuts.getOrNull(cutAt)
            if (cut != null && start >= cut.from) {
                start = max(start, cut.to)
                cutAt++
                continue
            }
            val end = min(length, cut?.from ?: length)
            fill(index, chapter, set, start, end, pages)
            start = end
        }
        // Every chapter needs at least one page so the contents list can point at it.
        if (pages.isEmpty()) pages.add(PageRef(index, 0, 0, false, IntArray(0), DoubleArray(0), 0.0))
        return pages
    }

    private fun paraAt(set: Setting, offset: Int): Int {
        var lo = 0
        var hi = set.paras.size
        while (lo < hi) {
            val mid = (lo + hi) / 2
            if (set.paras[mid].end < offset) lo = mid + 1 else hi = mid
        }
        return lo
    }

    private fun fill(index: Int, chapter: ChapterText, set: Setting, from: Int, to: Int, pages: MutableList<PageRef>) {
        var lines = IntList()
        var places = DoubleList()
        var at = 0.0
        var pageStart = 0

        fun flush(next: Int) {
            if (places.size == 0) return
            val isTitle = pageStart < chapter.titleLength
            var shift = 0.0
            if (isTitle) {
                // The lines of a title page stand in the middle of it, a little above when they run across.
                val firstPara = set.paras[lines[0]]
                val lastPara = set.paras[lines[lines.size - 3]]
                val lastAt = places[places.size - 1]
                shift = if (vertical) {
                    extent / 2 - (places[0] + firstPara.lineHeight / 2 + lastAt + lastPara.lineHeight / 2) / 2
                } else {
                    max(0.0, extent * 0.45 - (lastAt + lastPara.lineHeight / 2 + lastPara.size * 0.38) / 2)
                }
            }
            pages.add(PageRef(index, pageStart, next, isTitle, lines.toArray(), places.toArray(), shift))
            lines = IntList()
            places = DoubleList()
            at = 0.0
        }

        var pi = paraAt(set, from)
        while (pi < set.paras.size) {
            val p = set.paras[pi]
            if (p.start >= to) break
            if (p.blank) {
                // An empty line at the head of a page is no line at all.
                if (places.size > 0) {
                    at += p.lineHeight
                    if (at > extent + EPS) flush(p.start)
                }
                pi++
                continue
            }
            val atoms = atoms(chapter, p)
            val broken = breakLines(atoms, p, set.measure)
            var k = 0
            while (k < broken.size) {
                // Spaces at the end of a line are not of the line.
                var last = broken[k + 1] - 1
                while (last > broken[k] && atoms[last].kind == SPACE) last--
                val s = atoms[broken[k]].start
                val e = atoms[last].end
                if (s >= to) break
                if (s >= from && atoms[last].kind != SPACE) {
                    // A heading keeps the room above it even at the head of a page.
                    val room = if (k == 0 && (places.size > 0 || p.heading > 0)) p.before else 0.0
                    var lineAt = at + room
                    if (lineAt + p.lineHeight > extent + EPS && places.size > 0) {
                        flush(s)
                        lineAt = if (k == 0 && p.heading > 0) p.before else 0.0
                    }
                    if (places.size == 0) pageStart = s
                    lines.add(pi)
                    lines.add(s)
                    lines.add(e)
                    places.add(lineAt)
                    at = lineAt + p.lineHeight
                }
                k += 2
            }
            at += p.after
            pi++
        }
        flush(to)
    }

    // Where everything on a page stands

    private class Builder {
        val pieces = ArrayList<Piece>()
        val dots = ArrayList<Dot>()
        val strokes = ArrayList<Stroke>()
        val fills = ArrayList<Fill>()

        // Squares that follow each other without a gap are drawn as one piece.
        private val run = StringBuilder()
        private var runX = 0.0
        private var runY = 0.0
        private var runSize = 0.0
        private var runBold = false
        private var runInk = Ink.TEXT
        private var runStart = 0
        private var runEnd = 0
        private var runNext = 0.0

        fun across(text: String, x: Double, y: Double, size: Double, advance: Double, bold: Boolean, ink: Ink, start: Int, end: Int, joins: Boolean) {
            if (joins && run.isNotEmpty() && runY == y && runSize == size && runBold == bold && runInk == ink && runEnd == start && kotlin.math.abs(runNext - x) < 0.01) {
                run.append(text)
                runEnd = end
                runNext = x + advance
                return
            }
            flush()
            if (!joins) {
                pieces.add(Piece(text, x, y, size, advance, Piece.ACROSS, bold, ink, start, end))
                return
            }
            run.append(text)
            runX = x
            runY = y
            runSize = size
            runBold = bold
            runInk = ink
            runStart = start
            runEnd = end
            runNext = x + advance
        }

        fun flush() {
            if (run.isEmpty()) return
            pieces.add(Piece(run.toString(), runX, runY, runSize, runNext - runX, Piece.ACROSS, runBold, runInk, runStart, runEnd))
            run.setLength(0)
        }
    }

    /** One line: its atoms from [i0] up to [i1], beginning [lineAt] from the first edge of the text. */
    private fun place(set: Setting, p: Para, atoms: List<Atom>, i0: Int, i1: Int, firstLine: Boolean, lineAt: Double, out: Builder) {
        var e = i1
        while (e > i0 && atoms[e - 1].kind == SPACE) e--
        if (e <= i0) return
        var natural = 0.0
        for (j in i0 until e) natural += atoms[j].width
        val indent = if (firstLine) p.first else p.head
        val limit = set.measure - indent - p.tail
        val hanging = atoms[e - 1].kind == WIDE && Letters.hangs(atoms[e - 1].first) && natural > limit + EPS
        val used = if (hanging) natural - atoms[e - 1].width else natural
        var isLast = true
        for (j in i1 until atoms.size) if (atoms[j].kind != SPACE) {
            isLast = false
            break
        }

        /** Whether the room that is left over may go in front of the atom at [j]. */
        fun opens(j: Int): Boolean {
            if (j <= i0 || atoms[j].kind == SPACE) return false
            if (hanging && j == e - 1) return false
            val before = atoms[j - 1]
            if (set.alphabetic) return before.kind == SPACE
            if (before.kind == WORD && atoms[j].kind == WORD) return false
            if (before.kind != SPACE && before.last == atoms[j].first && Letters.paired(before.last)) return false
            return true
        }

        var each = 0.0
        var offset = 0.0
        val slack = limit - used
        when (p.align) {
            CENTER -> offset = slack / 2
            END -> offset = slack
            JUSTIFY -> if ((!isLast || hanging) && slack > EPS) {
                var gaps = 0
                for (j in i0 until e) if (opens(j)) gaps++
                // Rather a ragged edge than holes in the line.
                if (gaps > 0 && slack / gaps <= p.size * (if (set.alphabetic) 0.75 else 0.5)) each = slack / gaps
            }
        }

        val middle = lineAt + p.lineHeight / 2
        var at = set.inset + indent + offset
        for (j in i0 until e) {
            val atom = atoms[j]
            if (each > 0 && opens(j)) at += each
            if (atom.kind == RUBY) {
                var inner = at + (atom.width - atom.baseWidth) / 2
                for (part in atom.parts!!) {
                    put(part, p, inner, middle, out)
                    inner += part.width
                }
                reading(atom, p, at, middle, out)
            } else {
                put(atom, p, at, middle, out)
            }
            at += atom.width
        }
        out.flush()
    }

    /** One atom, [at] along its line; [middle] is where the middle of the line runs. */
    private fun put(atom: Atom, p: Para, at: Double, middle: Double, out: Builder) {
        if (atom.kind == SPACE) return
        val size = p.size
        if (!vertical) {
            val x = textLeft + at
            val y = textTop + middle + size * 0.38
            out.across(atom.text, x, y, size, atom.width, p.bold, p.ink, atom.start, atom.end, atom.kind == WIDE)
            if (atom.dotted) out.dots.add(Dot(x + atom.width / 2, textTop + middle - size * 0.5 - size * 0.16, size * 0.07, p.ink))
            return
        }
        out.flush()
        val x = textLeft + textWidth - middle
        val y = textTop + at
        val mode = when (atom.kind) {
            WORD -> Piece.SIDEWAYS
            COMBINED -> Piece.COMBINED
            else -> Piece.UPRIGHT
        }
        out.pieces.add(Piece(atom.text, x, y, size, atom.width, mode, p.bold, p.ink, atom.start, atom.end))
        if (atom.dotted) out.dots.add(Dot(x + size * 0.5 + size * 0.16, y + atom.width / 2, size * 0.07, p.ink))
    }

    /** The reading of a word: half its size, above the line or to the right of the column. */
    private fun reading(atom: Atom, p: Para, at: Double, middle: Double, out: Builder) {
        val text = atom.reading ?: return
        val small = p.size * 0.5
        // Kana are spread over a longer word: one part of room before, two between, one after.
        val cells = ArrayList<String>()
        var i = 0
        var squares = true
        while (i < text.length) {
            val cp = text.codePointAt(i)
            if (!Letters.isWide(cp)) squares = false
            cells.add(text.substring(i, i + Character.charCount(cp)))
            i += Character.charCount(cp)
        }
        out.flush()
        if (!squares && !vertical) {
            val x = textLeft + at + (atom.width - atom.readingWidth) / 2
            out.pieces.add(Piece(text, x, textTop + middle - p.size * 0.5 - small * 0.12, small, atom.readingWidth, Piece.ACROSS, false, p.ink, -1, -1))
            return
        }
        val each = if (squares) small else atom.readingWidth / max(1, cells.size)
        val spare = max(0.0, atom.baseWidth - atom.readingWidth)
        val unit = if (cells.size > 1) spare / (2 * cells.size) else spare / 2
        var along = at + (atom.width - max(atom.baseWidth, atom.readingWidth)) / 2 + unit
        for (cell in cells) {
            if (vertical) {
                out.pieces.add(Piece(cell, textLeft + textWidth - middle + p.size * 0.5 + small * 0.5, textTop + along, small, each, Piece.UPRIGHT, false, p.ink, -1, -1))
            } else {
                out.pieces.add(Piece(cell, textLeft + along, textTop + middle - p.size * 0.5 - small * 0.12, small, each, Piece.ACROSS, false, p.ink, -1, -1))
            }
            along += each + (if (cells.size > 1) unit * 2 else 0.0)
        }
    }

    /**
     * Everything on one page. [head] is printed small at the top and [folio] at the foot, unless it is a title page:
     * that carries nothing else.
     */
    fun layout(chapter: ChapterText, ref: PageRef, head: String?, folio: String?): PageLayout {
        val set = setting(chapter)
        val out = Builder()
        var cached = -1
        var atoms = ArrayList<Atom>()
        var broken = IntArray(0)
        // Title page: where the line of the author and the one above it stand.
        var nameAt = Double.NaN
        var aboveFoot = Double.NaN
        for (k in ref.places.indices) {
            val pi = ref.lines[k * 3]
            val s = ref.lines[k * 3 + 1]
            val p = set.paras[pi]
            if (pi != cached) {
                // The same atoms and the same lines as when the pages were made.
                atoms = atoms(chapter, p)
                broken = breakLines(atoms, p, set.measure)
                cached = pi
            }
            var line = 0
            while (line < broken.size && atoms[broken[line]].start != s) line += 2
            if (line >= broken.size) continue
            val lo = broken[line]
            val i1 = broken[line + 1]
            val lineAt = ref.places[k] + ref.shift
            place(set, p, atoms, lo, i1, lo == 0, lineAt, out)
            if (ref.isTitle && !vertical && p.role != null) {
                val baseline = textTop + lineAt + p.lineHeight / 2 + p.size * 0.38
                if (p.role == TitleLine.NAME) {
                    if (nameAt.isNaN()) nameAt = baseline
                } else if (nameAt.isNaN()) {
                    aboveFoot = baseline + p.size * 0.12
                }
            }
        }
        if (ref.isTitle) {
            titleFrame(out, nameAt, aboveFoot)
        } else {
            // Running head and folio.
            val small = max(9.0, fs * 0.62)
            if (!head.isNullOrEmpty()) {
                out.pieces.add(Piece(truncated(head, small, textWidth), textLeft, headerY + small * 0.44, small, textWidth, Piece.ACROSS, false, Ink.MUTED, -1, -1))
            }
            if (!folio.isNullOrEmpty()) {
                val w = plainWidth(folio, small, false)
                out.pieces.add(Piece(folio, page.width / 2 - w / 2, footerY + small * 0.44, small, w, Piece.ACROSS, false, Ink.MUTED, -1, -1))
            }
        }
        return PageLayout(page, out.pieces, out.dots, out.strokes, out.fills, ref.isTitle, vertical)
    }

    private fun truncated(text: String, size: Double, room: Double): String {
        if (plainWidth(text, size, false) <= room) return text
        var end = text.length
        while (end > 1) {
            end--
            if (Character.isLowSurrogate(text[end])) continue
            val cut = text.substring(0, end).trimEnd() + "…"
            if (plainWidth(cut, size, false) <= room) return cut
        }
        return "…"
    }

    /** Fine lines around the title page, and a small ornament above the author. */
    private fun titleFrame(out: Builder, nameAt: Double, aboveFoot: Double) {
        fun box(inset: Double, width: Double) {
            val l = inset
            val t = inset
            val r = page.width - inset
            val b = page.height - inset
            out.strokes.add(Stroke(l, t, r, t, width, Ink.MUTED, 0.62))
            out.strokes.add(Stroke(r, t, r, b, width, Ink.MUTED, 0.62))
            out.strokes.add(Stroke(r, b, l, b, width, Ink.MUTED, 0.62))
            out.strokes.add(Stroke(l, b, l, t, width, Ink.MUTED, 0.62))
        }
        box(side * 0.62, 1.1)
        box(side * 0.62 + 3.4, 0.5)
        if (vertical || nameAt.isNaN() || aboveFoot.isNaN()) return
        // Halfway between the foot of the title and the head of the name.
        val cx = page.width / 2
        val cy = (aboveFoot + nameAt - fs) / 2
        for (way in doubleArrayOf(-1.0, 1.0)) out.strokes.add(Stroke(cx + way * 9, cy, cx + way * 44, cy, 0.7, Ink.MUTED, 1.0))
        out.fills.add(Fill(doubleArrayOf(cx, cy - 3.4, cx + 3.4, cy, cx, cy + 3.4, cx - 3.4, cy), Ink.MUTED))
    }

    private class IntList {
        private var items = IntArray(16)
        var size = 0
            private set

        fun add(v: Int) {
            if (size == items.size) items = items.copyOf(size * 2)
            items[size++] = v
        }

        operator fun get(i: Int) = items[i]
        fun toArray(): IntArray = items.copyOf(size)
    }

    private class DoubleList {
        private var items = DoubleArray(8)
        var size = 0
            private set

        fun add(v: Double) {
            if (size == items.size) items = items.copyOf(size * 2)
            items[size++] = v
        }

        operator fun get(i: Int) = items[i]
        fun toArray(): DoubleArray = items.copyOf(size)
    }

    private companion object {
        const val EPS = 0.01

        const val START = 0
        const val CENTER = 1
        const val END = 2
        const val JUSTIFY = 3

        const val WIDE = 0
        const val SINGLE = 1
        const val WORD = 2
        const val SPACE = 3
        const val COMBINED = 4
        const val RUBY = 5
    }
}

/** A text book set in pages: which page holds which character, and what stands at its head. */
class TextPages(val title: String, val chapters: List<ChapterText>, measurer: Measurer, val style: TypeStyle, val pageSize: Size) {
    private val setter = Typesetter(measurer, style, pageSize)

    val pages: List<PageRef>

    /** The first page of every chapter. */
    val chapterStart: IntArray

    /** Where every chapter begins, counted in the characters of the whole book. */
    val offsets: IntArray

    init {
        val all = ArrayList<PageRef>()
        chapterStart = IntArray(chapters.size)
        offsets = IntArray(chapters.size)
        var characters = 0
        for ((i, c) in chapters.withIndex()) {
            chapterStart[i] = all.size
            offsets[i] = characters
            characters += c.text.length
            all.addAll(setter.paginate(i, c))
        }
        pages = all
    }

    val pageCount: Int get() = pages.size

    /** The chapters, when there is more than one, for a table of contents: title and first page. */
    val contents: List<Pair<String, Int>>
        get() = if (chapters.size > 1) chapters.indices.map { chapters[it].title to chapterStart[it] } else emptyList()

    /** Where a page begins, in the characters of the whole book: a place that holds whatever the size of the letters. */
    fun offset(page: Int): Int {
        if (pages.isEmpty()) return 0
        val ref = pages[page.coerceIn(0, pages.size - 1)]
        return offsets[ref.chapter] + ref.start
    }

    fun page(offset: Int): Int {
        var lo = 0
        var hi = pages.size - 1
        // The last page that begins at or before the place.
        while (lo < hi) {
            val mid = (lo + hi + 1) / 2
            if (offsets[pages[mid].chapter] + pages[mid].start <= offset) lo = mid else hi = mid - 1
        }
        return max(0, lo)
    }

    fun chapter(page: Int): Int = if (pages.isEmpty()) 0 else pages[page.coerceIn(0, pages.size - 1)].chapter

    fun layout(page: Int): PageLayout {
        val ref = pages[page]
        val chapter = chapters[ref.chapter]
        val head = if (chapters.size > 1 && chapter.title != title) chapter.title else title
        return setter.layout(chapter, ref, head, (page + 1).toString())
    }

    /** The words on a page, for reading aloud or searching. */
    fun text(page: Int): String {
        val ref = pages[page]
        return chapters[ref.chapter].text.substring(ref.start, ref.end)
    }
}
