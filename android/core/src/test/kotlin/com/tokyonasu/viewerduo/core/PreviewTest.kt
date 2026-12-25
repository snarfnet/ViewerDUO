package com.tokyonasu.viewerduo.core

import java.awt.BasicStroke
import java.awt.Color
import java.awt.Font
import java.awt.Graphics2D
import java.awt.RenderingHints
import java.awt.font.FontRenderContext
import java.awt.geom.Ellipse2D
import java.awt.geom.Line2D
import java.awt.geom.Path2D
import java.awt.image.BufferedImage
import java.io.File
import javax.imageio.ImageIO
import kotlin.test.Test

/**
 * Draws pages with the letters this machine has, to look at: build/preview. No judge of anything, but the quickest way
 * to see what the typesetter does. The drawing follows the same rules as the app's (PageDrawer), with the column forms
 * made by hand, as the app does where the letters have none of their own.
 */
class PreviewTest {
    private val resources = File(System.getProperty("viewerduo.resources") ?: "../../ViewerDUO/Resources")
    private val base: Font = listOf("/usr/share/fonts/opentype/ipafont-gothic/ipag.ttf", "/usr/share/fonts/truetype/fonts-japanese-gothic.ttf")
        .map(::File).firstOrNull { it.exists() }?.let { Font.createFont(Font.TRUETYPE_FONT, it) } ?: Font(Font.SERIF, Font.PLAIN, 1)
    private val frc = FontRenderContext(null, true, true)
    private val measurer = Measurer { text, size, _, _ -> base.deriveFont(size.toFloat()).getStringBounds(text, frc).width }

    private val paper = Color(250, 244, 230)
    private val inks = mapOf(Ink.TEXT to Color(43, 36, 28), Ink.HEADING to Color(31, 23, 15), Ink.MUTED to Color(148, 135, 117))

    private fun draw(g: Graphics2D, layout: PageLayout) {
        g.color = paper
        g.fillRect(0, 0, layout.size.width.toInt() + 1, layout.size.height.toInt() + 1)
        for (s in layout.strokes) {
            val c = inks.getValue(s.ink)
            g.color = Color(c.red, c.green, c.blue, (s.alpha * 255).toInt())
            g.stroke = BasicStroke(s.width.toFloat())
            g.draw(Line2D.Double(s.x1, s.y1, s.x2, s.y2))
        }
        for (f in layout.fills) {
            g.color = inks.getValue(f.ink)
            val path = Path2D.Double()
            path.moveTo(f.points[0], f.points[1])
            for (i in 2 until f.points.size step 2) path.lineTo(f.points[i], f.points[i + 1])
            path.closePath()
            g.fill(path)
        }
        for (d in layout.dots) {
            g.color = inks.getValue(d.ink)
            g.fill(Ellipse2D.Double(d.x - d.radius, d.y - d.radius, d.radius * 2, d.radius * 2))
        }
        for (p in layout.pieces) {
            g.color = inks.getValue(p.ink)
            g.font = base.deriveFont(if (p.bold) Font.BOLD else Font.PLAIN, p.size.toFloat())
            val size = p.size
            when (p.mode) {
                Piece.ACROSS -> g.drawString(p.text, p.x.toFloat(), p.y.toFloat())
                Piece.UPRIGHT -> {
                    val w = g.font.getStringBounds(p.text, frc).width
                    val old = g.transform
                    when (Letters.Column.form(p.text.codePointAt(0))) {
                        Letters.Column.TURNED -> {
                            g.rotate(Math.PI / 2, p.x, p.y + size / 2)
                            g.drawString(p.text, (p.x - w / 2).toFloat(), (p.y + size / 2 + size * 0.38).toFloat())
                        }
                        Letters.Column.CORNER -> g.drawString(p.text, (p.x - w / 2 + size * 0.6).toFloat(), (p.y + size * 0.88 - size * 0.55).toFloat())
                        Letters.Column.SMALL -> g.drawString(p.text, (p.x - w / 2 + size * 0.1).toFloat(), (p.y + size * 0.88 - size * 0.1).toFloat())
                        else -> g.drawString(p.text, (p.x - w / 2).toFloat(), (p.y + size * 0.88).toFloat())
                    }
                    g.transform = old
                }
                Piece.SIDEWAYS -> {
                    val old = g.transform
                    g.rotate(Math.PI / 2, p.x, p.y)
                    g.drawString(p.text, p.x.toFloat(), (p.y + size * 0.36).toFloat())
                    g.transform = old
                }
                Piece.COMBINED -> {
                    val w = g.font.getStringBounds(p.text, frc).width
                    val old = g.transform
                    val squeeze = minOf(1.0, size / w)
                    g.translate(p.x - w * squeeze / 2, p.y + size * 0.86)
                    g.scale(squeeze, 1.0)
                    g.drawString(p.text, 0f, 0f)
                    g.transform = old
                }
            }
        }
    }

    private fun sheet(name: String, pages: TextPages, which: List<Int>) {
        val scale = 2.0
        val w = pages.pageSize.width
        val h = pages.pageSize.height
        val shown = which.filter { it < pages.pageCount }
        val image = BufferedImage(((w + 8) * shown.size * scale).toInt(), (h * scale).toInt(), BufferedImage.TYPE_INT_RGB)
        val g = image.createGraphics()
        g.setRenderingHint(RenderingHints.KEY_ANTIALIASING, RenderingHints.VALUE_ANTIALIAS_ON)
        g.setRenderingHint(RenderingHints.KEY_TEXT_ANTIALIASING, RenderingHints.VALUE_TEXT_ANTIALIAS_ON)
        g.setRenderingHint(RenderingHints.KEY_FRACTIONALMETRICS, RenderingHints.VALUE_FRACTIONALMETRICS_ON)
        g.color = Color(60, 40, 28)
        g.fillRect(0, 0, image.width, image.height)
        g.scale(scale, scale)
        for ((i, page) in shown.withIndex()) {
            val old = g.transform
            g.translate((w + 8) * i + 4, 0.0)
            draw(g, pages.layout(page))
            g.transform = old
        }
        g.dispose()
        val dir = File("build/preview").apply { mkdirs() }
        ImageIO.write(image, "png", File(dir, "$name.png"))
    }

    @Test
    fun `pages to look at`() {
        TextMarkup.rareTable = { File(resources, "gaiji.txt").readText() }
        fun book(file: String, title: String) = PlainText.chapters(TextMarkup.decode(File(resources, file).readBytes()), title)
        val size = Size(362.0, 525.0)
        val restaurant = book("restaurant_ja.txt", "注文の多い料理店")
        sheet("restaurant_columns", TextPages("注文の多い料理店", restaurant, measurer, TypeStyle(vertical = true), size), listOf(0, 1, 2, 3))
        sheet("restaurant_across", TextPages("注文の多い料理店", restaurant, measurer, TypeStyle(), size), listOf(0, 1, 2, 3))
        val guide = book("sample_ja.txt", "Viewer DUO の使い方")
        sheet("guide_across", TextPages("Viewer DUO の使い方", guide, measurer, TypeStyle(), size), listOf(0, 1, 2, 3))
        sheet("guide_columns", TextPages("Viewer DUO の使い方", guide, measurer, TypeStyle(vertical = true), size), listOf(0, 1, 2, 3))
        val giant = book("giant_en.txt", "The Selfish Giant")
        sheet("giant", TextPages("The Selfish Giant", giant, measurer, TypeStyle(), size), listOf(0, 1, 2, 3))
        val last = TextPages("注文の多い料理店", restaurant, measurer, TypeStyle(vertical = true), size)
        sheet("restaurant_end", last, listOf(last.pageCount - 2, last.pageCount - 1))
    }
}
