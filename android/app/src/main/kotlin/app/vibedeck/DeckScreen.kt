package app.vibedeck

import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.*
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.hypot
import kotlin.math.min

/** A wave of light that starts at the tapped key. */
private class Wave(val x: Float, val y: Float, val start: Long)

@Composable
fun DeckScreen(link: Link, deck: Deck, dim: (Boolean) -> Unit) {
    var touched by remember { mutableLongStateOf(System.currentTimeMillis()) }
    var resting by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val alert = link.live.values.any { it.alert }

    LaunchedEffect(touched, deck.restMinutes, alert) {
        resting = false
        if (deck.restMinutes > 0 && !alert) {
            delay(deck.restMinutes * 60_000L)
            resting = true
        }
    }
    LaunchedEffect(resting) { dim(resting) }
    // In auto-rotate mode, the Mac rearranges the grid for the current position.
    val conf = androidx.compose.ui.platform.LocalConfiguration.current
    val portrait = conf.screenHeightDp > conf.screenWidthDp
    LaunchedEffect(portrait, link.online) { if (link.online) link.turned(portrait) }
    DisposableEffect(Unit) { onDispose { dim(false) } }
    BackHandler { if (deck.folder) link.back() else menu = true }

    Box(
        Modifier.fillMaxSize()
            .background(Brush.verticalGradient(0.25f to Color(deck.base), 1f to Color(deck.horizon)))
            .pointerInput(Unit) { awaitEachGesture { awaitFirstDown(requireUnconsumed = false); touched = System.currentTimeMillis() } }
            .pointerInput(Unit) {
                var total = 0f
                detectHorizontalDragGestures(onDragStart = { total = 0f }, onDragEnd = { if (abs(total) > 60.dp.toPx()) link.page(if (total < 0) 1 else -1) }) { c, d -> c.consume(); total += d }
            },
    ) {
        Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.displayCutout)) {
            // Same split as PanelSplit, in Panel.swift.
            val p = deck.panel
            val m = with(LocalDensity.current) { (LocalView.current.let { v -> kotlin.math.min(v.width, v.height) } * 0.022f).toDp() }
            val view = @Composable { mod: Modifier -> if (p != null) PanelView(link, deck, p, !resting && link.online, mod.padding(m)) }
            val body = Modifier.weight(1f).fillMaxWidth()
            when (p?.side) {
                null -> Grid(link, deck, body)
                "top", "bottom" -> Column(body) {
                    if (p.side == "top") view(Modifier.weight(p.share).fillMaxWidth())
                    Grid(link, deck, Modifier.weight(1 - p.share).fillMaxWidth())
                    if (p.side == "bottom") view(Modifier.weight(p.share).fillMaxWidth())
                }
                else -> Row(body) {
                    if (p.side == "left") view(Modifier.weight(p.share).fillMaxHeight())
                    Grid(link, deck, Modifier.weight(1 - p.share).fillMaxHeight())
                    if (p.side == "right") view(Modifier.weight(p.share).fillMaxHeight())
                }
            }
            Footer(link, deck) { menu = true }
        }
        if (!link.online) {
            Box(Modifier.fillMaxSize().background(Color(0xB3000000)), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(L("Looking for {0}…", link.macName), color = Color.White, style = MaterialTheme.typography.titleLarge)
                    Text(L("The deck comes back on its own when your Mac responds."), color = Color(0xCCFFFFFF))
                    TextButton({ link.leave() }) { Text(L("Choose another Mac")) }
                }
            }
        }
        if (resting) Rest { touched = System.currentTimeMillis() }
    }
    if (menu) AlertDialog(
        onDismissRequest = { menu = false },
        title = { Text(link.macName) },
        text = { Text(L("Profile: {0}. Set up the keys in the Mac app.", deck.profile)) },
        confirmButton = { TextButton({ menu = false }) { Text(L("Stay on the deck")) } },
        dismissButton = {
            Row {
                TextButton({ menu = false; link.forgetMac() }) { Text(L("Forget this Mac")) }
                TextButton({ menu = false; link.leave() }) { Text(L("Switch Mac")) }
            }
        },
    )
}

@Composable
private fun Grid(link: Link, deck: Deck, modifier: Modifier) {
    val waves = remember { mutableStateListOf<Wave>() }
    var now by remember { mutableLongStateOf(0L) }
    // Only animates while a wave is on screen, to spare the battery and older devices.
    LaunchedEffect(waves.isNotEmpty()) {
        while (waves.isNotEmpty()) withFrameNanos { t -> now = t; waves.removeAll { t - it.start > 1_400_000_000L } }
    }
    BoxWithConstraints(modifier, contentAlignment = Alignment.Center) {
        // Same math as DeckLayout, in Model.swift.
        val g = 0.13f
        val byW = maxWidth.value / (deck.cols + (deck.cols - 1) * g + 0.5f)
        val byH = maxHeight.value / (deck.rows + (deck.rows - 1) * g + 0.36f)
        val fillGap = min(maxWidth.value / deck.cols, maxHeight.value / deck.rows) * 0.1f
        val h = when (deck.shape) {
            "fill" -> (maxHeight.value - fillGap * (deck.rows + 1)) / deck.rows
            "wide" -> min(byH, byW * 1.25f)
            else -> min(byH, byW)
        }.dp
        val w = when (deck.shape) {
            "fill" -> (maxWidth.value - fillGap * (deck.cols + 1)) / deck.cols
            "wide" -> min(byW, h.value * 1.4f)
            else -> h.value
        }.dp
        val gap = (if (deck.shape == "fill") fillGap else min(w.value, h.value) * g).dp
        val totalW = w * deck.cols + gap * (deck.cols - 1)
        val totalH = h * deck.rows + gap * (deck.rows - 1)
        val left = (maxWidth - totalW) / 2
        val top = (maxHeight - totalH) / 2
        val density = LocalDensity.current
        fun cx(slot: Int) = with(density) { (left + (w + gap) * (slot % deck.cols) + w / 2).toPx() }
        fun cy(slot: Int) = with(density) { (top + (h + gap) * (slot / deck.cols) + h / 2).toPx() }

        Canvas(Modifier.fillMaxSize()) {
            val t = now
            val wp = w.toPx(); val hp = h.toPx()
            for (k in deck.keys) {
                val c = Offset(cx(k.slot), cy(k.slot))
                var boost = 0f
                for (o in waves) {
                    val d = hypot((c.x - o.x) / wp, (c.y - o.y) / hp)
                    val x = (t - o.start) / 1e9f - d * 0.09f
                    if (x > 0) boost = maxOf(boost, min(1f, x / 0.06f) * exp(-x * 5f) * exp(-d * 0.35f))
                }
                val color = Color(k.color)
                val r = hp * (0.86f + 0.25f * boost)
                scale(wp / hp, 1f, c) {
                    drawCircle(Brush.radialGradient(0.35f to color.copy(alpha = 0.42f + 0.5f * boost), 1f to color.copy(alpha = 0f), center = c, radius = r), r, c)
                }
            }
        }
        for (slot in 0 until deck.rows * deck.cols) {
            val key = deck.keys.firstOrNull { it.slot == slot }
            Box(Modifier.align(Alignment.TopStart).offset { IntOffset((cx(slot) - w.toPx() / 2).toInt(), (cy(slot) - h.toPx() / 2).toInt()) }.size(w, h)) {
                if (key != null) key(key.id) { Key(link, deck, key, w, h) { waves.add(Wave(cx(slot), cy(slot), System.nanoTime())) } }
                else Box(Modifier.fillMaxSize().clip(RoundedCornerShape(h * 0.2f)).background(Color(0x2E000000)))
            }
        }
    }
}

@Composable
private fun Key(link: Link, deck: Deck, key: DeckKey, w: Dp, h: Dp, wave: () -> Unit) {
    val view = LocalView.current
    val light = Color(key.color)
    val u = min(h.value, w.value * 1.1f).dp // a narrow key shrinks its content
    val shape = RoundedCornerShape(u * 0.2f)
    val tint = key.tint?.let { Color(it) }
    val live = link.live[key.id]
    var pressed by remember { mutableStateOf(false) }
    var drag by remember { mutableStateOf<Float?>(null) }
    val press by animateFloatAsState(if (pressed) 1f else 0f, spring(stiffness = if (pressed) 4000f else 500f, dampingRatio = 0.6f), label = "press")
    val failed = link.notice?.keyId == key.id
    val current by rememberUpdatedState(key)
    val haptics by rememberUpdatedState(deck.haptics)
    val liveLevel by rememberUpdatedState(live?.level ?: 0f)
    fun buzz(type: Int) { if (haptics) view.performHapticFeedback(type) }

    // After the fader is released, waits for the Mac to confirm before following its value again.
    LaunchedEffect(drag, pressed) { if (!pressed && drag != null) { delay(1200); drag = null } }

    val gesture = if (key.kind == "fader") Modifier.pointerInput(key.id) {
        awaitEachGesture {
            val down = awaitFirstDown()
            down.consume()
            pressed = true
            buzz(HapticFeedbackConstants.VIRTUAL_KEY)
            var v = drag ?: liveLevel
            var sent = 0L
            var end = false
            while (!end) {
                val e = awaitPointerEvent()
                val c = e.changes.firstOrNull { it.id == down.id } ?: break
                end = !c.pressed
                v = (v - (c.position.y - c.previousPosition.y) / (size.height * 0.9f)).coerceIn(0f, 1f)
                c.consume()
                if (v != drag) {
                    drag = v
                    if (c.uptimeMillis - sent > 33) { sent = c.uptimeMillis; link.fader(current, v) }
                }
            }
            drag?.let { link.fader(current, it) }
            pressed = false
            wave()
        }
    } else Modifier.pointerInput(key.id) {
        awaitEachGesture {
            awaitFirstDown()
            pressed = true
            buzz(HapticFeedbackConstants.VIRTUAL_KEY)
            var held = false
            val up = try {
                if (current.hold) withTimeout(viewConfiguration.longPressTimeoutMillis) { waitForUpOrCancellation() } else waitForUpOrCancellation()
            } catch (_: PointerEventTimeoutCancellationException) {
                held = true
                buzz(HapticFeedbackConstants.LONG_PRESS)
                wave()
                link.hold(current)
                waitForUpOrCancellation()
            }
            pressed = false
            if (up != null && !held) {
                wave()
                // Only keys with a double tap wait for the second tap.
                val second = if (current.double) withTimeoutOrNull(260) { awaitFirstDown() } else null
                if (second == null) link.tap(current) else {
                    buzz(HapticFeedbackConstants.VIRTUAL_KEY)
                    waitForUpOrCancellation()
                    link.double(current)
                }
            }
        }
    }

    val blink = if (live?.alert == true) rememberInfiniteTransition(label = "a").animateFloat(0f, 1f, infiniteRepeatable(tween(420), RepeatMode.Reverse), label = "a").value else 0f
    val glow = (if (live?.on == true) 0.6f else 0.26f) + 0.35f * press + 0.4f * blink
    val level = drag ?: live?.level ?: 0f

    Box(
        Modifier.fillMaxSize()
            .graphicsLayer { val s = 1f - 0.05f * press; scaleX = s; scaleY = s }
            .clip(shape)
            .background(Color(0xE6121212))
            .drawBehind {
                if (tint != null) drawRect(Brush.verticalGradient(listOf(tint.copy(alpha = 0.22f + 0.2f * press), tint.copy(alpha = 0.5f + 0.3f * press))))
                else drawRect(Brush.verticalGradient(listOf(light.copy(alpha = 0.05f + 0.3f * blink), light.copy(alpha = glow.coerceAtMost(1f)))))
                if (key.kind == "fader") drawRect(light.copy(alpha = 0.8f), Offset(0f, size.height * (1 - level)), Size(size.width, size.height * level))
            }
            .border(if (failed) 2.dp else 1.dp, if (failed) SolidColor(Color(0xFFFF5A4F)) else Brush.verticalGradient(listOf(Color(0x33FFFFFF), light.copy(alpha = 0.4f))), shape)
            .semantics {
                role = Role.Button
                contentDescription = listOfNotNull(key.title.ifEmpty { L("Key {0}", key.slot + 1) }, live?.text, live?.detail).joinToString(", ")
                onClick { link.tap(key); true }
            }
            .then(gesture),
        contentAlignment = Alignment.Center,
    ) {
        val filled = deck.fillIcons && key.kind == "button"
        val art = if (filled && tint == null) key.img?.let { link.images[it] } else null
        if (art != null) {
            Image(art, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, filterQuality = FilterQuality.Medium)
            if (key.title.isNotEmpty()) {
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color(0xC7000000))))
                Text(key.title, color = Color.White, fontSize = with(LocalDensity.current) { (u * 0.135f).toSp() }, fontWeight = FontWeight.SemiBold, maxLines = 1,
                    overflow = TextOverflow.Ellipsis, modifier = Modifier.align(Alignment.BottomCenter).padding(horizontal = 8.dp).padding(bottom = h * 0.05f))
            }
            // The image covers the key's light: taps and the on state are drawn over it.
            Box(Modifier.fillMaxSize().background(light.copy(alpha = 0.35f * press)))
            if (live?.on == true) Box(Modifier.fillMaxSize().border(3.dp, light, shape))
            if (failed) Box(Modifier.fillMaxSize().border(3.dp, Color(0xFFFF5A4F), shape))
            return@Box
        }
        if (live?.text != null && (live.graph != null || live.detail != null)) {
            Meter(live, live.text, key.title, light, w, h)
            return@Box
        }
        Column(Modifier.padding(horizontal = 6.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(h * 0.06f)) {
            val d = LocalDensity.current
            val text = live?.text
            if (key.kind == "live" && text != null) {
                Text(text, color = Color.White, fontSize = with(d) { (min(w.value, h.value * 1.15f).dp * 0.27f).toSp() }, fontWeight = FontWeight.SemiBold, maxLines = 1,
                    style = LocalTextStyle.current.copy(fontFeatureSettings = "tnum"))
                live.level?.let { Box(Modifier.width(w * 0.62f).height(h * 0.04f).clip(CircleShape).background(Color(0x29FFFFFF))) { Box(Modifier.fillMaxHeight().fillMaxWidth(it).background(light)) } }
            } else if (tint != null) key.img?.let { link.images[it] }?.let {
                // App icon: always whole, square and the same size.
                Image(it, null, Modifier.size(u * (if (!filled) 0.46f else if (key.title.isEmpty()) 0.78f else 0.58f)), contentScale = ContentScale.Fit, filterQuality = FilterQuality.High)
            } ?: Spacer(Modifier.size(u * 0.46f))
            else Icon(link, key, u * (if (filled) 0.56f else 0.4f))
            if (key.title.isNotEmpty()) Text(key.title, color = Color(0xDBFFFFFF), fontSize = with(d) { (u * 0.125f).toSp() }, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                style = LocalTextStyle.current.copy(lineHeight = androidx.compose.ui.unit.TextUnit.Unspecified))
        }
    }
}

/** Meter: name on top, large value and, below, the graph or the bar. Same drawing as KeyTile, in DeckCanvas.swift. */
@Composable
private fun Meter(live: LiveValue, text: String, title: String, light: Color, w: Dp, h: Dp) {
    val d = LocalDensity.current
    // On a narrow key the text shrinks to the width, so "245 GB free" fits.
    val u = min(w.value, h.value).dp
    live.graph?.let { Graph(it, live.bars, light, if (live.detail == null) 0.42f else 0.26f) }
    Column(Modifier.fillMaxSize().padding(horizontal = 4.dp).padding(top = h * 0.08f), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = if (live.graph != null) Arrangement.Top else Arrangement.Center) {
        val tight = LocalTextStyle.current.copy(fontFeatureSettings = "tnum", lineHeight = androidx.compose.ui.unit.TextUnit.Unspecified)
        if (title.isNotEmpty()) Text(title, color = Color(0xCCFFFFFF), fontSize = with(d) { (u * 0.13f).toSp() }, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis, style = tight)
        Text(text, color = Color.White, overflow = TextOverflow.Ellipsis, fontSize = with(d) { (u * (if (text.length > 8) 0.16f else 0.28f)).toSp() }, fontWeight = FontWeight.SemiBold, maxLines = 1, style = tight)
        live.detail?.let { Text(it, color = Color(0xDBFFFFFF), fontSize = with(d) { (u * 0.125f).toSp() }, maxLines = 1, style = tight) }
        if (live.graph == null) live.level?.let {
            Spacer(Modifier.height(h * 0.05f))
            Box(Modifier.width(w * 0.7f).height(h * 0.06f).clip(CircleShape).background(Color(0x29FFFFFF))) { Box(Modifier.fillMaxHeight().fillMaxWidth(it).background(light)) }
        }
    }
}

/** The newest point is on the right. */
@Composable
internal fun Graph(points: List<Float>, bars: Boolean, light: Color, area: Float) = Canvas(Modifier.fillMaxSize()) {
    if (points.isEmpty()) return@Canvas
    val step = size.width / 39f
    fun x(i: Int) = size.width - (points.size - 1 - i) * step
    fun y(v: Float) = size.height - maxOf(0.02f, v) * size.height * area
    if (bars) points.forEachIndexed { i, v -> drawRect(light.copy(alpha = 0.85f), Offset(x(i) - step * 0.8f, y(v)), Size(step * 0.75f, size.height - y(v))) }
    else {
        val line = Path().apply { moveTo(x(0), y(points[0])); for (i in 1 until points.size) lineTo(x(i), y(points[i])); lineTo(size.width, y(points.last())) }
        val fill = Path().apply { addPath(line); lineTo(size.width, size.height); lineTo(x(0), size.height); close() }
        drawPath(fill, light.copy(alpha = 0.3f))
        drawPath(line, light, style = Stroke(maxOf(3f, size.height * 0.02f), join = StrokeJoin.Round))
    }
}

@Composable
internal fun Icon(link: Link, key: DeckKey, size: Dp) {
    val img = key.img?.let { link.images[it] }
    when {
        img != null -> Image(img, null, Modifier.size(size * 1.15f), filterQuality = FilterQuality.Medium)
        key.emoji != null -> Text(key.emoji, fontSize = with(LocalDensity.current) { (size * 0.8f).toSp() })
        key.glyph != null -> {
            val path = remember(key.glyph) { PathParser().parsePathString(key.glyph).toPath() }
            Canvas(Modifier.size(size)) {
                scale(this.size.width / 24f, this.size.height / 24f, Offset.Zero) { drawPath(path, Color.White, style = Stroke(1.7f, cap = StrokeCap.Round, join = StrokeJoin.Round)) }
            }
        }
        else -> Spacer(Modifier.size(size))
    }
}

@Composable
private fun Footer(link: Link, deck: Deck, menu: () -> Unit) {
    val n = link.notice
    LaunchedEffect(n) { if (n != null) { delay(3500); link.notice = null } }
    Box(Modifier.fillMaxWidth().height(34.dp).padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
        when {
            n != null -> Text(n.text, color = Color(0xFFFFB4A8), maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
            link.update != null -> {
                val u = link.update ?: 0
                Text(if (u < 0) L("New VibeDeck version. Tap to update") else if (u < 100) L("Receiving from your Mac… {0}%", u) else L("Installing. Reopen VibeDeck afterward"),
                    color = Color(0xFFFFD9A0), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.clip(CircleShape).clickable(enabled = u < 0) { link.startUpdate() }.padding(horizontal = 18.dp, vertical = 6.dp))
            }
            deck.folder -> Text("‹  ${deck.folderName}", color = Color(0xCCFFFFFF), style = MaterialTheme.typography.bodyMedium, modifier = Modifier.clip(CircleShape).clickable { link.back() }.padding(horizontal = 18.dp, vertical = 6.dp))
            else -> Row(Modifier.clip(CircleShape).clickable(onClickLabel = L("Options"), onClick = menu).padding(horizontal = 18.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(deck.profile + (deck.panel?.name?.takeIf { it.isNotEmpty() }?.let { "  ·  $it" } ?: ""), color = Color(0x99FFFFFF), style = MaterialTheme.typography.bodySmall)
                if (deck.pages > 1) repeat(deck.pages) { i -> Box(Modifier.size(if (i == deck.page) 16.dp else 6.dp, 6.dp).clip(CircleShape).background(if (i == deck.page) Color(0xCCFFFFFF) else Color(0x55FFFFFF))) }
            }
        }
    }
}

/** Idle screen: a discreet clock that moves every minute to avoid burn-in. */
@Composable
private fun Rest(wake: () -> Unit) {
    var minute by remember { mutableLongStateOf(System.currentTimeMillis() / 60_000) }
    LaunchedEffect(Unit) { while (true) { delay(60_000 - System.currentTimeMillis() % 60_000); minute = System.currentTimeMillis() / 60_000 } }
    Box(Modifier.fillMaxSize().background(Color.Black).pointerInput(Unit) {
        // Consumes the tap: waking the screen never triggers a key.
        awaitEachGesture { awaitFirstDown().consume(); waitForUpOrCancellation()?.consume(); wake() }
    }) {
        val x = ((minute * 37) % 80 - 40) / 100f
        val y = ((minute * 53) % 80 - 40) / 100f
        Text(SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(minute * 60_000)), color = Color(0x99FFFFFF),
            style = MaterialTheme.typography.displayLarge, modifier = Modifier.align(androidx.compose.ui.BiasAlignment(x, y)))
    }
}
