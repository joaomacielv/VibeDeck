package app.vibedeck

import android.content.pm.ActivityInfo
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

class MainActivity : ComponentActivity() {
    private lateinit var link: Link

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val bars = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)
        enableEdgeToEdge(bars, bars)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        Language.load(this)
        link = Link(this)
        setContent {
            MaterialTheme(colorScheme = darkColorScheme(primary = Color(0xFFFF6A3D), onPrimary = Color(0xFF160D0B), background = Color(0xFF160D0B), surface = Color(0xFF231512))) {
                val deck = link.deck
                LaunchedEffect(deck != null, deck?.orientation, deck?.let { it.cols >= it.rows }) {
                    requestedOrientation = when {
                        deck == null -> ActivityInfo.SCREEN_ORIENTATION_FULL_USER
                        deck.orientation == "auto" -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
                        deck.orientation == "land" || deck.orientation != "port" && deck.cols >= deck.rows -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                        else -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
                    }
                    immersive(deck != null)
                }
                val showDeck = deck != null && !Language.asking
                // The deck has the same positions as on the Mac in any language: it is never mirrored.
                CompositionLocalProvider(LocalLayoutDirection provides if (Language.rtl && !showDeck) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                    if (deck != null && showDeck) DeckScreen(link, deck, ::brightness) else ConnectScreen(link)
                }
            }
        }
    }

    override fun onStart() { super.onStart(); link.resume() }
    override fun onStop() { link.pause(); super.onStop() }
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) immersive(link.deck != null)
    }

    private fun immersive(on: Boolean) {
        val c = WindowCompat.getInsetsController(window, window.decorView)
        c.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        if (on) c.hide(WindowInsetsCompat.Type.systemBars()) else c.show(WindowInsetsCompat.Type.systemBars())
    }

    private fun brightness(dim: Boolean) {
        window.attributes = window.attributes.apply { screenBrightness = if (dim) 0.01f else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
    }
}
