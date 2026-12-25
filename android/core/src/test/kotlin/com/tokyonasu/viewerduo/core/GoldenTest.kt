package com.tokyonasu.viewerduo.core

import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/**
 * The page and the hand must do on Android what they do on the iPhone. curl_golden.txt is written by the iPhone
 * app's own code (Tests/Golden/main.swift, scripts/golden.sh): a line is something done, then what came of it.
 */
class GoldenTest {
    @Test
    fun `the page turns as it does on the iPhone`() {
        val lines = javaClass.getResourceAsStream("/curl_golden.txt")!!.bufferedReader().readLines()
        assertTrue(lines.size > 5000, "the record is there")
        var e = CurlEngine()
        var hand: TurningHand? = null
        var compared = 0
        for ((n, line) in lines.withIndex()) {
            val parts = line.split(" | ")
            val a = parts[0].split(" ")
            val want = if (parts.size > 1) parts[1].split(" ") else emptyList()
            fun where() = "line ${n + 1}: $line"
            fun same(got: Double, i: Int) {
                compared++
                val w = want[i].toDouble()
                // Written down to seven places; the two machines' sines and powers differ in the last of sixteen.
                if (abs(got - w) > 1e-6 + 1e-9 * abs(w)) fail("${where()}\n  value $i is $got")
            }
            fun same(got: Int, i: Int) {
                compared++
                assertEquals(want[i].toInt(), got, where() + " (value $i)")
            }
            fun d(i: Int) = a[i].toDouble()
            when (a[0]) {
                "L" -> {
                    e = CurlEngine()
                    hand = null
                    e.layout = BookLayout.make(Size(d(1), d(2)), a[3] == "1", a[4] == "1", d(5), a[6].toDoubleOrNull(), d(7))
                    e.pageCount = a[8].toInt()
                    e.page = a[9].toInt()
                    e.coverAlone = a[10] == "1"
                    e.softness = d(11)
                    same(e.layout.pageSize.width, 0)
                    same(e.layout.pageSize.height, 1)
                    same(e.layout.spineX, 2)
                    same(e.layout.top, 3)
                }
                "Q" -> {
                    same(if (e.canGoForward) 1 else 0, 0)
                    same(if (e.canGoBackward) 1 else 0, 1)
                    same(e.slots.first, 2)
                    same(e.slots.second, 3)
                    assertEquals(want.getOrElse(4) { "" }, e.neededPages.joinToString(","), where())
                }
                "S" -> {
                    same(e.page, 0)
                    val t = e.turn
                    val c = e.curl()
                    same(if (t == null) 0 else 1, 1)
                    if (t != null && c != null) {
                        same(t.finger.x, 2); same(t.finger.y, 3)
                        same(c.axisPoint.x, 4); same(c.axisPoint.y, 5)
                        same(c.axisNormal.x, 6); same(c.axisNormal.y, 7)
                        same(c.radius, 8); same(c.progress, 9)
                        same(t.leaf, 10); same(t.back ?: -9, 11); same(t.under, 12); same(t.stationary ?: -9, 13)
                        same(if (t.mirrored) 1 else 0, 14)
                        same(e.flipX, 15)
                    } else {
                        assertEquals(2, want.size, where())
                    }
                }
                "A" -> same(if (e.autoTurn(a[1].toInt(), d(2), d(3))) 1 else 0, 0)
                "D" -> same(e.directionForTouch(Point(d(1), d(2))) ?: 0, 0)
                "W" -> same(e.directionForDrag(Point(d(1), d(2)), Point(d(3), d(4))) ?: 0, 0)
                "B" -> same(if (e.beginTurn(a[1].toInt(), Point(d(2), d(3)))) 1 else 0, 0)
                "U" -> e.update(Point(d(1), d(2)))
                "E" -> e.endTurn(Point(d(1), d(2)), d(3))
                "H" -> e.hurry(d(1), d(2))
                "T" -> same(if (e.tick(d(1))) 1 else 0, 0)
                "N" -> hand = TurningHand(e.turn!!, e.layout, d(1))
                "G" -> hand!!.letGo(d(1))
                "P" -> {
                    val h = hand!!
                    val p = h.pose(e.turn, e.curl(), d(1))
                    if (want[0] == "-") {
                        assertEquals(null, p, where())
                    } else {
                        if (p == null) fail(where() + "\n  no hand")
                        same(p.tip.x, 0); same(p.tip.y, 1); same(p.angle, 2); same(p.scale, 3); same(p.lift, 4); same(p.opacity, 5)
                        same(if (p.left) 1 else 0, 6)
                        same(if (h.isHolding) 1 else 0, 7)
                    }
                }
                else -> fail("what is ${where()}")
            }
        }
        assertTrue(compared > 40000, "compared $compared numbers")
        println("The page turns as it does on the iPhone: $compared numbers alike")
    }
}
