package com.tokyonasu.viewerduo.gl

import android.animation.ValueAnimator
import android.annotation.SuppressLint
import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Rect
import android.opengl.GLSurfaceView
import android.view.Choreographer
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.VelocityTracker
import android.view.ViewConfiguration
import com.tokyonasu.viewerduo.book.Look
import com.tokyonasu.viewerduo.book.PageSource
import com.tokyonasu.viewerduo.core.BookLayout
import com.tokyonasu.viewerduo.core.CurlEngine
import com.tokyonasu.viewerduo.core.HandPose
import com.tokyonasu.viewerduo.core.Paper
import com.tokyonasu.viewerduo.core.Point
import com.tokyonasu.viewerduo.core.Rgb
import com.tokyonasu.viewerduo.core.SceneBuilder
import com.tokyonasu.viewerduo.core.Size
import com.tokyonasu.viewerduo.core.TurningHand
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * The open book on its desk. It owns the paper's mechanics ([CurlEngine], shared with the iPhone app), listens to the
 * finger, and tells the drawing thread what to draw. Everything here runs on the main thread unless it says otherwise.
 */
@SuppressLint("ViewConstructor")
class CurlView(context: Context) : GLSurfaceView(context), Choreographer.FrameCallback {
    private val density = resources.displayMetrics.density.toDouble()
    private val renderer = CurlRenderer { post { contextCreated() } }
    private val engine = CurlEngine()

    /** Prints pages; never more than one at a time, for a PDF or a ZIP is read from one place. */
    private val printer: ExecutorService = Executors.newSingleThreadExecutor()

    /** Paints the desk and reads the pictures of the hand, so that neither waits for a long book to be set. */
    private val artist: ExecutorService = Executors.newSingleThreadExecutor()
    private val slop = ViewConfiguration.get(context).scaledTouchSlop / density

    private var source: PageSource? = null
    private var look = Look()

    /** Where the reader is, in a way that outlives a new size of letters. */
    private var place = 0
    private var hingeX: Double? = null
    private var hingeGap = 0.0
    private var laidOutFor: Any? = null
    private var contextReady = false
    private var released = false

    @Volatile
    private var generation = 0

    @Volatile
    private var wanted: List<Int> = emptyList()

    /** Pages whose pictures were sent or are being made; the one wanted longest ago comes first. */
    private val sent = LinkedHashMap<Int, Boolean>(16, 0.75f, true)

    private var hand: TurningHand? = null
    private var handPose: HandPose? = null
    private var handSent = false
    private var queued = 0

    /** The turn that begins now was asked for while another page was still turning: no time for a hand. */
    private var hasty = false
    private var frameAsked = false

    private var downAt = Point.Zero
    private var dragging = false
    private var waiting = false
    private var wandered = false
    private var tracker: VelocityTracker? = null

    /** True while a text is being set and has no pages yet. */
    var isLoading = false
        private set

    val page: Int get() = engine.page
    val pageCount: Int get() = engine.pageCount

    /** The reader has a page in hand, or one is on its way: not the moment for the book to turn another by itself. */
    val isBusy: Boolean get() = dragging || waiting || engine.isTurning

    /** The first number is the page that is open, the second how many there are. Also called when a book has been set. */
    var onPage: ((Int, Int) -> Unit)? = null

    /** A tap in the middle of the page. */
    var onTap: (() -> Unit)? = null

    /** The reader, or the book itself, begins to turn a page. */
    var onTurnBegan: (() -> Unit)? = null

    /** There is no page that way: +1 at the end of the book, -1 at its beginning. */
    var onBlocked: ((Int) -> Unit)? = null

    init {
        setEGLContextClientVersion(3)
        setEGLConfigChooser(SmoothConfig())
        setRenderer(renderer)
        renderMode = RENDERMODE_WHEN_DIRTY
        preserveEGLContextOnPause = true
        isFocusable = true
        isFocusableInTouchMode = true
        engine.onPageChanged = { moved() }
    }

    private fun now() = System.nanoTime() / 1e9

    // MARK: What to show

    fun open(source: PageSource, place: Int, look: Look) {
        this.source = source
        this.place = place
        val deskChanged = look.desk != this.look.desk
        this.look = look
        laidOutFor = null
        if (deskChanged) sendDesk()
        relayout()
    }

    fun setLook(look: Look) {
        if (look == this.look) return
        val deskChanged = look.desk != this.look.desk
        this.look = look
        if (deskChanged) sendDesk()
        relayout()
    }

    /** Where a folding screen folds, in points from the left, and how much the fold hides. Null: no fold to mind. */
    fun setHinge(x: Double?, gap: Double) {
        if (x == hingeX && gap == hingeGap) return
        hingeX = x
        hingeGap = gap
        relayout()
    }

    override fun onSizeChanged(w: Int, h: Int, oldw: Int, oldh: Int) {
        super.onSizeChanged(w, h, oldw, oldh)
        sendDesk()
        relayout()
        // A page is taken by its edge; the system's own swipe from the edge of the screen must leave the middle of
        // each side to the book. (It grants at most 200 points a side.)
        val reach = (32 * density).toInt()
        val half = (100 * density).toInt()
        systemGestureExclusionRects = listOf(Rect(0, h / 2 - half, reach, h / 2 + half), Rect(w - reach, h / 2 - half, w, h / 2 + half))
    }

    /** The colour of paper with nothing printed on it. Pages that are pictures wear the paper's tone over white. */
    private fun bare(): Rgb = when {
        source?.isReflowable != false -> look.paper.background
        look.paper.isDark -> Rgb(0.62, 0.60, 0.56)
        else -> look.paper.background
    }

    private fun relayout() {
        val w = width / density
        val h = height / density
        if (w < 10 || h < 10 || released) return
        val src = source
        // The book keeps clear of a camera set into the screen: of its height above and below, and of its width on
        // both sides alike, so that the book stays in the middle.
        val cut = rootWindowInsets?.displayCutout
        val above = (cut?.safeInsetTop ?: 0) / density
        val below = (cut?.safeInsetBottom ?: 0) / density
        val beside = max(cut?.safeInsetLeft ?: 0, cut?.safeInsetRight ?: 0) / density
        val room = Size(max(40.0, w - beside * 2), max(40.0, h - above - below))
        val spread = hingeX != null || w >= 600
        val gap = if (spread) hingeGap else 0.0
        val reflows = src?.isReflowable == true
        val rtl = if (reflows) look.style.vertical else look.rtl
        // A text can be printed on paper of any shape: a slim paperback on a telephone, a squarer page in an open
        // book. Pictures and PDFs bring their own shape. The slimmest is the shape of a Japanese shinsho, a little
        // slimmer than on the iPhone: telephones here are taller, and would show more desk than book.
        val aspect = when {
            src == null -> 1.45
            reflows -> {
                val pw = if (spread) (room.width - gap) / 2 - 14 else room.width - 28
                ((room.height - 28) / max(1.0, pw)).coerceIn(1.36, 1.74)
            }
            else -> src.aspect
        }
        val inRoom = BookLayout.make(room, spread, rtl, aspect, if (spread) hingeX?.minus(beside) else null, gap)
        val layout = inRoom.copy(viewSize = Size(w, h), spineX = inRoom.spineX + beside, top = inRoom.top + above)
        val key = listOf(layout, look.paper, look.style, src)
        if (key == laidOutFor) {
            refresh()
            return
        }
        laidOutFor = key
        engine.cancelTurn()
        hand = null
        handPose = null
        queued = 0
        dragging = false
        waiting = false
        engine.layout = layout
        generation++
        val gen = generation
        sent.clear()
        wanted = emptyList()
        queueEvent { renderer.reset(gen) }
        if (src == null) {
            engine.pageCount = 1
            engine.page = 0
        } else if (reflows) {
            isLoading = true
            val at = place
            val with = look
            printer.execute {
                runCatching { src.prepare(layout.pageSize, with) }
                post {
                    if (gen != generation) return@post
                    isLoading = false
                    engine.pageCount = max(1, src.pageCount)
                    engine.page = src.page(at).coerceIn(0, engine.pageCount - 1)
                    onPage?.invoke(engine.page, engine.pageCount)
                    refresh()
                }
            }
        } else {
            engine.pageCount = max(1, src.pageCount)
            engine.page = place.coerceIn(0, engine.pageCount - 1)
            onPage?.invoke(engine.page, engine.pageCount)
        }
        refresh()
    }

    /** Hands the drawing thread the book as it is now. */
    private fun refresh() {
        if (width == 0 || height == 0) return
        ensurePictures()
        val scene = if (source != null) SceneBuilder.build(engine, look.showStack) else null
        renderer.frame = Frame(scene, width / density, height / density, bare(), handPose, look.paper.isDark)
        requestRender()
    }

    private fun ensurePictures() {
        val src = source ?: return
        if (isLoading || !contextReady || released) return
        val layout = engine.layout
        // As sharp as the screen, but no page needs more than 1400 dots across.
        val scale = min(density, 1400.0 / layout.pageSize.width)
        val pw = max(1, (layout.pageSize.width * scale).roundToInt())
        val ph = max(1, (layout.pageSize.height * scale).roundToInt())
        val gen = generation
        val with = look
        val needed = engine.neededPages
        wanted = needed
        for (p in needed) {
            if (sent[p] != null) continue
            sent[p] = true
            printer.execute {
                // The reader may have leafed on, or changed the letters, while this page waited its turn.
                if (gen != generation || p !in wanted) {
                    post { if (gen == generation) sent.remove(p) }
                    return@execute
                }
                val bitmap = runCatching { src.render(p, pw, ph, with) }.getOrNull() ?: return@execute
                queueEvent { renderer.setPage(gen, p, bitmap) }
                requestRender()
            }
        }
        while (sent.size > KEPT) {
            val oldest = sent.keys.first()
            if (oldest in needed) break
            sent.remove(oldest)
            queueEvent { renderer.dropPage(oldest) }
        }
    }

    private fun sendDesk() {
        val w = width
        val h = height
        if (w == 0 || h == 0 || !contextReady || released) return
        val desk = look.desk
        // The desk is soft; half the dots of a large screen are plenty.
        val k = min(1.0, 1600.0 / max(w, h))
        artist.execute {
            val bitmap = DeskArt.bitmap(desk, (w * k).toInt(), (h * k).toInt(), (density * k).toFloat())
            queueEvent { renderer.setDesk(bitmap) }
            requestRender()
        }
    }

    private fun ensureHand() {
        if (handSent || !contextReady || released) return
        handSent = true
        val assets = context.assets
        artist.execute {
            val pictures = CurlRenderer.HAND_NAMES.mapNotNull { name ->
                runCatching { assets.open("hand/$name.webp").use { BitmapFactory.decodeStream(it) } }.getOrNull()
            }
            if (pictures.size == CurlRenderer.HAND_PICTURES) {
                queueEvent { renderer.setHand(pictures) }
                requestRender()
            } else {
                pictures.forEach { it.recycle() }
            }
        }
    }

    /** The drawing thread has a new context: whatever it held is gone and is sent again. */
    private fun contextCreated() {
        contextReady = true
        sent.clear()
        handSent = false
        sendDesk()
        if (look.showHand) ensureHand()
        refresh()
    }

    // MARK: Turning

    /**
     * Turns one page by itself: forward (+1) or back (-1). [pace]: seconds the turn takes, where it should not be the
     * usual one. False if there is no page that way.
     */
    fun turn(direction: Int, pace: Double? = null): Boolean {
        if (isLoading || source == null || dragging) return false
        val now = now()
        if (engine.isAnimating) {
            // Whoever leafs quickly does not wait for each page to come to rest.
            queued = direction
            engine.hurry(now = now)
            hand?.letGo(now)
            keepMoving()
            return true
        }
        if (engine.isTurning) return false
        val began = if (pace != null) engine.autoTurn(direction, pace, now) else engine.autoTurn(direction, now = now)
        if (!began) {
            onBlocked?.invoke(direction)
            return false
        }
        // A hand for this turn, unless it would have to hurry or movement is unwelcome on this device.
        if (look.showHand && !hasty && (pace ?: 1.0) >= 0.4 && hand == null && ValueAnimator.areAnimatorsEnabled()) {
            engine.turn?.let { hand = TurningHand(it, engine.layout, now) }
            ensureHand()
        }
        onTurnBegan?.invoke()
        keepMoving()
        return true
    }

    /** Opens the book at another page, without turning there. */
    fun jump(page: Int) {
        if (isLoading || source == null) return
        engine.cancelTurn()
        hand = null
        handPose = null
        queued = 0
        engine.page = page.coerceIn(0, engine.pageCount - 1)
        moved()
        refresh()
    }

    /** For pictures of the app: a page held half turned. */
    fun holdHalfTurned() {
        if (isLoading || !engine.canGoForward || engine.isTurning) return
        val l = engine.layout
        val pw = l.pageSize.width
        val ph = l.pageSize.height
        if (!engine.beginTurn(1, Point(l.spineX + pw * 0.95 * l.baseFlip, l.top + ph * 0.9))) return
        engine.update(Point(l.spineX + (if (l.spread) pw * 0.12 else pw * 0.56) * l.baseFlip, l.top + ph * 0.58))
        refresh()
    }

    /** For pictures of the app: the hand with the page it is turning, as they are a moment into the turn. */
    fun holdHandTurning() {
        if (isLoading || !engine.canGoForward || engine.isTurning) return
        if (!engine.autoTurn(1, now = 0.0)) return
        val turn = engine.turn ?: return
        // Gone through as the screen would show it, a hundred and twenty looks a second: the hand is where it would be.
        val coming = TurningHand(turn, engine.layout, 0.0)
        val moment = CurlEngine.AUTO_TURN * 0.16
        var now = 0.0
        var pose: HandPose? = null
        while (now < moment) {
            now = min(moment, now + 1.0 / 120)
            engine.tick(now)
            pose = coming.pose(engine.turn, engine.curl(), now)
        }
        handPose = pose
        ensureHand()
        refresh()
    }

    private fun moved() {
        val src = source ?: return
        place = src.place(engine.page)
        onPage?.invoke(engine.page, engine.pageCount)
    }

    /** The place to write down for next time. */
    fun currentPlace(): Int = place

    private fun keepMoving() {
        if (frameAsked) return
        frameAsked = true
        Choreographer.getInstance().postFrameCallback(this)
    }

    override fun doFrame(frameTimeNanos: Long) {
        frameAsked = false
        val now = now()
        val moving = engine.tick(now)
        handPose = hand?.pose(engine.turn, engine.curl(), now)
        if (handPose == null) hand = null
        if (!engine.isTurning && queued != 0) {
            val direction = queued
            queued = 0
            hasty = true
            turn(direction)
            hasty = false
        }
        refresh()
        if (moving || hand != null || engine.isAnimating) keepMoving()
    }

    // MARK: The finger

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(e: MotionEvent): Boolean {
        val p = Point(e.x / density, e.y / density)
        when (e.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                tracker?.recycle()
                tracker = VelocityTracker.obtain().also { it.addMovement(e) }
                downAt = p
                dragging = false
                waiting = false
                wandered = false
            }
            MotionEvent.ACTION_MOVE -> {
                tracker?.addMovement(e)
                if (!dragging && !waiting && !wandered && (p - downAt).length > slop) {
                    wandered = true
                    begin(downAt, p - downAt)
                }
                // The page before has come to rest: now this one can be taken.
                if (waiting && !engine.isTurning) {
                    waiting = false
                    begin(p, p - downAt)
                }
                if (dragging) {
                    engine.update(p)
                    refresh()
                }
            }
            MotionEvent.ACTION_UP -> {
                tracker?.addMovement(e)
                if (dragging) {
                    tracker?.computeCurrentVelocity(1000)
                    val v = Point((tracker?.xVelocity ?: 0f) / density, (tracker?.yVelocity ?: 0f) / density)
                    dragging = false
                    engine.endTurn(v, now())
                    keepMoving()
                } else if (waiting) {
                    // The finger was gone again before the page before had come to rest. A flick is not lost for
                    // that: the page it asked for follows.
                    val gone = p - downAt
                    val along = gone.x * engine.layout.baseFlip
                    if (abs(along) > slop && abs(along) > abs(gone.y) * 0.6) {
                        queued = if (along < 0) 1 else -1
                        keepMoving()
                    }
                } else if (!wandered) {
                    tap(p)
                }
                waiting = false
                tracker?.recycle()
                tracker = null
            }
            MotionEvent.ACTION_CANCEL -> {
                // The system took the touch away. That is not a flick: the page settles where it is nearest.
                if (dragging) {
                    dragging = false
                    engine.endTurn(Point.Zero, now())
                    keepMoving()
                }
                waiting = false
                tracker?.recycle()
                tracker = null
            }
        }
        return true
    }

    /** The finger has begun to move: [gone] is the way it went since it was set down. */
    private fun begin(at: Point, gone: Point) {
        if (isLoading || source == null) return
        if (engine.isAnimating) {
            val now = now()
            engine.hurry(now = now)
            hand?.letGo(now)
            waiting = true
            keepMoving()
            return
        }
        if (engine.isTurning) return
        val direction = engine.directionForDrag(at, gone)
        if (direction == null) {
            // Whichever way is still open was not the one asked for.
            onBlocked?.invoke(if (engine.canGoForward) -1 else 1)
            return
        }
        if (engine.beginTurn(direction, at)) {
            dragging = true
            parent?.requestDisallowInterceptTouchEvent(true)
            onTurnBegan?.invoke()
        }
    }

    /** A tap on the outer part of a page turns it; anywhere else it is for the controls. */
    private fun tap(p: Point) {
        val layout = engine.layout
        val local = layout.local(p, layout.baseFlip)
        val pw = layout.pageSize.width
        var direction = 0
        if (layout.spread) {
            if (local.x > pw * 0.72) direction = 1
            if (local.x < -pw * 0.72) direction = -1
        } else {
            if (local.x > pw * 0.78) direction = 1
            if (local.x < pw * 0.22) direction = -1
        }
        if (direction == 0 || isLoading) onTap?.invoke() else turn(direction)
    }

    /** With a keyboard: the arrow that points where the next page lies turns to it. */
    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        val forward = if (engine.layout.rtl) KeyEvent.KEYCODE_DPAD_LEFT else KeyEvent.KEYCODE_DPAD_RIGHT
        val back = if (engine.layout.rtl) KeyEvent.KEYCODE_DPAD_RIGHT else KeyEvent.KEYCODE_DPAD_LEFT
        when (keyCode) {
            forward, KeyEvent.KEYCODE_PAGE_DOWN, KeyEvent.KEYCODE_SPACE -> turn(1)
            back, KeyEvent.KEYCODE_PAGE_UP -> turn(-1)
            else -> return super.onKeyDown(keyCode, event)
        }
        return true
    }

    /** The book is put away: nothing more is printed for it, and its file is closed once the printer has finished. */
    fun release() {
        if (released) return
        released = true
        val closing = source
        source = null
        generation++
        sent.clear()
        Choreographer.getInstance().removeFrameCallback(this)
        frameAsked = false
        printer.execute { closing?.close() }
        printer.shutdown()
        artist.shutdown()
    }

    companion object {
        /** Pages kept printed. A page is a few megabytes. */
        private const val KEPT = 10
    }
}
