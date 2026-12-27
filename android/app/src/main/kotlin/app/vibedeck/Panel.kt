package app.vibedeck

import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.view.HapticFeedbackConstants
import android.view.Surface
import android.view.TextureView
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.delay
import java.io.File
import java.io.FileOutputStream
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin

/** Vídeo da faixa chegando em pedaços. Só vale se o conteúdo bater com o hash pedido. */
class Clip(private val dir: File, val hash: String, private val size: Int) {
    private val tmp = File(dir, "tmp.part")
    private val out = FileOutputStream(tmp)
    private var got = 0

    init { require(size in 1..30_000_000) }

    fun add(b: ByteArray): Boolean {
        got += b.size
        require(got <= size)
        out.write(b)
        if (got < size) return false
        out.close()
        return true
    }

    fun finish(): File? {
        val sum = DeckCrypto.sha256(tmp.readBytes()).take(16).joinToString("") { "%02x".format(it) }
        val f = File(dir, "$hash.mp4")
        if (sum != hash || !tmp.renameTo(f)) { tmp.delete(); return null }
        // Guarda só os vídeos usados mais recentemente.
        dir.listFiles().orEmpty().filter { it.name.endsWith(".mp4") }.sortedByDescending { it.lastModified() }.drop(8).filter { it != f }.forEach { it.delete() }
        return f
    }

    fun cancel() { runCatching { out.close() }; tmp.delete() }
}

/** Mesmo desenho de PanelTile, em PanelViews.swift. */
@Composable
fun PanelView(link: Link, deck: Deck, panel: Panel, animate: Boolean, modifier: Modifier) {
    // Deslizar na faixa troca de faixa; nos botões, continua trocando de página.
    val swipe = Modifier.pointerInput(Unit) {
        var total = 0f
        detectHorizontalDragGestures(onDragStart = { total = 0f }, onDragEnd = { if (kotlin.math.abs(total) > 48.dp.toPx()) link.strip(if (total < 0) 1 else -1) }) { c, d -> c.consume(); total += d }
    }
    AnimatedContent(panel, modifier.then(swipe), contentKey = { it.id }, label = "faixa") { Strip(link, deck, it, animate) }
}

@Composable
private fun Strip(link: Link, deck: Deck, panel: Panel, animate: Boolean) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val shape = RoundedCornerShape(min(maxWidth, maxHeight).coerceAtMost(200.dp) * 0.12f)
        val rows = max(1, (panel.items.size + panel.cols - 1) / panel.cols)
        // Em uma linha só, o nome da música ganha o dobro do espaço.
        fun weight(k: DeckKey) = if (rows == 1 && k.kind == "track") 2.2f else 1f
        val w = maxWidth / (if (rows == 1) panel.items.sumOf { weight(it).toDouble() }.toFloat().coerceAtLeast(1f) else panel.cols.toFloat())
        val h = maxHeight / rows
        Box(Modifier.fillMaxSize().clip(shape).background(Color(0x73000000)).border(1.dp, Color(0x24FFFFFF), shape)) {
            when (panel.bg) {
                "glow" -> Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(Color(panel.palette[0]).copy(alpha = 0.1f), Color(panel.palette[1]).copy(alpha = 0.35f)))))
                "aurora", "waves" -> Ambient(panel.bg == "waves", panel.palette, animate)
                "video" -> {
                    val path = panel.media?.let { link.media[it] }
                    if (path == null) Text(if (panel.media == null) "Escolha um vídeo no Mac" else "Recebendo o vídeo…", color = Color(0x99FFFFFF), modifier = Modifier.align(Alignment.Center))
                    else if (animate) key(path) { LoopingVideo(path) }
                    if (path != null && panel.items.isNotEmpty()) Box(Modifier.fillMaxSize().background(Color(0x59000000)))
                }
            }
            Column { panel.items.chunked(panel.cols).forEach { r -> Row { r.forEach { k -> key(k.id) { Item(link, deck, k, w * weight(k), h) } } } } }
        }
    }
}

@Composable
private fun Item(link: Link, deck: Deck, key: DeckKey, w: Dp, h: Dp) {
    val view = LocalView.current
    val live = link.live[key.id]
    val color = Color(key.color)
    val fader = key.kind == "fader"
    var pressed by remember { mutableStateOf(false) }
    var drag by remember { mutableStateOf<Float?>(null) }
    val current by rememberUpdatedState(key)
    val haptics by rememberUpdatedState(deck.haptics)
    val liveLevel by rememberUpdatedState(live?.level ?: 0f)
    LaunchedEffect(drag, pressed) { if (!pressed && drag != null) { delay(1200); drag = null } }
    fun buzz(t: Int) { if (haptics) view.performHapticFeedback(t) }

    val gesture = if (fader) Modifier.pointerInput(key.id) {
        awaitEachGesture {
            val down = awaitFirstDown()
            down.consume()
            pressed = true
            buzz(HapticFeedbackConstants.VIRTUAL_KEY)
            var v = drag ?: liveLevel
            var sent = 0L
            var end = false
            while (!end) {
                val c = awaitPointerEvent().changes.firstOrNull { it.id == down.id } ?: break
                end = !c.pressed
                v = (v + (c.position.x - c.previousPosition.x) / (size.width * 0.84f)).coerceIn(0f, 1f)
                c.consume()
                if (v != (drag ?: liveLevel)) {
                    drag = v
                    if (c.uptimeMillis - sent > 33) { sent = c.uptimeMillis; link.fader(current, v) }
                }
            }
            drag?.let { link.fader(current, it) }
            pressed = false
        }
    } else Modifier.pointerInput(key.id) {
        detectTapGestures(
            onPress = { pressed = true; tryAwaitRelease(); pressed = false },
            onLongPress = { if (current.hold) { buzz(HapticFeedbackConstants.LONG_PRESS); link.hold(current) } },
            onTap = { buzz(HapticFeedbackConstants.VIRTUAL_KEY); link.tap(current) },
        )
    }

    val u = min(h, w / 1.5f)
    val level = drag ?: live?.level
    val text = if (fader) "${((level ?: 0f) * 100).toInt()}%" else live?.text
    val d = LocalDensity.current
    fun sp(v: Dp) = with(d) { v.toSp() }
    val tight = LocalTextStyle.current.copy(fontFeatureSettings = "tnum", lineHeight = TextUnit.Unspecified, color = Color.White)
    val label = Modifier.semantics(mergeDescendants = true) { contentDescription = listOfNotNull(key.title, text, live?.detail).joinToString(", ") }
    if (key.kind == "button") {
        // Atalho dentro da faixa: ícone em cima, nome embaixo; acende quando está ligado.
        val on = live?.on == true
        val lift = if (pressed) 0.3f else 0f
        Box(Modifier.size(w, h).then(gesture).then(label), contentAlignment = Alignment.Center) {
            Column(Modifier.size(w * 0.9f, h * 0.8f).clip(RoundedCornerShape(u * 0.14f))
                .background(Brush.verticalGradient(listOf(color.copy(alpha = (if (on) 0.5f else 0.12f) + lift), color.copy(alpha = ((if (on) 0.75f else 0.32f) + lift).coerceAtMost(1f)))))
                .border(if (link.notice?.keyId == key.id) 2.dp else 0.dp, if (link.notice?.keyId == key.id) Color(0xFFFF5A4F) else Color.Transparent, RoundedCornerShape(u * 0.14f))
                .padding(horizontal = 4.dp),
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(u * 0.08f, Alignment.CenterVertically)) {
                Icon(link, key, u * 0.38f)
                if (key.title.isNotEmpty()) Text(key.title, fontSize = sp(u * 0.13f), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, style = tight)
            }
        }
        return
    }
    if (key.kind == "track") {
        Row(Modifier.size(w, h).background(Color.White.copy(alpha = if (pressed) 0.12f else 0f)).then(gesture).then(label).padding(horizontal = w * 0.07f),
            horizontalArrangement = Arrangement.spacedBy(u * 0.1f), verticalAlignment = Alignment.CenterVertically) {
            val art = key.img?.let { link.images[it] }
            if (art != null) Image(art, null, Modifier.size(min(h * 0.62f, w * 0.36f)).clip(RoundedCornerShape(u * 0.07f))) else Icon(link, key, u * 0.34f)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(u * 0.05f)) {
                Text(live?.text ?: "", fontSize = sp(u * 0.16f), fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis, style = tight)
                Text(live?.detail ?: "", fontSize = sp(u * 0.13f), maxLines = 1, overflow = TextOverflow.Ellipsis, style = tight.copy(color = Color(0xCCFFFFFF)))
                live?.level?.let { Box(Modifier.fillMaxWidth().height((u * 0.05f).coerceAtLeast(3.dp)).clip(CircleShape).background(Color(0x38FFFFFF))) { Box(Modifier.fillMaxHeight().fillMaxWidth(it).background(color)) } }
            }
        }
        return
    }
    Column(
        Modifier.size(w, h).background(Color.White.copy(alpha = if (pressed) 0.12f else 0f)).then(gesture)
            .semantics(mergeDescendants = true) { contentDescription = listOfNotNull(key.title, text, live?.detail).joinToString(", ") }
            .padding(horizontal = w * 0.08f),
        verticalArrangement = Arrangement.spacedBy(u * 0.05f, Alignment.CenterVertically),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(key.title, Modifier.weight(1f), fontSize = sp(u * 0.13f), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, style = tight)
            live?.detail?.let { Text(it, fontSize = sp(u * 0.12f), maxLines = 1, style = tight.copy(color = Color(0xCCFFFFFF))) }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Icon(link, key, u * 0.3f)
            if (text != null) Text(text, fontSize = sp(u * 0.28f), fontWeight = FontWeight.Bold, maxLines = 1, style = tight)
            else if (live?.on == true) Box(Modifier.size(u * 0.12f).clip(CircleShape).background(color))
        }
        val g = live?.graph
        // Altura fixa: nomes e valores ficam alinhados entre as infos.
        Box(Modifier.fillMaxWidth().height(h * 0.2f), contentAlignment = Alignment.Center) {
        if (g != null) Graph(g, live.bars, color, 1f)
        else if (level != null) Box(Modifier.fillMaxWidth().height((u * 0.07f).coerceAtLeast(4.dp)).clip(CircleShape).background(Color(0x38FFFFFF))) { Box(Modifier.fillMaxHeight().fillMaxWidth(level).background(color)) }
        }
    }
}

/** Mesmas contas de Ambient, em PanelViews.swift. */
@Composable
private fun Ambient(waves: Boolean, palette: List<Long>, animate: Boolean) {
    var t by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(animate) {
        var last = 0L
        // Cerca de 30 quadros por segundo bastam e poupam aparelhos antigos.
        while (animate) withFrameNanos { n -> if (n - last > 30_000_000L) { if (last != 0L) t += ((n - last) / 1e9f).coerceAtMost(0.1f); last = n } }
    }
    Canvas(Modifier.fillMaxSize()) {
        for (i in 0 until 4) {
            val c = Color(palette[i % palette.size])
            if (waves) {
                val p = Path().apply {
                    moveTo(0f, size.height)
                    for (j in 0..48) {
                        val x = j / 48f
                        lineTo(x * size.width, size.height * (0.42f + 0.13f * i + 0.12f * sin(x * 2 * PI.toFloat() * (1 + 0.3f * i) + t * (0.5f + 0.15f * i) + i)))
                    }
                    lineTo(size.width, size.height)
                    close()
                }
                drawPath(p, c.copy(alpha = 0.28f))
            } else {
                val o = Offset(size.width * (0.5f + 0.45f * sin(t * 0.21f * (1 + i * 0.17f) + i * 1.9f)), size.height * (0.5f + 0.4f * cos(t * 0.17f * (1 + i * 0.23f) + i * 2.3f)))
                val r = size.maxDimension * 0.38f
                drawCircle(Brush.radialGradient(listOf(c.copy(alpha = 0.5f), c.copy(alpha = 0f)), o, r), r, o)
            }
        }
    }
}

/** Vídeo mudo em repetição, cortado para preencher a faixa sem distorcer. */
@Composable
private fun LoopingVideo(path: String) = AndroidView(modifier = Modifier.fillMaxSize(), factory = { ctx ->
    TextureView(ctx).apply {
        surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            var player: MediaPlayer? = null
            fun crop() {
                val p = player ?: return
                val vw = p.videoWidth.toFloat(); val vh = p.videoHeight.toFloat()
                if (vw <= 0 || vh <= 0 || width == 0 || height == 0) return
                val k = max(width / vw, height / vh)
                setTransform(Matrix().apply { setScale(vw * k / width, vh * k / height, width / 2f, height / 2f) })
            }
            override fun onSurfaceTextureAvailable(s: SurfaceTexture, w: Int, h: Int) {
                player = MediaPlayer().apply {
                    setSurface(Surface(s))
                    setVolume(0f, 0f)
                    isLooping = true
                    setOnPreparedListener { crop(); it.start() }
                    setOnErrorListener { _, _, _ -> true }
                    runCatching { setDataSource(path); prepareAsync() }
                }
            }
            override fun onSurfaceTextureSizeChanged(s: SurfaceTexture, w: Int, h: Int) = crop()
            override fun onSurfaceTextureDestroyed(s: SurfaceTexture): Boolean { player?.release(); player = null; return true }
            override fun onSurfaceTextureUpdated(s: SurfaceTexture) {}
        }
    }
})
