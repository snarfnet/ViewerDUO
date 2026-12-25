package com.tokyonasu.viewerduo.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * A text must be read here as it is on the iPhone, to the character: a place in a book is a count of characters.
 * text_golden.jsonl is written by the iPhone app's own code (Tests/Golden/text.swift, scripts/golden.sh).
 */
class TextGoldenTest {
    private val resources = File(System.getProperty("viewerduo.resources") ?: "../../ViewerDUO/Resources")

    private fun fnv(s: String): String {
        var h = 0xcbf29ce484222325UL
        for (c in s) h = (h xor c.code.toULong()) * 0x100000001b3UL
        return h.toString(16)
    }

    /** Short texts are written down as they are, long ones by their length and a number that changes with any character. */
    private fun sameText(want: JsonElement, got: String, what: String) {
        if (want is JsonPrimitive) {
            assertEquals(want.content, got, what)
        } else {
            val o = want.jsonObject
            assertEquals(o.getValue("length").jsonPrimitive.int, got.length, "$what: length")
            assertEquals(o.getValue("hash").jsonPrimitive.content, fnv(got), "$what: characters")
        }
    }

    private fun rows(e: JsonElement?): List<List<String>> = (e as? JsonArray)?.map { row -> row.jsonArray.map { it.jsonPrimitive.content } } ?: emptyList()

    private fun <T> rows(runs: Runs<T>, same: (T, T) -> Boolean = { a, b -> a == b }, value: (T) -> String): List<List<String>> =
        runs.merged(same).map { listOf(it.start.toString(), it.length.toString(), value(it.value)) }

    @Test
    fun `texts are read as on the iPhone`() {
        TextMarkup.rareTable = { File(resources, "gaiji.txt").readText() }
        val lines = javaClass.getResourceAsStream("/text_golden.jsonl")!!.bufferedReader().readLines().filter { it.isNotBlank() }
        var texts = 0
        var compared = 0
        for (line in lines) {
            val o: JsonObject = Json.parseToJsonElement(line).jsonObject
            fun text(key: String) = o.getValue(key).jsonPrimitive.content
            when {
                "name" in o -> {
                    val name = text("name")
                    val raw = o["file"]?.let { TextMarkup.decode(File(resources, it.jsonPrimitive.content).readBytes()) } ?: text("raw")
                    val m = TextMarkup.parse(raw)
                    sameText(o.getValue("text"), m.text, "$name: cleaned text")
                    assertEquals(rows(o["ruby"]), m.ruby.map { listOf(it.span.start.toString(), it.span.length.toString(), it.text) }, "$name: ruby")
                    assertEquals(rows(o["dots"]), m.dots.map { listOf(it.start.toString(), it.length.toString()) }, "$name: dots")
                    assertEquals(rows(o["headings"]), m.headings.map { listOf(it.span.start.toString(), it.span.length.toString(), it.level.toString()) }, "$name: headings")
                    assertEquals(o["legend"]?.jsonArray?.map { it.jsonPrimitive.int }, m.legend?.let { listOf(it.start, it.length) }, "$name: legend")
                    assertEquals(o.getValue("breaks").jsonArray.map { it.jsonPrimitive.int }, m.breaks, "$name: breaks")
                    assertEquals(rows(o["indents"]), m.indents.map { listOf(it.span.start, it.span.length, it.first, it.rest).map(Int::toString) }, "$name: indents")
                    assertEquals(rows(o["ends"]), m.ends.map { listOf(it.span.start, it.span.length, it.up).map(Int::toString) }, "$name: ends")

                    val want = o.getValue("chapters").jsonArray.map { it.jsonObject }
                    val got = PlainText.chapters(raw, text("title"))
                    assertEquals(want.map { it.getValue("title").jsonPrimitive.content }, got.map { it.title }, "$name: chapters")
                    for ((w, g) in want.zip(got)) {
                        val what = "$name, chapter “${g.title}”"
                        sameText(w.getValue("text"), g.text, "$what: text")
                        assertEquals(w.getValue("titleLength").jsonPrimitive.int, g.titleLength, "$what: title length")
                        assertEquals(w.getValue("cuts").jsonArray.map { c -> c.jsonArray.map { it.jsonPrimitive.int } }, g.cuts.map { listOf(it.from, it.to) }, "$what: cuts")
                        assertEquals(rows(w["ruby"]), rows(g.ruby, { a, b -> a === b }) { it.text }, "$what: ruby")
                        assertEquals(rows(w["dots"]), rows(g.dots) { "1" }, "$what: dots")
                        assertEquals(rows(w["headings"]), rows(g.headings) { it.toString() }, "$what: headings")
                        assertEquals(rows(w["bold"]), rows(g.bold) { "1" }, "$what: bold")
                        assertEquals(rows(w["titles"]), rows(g.titles) { it.toString() }, "$what: title lines")
                        assertEquals(rows(w["small"]), rows(g.small) { "1" }, "$what: small print")
                        assertEquals(rows(w["indents"]), rows(g.indents) { it.toString() }, "$what: indents")
                        assertEquals(rows(w["ends"]), rows(g.ends) { it.toString() }, "$what: ends")
                        compared += 9
                    }
                    texts++
                }
                "upright" in o -> {
                    val u = TextMarkup.upright(text("upright"))
                    assertEquals(text("text"), u.text, "upright: ${text("upright")}")
                    assertEquals(rows(o["combined"]), u.combined.map { listOf(it.start.toString(), it.length.toString()) }, "combined: ${text("upright")}")
                    assertEquals(o.getValue("changed").jsonArray.map { it.jsonPrimitive.int }.sorted(), u.changed.sorted(), "changed: ${text("upright")}")
                    compared += 3
                }
                "heading" in o -> {
                    assertEquals(text("is") == "1", PlainText.isHeading(text("heading")), "is “${text("heading")}” a heading")
                    compared++
                }
            }
        }
        assertTrue(texts >= 20 && compared > 200, "$texts texts, $compared things compared")
        println("Texts are read as on the iPhone: $texts texts, $compared things alike")
    }

    @Test
    fun `files in any of the usual encodings are read`() {
        val words = "吾輩は猫である。名前はまだ無い。Émile"
        val plain = "吾輩は猫である。名前はまだ無い。"
        assertEquals(words, TextMarkup.decode(words.toByteArray(Charsets.UTF_8)))
        assertEquals(words, TextMarkup.decode(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + words.toByteArray(Charsets.UTF_8)), "with a mark at the head")
        assertEquals(words, TextMarkup.decode(byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + words.toByteArray(Charsets.UTF_16LE)))
        assertEquals(words, TextMarkup.decode(byteArrayOf(0xFE.toByte(), 0xFF.toByte()) + words.toByteArray(Charsets.UTF_16BE)))
        assertEquals(plain, TextMarkup.decode(plain.toByteArray(charset("windows-31j"))))
        assertEquals(plain, TextMarkup.decode(plain.toByteArray(charset("EUC-JP"))))
        // One stray byte in a Shift JIS file must not turn the book into gibberish.
        val damaged = plain.toByteArray(charset("windows-31j")).toMutableList().also { it.add(8, 0xFD.toByte()) }.toByteArray()
        val read = TextMarkup.decode(damaged)
        assertTrue(read.startsWith("吾輩は猫") && read.endsWith("名前はまだ無い。"), read)
    }

    @Test
    fun `what is said about a stretch replaces what was said before`() {
        val r = Runs<Int>()
        r.set(0, 10, 1)
        r.set(3, 5, 2)
        r.set(8, 14, 3)
        r.set(4, 9, 4)
        assertEquals(listOf(listOf(0, 3, 1), listOf(3, 4, 2), listOf(4, 9, 4), listOf(9, 14, 3)), r.all.map { listOf(it.start, it.end, it.value) })
        assertEquals(2, r[3])
        assertEquals(null, r[14])
        assertEquals(listOf(listOf(2, 3, 1), listOf(3, 4, 2), listOf(4, 6, 4)), r.within(2, 6).map { listOf(it.start, it.end, it.value) })
    }
}
