package com.tokyonasu.viewerduo.gl

import android.graphics.Bitmap
import android.os.Build
import android.opengl.GLES30
import android.opengl.GLSurfaceView
import android.opengl.GLUtils
import android.util.Log
import com.tokyonasu.viewerduo.core.HandPose
import com.tokyonasu.viewerduo.core.Quad
import com.tokyonasu.viewerduo.core.Rgb
import com.tokyonasu.viewerduo.core.Scene
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.ConcurrentLinkedQueue
import javax.microedition.khronos.egl.EGL10
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.egl.EGLDisplay
import javax.microedition.khronos.opengles.GL10
import kotlin.math.cos
import kotlin.math.sin

/** All that one frame shows. Made on the main thread and never changed afterwards, so the drawing thread may read it. */
class Frame(
    /** The sheets of the book; null while there is no book. */
    val scene: Scene?,
    /** The view, in points. */
    val width: Double,
    val height: Double,
    val paper: Rgb,
    val hand: HandPose?,
    /** The paper is dark: the hand is veiled and its shadow faint. */
    val dim: Boolean,
    /** Looked at more closely: a point p of the view is drawn at p * [zoom] + ([shiftX], [shiftY]). */
    val zoom: Double = 1.0,
    val shiftX: Double = 0.0,
    val shiftY: Double = 0.0,
)

/**
 * Whether the edges of the pages are smoothed by the graphics chip, four samples to a dot.
 *
 * On a telephone they are. In the emulator of the Android tools they are not, until it is known better: the emulator
 * itself — the whole telephone, not the app — has fallen over on the build machines every time a book was closed in
 * it, at once or some seconds later, and never while books were only opened; a surface that is drawn smoothed is the
 * one thing this app asks of it that few others do. `--ez smooth true|false` at the app's start decides it either
 * way, for whoever wants to see for themselves.
 */
object Smoothing {
    /** No telephone, but the emulator of the Android tools: its graphics are done by a program. */
    val emulated: Boolean = Build.HARDWARE == "ranchu" || Build.HARDWARE == "goldfish"

    @Volatile
    var wanted: Boolean = !emulated
}

/**
 * Smooth edges where the chip offers them, and the deepest depth there is. Eight bits a colour, exactly: asked for
 * "at least eight", a telephone with a ten-bit screen hands out ten first.
 */
class SmoothConfig : GLSurfaceView.EGLConfigChooser {
    override fun chooseConfig(egl: EGL10, display: EGLDisplay): EGLConfig {
        val value = IntArray(1)
        fun attr(config: EGLConfig, name: Int) = if (egl.eglGetConfigAttrib(display, config, name, value)) value[0] else 0
        for (smooth in if (Smoothing.wanted) booleanArrayOf(true, false) else booleanArrayOf(false)) {
            val want = intArrayOf(
                EGL10.EGL_RED_SIZE, 8, EGL10.EGL_GREEN_SIZE, 8, EGL10.EGL_BLUE_SIZE, 8, EGL10.EGL_DEPTH_SIZE, 16,
                EGL10.EGL_RENDERABLE_TYPE, 0x40, // EGL_OPENGL_ES3_BIT
                EGL10.EGL_SAMPLE_BUFFERS, if (smooth) 1 else 0, EGL10.EGL_SAMPLES, if (smooth) 4 else 0, EGL10.EGL_NONE,
            )
            val count = IntArray(1)
            if (!egl.eglChooseConfig(display, want, null, 0, count) || count[0] <= 0) continue
            val found = arrayOfNulls<EGLConfig>(count[0])
            if (!egl.eglChooseConfig(display, want, found, found.size, count)) continue
            val fitting = found.filterNotNull().filter {
                attr(it, EGL10.EGL_RED_SIZE) == 8 && attr(it, EGL10.EGL_GREEN_SIZE) == 8 && attr(it, EGL10.EGL_BLUE_SIZE) == 8 &&
                    (attr(it, EGL10.EGL_SAMPLE_BUFFERS) > 0) == smooth
            }
            // The deepest depth, then no more samples than asked for, then no alpha the screen has no use for.
            fitting.minWithOrNull(compareBy({ -minOf(attr(it, EGL10.EGL_DEPTH_SIZE), 24) }, { attr(it, EGL10.EGL_SAMPLES) }, { attr(it, EGL10.EGL_ALPHA_SIZE) }))
                ?.let {
                    Log.i(
                        "ViewerDUO",
                        "the pages are drawn with ${attr(it, EGL10.EGL_SAMPLES)} samples a dot (smoothing wanted: ${Smoothing.wanted}, on ${Build.HARDWARE}), " +
                            "depth ${attr(it, EGL10.EGL_DEPTH_SIZE)}, alpha ${attr(it, EGL10.EGL_ALPHA_SIZE)}, out of ${found.size} ways",
                    )
                    return it
                }
        }
        throw IllegalStateException("This device offers no way to draw the pages")
    }
}

/**
 * Draws the desk, the sheets of the book and the hand. Everything here happens on the drawing thread; the main thread
 * hands over a [Frame] and asks for pictures to be taken in through [ask].
 *
 * @param onContext called on the drawing thread whenever its pictures are gone and must be sent again.
 */
class CurlRenderer(private val onContext: () -> Unit) : GLSurfaceView.Renderer {
    @Volatile
    var frame: Frame? = null

    private var pageProgram = 0
    private var spriteProgram = 0
    private val page = HashMap<String, Int>()
    private val sprite = HashMap<String, Int>()
    private var grid = 0
    private var gridIndices = 0
    private var indexCount = 0
    private var spriteBuffer = 0
    private val spriteData: FloatBuffer = ByteBuffer.allocateDirect(16 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()

    private val pages = HashMap<Int, Int>()
    private var generation = 0
    private var blank = 0
    private var blankColor: Rgb? = null
    private var desk = 0
    private val hand = IntArray(HAND_PICTURES)
    private var pixelWidth = 1
    private var pixelHeight = 1

    /** The largest picture this device's graphics chip takes, along one side. */
    @Volatile
    var largestPicture = 2048
        private set

    /**
     * What others want done with pictures. It is done when the next frame is drawn and not as it comes: a frame is
     * drawn only while there is something to draw on, and whatever is asked of the graphics chip while the app is put
     * away, between its surface going and coming back, is asked of nobody. A page taken in then would stay black.
     */
    private val asked = ConcurrentLinkedQueue<() -> Unit>()

    /** Has [work] done on the drawing thread before the next frame is drawn; that frame is asked for by the caller. */
    fun ask(work: () -> Unit) {
        asked.add(work)
    }

    // MARK: Pictures, taken in on the drawing thread

    /** Everything printed so far is out of date: another size of letters, another paper, another book. */
    fun reset(generation: Int) {
        this.generation = generation
        if (pages.isNotEmpty()) {
            val ids = pages.values.toIntArray()
            GLES30.glDeleteTextures(ids.size, ids, 0)
            pages.clear()
        }
    }

    fun setPage(generation: Int, index: Int, bitmap: Bitmap) {
        if (generation == this.generation) {
            pages.remove(index)?.let { GLES30.glDeleteTextures(1, intArrayOf(it), 0) }
            pages[index] = texture(bitmap, mipmaps = true)
        }
        bitmap.recycle()
    }

    fun dropPage(index: Int) {
        pages.remove(index)?.let { GLES30.glDeleteTextures(1, intArrayOf(it), 0) }
    }

    fun setDesk(bitmap: Bitmap) {
        if (desk != 0) GLES30.glDeleteTextures(1, intArrayOf(desk), 0)
        desk = texture(bitmap, mipmaps = false)
        bitmap.recycle()
    }

    /** The pictures of the hand, in the order of [HAND_NAMES]. */
    fun setHand(pictures: List<Bitmap>) {
        for ((i, b) in pictures.withIndex()) {
            if (i < hand.size) {
                if (hand[i] != 0) GLES30.glDeleteTextures(1, intArrayOf(hand[i]), 0)
                hand[i] = texture(b, mipmaps = true)
            }
            b.recycle()
        }
    }

    private fun texture(bitmap: Bitmap, mipmaps: Boolean): Int {
        val id = IntArray(1)
        GLES30.glGenTextures(1, id, 0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, id[0])
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, if (mipmaps) GLES30.GL_LINEAR_MIPMAP_LINEAR else GLES30.GL_LINEAR)
        GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, bitmap, 0)
        if (mipmaps) GLES30.glGenerateMipmap(GLES30.GL_TEXTURE_2D)
        return id[0]
    }

    private fun blankPaper(color: Rgb): Int {
        if (blank != 0 && blankColor == color) return blank
        if (blank != 0) GLES30.glDeleteTextures(1, intArrayOf(blank), 0)
        val b = Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888)
        b.eraseColor(color.argb())
        blank = texture(b, mipmaps = false)
        b.recycle()
        blankColor = color
        return blank
    }

    // MARK: Renderer

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        // Whatever this thread held belongs to a context that is gone.
        pages.clear()
        blank = 0
        blankColor = null
        desk = 0
        hand.fill(0)
        pageProgram = program(Shaders.PAGE_VERTEX, Shaders.PAGE_FRAGMENT)
        spriteProgram = program(Shaders.SPRITE_VERTEX, Shaders.SPRITE_FRAGMENT)
        page.clear()
        for (name in PAGE_UNIFORMS) page[name] = GLES30.glGetUniformLocation(pageProgram, name)
        sprite.clear()
        for (name in SPRITE_UNIFORMS) sprite[name] = GLES30.glGetUniformLocation(spriteProgram, name)
        makeGrid()
        val ids = IntArray(1)
        GLES30.glGenBuffers(1, ids, 0)
        spriteBuffer = ids[0]
        // Both sides of a sheet are drawn; which one is seen, the shader finds out for itself.
        GLES30.glDisable(GLES30.GL_CULL_FACE)
        GLES30.glDepthFunc(GLES30.GL_LESS)
        GLES30.glClearDepthf(1f)
        val most = IntArray(1)
        GLES30.glGetIntegerv(GLES30.GL_MAX_TEXTURE_SIZE, most, 0)
        if (most[0] >= 2048) largestPicture = most[0]
        Log.i(TAG, "drawn by ${GLES30.glGetString(GLES30.GL_RENDERER)} (${GLES30.glGetString(GLES30.GL_VERSION)}), pictures up to ${most[0]} dots a side")
        onContext()
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        pixelWidth = width
        pixelHeight = height
        GLES30.glViewport(0, 0, width, height)
    }

    override fun onDrawFrame(gl: GL10?) {
        while (true) (asked.poll() ?: break)()
        val f = frame
        GLES30.glDepthMask(true)
        GLES30.glClearColor(0.24f, 0.15f, 0.10f, 1f)
        GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT or GLES30.GL_DEPTH_BUFFER_BIT)
        if (f == null || f.width < 1 || f.height < 1) return
        // From points of the view to the screen's own measure, and nearer by as much as the reader looks closer.
        val sx = (2 * f.zoom / f.width).toFloat()
        val sy = (-2 * f.zoom / f.height).toFloat()
        val tx = (2 * f.shiftX / f.width - 1).toFloat()
        val ty = (1 - 2 * f.shiftY / f.height).toFloat()

        // The desk.
        GLES30.glDisable(GLES30.GL_DEPTH_TEST)
        GLES30.glDisable(GLES30.GL_BLEND)
        GLES30.glUseProgram(spriteProgram)
        GLES30.glUniform4f(sprite.getValue("uViewTransform"), sx, sy, tx, ty)
        GLES30.glUniform1i(sprite.getValue("uTex"), 0)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        if (desk != 0) {
            val w = f.width.toFloat()
            val h = f.height.toFloat()
            drawSprite(desk, floatArrayOf(0f, 0f, 0f, 0f, w, 0f, 1f, 0f, 0f, h, 0f, 1f, w, h, 1f, 1f), 1f, 0f)
        }

        // The book.
        val scene = f.scene
        if (scene != null) {
            GLES30.glEnable(GLES30.GL_DEPTH_TEST)
            GLES30.glUseProgram(pageProgram)
            GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, grid)
            GLES30.glEnableVertexAttribArray(0)
            GLES30.glVertexAttribPointer(0, 2, GLES30.GL_FLOAT, false, 0, 0)
            GLES30.glDisableVertexAttribArray(1)
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, gridIndices)
            val ox = scene.origin.x
            val oy = scene.origin.y
            GLES30.glUniform4f(page.getValue("uViewTransform"), sx, sy, tx + (ox * sx).toFloat(), ty + (oy * sy).toFloat())
            GLES30.glUniform4f(page.getValue("uPaperTint"), f.paper.r.toFloat(), f.paper.g.toFloat(), f.paper.b.toFloat(), 1f)
            GLES30.glUniform2f(page.getValue("uAxisPoint"), scene.axisPoint.x.toFloat(), scene.axisPoint.y.toFloat())
            GLES30.glUniform2f(page.getValue("uAxisNormal"), scene.axisNormal.x.toFloat(), scene.axisNormal.y.toFloat())
            GLES30.glUniform1f(page.getValue("uRadius"), scene.radius.toFloat())
            GLES30.glUniform1f(page.getValue("uFlipX"), scene.flipX.toFloat())
            GLES30.glUniform1i(page.getValue("uFront"), 0)
            GLES30.glUniform1i(page.getValue("uBack"), 1)
            val paper = blankPaper(f.paper)
            for (q in scene.quads) drawSheet(q, paper)
            GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, 0)
            GLES30.glDisable(GLES30.GL_DEPTH_TEST)
        }

        // The hand, above everything.
        val pose = f.hand
        if (pose != null && hand.all { it != 0 }) {
            GLES30.glUseProgram(spriteProgram)
            GLES30.glUniform4f(sprite.getValue("uViewTransform"), sx, sy, tx, ty)
            GLES30.glEnable(GLES30.GL_BLEND)
            GLES30.glBlendFunc(GLES30.GL_ONE, GLES30.GL_ONE_MINUS_SRC_ALPHA)
            drawHand(pose, f.dim)
            GLES30.glDisable(GLES30.GL_BLEND)
        }
    }

    private fun drawSheet(q: Quad, paper: Int) {
        val front = q.front?.let { pages[it] } ?: paper
        val back = q.back?.let { pages[it] }
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, front)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, back ?: paper)
        GLES30.glUniform2f(page.getValue("uQuadSize"), q.width.toFloat(), q.height.toFloat())
        GLES30.glUniform2f(page.getValue("uQuadOffset"), q.x.toFloat(), q.y.toFloat())
        GLES30.glUniform1f(page.getValue("uMode"), q.mode.toFloat())
        // A back whose page has not been printed yet is plain paper for the moment.
        GLES30.glUniform1f(page.getValue("uBackMode"), (if (q.backMode == 0 && back == null) 2 else q.backMode).toFloat())
        GLES30.glUniform1f(page.getValue("uShadow"), q.shadow.toFloat())
        GLES30.glUniform1f(page.getValue("uZBase"), q.zBase.toFloat())
        GLES30.glUniform1f(page.getValue("uTint"), q.tint.toFloat())
        GLES30.glUniform1f(page.getValue("uSpineSide"), q.spineSide.toFloat())
        GLES30.glDrawElements(GLES30.GL_TRIANGLES, indexCount, GLES30.GL_UNSIGNED_SHORT, 0)
    }

    /**
     * The hand as the iPhone app lays it out: for each of its two attitudes a shadow, the arm and the hand itself,
     * all turning about the tip of the forefinger. Sizes are in metres, as the pictures were made.
     */
    private fun drawHand(pose: HandPose, dim: Boolean) {
        val lift = pose.lift
        fun step(from: Double, to: Double): Double {
            val t = ((lift - from) / (to - from)).coerceIn(0.0, 1.0)
            return t * t * (3 - 2 * t)
        }
        val touching = 1 - step(0.5, 0.7)
        val lifted = step(0.3, 0.5)
        val depth = if (dim) 0.35 else 0.8
        val all = pose.opacity
        val veil = if (dim) 0.52f else 0f
        val shadows = if (pose.left) intArrayOf(hand[5], hand[6]) else intArrayOf(hand[3], hand[4])
        drawPart(pose, shadows[0], 0.26, 0.45, 0.155 / 0.26, 0.03 / 0.45, (1 - lift) * depth * all, 0f)
        drawPart(pose, shadows[1], 0.26, 0.45, 0.155 / 0.26, 0.03 / 0.45, lift * depth * all, 0f)
        drawPart(pose, hand[2], 0.17, 0.22, 0.065 / 0.17, -0.20 / 0.22, touching * all, veil)
        drawPart(pose, hand[2], 0.17, 0.22, (0.065 - 0.00033) / 0.17, (-0.20 - 0.0056) / 0.22, lifted * all, veil)
        drawPart(pose, hand[0], 0.17, 0.28, 0.065 / 0.17, 0.03 / 0.28, touching * all, veil)
        drawPart(pose, hand[1], 0.17, 0.28, 0.065 / 0.17, 0.03 / 0.28, lifted * all, veil)
    }

    /** One picture, [w] by [h] metres, with the fingertip at ([ax], [ay]) of its size. */
    private fun drawPart(pose: HandPose, picture: Int, w: Double, h: Double, ax: Double, ay: Double, alpha: Double, veil: Float) {
        if (alpha <= 0.003) return
        val c = cos(pose.angle)
        val s = sin(pose.angle)
        val out = FloatArray(16)
        var k = 0
        for (corner in 0 until 4) {
            val u = if (corner % 2 == 0) 0.0 else 1.0
            val v = if (corner < 2) 0.0 else 1.0
            var x = (u - ax) * w * pose.scale
            val y = (v - ay) * h * pose.scale
            // The left hand is the right one in a mirror; then the whole is turned.
            if (pose.left) x = -x
            out[k++] = (pose.tip.x + x * c - y * s).toFloat()
            out[k++] = (pose.tip.y + x * s + y * c).toFloat()
            out[k++] = u.toFloat()
            out[k++] = v.toFloat()
        }
        drawSprite(picture, out, alpha.toFloat(), veil)
    }

    /** Four corners as x, y, u, v: top left, top right, bottom left, bottom right. */
    private fun drawSprite(picture: Int, corners: FloatArray, alpha: Float, veil: Float) {
        spriteData.clear()
        spriteData.put(corners)
        spriteData.flip()
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, spriteBuffer)
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, 16 * 4, spriteData, GLES30.GL_DYNAMIC_DRAW)
        GLES30.glEnableVertexAttribArray(0)
        GLES30.glVertexAttribPointer(0, 2, GLES30.GL_FLOAT, false, 16, 0)
        GLES30.glEnableVertexAttribArray(1)
        GLES30.glVertexAttribPointer(1, 2, GLES30.GL_FLOAT, false, 16, 8)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, picture)
        GLES30.glUniform1f(sprite.getValue("uAlpha"), alpha)
        GLES30.glUniform1f(sprite.getValue("uDim"), veil)
        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)
    }

    // MARK: Setting up

    /** A sheet is a net of small squares, fine enough to go smoothly round the roll. */
    private fun makeGrid() {
        val cols = 48
        val rows = 64
        val vertices = ByteBuffer.allocateDirect((cols + 1) * (rows + 1) * 2 * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        for (j in 0..rows) {
            for (i in 0..cols) {
                vertices.put(i.toFloat() / cols)
                vertices.put(j.toFloat() / rows)
            }
        }
        vertices.flip()
        val indices = ByteBuffer.allocateDirect(cols * rows * 6 * 2).order(ByteOrder.nativeOrder()).asShortBuffer()
        for (j in 0 until rows) {
            for (i in 0 until cols) {
                val a = j * (cols + 1) + i
                val b = a + 1
                val c = a + cols + 1
                val d = c + 1
                indices.put(a.toShort()); indices.put(b.toShort()); indices.put(c.toShort())
                indices.put(b.toShort()); indices.put(d.toShort()); indices.put(c.toShort())
            }
        }
        indices.flip()
        indexCount = cols * rows * 6
        val ids = IntArray(2)
        GLES30.glGenBuffers(2, ids, 0)
        grid = ids[0]
        gridIndices = ids[1]
        GLES30.glBindBuffer(GLES30.GL_ARRAY_BUFFER, grid)
        GLES30.glBufferData(GLES30.GL_ARRAY_BUFFER, vertices.remaining() * 4, vertices, GLES30.GL_STATIC_DRAW)
        GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, gridIndices)
        GLES30.glBufferData(GLES30.GL_ELEMENT_ARRAY_BUFFER, indices.remaining() * 2, indices, GLES30.GL_STATIC_DRAW)
        GLES30.glBindBuffer(GLES30.GL_ELEMENT_ARRAY_BUFFER, 0)
    }

    private fun program(vertex: String, fragment: String): Int {
        fun shader(kind: Int, source: String): Int {
            val id = GLES30.glCreateShader(kind)
            GLES30.glShaderSource(id, source)
            GLES30.glCompileShader(id)
            val ok = IntArray(1)
            GLES30.glGetShaderiv(id, GLES30.GL_COMPILE_STATUS, ok, 0)
            if (ok[0] == 0) Log.e(TAG, "shader: " + GLES30.glGetShaderInfoLog(id))
            return id
        }
        val id = GLES30.glCreateProgram()
        GLES30.glAttachShader(id, shader(GLES30.GL_VERTEX_SHADER, vertex))
        GLES30.glAttachShader(id, shader(GLES30.GL_FRAGMENT_SHADER, fragment))
        GLES30.glLinkProgram(id)
        val ok = IntArray(1)
        GLES30.glGetProgramiv(id, GLES30.GL_LINK_STATUS, ok, 0)
        if (ok[0] == 0) Log.e(TAG, "program: " + GLES30.glGetProgramInfoLog(id))
        return id
    }

    companion object {
        private const val TAG = "ViewerDUO"

        /** The files of the hand, in the order the pictures are handed over. */
        val HAND_NAMES = listOf(
            "hand_touch", "hand_lifted", "hand_arm", "hand_touch_shadow_r", "hand_lifted_shadow_r", "hand_touch_shadow_l", "hand_lifted_shadow_l",
        )
        const val HAND_PICTURES = 7

        private val PAGE_UNIFORMS = listOf(
            "uViewTransform", "uQuadSize", "uQuadOffset", "uAxisPoint", "uAxisNormal", "uRadius", "uFlipX", "uMode", "uZBase",
            "uFront", "uBack", "uPaperTint", "uBackMode", "uShadow", "uTint", "uSpineSide",
        )
        private val SPRITE_UNIFORMS = listOf("uViewTransform", "uTex", "uAlpha", "uDim")
    }
}
