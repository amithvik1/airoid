package dev.airoid.app

import android.content.Context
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
 * Finds the paired Mac on the Wi-Fi and keeps one connection to it.
 * Everything here runs on the main thread; other threads post to it.
 */
class MacLink(context: Context, private val onState: (Int) -> Unit) {
    private val prefs = context.getSharedPreferences("mac", Context.MODE_PRIVATE)
    private val nsd = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var discovery: NsdManager.DiscoveryListener? = null
    private var socket: WebSocket? = null
    private var resolving = false
    private var running = false
    private val found = ArrayDeque<NsdServiceInfo>()
    private val retry = Runnable { restart() }

    private fun log(message: String) { Log.i("Airoid", message) }

    fun pair(code: PairingCode) {
        prefs.edit().putString("fp", code.fingerprint).putString("token", code.token).apply()
        if (running) restart()
    }

    val macName: String get() = prefs.getString("name", null).orEmpty()

    fun start() {
        running = true
        restart()
    }

    fun stop() {
        running = false
        reset()
    }

    private fun reset() {
        main.removeCallbacks(retry)
        discovery?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        discovery = null
        socket?.cancel()
        socket = null
        found.clear()
    }

    private fun restart() {
        reset()
        if (prefs.getString("fp", null) == null) return onState(R.string.pair_title)
        onState(R.string.looking)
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
        main.postDelayed(retry, 10_000)
    }

    /** Tries the Macs found one at a time; only the paired one passes the certificate check. */
    @Suppress("DEPRECATION") // resolveService: its replacement needs API 34
    private fun next() {
        if (resolving || socket != null) return
        val service = found.removeFirstOrNull() ?: return
        log("resolving ${service.serviceName}")
        resolving = true
        nsd.resolveService(service, object : NsdManager.ResolveListener {
            override fun onServiceResolved(info: NsdServiceInfo) {
                log("resolved ${info.host}:${info.port}")
                main.post { resolving = false; val host = info.host; if (running && socket == null && host != null) connect(host, info.port) }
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
                    if (socket !== webSocket || reply?.optString("type") != "ok") return@post
                    main.removeCallbacks(retry)
                    prefs.edit().remove("token").putString("name", reply.optString("name").take(60)).apply()
                    onState(R.string.connected)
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
            onState(R.string.looking)
            main.removeCallbacks(retry)
            main.postDelayed(retry, 3_000)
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
