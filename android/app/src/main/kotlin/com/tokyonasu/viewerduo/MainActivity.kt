package com.tokyonasu.viewerduo

import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.window.layout.WindowInfoTracker
import com.tokyonasu.viewerduo.core.L10n
import com.tokyonasu.viewerduo.data.Library
import com.tokyonasu.viewerduo.data.Prefs
import com.tokyonasu.viewerduo.ui.App
import com.tokyonasu.viewerduo.ui.Demo
import kotlinx.coroutines.launch
import java.util.Locale

class MainActivity : ComponentActivity() {
    private var resumed by mutableStateOf(false)
    private var fold by mutableStateOf<Fold?>(null)

    /** A file another app has handed over, until it is on the shelf. */
    private var incoming by mutableStateOf<Uri?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        super.onCreate(savedInstanceState)
        // Pictures of the app are taken in a language named for them; readers get the language of their device.
        L10n.isJa = (intent.getStringExtra("lang") ?: Locale.getDefault().language) == "ja"
        val library = Library(applicationContext)
        val prefs = Prefs(applicationContext)
        val demo = Demo.from(intent.getStringExtra("shot"), intent.getStringExtra("book"), intent.getIntExtra("page", -1))
        // A file handed over is taken once. When the system makes the app anew after putting it away, it hands the
        // same file over again: that one is on the shelf already.
        if (savedInstanceState == null && intent.action == Intent.ACTION_VIEW) incoming = intent.data
        val density = resources.displayMetrics.density
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                WindowInfoTracker.getOrCreate(this@MainActivity).windowLayoutInfo(this@MainActivity).collect { fold = foldOf(it, density) }
            }
        }
        setContent {
            App(
                library = library, prefs = prefs, resumed = resumed, hingeX = fold?.x, hingeGap = fold?.gap ?: 0.0, demo = demo,
                incoming = incoming, onIncomingTaken = { incoming = null }, showBars = ::showBars, lightDesk = ::lightDesk,
            )
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == Intent.ACTION_VIEW) incoming = intent.data
    }

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        super.onPause()
    }

    /** While a page is read nothing of the system lies over it; a swipe from the edge brings the bars for a moment. */
    private fun showBars(visible: Boolean) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (visible) bars.show(WindowInsetsCompat.Type.systemBars()) else bars.hide(WindowInsetsCompat.Type.systemBars())
    }

    /** On a light desk the clock and the battery are drawn dark. */
    private fun lightDesk(light: Boolean) {
        val bars = WindowCompat.getInsetsController(window, window.decorView)
        bars.isAppearanceLightStatusBars = light
        bars.isAppearanceLightNavigationBars = light
    }
}
