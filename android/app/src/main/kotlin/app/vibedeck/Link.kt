package app.vibedeck

import android.content.Context
import android.graphics.BitmapFactory
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.DisplayMetrics
import android.util.Base64
import android.view.WindowManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import okio.ByteString.Companion.toByteString
import org.json.JSONObject
import java.io.File
import java.net.Inet4Address
import java.security.KeyPair
import java.security.MessageDigest
import java.security.interfaces.ECPublicKey
import java.util.UUID
import java.util.concurrent.TimeUnit

data class DeckKey(
    val id: String, val slot: Int, val title: String, val color: Long, val kind: String,
    val hold: Boolean, val double: Boolean, val glyph: String?, val emoji: String?, val img: String?, val tint: Long? = null,
)

/** Digital strip: the part of the screen with live info over an animated background. */
data class Panel(val id: String, val name: String, val side: String, val share: Float, val bg: String, val media: String?, val palette: List<Long>, val cols: Int, val items: List<DeckKey>)

data class Deck(
    val profile: String, val pageId: String, val folder: Boolean, val folderName: String,
    val page: Int, val pages: Int, val rows: Int, val cols: Int,
    val base: Long, val horizon: Long, val restMinutes: Int, val haptics: Boolean, val shape: String, val fillIcons: Boolean, val keys: List<DeckKey>,
    val orientation: String, val panel: Panel?,
)

data class LiveValue(val text: String?, val level: Float?, val on: Boolean, val alert: Boolean, val detail: String?, val graph: List<Float>?, val bars: Boolean)
data class Notice(val keyId: String?, val text: String, val at: Long = System.nanoTime())
data class FoundMac(val name: String, val host: String, val port: Int)

sealed interface Phase {
    data object Choosing : Phase
    data class Connecting(val name: String) : Phase
    data class Pairing(val name: String, val code: String, val known: Boolean, val confirmed: Boolean) : Phase
    data object Live : Phase
}

/** Connection to the Mac. All state lives on the main thread. */
class Link(private val ctx: Context) {
    var phase by mutableStateOf<Phase>(Phase.Choosing); private set
    var online by mutableStateOf(false); private set
    var deck by mutableStateOf<Deck?>(null); private set
    var notice by mutableStateOf<Notice?>(null)
    var problem by mutableStateOf<String?>(null); private set
    var macName by mutableStateOf(""); private set
    val live = mutableStateMapOf<String, LiveValue>()
    val images = mutableStateMapOf<String, ImageBitmap>()
    /** Strip videos already stored on this phone: hash → file. */
    val media = mutableStateMapOf<String, String>()
    val macs = mutableStateListOf<FoundMac>()

    private val main = Handler(Looper.getMainLooper())
    private val prefs = ctx.getSharedPreferences("link", Context.MODE_PRIVATE)
    private val http = OkHttpClient.Builder().connectTimeout(5, TimeUnit.SECONDS).pingInterval(8, TimeUnit.SECONDS).build()
    private var socket: WebSocket? = null
    private var channel: SealedChannel? = null
    private var next: SealedChannel? = null
    private var pair: KeyPair? = null
    private var shared = ByteArray(0)
    private var transcript = ByteArray(0)
    private var pairing = false
    private var pendingSave: Saved? = null
    private var target: FoundMac? = null
    private var attempts = 0
    private var active = false
    private val asked = HashSet<String>()
    private val imageDir = File(ctx.cacheDir, "icons").apply {
        mkdirs()
        listFiles().orEmpty().sortedByDescending { it.lastModified() }.drop(200).forEach { it.delete() }
    }

    private val deviceId = prefs.getString("device", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("device", it).apply() }
    private val deviceName = Settings.Global.getString(ctx.contentResolver, "device_name") ?: Build.MODEL

    init { prefs.edit().remove("mac").apply() } // old format, with the secret unencrypted

    private class Saved(val id: String, val name: String, val host: String, val port: Int, val secret: ByteArray)

    private fun saved(): Saved? {
        val o = JSONObject(prefs.getString("mac2", null) ?: return null)
        val secret = runCatching { Vault.open(unb64(o.getString("secret"))) }.getOrNull() ?: return null
        return Saved(o.getString("id"), o.getString("name"), o.getString("host"), o.getInt("port"), secret)
    }

    private fun save(s: Saved) = prefs.edit().putString("mac2", JSONObject().put("id", s.id).put("name", s.name)
        .put("host", s.host).put("port", s.port).put("secret", b64(Vault.seal(s.secret))).toString()).apply()

    fun resume() {
        active = true
        Update.onFailure = { why -> notice = Notice(null, why); update = -1 }
        startDiscovery()
        if (socket == null) saved()?.let { connect(FoundMac(it.name, it.host, it.port)) }
    }

    fun pause() {
        active = false
        stopDiscovery()
        main.removeCallbacksAndMessages(null)
        closeSocket()
    }

    fun connect(mac: FoundMac) {
        main.removeCallbacks(retry)
        closeSocket()
        target = mac
        problem = null
        macName = mac.name
        if (deck == null) phase = Phase.Connecting(mac.name)
        val request = runCatching { Request.Builder().url("ws://${mac.host}:${mac.port}/").build() }.getOrNull()
        if (request == null) {
            leave(L("Invalid address."))
            return
        }
        socket = http.newWebSocket(request, listener)
    }

    /** Survives a failed attempt, so it does not have to be typed again. */
    var typedAddress = ""; private set

    fun connectManually(address: String) {
        val a = address.trim()
        typedAddress = a
        val host = a.substringBefore(':')
        val port = if (':' in a) a.substringAfter(':').toIntOrNull() ?: 0 else PORT
        if (host.isEmpty() || port !in 1..65535) problem = L("Invalid address.") else connect(FoundMac(host, host, port))
    }

    /** Back to the list of Macs. */
    fun leave(why: String? = null) {
        main.removeCallbacks(retry)
        closeSocket()
        target = null
        deck = null
        live.clear()
        problem = why
        phase = Phase.Choosing
    }

    fun forgetMac() {
        prefs.edit().remove("mac2").apply()
        leave()
    }

    fun tap(k: DeckKey) = send(JSONObject().put("t", "tap").put("id", k.id))
    fun hold(k: DeckKey) = send(JSONObject().put("t", "hold").put("id", k.id))
    fun double(k: DeckKey) = send(JSONObject().put("t", "double").put("id", k.id))

    /** null: nothing new; -1: available; 0 to 100: downloading. */
    var update by mutableStateOf<Int?>(null); private set
    private var incoming: Update? = null

    fun startUpdate() {
        if (update != -1) return
        if (!Update.allowed(ctx)) {
            notice = Notice(null, L("Allow VibeDeck to install apps, then tap update again"))
            Update.askPermission(ctx)
            return
        }
        update = 0
        send(JSONObject().put("t", "update"))
    }

    fun fader(k: DeckKey, v: Float) = send(JSONObject().put("t", "fader").put("id", k.id).put("v", v.toDouble()))
    fun page(d: Int) = send(JSONObject().put("t", "page").put("d", d))
    fun turned(portrait: Boolean) = send(JSONObject().put("t", "turn").put("portrait", portrait))
    fun strip(d: Int) = send(JSONObject().put("t", "strip").put("d", d))
    fun back() = send(JSONObject().put("t", "back"))

    private fun send(o: JSONObject) {
        val c = channel ?: return
        val s = socket ?: return
        s.send(c.seal(o.toString().toByteArray()).toByteString())
    }

    private fun plain(o: JSONObject) { socket?.send(o.toString()) }

    private fun closeSocket() {
        val s = socket
        socket = null
        channel = null
        next = null
        pair = null
        pairing = false
        pendingSave = null
        shared = ByteArray(0)
        transcript = ByteArray(0)
        online = false
        incoming?.cancel()
        incoming = null
        update = null
        s?.cancel()
    }

    private val retry = Runnable { target?.let { if (active) connect(it) } }

    private fun lost() {
        val paired = saved()
        val wasPairing = phase is Phase.Pairing
        closeSocket()
        if (paired != null && !wasPairing && target?.name == paired.name) {
            // The Mac went to sleep or changed networks: keeps the deck on screen and tries again.
            attempts++
            main.postDelayed(retry, minOf(1000L * attempts, 8000L))
        } else {
            leave(if (wasPairing) L("Pairing was interrupted.") else L("Couldn’t find VibeDeck at that address. Check that it’s open on your Mac and that both are on the same Wi-Fi."))
        }
    }

    private val listener = object : WebSocketListener() {
        private fun on(ws: WebSocket, f: () -> Unit) {
            main.post { if (ws === socket) runCatching(f).onFailure { lost() } }
        }

        override fun onOpen(webSocket: WebSocket, response: Response) = on(webSocket) {
            val p = DeckCrypto.newKeyPair()
            pair = p
            plain(JSONObject().put("t", "commit").put("h", b64(DeckCrypto.sha256(DeckCrypto.encode(p.public as ECPublicKey)))))
        }

        override fun onMessage(webSocket: WebSocket, text: String) = on(webSocket) { if (channel == null) exchange(JSONObject(text)) else lost() }
        override fun onMessage(webSocket: WebSocket, bytes: ByteString) = on(webSocket) {
            val m = JSONObject(String((channel ?: return@on).open(bytes.toByteArray())))
            if (transcript.isNotEmpty()) identify(m) else message(m)
        }
        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = on(webSocket) { lost() }
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = on(webSocket) { lost() }
    }

    /** Exchange of throwaway keys; the protocol is described in Crypto.swift. */
    private fun exchange(m: JSONObject) {
        if (m.getString("t") != "key") return leave(L("Update VibeDeck on your Mac."))
        val p = pair ?: return
        val mac = unb64(m.getString("k"))
        val mine = DeckCrypto.encode(p.public as ECPublicKey)
        shared = DeckCrypto.agree(p, mac)
        transcript = DeckCrypto.transcript(DeckCrypto.sha256(mine), mac, mine)
        pair = null
        plain(JSONObject().put("t", "key").put("k", b64(mine)))
        channel = SealedChannel(DeckCrypto.hkdf(shared, transcript, "pre-c2s"), DeckCrypto.hkdf(shared, transcript, "pre-s2c"))
        val hello = JSONObject().put("t", "hello").put("id", deviceId).put("name", deviceName)
            .put("ver", ctx.packageManager.getPackageInfo(ctx.packageName, 0).versionCode)
        @Suppress("DEPRECATION")
        val screen = DisplayMetrics().also { (ctx.getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(it) }
        hello.put("w", screen.widthPixels).put("h", screen.heightPixels)
        known()?.let { hello.put("proof", b64(DeckCrypto.proof(it.secret, "phone", transcript))) }
        send(hello)
    }

    private fun known() = saved()?.takeIf { it.name == target?.name || it.host == target?.host }

    private fun identify(m: JSONObject) {
        when (m.getString("t")) {
            "pair" -> {
                if (pairing) return
                pairing = true
                macName = m.getString("name")
                val known = saved()?.id == m.getString("mac")
                deck = null
                phase = Phase.Pairing(macName, DeckCrypto.code(transcript), known, false)
            }
            "session" -> {
                val t = target ?: return
                val id = m.getString("mac")
                val secret = if (pairing) DeckCrypto.hkdf(shared, transcript, "pair")
                    else known()?.takeIf { it.id == id }?.secret ?: return leave(L("This Mac needs to be paired again."))
                if (!MessageDigest.isEqual(unb64(m.getString("proof")), DeckCrypto.proof(secret, "mac", transcript)))
                    return leave(L("This Mac couldn’t prove it’s the one you paired. Connection refused."))
                val name = m.getString("name")
                pendingSave = Saved(id, name, t.host, t.port, secret)
                next = SealedChannel(DeckCrypto.hkdf(shared + secret, transcript, "c2s"), DeckCrypto.hkdf(shared + secret, transcript, "s2c"))
                val p = phase
                if (!pairing || (p is Phase.Pairing && p.confirmed)) finish()
            }
            "denied" -> leave(L("Your Mac declined the pairing."))
            "closed" -> leave(L("To pair, click Connect phone in VibeDeck on your Mac and keep that window open."))
            "busy" -> leave(L("Your Mac is busy with another pairing. Try again in a few seconds."))
        }
    }

    /** The person checked the code here on the phone. Without this, a fake Mac could approve itself. */
    fun confirmCode() {
        val p = phase as? Phase.Pairing ?: return
        phase = p.copy(confirmed = true)
        if (next != null) finish()
    }

    private fun finish() {
        val s = pendingSave ?: return
        save(s)
        target = target?.copy(name = s.name)
        macName = s.name
        channel = next
        next = null
        pendingSave = null
        pairing = false
        shared = ByteArray(0)
        transcript = ByteArray(0)
        asked.clear()
        send(JSONObject().put("t", "ready"))
    }

    private fun message(m: JSONObject) {
        online = true
        attempts = 0
        when (m.getString("t")) {
            "deck" -> {
                fun keysOf(arr: org.json.JSONArray) = (0 until arr.length()).map { arr.getJSONObject(it) }.map { k ->
                    fun s(n: String) = if (k.has(n)) k.getString(n) else null
                    DeckKey(k.getString("id"), k.getInt("slot"), k.getString("title"), hex(k.getString("color")), k.getString("kind"),
                        k.getBoolean("hold"), k.optBoolean("double"), s("glyph"), s("emoji"), s("img"), s("tint")?.let(::hex))
                }
                val keys = keysOf(m.getJSONArray("keys"))
                val panel = m.optJSONObject("panel")?.takeIf { it.has("side") }?.let { p ->
                    val pal = p.getJSONArray("palette")
                    Panel(p.optString("id"), p.optString("name"), p.getString("side"), p.getDouble("share").toFloat().coerceIn(0.05f, 0.9f), p.getString("bg"), if (p.has("media")) p.getString("media") else null,
                        (0 until pal.length()).map { hex(pal.getString(it)) }, p.getInt("cols").coerceAtLeast(1), keysOf(p.getJSONArray("items")))
                }
                deck = Deck(m.getString("profile"), m.getString("pageId"), m.getBoolean("folder"), m.getString("folderName"),
                    m.getInt("page"), m.getInt("pages"), m.getInt("rows"), m.getInt("cols"),
                    hex(m.getString("base")), hex(m.getString("horizon")), m.getInt("rest"), m.getBoolean("haptics"), m.optString("shape", "square"), m.optBoolean("fillIcons"), keys, m.optString("orientation"), panel)
                panel?.media?.let(::needMedia)
                val shown = (keys + panel?.items.orEmpty()).mapNotNull { it.img }.toSet()
                // Album covers pile up: keeps in memory only what may still appear.
                if (images.size > 60) images.keys.filter { it !in shown }.forEach { images.remove(it) }
                shown.forEach(::needImage)
                val ids = (keys + panel?.items.orEmpty()).map { it.id }.toSet()
                live.keys.filter { it !in ids }.forEach { live.remove(it) }
                phase = Phase.Live
            }
            "state" -> {
                val o = m.getJSONObject("keys")
                for (id in o.keys()) {
                    val v = o.getJSONObject(id)
                    live[id] = LiveValue(if (v.has("text")) v.getString("text") else null,
                        if (v.has("level")) v.getDouble("level").toFloat() else null, v.getBoolean("on"), v.getBoolean("alert"),
                        if (v.has("detail")) v.getString("detail") else null,
                        v.optJSONArray("graph")?.let { a -> (0 until a.length()).map { a.getInt(it) / 100f } }, v.optBoolean("bars"))
                }
            }
            "ack" -> if (!m.getBoolean("ok")) notice = Notice(m.getString("id"), m.optString("msg", L("That didn’t work")))
            "newversion" -> if (update == null) update = -1
            "apk" -> if (update == 0) incoming = Update(ctx, m.getInt("size"), unb64(m.getString("sha")))
            "chunk" -> incoming?.let { u ->
                if (u.add(unb64(m.getString("b")))) {
                    incoming = null
                    update = 100
                    runCatching { u.install() }.onFailure { Update.onFailure(L("The file arrived damaged")) }
                } else update = u.progress
            }
            "media" -> {
                val h = m.getString("h")
                if ("m$h" in asked) { clip?.cancel(); clip = Clip(mediaDir, h, m.getInt("size")) }
            }
            "mchunk" -> clip?.takeIf { it.hash == m.getString("h") }?.let { c ->
                if (c.add(unb64(m.getString("b")))) { clip = null; c.finish()?.let { media[c.hash] = it.path } }
            }
            "img" -> {
                val h = m.getString("h")
                if (h in asked) {
                    val b = unb64(m.getString("b"))
                    File(imageDir, h).writeBytes(b)
                    show(h, b)
                }
            }
        }
    }

    private val mediaDir = File(ctx.filesDir, "media").apply { mkdirs() }
    private var clip: Clip? = null

    private fun needMedia(h: String) {
        if (h in media || h.length != 32 || !h.all { it.isLetterOrDigit() }) return
        val f = File(mediaDir, "$h.mp4")
        if (f.exists()) { f.setLastModified(System.currentTimeMillis()); media[h] = f.path; return }
        if (asked.add("m$h")) send(JSONObject().put("t", "media").put("h", h))
    }

    private fun needImage(h: String) {
        if (h in images || !h.all { it.isLetterOrDigit() }) return
        val f = File(imageDir, h)
        if (f.exists() && show(h, f.readBytes())) return
        if (asked.add(h)) send(JSONObject().put("t", "img").put("h", h))
    }

    private fun show(h: String, b: ByteArray): Boolean {
        images[h] = BitmapFactory.decodeByteArray(b, 0, b.size)?.asImageBitmap() ?: return false
        return true
    }

    // --- Finding the Mac on the network (Bonjour) ---

    private val nsd = ctx.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val multicast = (ctx.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager)?.createMulticastLock("vibedeck")?.apply { setReferenceCounted(false) }
    private var discovery: NsdManager.DiscoveryListener? = null
    private val queue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false

    private fun startDiscovery() {
        if (discovery != null) return
        runCatching { multicast?.acquire() }
        val l = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(t: String) {}
            override fun onDiscoveryStopped(t: String) {}
            override fun onStartDiscoveryFailed(t: String, e: Int) { main.post { if (discovery === this) discovery = null } }
            override fun onStopDiscoveryFailed(t: String, e: Int) {}
            override fun onServiceFound(s: NsdServiceInfo) { main.post { queue.add(s); resolveNext() } }
            override fun onServiceLost(s: NsdServiceInfo) { main.post { macs.removeAll { it.name == s.serviceName } } }
        }
        discovery = l
        runCatching { nsd.discoverServices("_vibedeck._tcp", NsdManager.PROTOCOL_DNS_SD, l) }.onFailure { discovery = null }
    }

    private fun stopDiscovery() {
        discovery?.let { l -> runCatching { nsd.stopServiceDiscovery(l) } }
        discovery = null
        queue.clear()
        resolving = false
        runCatching { multicast?.release() }
    }

    /** Android only resolves one service at a time. */
    @Suppress("DEPRECATION")
    private fun resolveNext() {
        if (resolving) return
        val s = queue.removeFirstOrNull() ?: return
        resolving = true
        nsd.resolveService(s, object : NsdManager.ResolveListener {
            override fun onResolveFailed(i: NsdServiceInfo, e: Int) { main.post { resolving = false; resolveNext() } }
            override fun onServiceResolved(i: NsdServiceInfo) {
                val host = (i.host as? Inet4Address)?.hostAddress
                main.post {
                    resolving = false
                    if (host != null) found(FoundMac(i.serviceName, host, i.port))
                    resolveNext()
                }
            }
        })
    }

    private fun found(mac: FoundMac) {
        macs.removeAll { it.name == mac.name }
        macs.add(mac)
        // The paired Mac changed its IP: goes straight to the new address.
        val t = target ?: return
        if (!online && saved()?.name == mac.name && t.name == mac.name && t.host != mac.host) connect(mac)
    }

    companion object {
        const val PORT = 48620
        private fun b64(b: ByteArray) = Base64.encodeToString(b, Base64.NO_WRAP)
        private fun unb64(s: String) = Base64.decode(s, Base64.DEFAULT)
        private fun hex(s: String) = 0xFF000000L or (s.removePrefix("#").toLongOrNull(16) ?: 0xFFFFFFL)
    }
}
