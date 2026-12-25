package com.tokyonasu.viewerduo.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** The rules a page is set by, checked with letters whose widths are known: kanji a square, Latin letters half of one. */
class TypesetterTest {
    private val resources = File(System.getProperty("viewerduo.resources") ?: "../../ViewerDUO/Resources")
    private val plain = Measurer { text, size, _, _ -> text.sumOf { if (it == ' ') 0.25 else if (it.code < 0x2000) 0.5 else 1.0 } * size }

    private fun book(file: String, title: String): List<ChapterText> {
        TextMarkup.rareTable = { File(resources, "gaiji.txt").readText() }
        return PlainText.chapters(TextMarkup.decode(File(resources, file).readBytes()), title)
    }

    /** The lines of a page as the words they hold. */
    private fun lines(pages: TextPages, page: Int): List<String> {
        val ref = pages.pages[page]
        val text = pages.chapters[ref.chapter].text
        return ref.places.indices.map { text.substring(ref.lines[it * 3 + 1], ref.lines[it * 3 + 2]) }
    }

    private fun one(text: String, style: TypeStyle, size: Size = Size(240.0, 400.0)) = TextPages("x", PlainText.chapters(text, "x"), plain, style, size)

    @Test
    fun `no comma begins a line and no bracket ends one`() {
        // A page 240 wide at a margin of 1 leaves 204 points: twelve squares of 17.
        val style = TypeStyle()
        val hang = lines(one("あいうえおかきくけこさし。たちつ", style), 0)
        assertEquals(listOf("あいうえおかきくけこさし。", "たちつ"), hang, "a full stop for which there is no room stands in the margin")
        val bracket = lines(one("あいうえおかきくけこさ「しすせ」そ", style), 0)
        assertEquals(listOf("あいうえおかきくけこさ", "「しすせ」そ"), bracket, "an opening bracket goes to the next line")
        val closing = lines(one("あいうえおかきくけこさし」たち", style), 0)
        assertEquals(listOf("あいうえおかきくけこさ", "し」たち"), closing, "a closing bracket takes the character before it along")
        val both = lines(one("あいうえおかきくけこさし。」たち", style), 0)
        assertEquals(listOf("あいうえおかきくけこさ", "し。」たち"), both)
        val dashes = lines(one("あいうえおかきくけこさ――たち", style), 0)
        assertEquals(listOf("あいうえおかきくけこさ", "――たち"), dashes, "two dashes stay together")
        val words = lines(one("The quick brown fox jumps over the lazy dog again and again.", style), 0)
        assertTrue(words.size >= 2 && words.none { it.startsWith(" ") || it.endsWith(" ") }, "$words")
        assertEquals("The quick brown fox jumps over the lazy dog again and again.", words.joinToString(" "))
    }

    @Test
    fun `a reading stays with its word`() {
        val pages = one("あいうえおかきくけこさ漢字《かんじ》のよみ", TypeStyle())
        assertEquals(listOf("あいうえおかきくけこさ", "漢字のよみ"), lines(pages, 0))
        val layout = pages.layout(0)
        val reading = layout.pieces.filter { it.start < 0 && it.size < 10 }.joinToString("") { it.text }
        assertEquals("かんじ", reading)
        // Three kana of half size are as wide as a kanji and a half: they stand over the two kanji, spread a little.
        val base = layout.pieces.first { it.text.startsWith("漢字") }
        val kana = layout.pieces.filter { it.start < 0 && it.size < 10 }
        assertTrue(kana.first().x > base.x && kana.last().x + kana.last().advance < base.x + 34.0 + 0.01, "the reading stands over its word")
    }

    @Test
    fun `every character of a book is on one page and one line`() {
        val books = listOf("sample_ja.txt" to "Viewer DUO の使い方", "restaurant_ja.txt" to "注文の多い料理店", "giant_en.txt" to "The Selfish Giant", "sample_en.txt" to "How to use Viewer DUO")
        var pagesSeen = 0
        for ((file, title) in books) {
            val chapters = book(file, title)
            for (vertical in listOf(false, true)) for (size in listOf(Size(362.0, 525.0), Size(280.0, 406.0), Size(520.0, 754.0))) for (font in listOf(14.0, 17.0, 24.0)) {
                val what = "$file ${if (vertical) "in columns" else "across"} ${size.width.toInt()} at $font"
                val style = TypeStyle(fontSize = font, vertical = vertical)
                val pages = TextPages(title, chapters, plain, style, size)
                assertTrue(pages.pageCount >= chapters.size, what)
                pagesSeen += pages.pageCount
                for ((ci, chapter) in chapters.withIndex()) {
                    val text = chapter.text
                    val covered = BooleanArray(text.length)
                    var before = -1
                    for (ref in pages.pages.filter { it.chapter == ci }) {
                        assertTrue(ref.start >= before, "$what: pages in order")
                        before = ref.end
                        for (k in ref.places.indices) {
                            val s = ref.lines[k * 3 + 1]
                            val e = ref.lines[k * 3 + 2]
                            assertTrue(s >= ref.start && e <= ref.end && s < e, "$what: a line inside its page")
                            for (i in s until e) {
                                assertTrue(!covered[i], "$what: character $i twice")
                                covered[i] = true
                            }
                            val line = text.substring(s, e)
                            val para = text.lastIndexOf('\n', s - 1) + 1
                            val end = text.indexOf('\n', e).let { if (it < 0) text.length else it }
                            if (s > para) assertTrue(!Letters.notFirst(line.codePointAt(0)), "$what: “$line” begins with what no line begins with")
                            if (text.substring(e, end).isNotBlank()) assertTrue(!Letters.notLast(line.codePointBefore(line.length)), "$what: “$line” ends with what no line ends with: ${text.substring(maxOf(0, s - 12), minOf(text.length, e + 12)).replace("\n", "/")}")
                        }
                    }
                    for (i in text.indices) {
                        if (covered[i] || text[i].isWhitespace() || text[i] == '\u200B') continue
                        assertTrue(chapter.cuts.any { i >= it.from && i < it.to }, "$what: character $i “${text[i]}” of “${chapter.title}” is on no page")
                    }
                    for (r in chapter.ruby.all) {
                        val ref = pages.pages.firstOrNull { it.chapter == ci && r.start >= it.start && r.start < it.end } ?: continue
                        assertTrue(ref.places.indices.any { ref.lines[it * 3 + 1] <= r.start && ref.lines[it * 3 + 2] >= r.end }, "$what: a word with a reading on two lines")
                    }
                }
                for (p in 0 until pages.pageCount) assertEquals(p, pages.page(pages.offset(p)), "$what: the page of the place of page $p")
                if (chapters[0].titleLength > 0) assertTrue(pages.pages[0].isTitle && !pages.pages[1].isTitle, "$what: the title has a page of its own")

                // Nothing is printed beyond the paper, and nothing of the text far outside the lines.
                val setter = Typesetter(plain, style, size)
                for (p in listOf(0, 1, pages.pageCount / 2, pages.pageCount - 1).distinct().filter { it < pages.pageCount }) {
                    val layout = pages.layout(p)
                    val ref = pages.pages[p]
                    var drawn = 0
                    for (piece in layout.pieces) {
                        if (piece.start >= 0) drawn += piece.end - piece.start
                        val along = if (piece.mode == Piece.ACROSS) piece.x else piece.y
                        val from = if (vertical && piece.mode != Piece.ACROSS) setter.textTop else setter.textLeft
                        val room = if (vertical && piece.mode != Piece.ACROSS) setter.textHeight else setter.textWidth
                        if (piece.start >= 0) {
                            assertTrue(along >= from - 0.01 && along + piece.advance <= from + room + piece.size + 0.01, "$what, page $p: “${piece.text}” at $along+${piece.advance} outside $from..${from + room}")
                        }
                        assertTrue(piece.x >= 0 && piece.x <= size.width && piece.y >= 0 && piece.y <= size.height, "$what, page $p: “${piece.text}” off the paper")
                    }
                    val text = pages.chapters[ref.chapter].text
                    val ink = ref.places.indices.sumOf { k -> text.substring(ref.lines[k * 3 + 1], ref.lines[k * 3 + 2]).count { !Letters.isSpace(it.code) } }
                    assertEquals(ink, drawn, "$what, page $p: every character of its lines is drawn once")
                    if (layout.isTitle) assertTrue(layout.strokes.size >= 8, "$what: fine lines around the title")
                }
            }
        }
        println("Pages set and checked: $pagesSeen")
    }

    @Test
    fun `in a column short numbers share a square and words lie on their side`() {
        val pages = one("12月24日にViewerを100回、2026年", TypeStyle(vertical = true))
        val pieces = pages.layout(0).pieces.filter { it.start >= 0 }
        assertEquals(listOf("12", "24", "100"), pieces.filter { it.mode == Piece.COMBINED }.map { it.text })
        assertEquals(listOf("Viewer"), pieces.filter { it.mode == Piece.SIDEWAYS }.map { it.text })
        assertEquals("月日にを回、２０２６年", pieces.filter { it.mode == Piece.UPRIGHT }.joinToString("") { it.text })
        // All in the first column, at the right, one below the other.
        assertTrue(pieces.all { it.x == pieces[0].x } && pieces.zipWithNext().all { (a, b) -> b.y >= a.y + a.advance - 0.01 }, "one column, downward")
        assertTrue(pieces[0].x > 240.0 / 2, "the first column is at the right")
    }
}
