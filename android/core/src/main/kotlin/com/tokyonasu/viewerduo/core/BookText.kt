package com.tokyonasu.viewerduo.core

/** What a line on the title page says. */
enum class TitleLine(val raw: Int) {
    TITLE(1), SUBTITLE(2), NAME(3);

    companion object {
        fun of(raw: Int): TitleLine? = entries.firstOrNull { it.raw == raw }
    }
}

/** A reading printed beside a word. Two equal readings next to each other (人《ひと》人《ひと》) stay two. */
class RubyReading(val text: String)

/** One stretch of text that something is said about. */
class Run<T>(val start: Int, val end: Int, val value: T) {
    val length: Int get() = end - start
}

/**
 * What is said about stretches of a text, as an attributed string keeps it: no two stretches overlap, and what is said
 * later about a stretch replaces what was said before.
 */
class Runs<T> {
    private val list = ArrayList<Run<T>>()

    val all: List<Run<T>> get() = list

    fun isEmpty() = list.isEmpty()

    /** Index of the first run that ends after [at]. */
    private fun firstAfter(at: Int): Int {
        var lo = 0
        var hi = list.size
        while (lo < hi) {
            val mid = (lo + hi) / 2
            if (list[mid].end <= at) lo = mid + 1 else hi = mid
        }
        return lo
    }

    fun set(start: Int, end: Int, value: T) {
        if (end <= start) return
        val i = firstAfter(start)
        var j = i
        var left: Run<T>? = null
        var right: Run<T>? = null
        while (j < list.size && list[j].start < end) {
            val r = list[j++]
            if (r.start < start) left = Run(r.start, start, r.value)
            if (r.end > end) right = Run(end, r.end, r.value)
        }
        list.subList(i, j).clear()
        var at = i
        left?.let { list.add(at++, it) }
        list.add(at++, Run(start, end, value))
        right?.let { list.add(at, it) }
    }

    /** The value at [at], or null. */
    operator fun get(at: Int): T? {
        val i = firstAfter(at)
        return if (i < list.size && list[i].start <= at) list[i].value else null
    }

    fun runAt(at: Int): Run<T>? {
        val i = firstAfter(at)
        return if (i < list.size && list[i].start <= at) list[i] else null
    }

    /** The runs that touch [start] until [end], cut to it. */
    fun within(start: Int, end: Int): List<Run<T>> {
        val out = ArrayList<Run<T>>()
        var i = firstAfter(start)
        while (i < list.size && list[i].start < end) {
            val r = list[i++]
            out.add(Run(maxOf(r.start, start), minOf(r.end, end), r.value))
        }
        return out
    }

    /** Puts the runs of [other] between [start] and [end] here, as they would stand from [at] on. */
    fun append(other: Runs<T>, start: Int, end: Int, at: Int) {
        for (r in other.within(start, end)) list.add(Run(r.start - start + at, r.end - start + at, r.value))
    }

    /** Neighbours that say the same thing as one run: the way such stretches are told when they are asked for. */
    fun merged(same: (T, T) -> Boolean = { a, b -> a == b }): List<Run<T>> {
        val out = ArrayList<Run<T>>()
        for (r in list) {
            val last = out.lastOrNull()
            if (last != null && last.end == r.start && same(last.value, r.value)) out[out.size - 1] = Run(last.start, r.end, r.value) else out.add(r)
        }
        return out
    }
}

/** A chapter's words, and what is known about them before any typography. */
class ChapterText(val title: String) {
    /** What follows begins on a new page; the text between the two places is on no page at all. */
    data class Cut(val from: Int, val to: Int)

    var text: String = ""
        internal set

    /** Characters at the top that name the book and its author and get a page of their own. */
    var titleLength = 0
        internal set
    val cuts = ArrayList<Cut>()

    val ruby = Runs<RubyReading>()

    /** A dot beside every character. */
    val dots = Runs<Boolean>()

    /** Heading lines, with their level (1 to 6). */
    val headings = Runs<Int>()
    val bold = Runs<Boolean>()
    val italic = Runs<Boolean>()

    /** Lines of the title page, with their [TitleLine]. */
    val titles = Runs<Int>()

    /** The small print at the end: edition, typists. */
    val small = Runs<Boolean>()

    /** Characters before the first line * 100 + before the others. */
    val indents = Runs<Int>()

    /** Lines standing at the far end, that many characters away from it. */
    val ends = Runs<Int>()
    val centered = Runs<Boolean>()
    val quotes = Runs<Boolean>()
}

/** Makes chapters of a plain text file: the iPhone app's RichText.fromPlainText, line for line. */
object PlainText {
    private val headingPatterns = listOf(
        "^(第[0-9０-９〇一二三四五六七八九十百千]+[章話部節幕巻編])([\\s\\p{Z}]|$|[　：:].*$)",
        "^(序章|終章|序|跋|前書き|あとがき|プロローグ|エピローグ|序幕|終幕)([\\s\\p{Z}]|$|[　：:].*$)",
        "^(CHAPTER|Chapter|PART|Part|BOOK|Book)[\\s\\p{Z}]+([0-9]+|[IVXLC]+|[A-Za-z]+)\\b.*$",
        "^(PROLOGUE|Prologue|EPILOGUE|Epilogue|PREFACE|Preface|INTRODUCTION|Introduction|AFTERWORD|Afterword)[\\s\\p{Z}]*$",
        "^([0-9]{1,3})\\.?[\\s\\p{Z}]+[A-Z][A-Za-z ,'’-]{2,60}$",
    ).map { Regex(it) }

    /** Spaces and tabs, not line ends: what "whitespaces" means on the iPhone. */
    internal fun isSpace(c: Char) = c == '\t' || Character.getType(c) == Character.SPACE_SEPARATOR.toInt()

    internal fun trimSpaces(s: String): String {
        var a = 0
        var b = s.length
        while (a < b && isSpace(s[a])) a++
        while (b > a && isSpace(s[b - 1])) b--
        return s.substring(a, b)
    }

    fun isHeading(line: String): Boolean {
        val t = trimSpaces(line)
        if (t.isEmpty() || t.codePointCount(0, t.length) > 60) return false
        return headingPatterns.any { it.find(t) != null }
    }

    /** The words of an Aozora-Bunko style text without its typesetting notes. */
    fun cleanPlain(raw: String): String = TextMarkup.parse(raw).text

    private enum class Kind { BODY, TITLE, HIDDEN, SMALL }

    private class Line(val start: Int, val text: String) {
        val end: Int get() = start + text.length
        var level = 0
        var kind = Kind.BODY
        var title: TitleLine? = null

        /** A new page has to begin here or at the next line with words. */
        var breaks = false
        val isBlank: Boolean = text.all { it.isWhitespace() }
    }

    fun chapters(raw: String, fallbackTitle: String): List<ChapterText> {
        val markup = TextMarkup.parse(raw)
        val whole = markup.text
        val ruby = Runs<RubyReading>()
        val dots = Runs<Boolean>()
        val indents = Runs<Int>()
        val ends = Runs<Int>()
        val titles = Runs<Int>()
        val small = Runs<Boolean>()
        for (r in markup.ruby) ruby.set(r.span.start, r.span.end, RubyReading(r.text))
        for (r in markup.dots) dots.set(r.start, r.end, true)
        for (i in markup.indents) indents.set(i.span.start, i.span.end, minOf(i.first, 60) * 100 + minOf(i.rest, 60))
        for (e in markup.ends) ends.set(e.span.start, e.span.end, minOf(e.up, 60))

        val lines = ArrayList<Line>()
        var location = 0
        for (text in whole.split("\n")) {
            lines.add(Line(location, text))
            location += text.length + 1
        }
        val legend = markup.legend?.let { l -> lines.indices.filter { lines[it].start in l } } ?: emptyList()
        for (i in legend) lines[i].kind = Kind.HIDDEN
        // The edition the file was made from, near the end: small print on a page of its own.
        val edition = lines.indexOfLast { it.text.startsWith("底本：") || it.text.startsWith("底本:") }
        if (edition > 0 && lines.size - edition <= 90) for (i in edition until lines.size) lines[i].kind = Kind.SMALL

        val declared = markup.headings.sortedBy { it.span.start }
        var nextDeclared = 0
        var nextBreak = 0
        for (line in lines) {
            val next = line.end + 1
            while (nextDeclared < declared.size && declared[nextDeclared].span.start < next) {
                val h = declared[nextDeclared++]
                if (h.span.start >= line.start && h.span.length <= 60) line.level = h.level
            }
            while (nextBreak < markup.breaks.size && markup.breaks[nextBreak] < next) {
                line.breaks = true
                nextBreak++
            }
            if (line.level == 0 && line.kind == Kind.BODY && isHeading(line.text)) line.level = 2
        }
        val headingIdx = lines.indices.filter { lines[it].level > 0 }

        // The lines at the top that name the book. Aozora puts its explanations right below them; elsewhere they are
        // short, stand apart from the text, and one of them says what the file is called.
        val first = lines.indexOfFirst { !it.isBlank }
        if (first >= 0 && lines[first].kind == Kind.BODY && lines[first].level == 0) {
            val limit = legend.firstOrNull() ?: if (headingIdx.size >= 2) {
                headingIdx[0]
            } else {
                (first until lines.size).firstOrNull { lines[it].isBlank } ?: lines.size
            }
            val said = (first until maxOf(first, limit)).filter { !lines[it].isBlank }
            val short = said.all { i ->
                val t = lines[i].text
                t.codePointCount(0, t.length) <= 60 && (t.lastOrNull() ?: ' ') !in "。、」』"
            }
            val named = alike(lines[first].text, fallbackTitle)
            val fits = if (legend.isEmpty()) short && said.size <= 4 && (named || headingIdx.size >= 2 && said.size <= 3) else said.size <= 8
            if (said.isNotEmpty() && limit < lines.size && fits) {
                // The author comes last, or before the translator.
                val last = said.size - 1
                val names = if (last > 1 && lines[said[last]].text.endsWith("訳")) last - 1 else last
                for ((k, i) in said.withIndex()) {
                    lines[i].kind = Kind.TITLE
                    lines[i].title = if (k == 0) TitleLine.TITLE else if (k < names) TitleLine.SUBTITLE else TitleLine.NAME
                }
            }
        }
        for (l in lines) {
            l.title?.let { titles.set(l.start, l.end, it.raw) }
            if (l.kind == Kind.SMALL) small.set(l.start, l.end, true)
        }
        val wraps = wrapped(lines.map { it.text }, headingIdx.toSet())

        fun build(slice: IntRange, title: String, heading: Line?): ChapterText {
            val out = StringBuilder()
            val chapter = ChapterText(title)
            fun take(start: Int, end: Int) {
                val at = out.length
                chapter.ruby.append(ruby, start, end, at)
                chapter.dots.append(dots, start, end, at)
                chapter.indents.append(indents, start, end, at)
                chapter.ends.append(ends, start, end, at)
                chapter.titles.append(titles, start, end, at)
                chapter.small.append(small, start, end, at)
                out.append(whole, start, end)
            }
            if (heading != null) {
                var a = heading.start
                var b = heading.end
                while (a < b && isSpace(whole[a])) a++
                while (b > a && isSpace(whole[b - 1])) b--
                take(a, b)
                out.append('\n')
                chapter.headings.set(0, out.length, minOf(3, maxOf(2, heading.level)))
                chapter.bold.set(0, out.length, true)
            }
            var blank = 0
            var before: Kind? = null
            var hiddenSince: Int? = null
            var breaks = false
            for (i in slice) {
                val line = lines[i]
                if (line.breaks) breaks = true
                if (line.isBlank) {
                    blank++
                    if (blank == 1) out.append('\n')
                    continue
                }
                blank = 0
                if (line.kind == Kind.HIDDEN) {
                    if (hiddenSince == null) hiddenSince = out.length
                } else {
                    var fresh = breaks && before != null
                    if (before == Kind.TITLE && line.kind != Kind.TITLE) fresh = true
                    if (line.kind == Kind.SMALL && before != Kind.SMALL && before != null) fresh = true
                    if (fresh || hiddenSince != null) chapter.cuts.add(ChapterText.Cut(hiddenSince ?: out.length, out.length))
                    hiddenSince = null
                    breaks = false
                }
                before = line.kind
                take(line.start, line.end)
                if (line.kind == Kind.TITLE) chapter.titleLength = out.length
                // A line that ends only because the file was wrapped goes on; the place keeps its one character.
                out.append(if (i in wraps) (if (line.text.endsWith("-")) '\u200B' else ' ') else '\n')
            }
            hiddenSince?.let { chapter.cuts.add(ChapterText.Cut(it, out.length)) }
            chapter.text = out.toString()
            return chapter
        }

        if (headingIdx.size < 2) return listOf(build(lines.indices, fallbackTitle, null))
        val chapters = ArrayList<ChapterText>()
        if ((0 until headingIdx[0]).any { !lines[it].isBlank }) chapters.add(build(0 until headingIdx[0], fallbackTitle, null))
        for ((k, h) in headingIdx.withIndex()) {
            val end = if (k + 1 < headingIdx.size) headingIdx[k + 1] else lines.size
            chapters.add(build(h + 1 until end, trimSpaces(lines[h].text), lines[h]))
        }
        return chapters
    }

    /** Whether two titles speak of the same book: "giant_en" and "The Selfish Giant" do not, "selfish-giant" does. */
    private fun alike(a: String, b: String): Boolean {
        val x = titleKey(a)
        val y = titleKey(b)
        return minOf(x.codePointCount(0, x.length), y.codePointCount(0, y.length)) >= 2 && (x.contains(y) || y.contains(x))
    }

    /** Two titles with the same key belong together, whatever their spaces and capitals look like. */
    fun titleKey(name: String): String {
        val narrow = StringBuilder()
        var i = 0
        while (i < name.length) {
            val cp = name.codePointAt(i)
            i += Character.charCount(cp)
            narrow.appendCodePoint(if (cp in 0xFF01..0xFF5E) cp - 0xFEE0 else if (cp == 0x3000) 0x20 else cp)
        }
        val lower = narrow.toString().lowercase()
        val out = StringBuilder()
        i = 0
        while (i < lower.length) {
            val cp = lower.codePointAt(i)
            i += Character.charCount(cp)
            if (cp > 0x2E7F || isAlphanumeric(cp)) out.appendCodePoint(cp)
        }
        return out.toString()
    }

    /** Letters, marks and numbers of any script. */
    private fun isAlphanumeric(cp: Int): Boolean = when (Character.getType(cp).toByte()) {
        Character.UPPERCASE_LETTER, Character.LOWERCASE_LETTER, Character.TITLECASE_LETTER, Character.MODIFIER_LETTER, Character.OTHER_LETTER,
        Character.NON_SPACING_MARK, Character.ENCLOSING_MARK, Character.COMBINING_SPACING_MARK,
        Character.DECIMAL_DIGIT_NUMBER, Character.LETTER_NUMBER, Character.OTHER_NUMBER -> true
        else -> false
    }

    /**
     * The lines of a hard-wrapped English text that end only because the next word did not fit, as in the files of
     * Project Gutenberg. Verse and short lines stay as they are.
     */
    private fun wrapped(lines: List<String>, headings: Set<Int>): Set<Int> {
        val inner = (0 until lines.size - 1).filter { lines[it].isNotEmpty() && lines[it + 1].isNotEmpty() }
        if (inner.size < 12) return emptySet()
        val lengths = inner.map { lines[it].length }.sorted()
        val width = lengths[lengths.size * 49 / 50]
        if (width !in 45..110 || lengths.count { it * 4 > width * 3 } * 2 <= lengths.size) return emptySet()
        var seen = 0
        var wide = 0
        sample@ for (line in lines) {
            var i = 0
            while (i < line.length) {
                if (seen == 4000) break@sample
                val cp = line.codePointAt(i)
                i += Character.charCount(cp)
                seen++
                if (cp >= 0x2E80) wide++
            }
        }
        if (wide * 20 >= seen) return emptySet()
        return inner.filter { i ->
            if (i in headings || i + 1 in headings) return@filter false
            val next = lines[i + 1]
            if (next.first().isWhitespace()) return@filter false
            val word = next.indexOfFirst { it.isWhitespace() }.let { if (it < 0) next.length else it }
            (lines[i].length + 1 + word) * 100 >= width * 86
        }.toSet()
    }
}
