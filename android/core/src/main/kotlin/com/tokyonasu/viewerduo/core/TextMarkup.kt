package com.tokyonasu.viewerduo.core

import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.text.Normalizer

/** Characters from [start] up to, not including, [end]: counted as the text's own UTF-16 units, as on the iPhone. */
data class Span(val start: Int, val end: Int) {
    val length: Int get() = end - start
    operator fun contains(i: Int) = i in start until end
}

/**
 * Reads the notes Aozora Bunko writes into plain text: ｜漢字《かんじ》 for furigana, ［＃「語」に傍点］ for emphasis dots.
 *
 * The iPhone app's TextMarkup, line for line. What it makes of a text must be the same here to the character: a place in
 * a book is a count of characters in the cleaned text, and a book read on one machine may be opened on the other.
 */
object TextMarkup {
    class Ruby(val span: Span, val text: String)
    class Heading(val span: Span, val level: Int)
    class Indent(val span: Span, val first: Int, val rest: Int)
    class End(val span: Span, val up: Int)

    class Result(var text: String) {
        val ruby = mutableListOf<Ruby>()

        /** Words with a dot beside every character. */
        val dots = mutableListOf<Span>()

        /** Lines the text itself declares to be headings, with their level (1 to 3). */
        val headings = mutableListOf<Heading>()

        /** The explanation of these notes that Aozora puts at the top of every file. */
        var legend: Span? = null

        /** Where a new page has to begin. */
        val breaks = mutableListOf<Int>()

        /** Lines set in from the margin, in characters: the first line of a paragraph and the ones after it. */
        val indents = mutableListOf<Indent>()

        /** Lines standing at the far end, and how many characters they stay away from it. */
        val ends = mutableListOf<End>()
    }

    // Decoding

    /** The words of a text file, whatever encoding it is in. A few damaged bytes must not turn the whole book into gibberish. */
    fun decode(data: ByteArray): String {
        val utf16 = data.size >= 2 && ((data[0] == 0xFF.toByte() && data[1] == 0xFE.toByte()) || (data[0] == 0xFE.toByte() && data[1] == 0xFF.toByte()))
        val text = (if (utf16) strict(data, "UTF-16") else null)
            ?: strict(data, "UTF-8")
            ?: strict(data, "windows-31j")
            ?: strict(data, "EUC-JP")
            ?: damaged(data)
        return text.removePrefix("\uFEFF")
    }

    private fun strict(data: ByteArray, name: String): String? = try {
        Charset.forName(name).newDecoder().onMalformedInput(CodingErrorAction.REPORT).onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(data)).toString()
    } catch (e: Exception) {
        null
    }

    /** The likeliest encoding, with a mark in place of what cannot be read. */
    private fun damaged(data: ByteArray): String {
        var best: String? = null
        var fewest = Int.MAX_VALUE
        for (name in listOf("UTF-8", "windows-31j", "EUC-JP")) {
            val text = try {
                String(data, Charset.forName(name))
            } catch (e: Exception) {
                continue
            }
            val lost = text.count { it == '\uFFFD' }
            if (lost < fewest) {
                fewest = lost
                best = text
            }
        }
        return best ?: String(data, Charsets.UTF_8)
    }

    // Parsing

    private val rubyPattern = Regex("｜|《([^》]{0,40})》")
    private val notePattern = Regex("［＃([^］]{0,80})］")
    private val quotedNote = Regex("^「(.+)」(に|は)(.+)$")
    private val legendPattern = Regex("^-{20,}[\\s\\p{Z}]*\\n【テキスト中に現れる記号について】[\\s\\S]{0,2000}?\\n-{20,}[ \\t]*$", RegexOption.MULTILINE)

    fun parse(raw: String): Result {
        var source = raw.replace("\r\n", "\n").replace("\r", "\n")
        if (source.contains("※［＃")) source = replacing(rareNote, source, ::rareCharacter)
        if (source.contains("〔")) source = replacing(accented, source, ::accentedWord)
        val out = Result(source)
        if (source.contains("《")) readRuby(out)
        if (out.text.contains("［＃")) readNotes(out)
        if (out.text.contains("【テキスト中に現れる記号について】")) {
            // The legend sits right after the title, so there is no need to look through the whole book.
            val head = out.text.substring(0, minOf(out.text.length, 4000))
            legendPattern.find(head)?.let { out.legend = Span(it.range.first, it.range.last + 1) }
        }
        return out
    }

    // Characters written as notes

    private val rareNote = Regex("※［＃([^］]{0,120})］")
    private val place = Regex("(?:第[34]水準|、)([12])-([0-9]{1,2})-([0-9]{1,2})")
    private val codePoint = Regex("U\\+([0-9A-Fa-f]{4,6})")
    private val accented = Regex("〔([^〔〕\\n]{1,200})〕")

    /** Only pairs that mean an accent: the apostrophe in n'est, the comma after a word stay what they are. */
    private val accentPair = Regex("ae&|AE&|oe&|OE&|s&|[oO]/|[aeiouyAEIOUY][`':_]|[a-zA-Z]\\^|[anoiuANOIU]~|[aAuU]&|[cC],")

    /** Where the table of rare characters comes from: the app reads it from its assets, the tests from the file. */
    @Volatile
    var rareTable: () -> String? = { null }

    /** The characters of JIS X 0213 that a Shift JIS file cannot hold, by plane and row. */
    private val rareCharacters: Map<String, List<String>> by lazy {
        val out = HashMap<String, List<String>>()
        rareTable()?.split("\n")?.forEach { line ->
            val cells = line.split(" ").filter { it.isNotEmpty() }
            if (cells.isNotEmpty()) out[cells[0]] = cells.drop(1)
        }
        out
    }

    private fun replacing(pattern: Regex, text: String, new: (String) -> String?): String {
        val out = StringBuilder()
        var copied = 0
        for (m in pattern.findAll(text)) {
            val word = new(m.groupValues[1]) ?: continue
            out.append(text, copied, m.range.first).append(word)
            copied = m.range.last + 1
        }
        if (copied == 0) return text
        return out.append(text, copied, text.length).toString()
    }

    /** ※［＃「てへん＋劣」、第3水準1-84-77］ is 挘. A character nobody has given a number stays a ※. */
    private fun rareCharacter(note: String): String? {
        place.find(note)?.let { m ->
            val row = rareCharacters[m.groupValues[1] + "-" + m.groupValues[2]]
            val cell = m.groupValues[3].toIntOrNull()
            if (row != null && cell != null && cell - 1 in row.indices && row[cell - 1] != "-") return row[cell - 1]
        }
        codePoint.find(note)?.let { m ->
            val v = m.groupValues[1].toInt(16)
            if (v > 0x20 && v <= 0x10FFFF && v !in 0xD800..0xDFFF) return String(Character.toChars(v))
        }
        return "※"
    }

    private val marksOfAccents = mapOf(
        '`' to "\u0300", '\'' to "\u0301", '^' to "\u0302", '~' to "\u0303", ':' to "\u0308", '&' to "\u030A", ',' to "\u0327", '_' to "\u0304",
    )

    /** 〔Ame'lie〕 is Amélie: accents follow their letters. */
    private fun accentedWord(word: String): String? {
        val out = StringBuilder()
        var copied = 0
        for (m in accentPair.findAll(word)) {
            val pair = m.value
            val letter: String? = when (pair) {
                "ae&" -> "æ"
                "AE&" -> "Æ"
                "oe&" -> "œ"
                "OE&" -> "Œ"
                "s&" -> "ß"
                "o/" -> "ø"
                "O/" -> "Ø"
                else -> marksOfAccents[pair.last()]?.let { Normalizer.normalize(pair.first() + it, Normalizer.Form.NFC) }
                    ?.takeIf { it.codePointCount(0, it.length) == 1 }
            }
            if (letter == null) continue
            out.append(word, copied, m.range.first).append(letter)
            copied = m.range.last + 1
        }
        return if (copied == 0) null else out.append(word, copied, word.length).toString()
    }

    // Furigana

    private fun readRuby(out: Result) {
        val s = out.text
        val clean = StringBuilder()
        var copied = 0
        // Where the last ｜ stood in the cleaned text; it says where the word below the next 《》 begins.
        var bar: Int? = null
        // End of the last word that got a reading; the next word cannot reach back over it.
        var taken = 0
        for (m in rubyPattern.findAll(s)) {
            clean.append(s, copied, m.range.first)
            copied = m.range.last + 1
            val group = m.groups[1]
            if (group == null) {
                bar = clean.length
                continue
            }
            val reading = group.value
            val end = clean.length
            val b = bar
            val start = if (b != null && b < end && end - b <= 40 && clean.indexOf("\n", b) < 0) b else wordStart(clean, end, taken)
            bar = null
            taken = end
            if (start < end && reading.isNotEmpty() && !reading.contains("\n")) out.ruby.add(Ruby(Span(start, end), reading))
        }
        clean.append(s, copied, s.length)
        out.text = clean.toString()
    }

    private enum class Script { KANJI, HIRAGANA, KATAKANA, LATIN, OTHER }

    private fun script(ch: Char): Script = when (ch.code) {
        in 0x4E00..0x9FFF, in 0x3400..0x4DBF, in 0xF900..0xFAFF, 0x3005, 0x3006, 0x3007, 0x303B, 0x30F5, 0x30F6, in 0xD800..0xDFFF, 0x203B -> Script.KANJI
        in 0x3041..0x309F -> Script.HIRAGANA
        in 0x30A1..0x30FF -> Script.KATAKANA
        in 0x30..0x39, in 0x41..0x5A, in 0x61..0x7A, in 0xC0..0x24F, in 0xFF10..0xFF19, in 0xFF21..0xFF3A, in 0xFF41..0xFF5A -> Script.LATIN
        else -> Script.OTHER
    }

    /** Without a ｜ the reading belongs to the run of kanji (or of one other script) right before it. */
    private fun wordStart(s: CharSequence, end: Int, limit: Int): Int {
        if (end <= limit) return end
        val kind = script(s[end - 1])
        if (kind == Script.OTHER) return end
        var start = end - 1
        while (start > limit && end - start < 24 && script(s[start - 1]) == kind) start--
        return start
    }

    // Other notes

    private class Cut(val start: Int, val end: Int, val removed: Int)
    private class Single(val at: Int, val first: Int?, val up: Int?)

    private fun readNotes(out: Result) {
        val s = out.text
        val clean = StringBuilder()
        var copied = 0
        // Cut-out pieces: where they were in the old text, and characters removed up to and including them.
        val cuts = ArrayList<Cut>()
        var removed = 0
        var openHeading: Pair<Int, Int>? = null
        var openDots: Int? = null
        var openIndent: Triple<Int, Int, Int>? = null
        var openEnd: Pair<Int, Int>? = null
        // Notes that hold for the line they begin.
        val single = ArrayList<Single>()

        fun closeIndent() {
            openIndent?.let { o -> if (clean.length > o.first) out.indents.add(Indent(Span(o.first, clean.length), o.second, o.third)) }
            openIndent = null
        }

        fun closeEnd() {
            openEnd?.let { o -> if (clean.length > o.first) out.ends.add(End(Span(o.first, clean.length), o.second)) }
            openEnd = null
        }

        /** Notes about where a line stands. False for a note about something else. */
        fun setting(note: String): Boolean {
            val numbers = numbers(note)
            // A block opens only where its note stands at the head of a line: the legend of a file shows such a note
            // as an example, behind "（例）".
            val atHead = clean.isEmpty() || clean[clean.length - 1] == '\n'
            if (note.startsWith("ここで")) {
                if (note.contains("字下げ終わり")) closeIndent() else if (note.contains("字上げ終わり") || note.contains("地付き終わり")) closeEnd() else return false
                return true
            }
            if (note.contains("字下げ")) {
                if (note.startsWith("ここから")) {
                    if (!atHead) return true
                    closeIndent()
                    val n = numbers.firstOrNull() ?: return true
                    openIndent = if (note.startsWith("ここから改行天付き")) {
                        Triple(clean.length, 0, n)
                    } else {
                        Triple(clean.length, n, if (note.contains("折り返して")) numbers.getOrNull(1) ?: n else n)
                    }
                } else {
                    numbers.firstOrNull()?.let { single.add(Single(clean.length, it, null)) }
                }
                return true
            }
            if (note.contains("地付き") || note.contains("字上げ")) {
                val up = if (note.contains("字上げ")) numbers.firstOrNull() ?: 0 else 0
                if (note.startsWith("ここから")) {
                    if (!atHead) return true
                    closeEnd()
                    openEnd = Pair(clean.length, up)
                } else {
                    single.add(Single(clean.length, null, up))
                }
                return true
            }
            if (note == "改ページ" || note == "改丁" || note == "改段" || note == "改見開き") {
                out.breaks.add(clean.length)
                return true
            }
            return false
        }

        for (m in notePattern.findAll(s)) {
            clean.append(s, copied, m.range.first)
            copied = m.range.last + 1
            removed += copied - m.range.first
            cuts.add(Cut(m.range.first, copied, removed))
            val note = m.groupValues[1]
            if (!note.contains("「") && setting(note)) continue
            if (note == "傍点") {
                openDots = clean.length
                continue
            }
            if (note == "傍点終わり") {
                openDots?.let { o -> if (clean.length > o) out.dots.add(Span(o, clean.length)) }
                openDots = null
                continue
            }
            val level = headingLevel(note)
            if (level != null) {
                if (note.endsWith("終わり")) {
                    openHeading?.let { o -> if (clean.length > o.first) out.headings.add(Heading(Span(o.first, clean.length), o.second)) }
                    openHeading = null
                    continue
                } else if (!note.contains("「")) {
                    openHeading = Pair(clean.length, level)
                    continue
                }
            }
            val q = quotedNote.find(note) ?: continue
            val word = q.groupValues[1]
            val what = q.groupValues[3]
            val length = word.length
            if (length == 0 || length > clean.length || clean.substring(clean.length - length) != word) continue
            val range = Span(clean.length - length, clean.length)
            val asHeading = headingLevel(what)
            if (asHeading != null) {
                out.headings.add(Heading(range, asHeading))
            } else if (what.contains("傍点")) {
                out.dots.add(range)
            }
        }
        clean.append(s, copied, s.length)
        closeIndent()
        closeEnd()
        for (n in single) {
            // Only at the head of a line does such a note say where the line stands.
            if (n.at != 0 && clean[n.at - 1] != '\n') continue
            val line = Span(n.at, paragraphEnd(clean, n.at))
            if (line.length <= 0) continue
            n.first?.let { out.indents.add(Indent(line, it, it)) }
            n.up?.let { out.ends.add(End(line, it)) }
        }
        out.text = clean.toString()

        /** Null for a place inside a note. */
        fun moved(p: Int): Int? {
            // The last cut that ends at or before p.
            var lo = 0
            var hi = cuts.size
            while (lo < hi) {
                val mid = (lo + hi) / 2
                if (cuts[mid].end <= p) lo = mid + 1 else hi = mid
            }
            if (lo < cuts.size && cuts[lo].start < p) return null
            return if (lo == 0) p else p - cuts[lo - 1].removed
        }
        val kept = out.ruby.mapNotNull { r ->
            val a = moved(r.span.start) ?: return@mapNotNull null
            val b = moved(r.span.end) ?: return@mapNotNull null
            if (b > a && b <= clean.length) Ruby(Span(a, b), r.text) else null
        }
        out.ruby.clear()
        out.ruby.addAll(kept)
    }

    /** Where the paragraph that holds [at] ends, with the mark that ends it. */
    internal fun paragraphEnd(s: CharSequence, at: Int): Int {
        var i = at
        while (i < s.length) {
            val c = s[i]
            if (c == '\n' || c == '\u2029') return i + 1
            if (c == '\r') return if (i + 1 < s.length && s[i + 1] == '\n') i + 2 else i + 1
            i++
        }
        return s.length
    }

    private val digits = Regex("[0-9０-９]+")

    private fun numbers(note: String): List<Int> = digits.findAll(note).mapNotNull { m ->
        m.value.map { if (it.code >= 0xFF10) (it.code - 0xFEE0).toChar() else it }.joinToString("").toIntOrNull()
    }.toList()

    private fun headingLevel(note: String): Int? = when {
        note.contains("大見出し") -> 1
        note.contains("中見出し") -> 2
        note.contains("小見出し") -> 3
        else -> null
    }

    // Vertical writing

    private val shortNumber = Regex("(?<![0-9A-Za-z.,:/%+\\-])([0-9]+|[A-Z])(?![0-9A-Za-z%]|[.,:/\\-][0-9A-Za-z])")
    private val marks = Regex("(?<![!?！？])[!?！？]{1,2}(?![!?！？])")
    private val again = Regex("／″?＼")

    class Upright(val text: String, val combined: List<Span>, val changed: List<Int>)

    /**
     * Prepares a line of vertical writing: short numbers and "!?" stand upright inside one character cell
     * (tate-chu-yoko), single digits and longer numbers become full-width, and the two strokes ／＼ that stand for a
     * long repetition mark become one. The length never changes.
     */
    fun upright(text: String): Upright {
        val out = StringBuilder(text)
        val combined = ArrayList<Span>()
        val changed = ArrayList<Int>()
        fun widen(r: IntRange) {
            for (i in r) {
                val c = out[i].code
                if (c <= 0x20 || c >= 0x7F) continue
                out.setCharAt(i, (c + 0xFEE0).toChar())
                changed.add(i)
            }
        }
        for (m in again.findAll(text)) {
            val r = m.range
            out.replace(r.first, r.last + 1, if (r.last - r.first + 1 == 2) "\u3033\u3035" else "\u3034\u3035\u200B")
            changed.addAll(r)
        }
        for (m in shortNumber.findAll(text)) {
            val length = m.range.last - m.range.first + 1
            if (length in 2..3) combined.add(Span(m.range.first, m.range.last + 1)) else widen(m.range)
        }
        for (m in marks.findAll(text)) {
            if (m.range.last - m.range.first + 1 == 2) {
                for (i in m.range) {
                    val c = out[i]
                    if (c != '！' && c != '？') continue
                    out.setCharAt(i, if (c == '！') '!' else '?')
                    changed.add(i)
                }
                combined.add(Span(m.range.first, m.range.last + 1))
            } else {
                widen(m.range)
            }
        }
        return Upright(out.toString(), combined, changed)
    }
}
