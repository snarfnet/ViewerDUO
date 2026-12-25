package com.tokyonasu.viewerduo.gl

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.DashPathEffect
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import com.tokyonasu.viewerduo.core.Desk
import com.tokyonasu.viewerduo.core.SeededRandom
import kotlin.math.max
import kotlin.math.sin

/**
 * The surface the book rests on: a gradient, the grain of its material, and darker corners. Drawn the way the iPhone
 * app draws it, with the same numbers from the same generator, so that the walnut is the same piece of wood.
 */
object DeskArt {
    /** A picture of [width] by [height] pixels, with [density] pixels for a point. */
    fun bitmap(desk: Desk, width: Int, height: Int, density: Float): Bitmap {
        val bitmap = Bitmap.createBitmap(max(1, width), max(1, height), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        canvas.scale(density, density)
        draw(canvas, desk, width / density, height / density)
        return bitmap
    }

    fun draw(c: Canvas, desk: Desk, w: Float, h: Float) {
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        fill.shader = LinearGradient(0f, 0f, w, h, intArrayOf(desk.highlight.argb(), desk.base.argb(), desk.shadow.argb()), null, Shader.TileMode.CLAMP)
        c.drawRect(0f, 0f, w, h, fill)
        fill.shader = null
        val line = Paint(Paint.ANTI_ALIAS_FLAG)
        line.style = Paint.Style.STROKE
        val rng = SeededRandom(7)
        val path = Path()
        when (desk) {
            Desk.WALNUT -> {
                // Long wavy lines of grain, running across.
                val count = (h / 9).toInt() + 8
                for (i in 0 until count) {
                    path.rewind()
                    val y0 = i * 9 + rng.range(-4.0, 4.0).toFloat()
                    path.moveTo(-20f, y0)
                    var x = -20f
                    val amp = rng.range(2.0, 9.0).toFloat()
                    val freq = rng.range(0.004, 0.012).toFloat()
                    val phase = rng.range(0.0, 6.28).toFloat()
                    while (x < w + 20) {
                        x += 24
                        path.lineTo(x, y0 + sin(x * freq + phase) * amp + rng.range(-0.8, 0.8).toFloat())
                    }
                    line.strokeWidth = rng.range(0.4, 1.6).toFloat()
                    line.color = desk.grain.argb(rng.range(0.10, 0.28))
                    c.drawPath(path, line)
                }
                // A few darker knots.
                line.strokeWidth = 0.8f
                line.color = desk.grain.argb(0.18)
                for (n in 0 until 3) {
                    val cx = rng.range(0.1, 0.9).toFloat() * w
                    val cy = rng.range(0.1, 0.9).toFloat() * h
                    for (k in 0 until 5) {
                        val r = 18f + k * 9
                        c.drawOval(RectF(cx - r * 1.8f, cy - r * 0.55f, cx + r * 1.8f, cy + r * 0.55f), line)
                    }
                }
            }
            Desk.MARBLE -> {
                for (n in 0 until 9) {
                    path.rewind()
                    var px = rng.range(-0.1, 1.1).toFloat() * w
                    var py = -10f
                    path.moveTo(px, py)
                    while (py < h + 10) {
                        val nx = px + rng.range(-70.0, 70.0).toFloat()
                        val ny = py + rng.range(40.0, 120.0).toFloat()
                        val c1x = px + rng.range(-50.0, 50.0).toFloat()
                        val c2x = nx + rng.range(-50.0, 50.0).toFloat()
                        path.cubicTo(c1x, py + 30, c2x, ny - 30, nx, ny)
                        px = nx
                        py = ny
                    }
                    line.color = desk.grain.argb(rng.range(0.08, 0.22))
                    line.strokeWidth = rng.range(0.5, 2.2).toFloat()
                    c.drawPath(path, line)
                }
                for (n in 0 until 40) {
                    val r = rng.range(30.0, 160.0).toFloat()
                    val x = rng.range(0.0, 1.0).toFloat() * w - r / 2
                    val y = rng.range(0.0, 1.0).toFloat() * h - r / 2
                    fill.color = (0xFFFFFF) or (((rng.range(0.03, 0.09) * 255).toInt()) shl 24)
                    c.drawOval(RectF(x, y, x + r, y + r * 0.6f), fill)
                }
            }
            Desk.LINEN -> {
                line.color = desk.grain.argb(0.16)
                line.strokeWidth = 0.6f
                var x = 0f
                while (x < w) {
                    c.drawLine(x, 0f, x, h, line)
                    x += 3
                }
                var y = 0f
                while (y < h) {
                    c.drawLine(0f, y, w, y, line)
                    y += 3
                }
                for (n in 0 until 120) {
                    val rx = rng.range(0.0, 1.0).toFloat() * w
                    val ry = rng.range(0.0, 1.0).toFloat() * h
                    val rw = rng.range(6.0, 40.0).toFloat()
                    fill.color = desk.highlight.argb(rng.range(0.10, 0.30))
                    c.drawRect(rx, ry, rx + rw, ry + 1, fill)
                }
            }
            Desk.LEATHER -> {
                for (n in 0 until 700) {
                    val r = rng.range(1.2, 4.5).toFloat()
                    val x = rng.range(0.0, 1.0).toFloat() * w
                    val y = rng.range(0.0, 1.0).toFloat() * h
                    val tall = r * rng.range(0.6, 1.4).toFloat()
                    val dark = rng.next() > 0.5
                    fill.color = (if (dark) desk.shadow else desk.highlight).argb(rng.range(0.10, 0.35))
                    c.drawOval(RectF(x, y, x + r, y + tall), fill)
                }
                // A stitched border.
                line.color = desk.accent.argb(0.45)
                line.strokeWidth = 1.4f
                line.pathEffect = DashPathEffect(floatArrayOf(7f, 6f), 0f)
                c.drawRoundRect(RectF(26f, 26f, w - 26, h - 26), 18f, 18f, line)
                line.pathEffect = null
            }
            Desk.SLATE -> {
                for (n in 0 until 500) {
                    val r = rng.range(0.6, 2.2).toFloat()
                    val x = rng.range(0.0, 1.0).toFloat() * w
                    val y = rng.range(0.0, 1.0).toFloat() * h
                    fill.color = desk.grain.argb(rng.range(0.15, 0.45))
                    c.drawOval(RectF(x, y, x + r, y + r), fill)
                }
            }
            Desk.IVORY -> {
                for (n in 0 until 60) {
                    val r = rng.range(60.0, 260.0).toFloat()
                    val x = rng.range(0.0, 1.0).toFloat() * w - r / 2
                    val y = rng.range(0.0, 1.0).toFloat() * h - r / 2
                    fill.color = desk.grain.argb(rng.range(0.03, 0.08))
                    c.drawOval(RectF(x, y, x + r, y + r), fill)
                }
            }
        }
        // Darker towards the corners, as under one lamp.
        val dark = desk.shadow
        fill.shader = RadialGradient(
            w / 2, h / 2, 1100f, intArrayOf(dark.argb(0.0), dark.argb(0.0), dark.argb(if (desk.isLight) 0.28 else 0.55)),
            floatArrayOf(0f, 380f / 1100f, 1f), Shader.TileMode.CLAMP,
        )
        fill.color = 0xFF000000.toInt()
        c.drawRect(0f, 0f, w, h, fill)
    }
}
