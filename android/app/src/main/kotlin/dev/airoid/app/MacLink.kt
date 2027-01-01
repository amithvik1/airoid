package dev.airoid.app

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.provider.Settings
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Log
import okhttp3.Dns
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONObject
import java.net.InetAddress
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.concurrent.TimeUnit
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

/**
 * Finds the paired Mac on the Wi-Fi and keeps one connection to it, for as long as the
 * screen or the service holds it. Everything here runs on the main thread; other threads post to it.
 */
class MacLink private constructor(private val context: Context) {
    companion object {
        private const val FIRST_WAIT = 10_000L
        // shortcut: a returning Mac can take this long to be found; watch for Wi-Fi changes if that grates.
        private const val LONGEST_WAIT = 60_000L
        private var instance: MacLink? = null
        fun get(context: Context) = instance ?: MacLink(context.applicationContext).also { instance = it }
    }

    var onState: (Int) -> Unit = {}
    var onCommand: (JSONObject) -> Unit = {}
    @Volatile var state = R.string.pair_title
        private set
    private var call: String? = null // told to the Mac again on every connect
    private val holders = mutableSetOf<Any>()
    private val prefs = context.getSharedPreferences("mac", Context.MODE_PRIVATE)
    private val nsd = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var discovery: NsdManager.DiscoveryListener? = null
    @Volatile private var socket: WebSocket? = null
    private var resolving = false
    private var guessing = false // trying the last address, which discovery may overrule
    private val running get() = holders.isNotEmpty()
    private val found = ArrayDeque<NsdServiceInfo>()
    private val retry = Runnable { restart() }
    private var wait = FIRST_WAIT // doubles while the Mac is away, to spare the battery

    private fun log(message: String) { Log.i("Airoid", message) }

    fun pair(code: PairingCode) {
        prefs.edit().putString("fp", code.fingerprint).putString("token", code.token)
            .putString("host", code.host).putInt("port", code.port).apply()
        search()
    }

    /** The Mac's charge, and whether it is plugged in. Null until it says, or if it has no battery. */
    var macPower: Pair<Int, Boolean>? = null
        private set

    val macName: String get() = prefs.getString("name", null).orEmpty()

    val paired: Boolean get() = prefs.getString("fp", null) != null

    fun hold(holder: Any) {
        if (holders.add(holder) && (holders.size == 1 || state != R.string.connected)) search()
    }

    fun release(holder: Any) {
        if (holders.remove(holder) && holders.isEmpty()) reset()
    }

    /** `message` is the current call, as the Mac reads it. */
    fun report(message: JSONObject) {
        call = message.toString()
        send(message)
    }

    /** Dropped while there is no Mac. */
    fun send(message: JSONObject) {
        if (state == R.string.connected) socket?.send(message.toString())
    }

    /** The socket to the Mac, or null without one. Safe to use from any thread. */
    fun pipe(): WebSocket? = socket?.takeIf { state == R.string.connected }

    fun search() {
        wait = FIRST_WAIT
        if (running) restart()
    }

    private fun show(new: Int) {
        state = new
        onState(new)
    }

    private fun reset() {
        main.removeCallbacks(retry)
        discovery?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        discovery = null
        // close() sends what is still queued, such as the end of a call.
        socket?.let { if (state == R.string.connected) it.close(1000, null) else it.cancel() }
        socket = null
        macPower = null
        resolving = false // a lookup that never answers must not block the next
        guessing = false
        if (paired) state = R.string.looking
        found.clear()
    }

    private fun restart() {
        reset()
        if (!paired) return show(R.string.pair_title)
        show(R.string.looking)
        // The last address first: mDNS can be slow with the screen off.
        val last = prefs.getString("host", null)
        if (last != null) runCatching {
            connect(InetAddress.getByName(last), prefs.getInt("port", 0))
            guessing = true
        }
        val listener = object : NsdManager.DiscoveryListener {
            override fun onServiceFound(service: NsdServiceInfo) { log("found ${service.serviceName}"); main.post { if (discovery === this) { found.add(service); next() } } }
            override fun onServiceLost(service: NsdServiceInfo) {}
            override fun onDiscoveryStarted(type: String) { log("discovery started") }
            override fun onDiscoveryStopped(type: String) {}
            override fun onStartDiscoveryFailed(type: String, error: Int) { log("discovery failed $error") }
            override fun onStopDiscoveryFailed(type: String, error: Int) {}
        }
        discovery = listener
        nsd.discoverServices("_openlinkmac._tcp", NsdManager.PROTOCOL_DNS_SD, listener)
        // Start over if nothing has worked: the Mac may be asleep or not yet advertising.
        main.postDelayed(retry, wait)
        wait = (wait * 2).coerceAtMost(LONGEST_WAIT)
    }

    /** Tries the Macs found one at a time; only the paired one passes the certificate check. */
    @Suppress("DEPRECATION") // resolveService: its replacement needs API 34
    private fun next() {
        if (resolving || (socket != null && !guessing)) return
        val service = found.removeFirstOrNull() ?: return
        log("resolving ${service.serviceName}")
        resolving = true
        nsd.resolveService(service, object : NsdManager.ResolveListener {
            override fun onServiceResolved(info: NsdServiceInfo) {
                log("resolved ${info.host}:${info.port}")
                main.post {
                    resolving = false
                    val host = info.host
                    if (!running || host == null || (socket != null && !guessing)) return@post
                    socket?.cancel()
                    guessing = false
                    connect(host, info.port)
                }
            }
            override fun onResolveFailed(info: NsdServiceInfo, error: Int) { log("resolve failed $error"); main.post { resolving = false; next() } }
        })
    }

    private fun connect(host: InetAddress, port: Int) {
        val pinned = prefs.getString("fp", null) ?: return
        val trust = object : X509TrustManager {
            override fun checkServerTrusted(chain: Array<X509Certificate>, type: String) {
                val actual = MessageDigest.getInstance("SHA-256").digest(chain[0].encoded).joinToString("") { "%02x".format(it) }
                if (actual != pinned) throw CertificateException("not the paired Mac")
            }
            override fun checkClientTrusted(chain: Array<X509Certificate>, type: String) = throw CertificateException()
            override fun getAcceptedIssuers() = emptyArray<X509Certificate>()
        }
        val tls = SSLContext.getInstance("TLS").apply { init(keys().keyManagers, arrayOf(trust), null) }
        val client = OkHttpClient.Builder()
            .sslSocketFactory(tls.socketFactory, trust)
            .hostnameVerifier { _, _ -> true } // the certificate itself is pinned
            // Keeps the interface of a link-local address, which a URL cannot hold.
            .dns(object : Dns { override fun lookup(hostname: String) = listOf(host) })
            .pingInterval(15, TimeUnit.SECONDS)
            .build()
        socket = client.newWebSocket(Request.Builder().url("https://mac.airoid:$port/").build(), object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                log("socket open")
                val hello = JSONObject().put("type", "hello").put("name", Build.MODEL)
                prefs.getString("token", null)?.let { hello.put("token", it) }
                webSocket.send(hello.toString())
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                main.post {
                    val reply = runCatching { JSONObject(text) }.getOrNull()
                    if (socket !== webSocket || reply == null) return@post
                    if (reply.optString("type") == "mac") {
                        macPower = reply.optString("battery").toIntOrNull()?.let { it.coerceIn(0, 100) to (reply.optString("charging") == "1") }
                        return@post onState(state)
                    }
                    if (reply.optString("type") != "ok") return@post onCommand(reply)
                    main.removeCallbacks(retry)
                    guessing = false  // it answered: discovery must not replace this link
                    prefs.edit().remove("token").putString("name", reply.optString("name").take(60))
                        .apply { if (!host.isLoopbackAddress) putString("host", host.hostAddress) }.putInt("port", port).apply()
                    call?.let { webSocket.send(it) }
                    webSocket.send(phoneStatus(context).toString())
                    wait = FIRST_WAIT
                    show(R.string.connected)
                }
            }

            override fun onClosing(webSocket: WebSocket, code: Int, reason: String) { log("closing $code $reason"); lost(webSocket) }
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { log("failed: $t ${t.cause ?: ""}"); lost(webSocket) }
        })
    }

    private fun lost(webSocket: WebSocket) {
        main.post {
            if (socket !== webSocket) return@post
            socket = null
            macPower = null
            // The last address did not answer: a USB cable may (the Mac's "Connect over USB" add-on).
            val cable = guessing
            guessing = false
            onCommand(JSONObject().put("type", "disconnected"))
            // Without the Mac the phone's own mic must work again.
            onCommand(JSONObject().put("type", "mute"))
            show(R.string.looking)
            // One already waiting keeps its longer delay, or a Mac that is away is tried every few seconds.
            if (!main.hasCallbacks(retry)) main.postDelayed(retry, wait)
            if (cable) connect(InetAddress.getByName("127.0.0.1"), prefs.getInt("port", 47653))
            next()
        }
    }

    /** This phone's own key and certificate, made once and never leaving the Keystore. */
    private fun keys(): KeyManagerFactory {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias("airoid")) {
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply {
                initialize(
                    KeyGenParameterSpec.Builder("airoid", KeyProperties.PURPOSE_SIGN)
                        .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA384, KeyProperties.DIGEST_SHA512)
                        .build()
                )
            }.generateKeyPair()
        }
        return KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(store, null) }
    }
}

/** The name the owner knows this phone by, and its charge. */
fun phoneStatus(context: Context): JSONObject {
    val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
    val level = battery?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
    val scale = battery?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
    val status = JSONObject().put("type", "phone")
        .put("label", Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME) ?: Build.MODEL)
        .put("charging", if ((battery?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0) != 0) "1" else "0")
    val quiet = context.getSystemService(NotificationManager::class.java).currentInterruptionFilter
    status.put("dnd", if (quiet > NotificationManager.INTERRUPTION_FILTER_ALL) "1" else "0")
    if (level >= 0 && scale > 0) status.put("battery", (level * 100 / scale).toString())
    return status
}
