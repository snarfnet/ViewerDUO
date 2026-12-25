package com.tokyonasu.viewerduo.core

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** What the app decides without looking at a screen: sheets to draw, the pace of pages, the list of books. */
class AppLogicTest {
    private fun engine(spread: Boolean, rtl: Boolean, pages: Int, page: Int): CurlEngine {
        val e = CurlEngine()
        e.layout = BookLayout.make(Size(if (spread) 900.0 else 400.0, 700.0), spread, rtl, 1.45, null, 0.0)
        e.pageCount = pages
        e.page = page
        return e
    }

    @Test
    fun `The sheets of a book at rest`() {
        val single = SceneBuilder.build(engine(false, false, 20, 4), showStack = false)
        assertEquals(listOf(4), single.quads.map { it.front })
        assertEquals(1, single.quads[0].spineSide)
        assertEquals(1.0, single.flipX)

        val e = engine(true, false, 20, 4)
        val spread = SceneBuilder.build(e, showStack = false)
        assertEquals(listOf(e.slots.first, e.slots.second), spread.quads.map { it.front })
        assertEquals(listOf(2, 1), spread.quads.map { it.spineSide })
        assertEquals(-e.layout.pageSize.width, spread.quads[0].x)

        // The thickness: nothing before the first page, everything after it; and the other way round at the end.
        val first = SceneBuilder.build(engine(false, false, 20, 0), showStack = true)
        assertEquals(7, first.quads.count { it.front == null })
        val last = SceneBuilder.build(engine(false, false, 20, 19), showStack = true)
        assertEquals(0, last.quads.count { it.front == null }, "a single page shows only what is to come")
        val middle = SceneBuilder.build(engine(true, false, 21, 10), showStack = true)
        val strips = middle.quads.filter { it.front == null }
        assertTrue(strips.any { it.x < 0 } && strips.any { it.x == 0.0 }, "both sides of an open book are thick")
        assertTrue(strips.all { it.zBase < -3 && it.tint < 0.97 }, "they lie below the pages and are a little darker")
        // In a book read from right to left what is to come lies on the left of the screen: the far side of mirrored space.
        val rtl = SceneBuilder.build(engine(false, true, 20, 0), showStack = true)
        assertEquals(-1.0, rtl.flipX)
        assertEquals(7, rtl.quads.count { it.front == null })
    }

    @Test
    fun `A book of one page, and one that is still being set`() {
        // What is on the screen before a text has been set: one page, open, nothing to turn.
        for (spread in listOf(false, true)) {
            for (rtl in listOf(false, true)) {
                val e = engine(spread, rtl, 1, 0)
                val scene = SceneBuilder.build(e, showStack = true)
                assertTrue(scene.quads.isNotEmpty())
                assertTrue(scene.quads.all { it.width > 0 && it.height > 0 })
                assertTrue(!e.canGoForward && !e.canGoBackward)
                assertTrue(SceneBuilder.wanted(e).all { it == 0 })
            }
        }
    }

    @Test
    fun `The hand a moment into a turn, as pictures of the app show it`() {
        for (spread in listOf(false, true)) {
            for (rtl in listOf(false, true)) {
                val e = engine(spread, rtl, 20, 4)
                assertTrue(e.autoTurn(1, now = 0.0))
                val hand = TurningHand(e.turn!!, e.layout, 0.0)
                val moment = CurlEngine.AUTO_TURN * 0.16
                var now = 0.0
                var pose: HandPose? = null
                while (now < moment) {
                    now = minOf(moment, now + 1.0 / 120)
                    e.tick(now)
                    pose = hand.pose(e.turn, e.curl(), now)
                }
                val seen = assertNotNull(pose, "the hand is there")
                assertTrue(seen.opacity > 0.5, "and to be seen: ${seen.opacity}")
                assertTrue(e.isTurning, "the page has not come to rest")
                // On the page it turns: within the view, not far outside it.
                assertTrue(seen.tip.x > -40 && seen.tip.x < e.layout.viewSize.width + 40 && seen.tip.y > 0 && seen.tip.y < e.layout.viewSize.height)
                // With pages from right to left it is the other hand.
                assertEquals(rtl, seen.left)
            }
        }
    }

    @Test
    fun `The sheets while a page turns`() {
        val e = engine(false, false, 20, 4)
        assertTrue(e.autoTurn(1, now = 0.0))
        e.tick(0.2)
        val scene = SceneBuilder.build(e, showStack = false)
        assertEquals(2, scene.quads.size)
        val (under, leaf) = scene.quads
        assertEquals(5, under.front)
        assertEquals(SceneBuilder.SHADOW, under.shadow)
        assertEquals(4, leaf.front)
        assertEquals(1, leaf.mode)
        assertEquals(1, leaf.backMode, "a single page has nothing printed on its back: the front shines through")
        assertTrue(scene.radius > 0 && leaf.zBase > under.zBase)

        val s = engine(true, false, 20, 4)
        val before = s.slots
        assertTrue(s.autoTurn(1, now = 0.0))
        s.tick(0.2)
        val open = SceneBuilder.build(s, showStack = false)
        assertEquals(3, open.quads.size)
        assertEquals(before.first, open.quads[0].front, "the other page stays")
        assertEquals(before.second, open.quads[2].front)
        assertEquals(0, open.quads[2].backMode)
        assertEquals(before.second + 1, open.quads[2].back, "the back of the leaf is the next page")
        assertEquals(before.second + 2, open.quads[1].front)
        // Whatever the scene shows is asked for, and nothing that is no page.
        val wanted = SceneBuilder.wanted(s)
        assertTrue(open.quads.mapNotNull { it.front }.all { it in wanted } && wanted.all { it in 0 until 20 })
    }

    @Test
    fun `The pace of pages that turn themselves`() {
        assertEquals(6, AutoPace.step(5, 1))
        assertEquals(4, AutoPace.step(5, -1))
        assertEquals(2, AutoPace.step(2, -1))
        assertEquals(25, AutoPace.step(20, 1))
        assertEquals(19, AutoPace.step(20, -1))
        assertEquals(70, AutoPace.step(62, 1))
        assertEquals(60, AutoPace.step(62, -1))
        assertEquals(55, AutoPace.step(60, -1))
        assertEquals(210, AutoPace.step(180, 1))
        assertEquals(170, AutoPace.step(180, -1))
        assertEquals(600, AutoPace.step(600, 1))
        assertEquals(570, AutoPace.step(9999, -1))
        val up = ArrayList<Int>()
        var s = AutoPace.SHORTEST
        while (s < AutoPace.LONGEST) { up += s; s = AutoPace.step(s, 1) }
        val down = ArrayList<Int>()
        while (s > AutoPace.SHORTEST) { s = AutoPace.step(s, -1); down += s }
        assertEquals(up, down.reversed(), "the way down is the way up")
        assertTrue(up.containsAll(AutoPace.usual))
        val was = L10n.isJa
        try {
            L10n.isJa = true
            assertEquals(listOf("45秒", "1分", "1分30秒", "2分"), listOf(45, 60, 90, 120).map(AutoPace::words))
            assertEquals("1分30秒ごと", AutoPace.every(90))
            L10n.isJa = false
            assertEquals(listOf("45 seconds", "1 minute", "1 min 30 s", "2 minutes", "1 second"), listOf(45, 60, 90, 120, 1).map(AutoPace::words))
            assertEquals("Every 20 seconds", AutoPace.every(20))
        } finally {
            L10n.isJa = was
        }
    }

    @Test
    fun `The list of books`() {
        var shelf = Shelf()
        shelf = shelf.with(Book("a", "A", file = "a.txt", added = 1))
        shelf = shelf.with(Book("b", "B", file = "asset:b.txt", added = 2))
        shelf = shelf.with(Book("c", "C", kind = "pdf", file = "c.pdf", added = 3))
        assertEquals(listOf("c", "b", "a"), shelf.sorted.map { it.id }, "the newest first while none was opened")
        assertNull(shelf.current)
        shelf = shelf.changed("a") { it.copy(opened = 10, place = 1200, progress = 0.4) }
        assertEquals(listOf("a", "c", "b"), shelf.sorted.map { it.id })
        assertEquals("a", shelf.current?.id)
        shelf = shelf.changed("b") { it.copy(opened = 20, progress = 1.0) }
        assertEquals("a", shelf.current?.id, "a finished book is not the one to go on with")
        val back = Shelf.decoded(shelf.encoded())
        assertEquals(shelf, back)
        assertEquals(1200, back["a"]?.place)
        assertTrue(back["b"]!!.isSample && !back["a"]!!.isSample)
        assertEquals(BookKind.PDF, back["c"]?.bookKind)
        assertEquals(listOf("a", "b"), back.without("c").books.map { it.id })
        assertEquals(Shelf(), Shelf.decoded("{ not a list"))
        assertEquals(Shelf(), Shelf.decoded(null))
        assertEquals(1, Shelf.decoded("""{"version":1,"books":[{"id":"x","title":"X","file":"x.txt","later":true}]}""").books.size, "a list written by a newer app")
        assertEquals(BookKind.PICTURES, BookKind.forFile("Comic.CBZ"))
        assertEquals(BookKind.TEXT, BookKind.forFile("a.b.txt"))
        assertNull(BookKind.forFile("song.mp3"))
        assertNull(BookKind.forFile("noextension"))
    }

    @Test
    fun `A text names itself`() {
        val resources = File(System.getProperty("viewerduo.resources"))
        TextMarkup.rareTable = { File(resources, "gaiji.txt").readText() }
        val raw = TextMarkup.decode(File(resources, "restaurant_ja.txt").readBytes())
        val names = bookNames(PlainText.chapters(raw, "restaurant_ja"))
        assertNotNull(names)
        assertEquals("注文の多い料理店", names.first)
        assertEquals("宮沢賢治", names.second)
        assertNull(bookNames(PlainText.chapters("ただの一行。\n\n本文がつづく。それだけの文章。\n", "memo")), "a note has no title page")
    }

    @Test
    fun `The grain of the desk is the iPhone's`() {
        // The first numbers of the iPhone app's SeededRandom(seed: 7).
        var state = 7uL * 0x9E3779B97F4A7C15uL or 1uL
        val r = SeededRandom(7)
        repeat(5) {
            state = state xor (state shl 13); state = state xor (state shr 7); state = state xor (state shl 17)
            assertEquals((state % 1_000_000uL).toDouble() / 1_000_000, r.next())
        }
        assertEquals(0xFFFAF4E6.toInt(), Paper.CREAM.background.argb())
        assertEquals(Paper.CREAM, Paper.of("nothing"))
        assertEquals(Desk.LEATHER, Desk.of("leather"))
    }
}
