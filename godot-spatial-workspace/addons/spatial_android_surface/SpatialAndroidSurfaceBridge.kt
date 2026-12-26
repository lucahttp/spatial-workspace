package com.godot.game

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaPlayer
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import android.view.Display
import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import android.view.View
import android.view.View.MeasureSpec
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.JsPromptResult
import android.webkit.JsResult
import android.webkit.PermissionRequest
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import java.lang.ref.WeakReference
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue
import org.json.JSONObject

object SpatialAndroidSurfaceBridge {
    init {
        // Register the MapLibre GDExtension shared library with the JVM's
        // classloader so its JNI entry points can be resolved from Kotlin.
        try {
            System.loadLibrary("maplibre_native_godot.android.template_release.arm64")
        } catch (t: Throwable) {
            android.util.Log.e("SpatialBridge", "MapLibre native library load failed", t)
        }
    }

    private const val TAG: String = "SpatialBridge"
    private var appContextRef: Context? = null
    private var activityRef: WeakReference<Activity>? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val webViews = ConcurrentHashMap<String, WebViewEntry>()
    private val pendingLoads = ConcurrentHashMap<String, Pair<String, String>>()
    private val videoPlayers = ConcurrentHashMap<String, VideoEntry>()
    private val pdfRenderers = ConcurrentHashMap<String, PdfEntry>()
    private val drawRunnables = ConcurrentHashMap<String, Runnable>()
    private val surfaceStates = ConcurrentHashMap<String, String>()
    private val surfaceErrors = ConcurrentHashMap<String, String>()

    private const val DRAW_INTERVAL_MS: Long = 33L
    private const val SCROLL_DELTA_PX: Int = 140
    private const val DEFAULT_DISPLAY_DPI: Int = 160

    @JvmStatic
    fun isAvailable(): Boolean = true

    @JvmStatic
    fun setActivity(activity: Activity) {
        activityRef = WeakReference(activity)
        appContextRef = activity.applicationContext
        Log.i(TAG, "Activity registered: ${activity.javaClass.name}")
    }

    @JvmStatic
    fun setAppContext(ctx: Context) {
        appContextRef = ctx
        if (ctx is Activity) {
            activityRef = WeakReference(ctx)
            Log.i(TAG, "Activity registered via setAppContext: ${ctx.javaClass.name}")
        }
    }

    private fun getActivity(): Activity? {
        val live = activityRef?.get()
        if (live != null && !live.isFinishing && !live.isDestroyed) {
            return live
        }
        return try {
            val atClass = Class.forName("android.app.ActivityThread")
            val currentAT = atClass.getMethod("currentActivityThread").invoke(null) ?: return null
            val field = atClass.getDeclaredField("mActivities")
            field.isAccessible = true
            val activities = field.get(currentAT) as? Map<*, *> ?: return null
            for (record in activities.values) {
                if (record == null) continue
                val recordClass = record.javaClass
                val pausedField = recordClass.getDeclaredField("paused")
                pausedField.isAccessible = true
                if (pausedField.getBoolean(record)) continue
                val actField = recordClass.getDeclaredField("activity")
                actField.isAccessible = true
                val act = actField.get(record) as? Activity
                if (act != null && !act.isFinishing && !act.isDestroyed) {
                    activityRef = WeakReference(act)
                    return act
                }
            }
            null
        } catch (e: Throwable) {
            null
        }
    }

    private fun resolveDensityDpi(): Int = DEFAULT_DISPLAY_DPI

    private class SpatialWebPresentation(
        outerContext: Context,
        display: Display
    ) : Presentation(outerContext, display) {
        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            window?.addFlags(
                WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED or
                    WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
            )
        }
    }

    private external fun nativeInitMapLibreHttp()

    @Volatile
    private var mapLibreHttpReady: Boolean = false

    /**
     * Initializes the JNI HTTP bridge used by the native MapLibreMap GDExtension
     * (on the Android main thread so the app classloader is available to JNI).
     */
    @JvmStatic
    fun initMapLibreHttp() {
        if (mapLibreHttpReady) {
            return
        }
        val run = Runnable {
            if (!mapLibreHttpReady) {
                try {
                    nativeInitMapLibreHttp()
                    mapLibreHttpReady = true
                } catch (t: Throwable) {
                    android.util.Log.e("SpatialBridge", "MapLibre JNI init failed", t)
                }
            }
        }
        if (Looper.myLooper() == Looper.getMainLooper()) {
            run.run()
        } else {
            val latch = java.util.concurrent.CountDownLatch(1)
            val posted = mainHandler.post {
                try {
                    run.run()
                } finally {
                    latch.countDown()
                }
            }
            if (posted) {
                try {
                    latch.await(3, java.util.concurrent.TimeUnit.SECONDS)
                } catch (ignored: InterruptedException) {
                    Thread.currentThread().interrupt()
                }
            } else {
                run.run()
            }
        }
    }

    private fun getContext(): Context? {
        return appContextRef ?: try {
            val atClass = Class.forName("android.app.ActivityThread")
            val currentAT = atClass.getMethod("currentActivityThread").invoke(null)
            val app = atClass.getMethod("getApplication").invoke(currentAT)
            val ctx = (app as? android.content.ContextWrapper)?.baseContext ?: app
            ctx as? Context
        } catch (e: Exception) {
            null
        }
    }

    private class WebViewEntry(
        val webView: WebView,
        val surfaceId: String,
        val surface: Surface,
        val flipY: Boolean,
        val width: Int,
        val height: Int,
        val densityDpi: Int = DEFAULT_DISPLAY_DPI,
        var virtualDisplay: VirtualDisplay? = null,
        var presentation: Presentation? = null,
        var container: FrameLayout? = null,
        var downTimeMs: Long = 0L,
        var isPressed: Boolean = false,
        var isHovered: Boolean = false,
        var lastX: Float = 0f,
        var lastY: Float = 0f,
        val eventQueue: ConcurrentLinkedQueue<String> = ConcurrentLinkedQueue()
    )

    private class VideoEntry(
        val player: MediaPlayer,
        val surfaceId: String
    )

    private class PdfEntry(
        val renderer: PdfRenderer,
        val fileDescriptor: ParcelFileDescriptor,
        val pageCount: Int
    )

    private const val DESKTOP_USER_AGENT: String =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"

    private fun configureWebView(surfaceId: String, webView: WebView, entryQueue: ConcurrentLinkedQueue<String>) {
        webView.setBackgroundColor(Color.parseColor("#11141B"))
        webView.isFocusable = true
        webView.isFocusableInTouchMode = true
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                val scheme = request?.url?.scheme?.lowercase() ?: return false
                return scheme != "http" && scheme != "https" && scheme != "about" && scheme != "data" && scheme != "file"
            }
            override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                surfaceErrors.remove(surfaceId)
                entryQueue.offer(jsonUrlEvent(url))
            }
            override fun onPageFinished(view: WebView?, url: String?) {
                entryQueue.offer(jsonPageEvent("page_loaded", url, view?.title, null))
            }
            override fun onReceivedError(view: WebView?, request: WebResourceRequest?, error: WebResourceError?) {
                val isMain = request?.isForMainFrame ?: false
                val reqUrl = request?.url?.toString() ?: ""
                val desc = error?.description?.toString() ?: "web_error"
                if (isMain) {
                    Log.e(TAG, "[$surfaceId] main-frame error on $reqUrl: $desc")
                    surfaceErrors[surfaceId] = desc
                    entryQueue.offer(jsonPageEvent("page_error", reqUrl, view?.title, desc))
                } else {
                    Log.w(TAG, "[$surfaceId] subresource error on $reqUrl: $desc")
                }
            }
            override fun onRenderProcessGone(view: WebView?, detail: RenderProcessGoneDetail?): Boolean {
                val crashed = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    detail?.didCrash() ?: false
                } else {
                    false
                }
                val msg = if (crashed) "render_process_crashed" else "render_process_killed"
                Log.e(TAG, "[$surfaceId] WebView onRenderProcessGone: $msg")
                surfaceErrors[surfaceId] = msg
                surfaceStates[surfaceId] = "failed_renderer"
                entryQueue.offer(jsonPageEvent("page_error", view?.url, view?.title, msg))
                return true
            }
        }
        webView.webChromeClient = object : WebChromeClient() {
            override fun onPermissionRequest(request: PermissionRequest?) {
                request?.grant(request.resources)
            }
            override fun onJsAlert(view: WebView?, url: String?, message: String?, result: JsResult?): Boolean {
                Log.w(TAG, "[$surfaceId] JS alert cancelled: $message")
                result?.cancel()
                return true
            }
            override fun onJsConfirm(view: WebView?, url: String?, message: String?, result: JsResult?): Boolean {
                Log.w(TAG, "[$surfaceId] JS confirm cancelled: $message")
                result?.cancel()
                return true
            }
            override fun onJsPrompt(
                view: WebView?,
                url: String?,
                message: String?,
                defaultValue: String?,
                result: JsPromptResult?
            ): Boolean {
                Log.w(TAG, "[$surfaceId] JS prompt cancelled: $message")
                result?.cancel()
                return true
            }
        }
        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.databaseEnabled = true
        settings.setMediaPlaybackRequiresUserGesture(false)
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true
        settings.builtInZoomControls = false
        settings.displayZoomControls = false
        settings.setSupportZoom(false)
        settings.setSupportMultipleWindows(false)
        settings.javaScriptCanOpenWindowsAutomatically = false
        settings.allowFileAccess = true
        settings.allowContentAccess = true
        settings.allowFileAccessFromFileURLs = true
        settings.allowUniversalAccessFromFileURLs = true
        settings.cacheMode = WebSettings.LOAD_DEFAULT
        settings.userAgentString = DESKTOP_USER_AGENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            settings.forceDark = WebSettings.FORCE_DARK_OFF
        }
        CookieManager.getInstance().setAcceptCookie(true)
        CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)
        webView.addJavascriptInterface(object {
            @JavascriptInterface
            fun postEvent(jsonStr: String) {
                entryQueue.offer(jsonStr)
            }
        }, "SpatialBridge")
        webView.onResume()
    }

    private fun createVirtualDisplayForSurface(
        dm: DisplayManager,
        surfaceId: String,
        width: Int,
        height: Int,
        densityDpi: Int,
        surface: Surface
    ): VirtualDisplay? {
        val primaryFlags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            DisplayManager.VIRTUAL_DISPLAY_FLAG_PRESENTATION
        try {
            val vd = dm.createVirtualDisplay(
                "SpatialWeb_$surfaceId",
                width,
                height,
                densityDpi,
                surface,
                primaryFlags
            )
            if (vd != null) return vd
        } catch (e: Throwable) {
            Log.w(TAG, "[$surfaceId] VirtualDisplay with PRESENTATION flag failed, retrying OWN_CONTENT_ONLY", e)
        }
        return try {
            dm.createVirtualDisplay(
                "SpatialWeb_$surfaceId",
                width,
                height,
                densityDpi,
                surface,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY
            )
        } catch (e: Throwable) {
            Log.e(TAG, "[$surfaceId] VirtualDisplay OWN_CONTENT_ONLY failed", e)
            null
        }
    }

    @JvmStatic
    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface", "WebViewApiAvailability")
    fun attachWebView(surfaceId: String, surface: Surface, width: Int, height: Int, flipY: Boolean): Boolean {
        val ctx = getActivity() ?: getContext() ?: run {
            surfaceErrors[surfaceId] = "no_context"
            surfaceStates[surfaceId] = "failed"
            Log.e(TAG, "[$surfaceId] attachWebView failed: no context")
            return false
        }
        if (!surface.isValid) {
            surfaceErrors[surfaceId] = "invalid_surface"
            surfaceStates[surfaceId] = "failed"
            Log.e(TAG, "[$surfaceId] attachWebView failed: invalid surface")
            return false
        }

        detachSurface(surfaceId)
        surfaceStates[surfaceId] = "pending"
        surfaceErrors.remove(surfaceId)
        val densityDpi = resolveDensityDpi()

        mainHandler.post {
            try {
                // Preferred path (Wolvic OffscreenDisplay pattern): always use a
                // hardware-accelerated VirtualDisplay + Presentation hosted on an Activity
                // context so WebGL/MapLibre/modern sites render on GPU directly into the
                // OpenXR surface. Vertical flip is handled at the OpenXR composition layer.
                var attachedViaVirtualDisplay = false
                val activity = getActivity()
                if (activity != null) {
                    var vd: VirtualDisplay? = null
                    var pres: SpatialWebPresentation? = null
                    try {
                        val dm = activity.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager
                        if (dm != null) {
                            vd = createVirtualDisplayForSurface(dm, surfaceId, width, height, densityDpi, surface)
                            val display = vd?.display
                            if (vd != null && display != null) {
                                pres = SpatialWebPresentation(activity, display)
                                val displayCtx = pres.context
                                val webView = WebView(displayCtx)
                                val queue = ConcurrentLinkedQueue<String>()
                                configureWebView(surfaceId, webView, queue)
                                val container = FrameLayout(displayCtx)
                                container.setBackgroundColor(Color.parseColor("#11141B"))
                                container.addView(
                                    webView,
                                    FrameLayout.LayoutParams(
                                        ViewGroup.LayoutParams.MATCH_PARENT,
                                        ViewGroup.LayoutParams.MATCH_PARENT
                                    )
                                )
                                pres.setContentView(container)
                                pres.show()
                                val entry = WebViewEntry(
                                    webView = webView,
                                    surfaceId = surfaceId,
                                    surface = surface,
                                    flipY = false,
                                    width = width,
                                    height = height,
                                    densityDpi = densityDpi,
                                    virtualDisplay = vd,
                                    presentation = pres,
                                    container = container,
                                    eventQueue = queue
                                )
                                webViews[surfaceId] = entry
                                flushPendingLoad(surfaceId, webView)
                                surfaceStates[surfaceId] = "ready_vd"
                                attachedViaVirtualDisplay = true
                                Log.i(TAG, "[$surfaceId] VirtualDisplay + Presentation ready (${width}x${height} @ ${densityDpi}dpi, flipY=$flipY)")
                            } else {
                                surfaceErrors[surfaceId] = "virtual_display_null"
                                Log.e(TAG, "[$surfaceId] VirtualDisplay or display was null")
                                vd?.release()
                            }
                        } else {
                            surfaceErrors[surfaceId] = "no_display_manager"
                            Log.e(TAG, "[$surfaceId] DisplayManager unavailable")
                        }
                    } catch (e: Throwable) {
                        surfaceErrors[surfaceId] = "vd_error:${e.javaClass.simpleName}:${e.message}"
                        Log.e(TAG, "[$surfaceId] VirtualDisplay/Presentation failed, falling back to SW", e)
                        try {
                            pres?.dismiss()
                        } catch (ignored: Throwable) {
                        }
                        try {
                            vd?.release()
                        } catch (ignored: Throwable) {
                        }
                        attachedViaVirtualDisplay = false
                    }
                } else {
                    surfaceErrors[surfaceId] = "no_activity_for_presentation"
                    Log.w(TAG, "[$surfaceId] No Activity registered; Presentation skipped, falling back to SW")
                }

                if (!attachedViaVirtualDisplay) {
                    // Fallback path: software-rasterized WebView onto Surface canvas so
                    // unattached Chromium layers still draw cleanly without black frames.
                    val webView = WebView(activity ?: ctx)
                    val queue = ConcurrentLinkedQueue<String>()
                    configureWebView(surfaceId, webView, queue)
                    webView.setLayerType(View.LAYER_TYPE_SOFTWARE, null)
                    val ws = MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY)
                    val hs = MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
                    webView.measure(ws, hs)
                    webView.layout(0, 0, width, height)
                    val entry = WebViewEntry(
                        webView = webView,
                        surfaceId = surfaceId,
                        surface = surface,
                        flipY = flipY,
                        width = width,
                        height = height,
                        densityDpi = densityDpi,
                        eventQueue = queue
                    )
                    webViews[surfaceId] = entry
                    flushPendingLoad(surfaceId, webView)

                    val drawRunnable = object : Runnable {
                        override fun run() {
                            val currentEntry = webViews[surfaceId] ?: return
                            val wv = currentEntry.webView
                            if (!surface.isValid) return
                            try {
                                val canvas: Canvas? = try {
                                    surface.lockCanvas(null)
                                } catch (e: Exception) {
                                    null
                                }
                                if (canvas != null) {
                                    try {
                                        canvas.drawColor(Color.parseColor("#11141B"))
                                        canvas.save()
                                        if (currentEntry.flipY) {
                                            canvas.translate(0f, canvas.height.toFloat())
                                            canvas.scale(1f, -1f)
                                        }
                                        wv.draw(canvas)
                                    } finally {
                                        canvas.restore()
                                        try {
                                            surface.unlockCanvasAndPost(canvas)
                                        } catch (e: Exception) {
                                        }
                                    }
                                }
                            } catch (e: Exception) {
                            }
                            if (webViews.containsKey(surfaceId)) {
                                mainHandler.postDelayed(this, DRAW_INTERVAL_MS)
                            }
                        }
                    }
                    drawRunnables[surfaceId] = drawRunnable
                    mainHandler.postDelayed(drawRunnable, DRAW_INTERVAL_MS)
                    surfaceStates[surfaceId] = "ready_sw"
                    Log.i(TAG, "[$surfaceId] Fallback SW WebView ready (${width}x${height})")
                }
            } catch (e: Exception) {
                surfaceErrors[surfaceId] = "attach_exception:${e.javaClass.simpleName}:${e.message}"
                surfaceStates[surfaceId] = "failed"
                Log.e(TAG, "[$surfaceId] attachWebView fatal exception", e)
            }
        }

        return true
    }

    @JvmStatic
    fun onActivityPause() {
        mainHandler.post {
            for ((surfaceId, entry) in webViews) {
                try {
                    entry.webView.onPause()
                } catch (e: Throwable) {
                    Log.w(TAG, "[$surfaceId] webView.onPause failed", e)
                }
                if (entry.presentation != null || entry.virtualDisplay != null) {
                    try {
                        val parent = entry.container?.parent as? ViewGroup
                        parent?.removeView(entry.container)
                    } catch (ignored: Throwable) {
                    }
                    try {
                        entry.presentation?.dismiss()
                    } catch (e: Throwable) {
                        Log.w(TAG, "[$surfaceId] presentation.dismiss failed", e)
                    }
                    try {
                        entry.virtualDisplay?.release()
                    } catch (e: Throwable) {
                        Log.w(TAG, "[$surfaceId] virtualDisplay.release failed", e)
                    }
                    entry.presentation = null
                    entry.virtualDisplay = null
                    Log.i(TAG, "[$surfaceId] paused: dismissed Presentation & released VirtualDisplay")
                }
            }
        }
    }

    @JvmStatic
    fun onActivityResume() {
        mainHandler.post {
            val activity = getActivity() ?: return@post
            val dm = activity.getSystemService(Context.DISPLAY_SERVICE) as? DisplayManager ?: return@post
            for ((surfaceId, entry) in webViews) {
                if (entry.container != null && entry.presentation == null && entry.surface.isValid) {
                    var vd: VirtualDisplay? = null
                    var pres: SpatialWebPresentation? = null
                    try {
                        vd = createVirtualDisplayForSurface(
                            dm,
                            surfaceId,
                            entry.width,
                            entry.height,
                            entry.densityDpi,
                            entry.surface
                        )
                        val display = vd?.display
                        if (vd != null && display != null) {
                            pres = SpatialWebPresentation(activity, display)
                            val container = entry.container!!
                            val parent = container.parent as? ViewGroup
                            parent?.removeView(container)
                            pres.setContentView(container)
                            pres.show()
                            entry.virtualDisplay = vd
                            entry.presentation = pres
                            surfaceStates[surfaceId] = "ready_vd"
                            surfaceErrors.remove(surfaceId)
                            Log.i(TAG, "[$surfaceId] resumed: recreated VirtualDisplay & Presentation")
                        } else {
                            vd?.release()
                            surfaceStates[surfaceId] = "failed_resume"
                            surfaceErrors[surfaceId] = "resume_vd_null"
                        }
                    } catch (e: Throwable) {
                        surfaceStates[surfaceId] = "failed_resume"
                        surfaceErrors[surfaceId] = "resume_error:${e.javaClass.simpleName}:${e.message}"
                        Log.e(TAG, "[$surfaceId] resume VirtualDisplay recreation failed", e)
                        try {
                            pres?.dismiss()
                        } catch (ignored: Throwable) {
                        }
                        try {
                            vd?.release()
                        } catch (ignored: Throwable) {
                        }
                    }
                }
                try {
                    entry.webView.onResume()
                } catch (e: Throwable) {
                    Log.w(TAG, "[$surfaceId] webView.onResume failed", e)
                }
            }
        }
    }

    @JvmStatic
    fun onActivityDestroy() {
        val ids = webViews.keys.toList()
        for (id in ids) {
            releaseSurface(id)
        }
        val videoIds = videoPlayers.keys.toList()
        for (id in videoIds) {
            stopVideo(id)
        }
        val pdfIds = pdfRenderers.keys.toList()
        for (id in pdfIds) {
            closePdf(id)
        }
        activityRef = null
        Log.i(TAG, "onActivityDestroy completed")
    }

    @JvmStatic
    fun detachSurface(surfaceId: String) {
        val runnable = drawRunnables.remove(surfaceId)
        if (runnable != null) {
            mainHandler.removeCallbacks(runnable)
        }
        val entry = webViews.remove(surfaceId)
        if (entry != null) {
            mainHandler.post {
                try {
                    entry.webView.stopLoading()
                    entry.webView.onPause()
                    entry.webView.destroy()
                } catch (e: Exception) {
                }
                try {
                    entry.presentation?.dismiss()
                } catch (e: Exception) {
                }
                try {
                    entry.virtualDisplay?.release()
                } catch (e: Exception) {
                }
            }
        }
        surfaceStates.remove(surfaceId)
    }

    private fun jsonUrlEvent(url: String?): String {
        val safe = url?.replace("\"", "\\\"") ?: ""
        return "{\"type\":\"url_changed\",\"url\":\"$safe\"}"
    }

    private fun jsonPageEvent(type: String, url: String?, title: String?, description: String?): String {
        val o = JSONObject()
        o.put("type", type)
        if (url != null) o.put("url", url)
        if (!title.isNullOrEmpty()) o.put("title", title)
        if (!description.isNullOrEmpty()) o.put("description", description)
        return o.toString()
    }

    private fun flushPendingLoad(surfaceId: String, webView: WebView) {
        val pending = pendingLoads.remove(surfaceId) ?: return
        val (kind, payload) = pending
        try {
            if (kind == "url") {
                webView.loadUrl(payload)
            } else if (kind.startsWith("html:")) {
                val baseUrl = kind.removePrefix("html:")
                webView.loadDataWithBaseURL(baseUrl, payload, "text/html", "UTF-8", null)
            }
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun loadUrl(surfaceId: String, url: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    entry.webView.loadUrl(url)
                } catch (e: Exception) {
                }
            } else {
                pendingLoads[surfaceId] = Pair("url", url)
            }
        }
    }

    @JvmStatic
    fun loadHtml(surfaceId: String, html: String, baseUrl: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    entry.webView.loadDataWithBaseURL(baseUrl, html, "text/html", "UTF-8", null)
                } catch (e: Exception) {
                }
            } else {
                pendingLoads[surfaceId] = Pair("html:$baseUrl", html)
            }
        }
    }

    @JvmStatic
    fun goBack(surfaceId: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    if (entry.webView.canGoBack()) {
                        entry.webView.goBack()
                    }
                } catch (e: Exception) {
                }
            }
        }
    }

    @JvmStatic
    fun goForward(surfaceId: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    if (entry.webView.canGoForward()) {
                        entry.webView.goForward()
                    }
                } catch (e: Exception) {
                }
            }
        }
    }

    @JvmStatic
    fun reload(surfaceId: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    entry.webView.reload()
                } catch (e: Exception) {
                }
            }
        }
    }

    @JvmStatic
    fun evalJs(surfaceId: String, js: String) {
        mainHandler.post {
            val entry = webViews[surfaceId]
            if (entry != null) {
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT) {
                        entry.webView.evaluateJavascript(js, null)
                    } else {
                        entry.webView.loadUrl("javascript:$js")
                    }
                } catch (e: Exception) {
                }
            }
        }
    }

    private fun dispatchMotionEvent(
        wv: WebView,
        downTime: Long,
        eventTime: Long,
        action: Int,
        pxX: Float,
        pxY: Float,
        source: Int,
        toolType: Int,
        pressure: Float,
        isHover: Boolean
    ) {
        val props = arrayOf(MotionEvent.PointerProperties().apply {
            id = 0
            this.toolType = toolType
        })
        val coords = arrayOf(MotionEvent.PointerCoords().apply {
            x = pxX
            y = pxY
            this.pressure = pressure
            size = 1f
        })
        val event = MotionEvent.obtain(
            downTime,
            eventTime,
            action,
            1,
            props,
            coords,
            0,
            0,
            1f,
            1f,
            0,
            0,
            source,
            0
        )
        try {
            if (isHover) {
                wv.dispatchGenericMotionEvent(event)
            } else {
                wv.dispatchTouchEvent(event)
            }
        } finally {
            event.recycle()
        }
    }

    private fun dispatchScrollInternal(entry: WebViewEntry, normX: Float, normY: Float, hScroll: Float, vScroll: Float) {
        val wv = entry.webView
        val viewW = if (wv.width > 0) wv.width else entry.width
        val viewH = if (wv.height > 0) wv.height else entry.height
        val pxX = (normX.coerceIn(0f, 1f)) * viewW
        val pxY = (normY.coerceIn(0f, 1f)) * viewH
        val now = SystemClock.uptimeMillis()
        val props = arrayOf(MotionEvent.PointerProperties().apply {
            id = 0
            toolType = MotionEvent.TOOL_TYPE_MOUSE
        })
        val coords = arrayOf(MotionEvent.PointerCoords().apply {
            x = pxX
            y = pxY
            setAxisValue(MotionEvent.AXIS_HSCROLL, hScroll)
            setAxisValue(MotionEvent.AXIS_VSCROLL, vScroll)
        })
        val event = MotionEvent.obtain(
            now,
            now,
            MotionEvent.ACTION_SCROLL,
            1,
            props,
            coords,
            0,
            0,
            1f,
            1f,
            0,
            0,
            InputDevice.SOURCE_MOUSE,
            0
        )
        val handled = try {
            wv.dispatchGenericMotionEvent(event)
        } catch (e: Exception) {
            false
        } finally {
            event.recycle()
        }
        if (!handled) {
            try {
                val dx = (-hScroll * SCROLL_DELTA_PX).toInt()
                val dy = (-vScroll * SCROLL_DELTA_PX).toInt()
                wv.scrollBy(dx, dy)
            } catch (e: Exception) {
            }
        }
    }

    @JvmStatic
    fun dispatchScroll(surfaceId: String, normX: Float, normY: Float, hScroll: Float, vScroll: Float) {
        mainHandler.post {
            val entry = webViews[surfaceId] ?: return@post
            dispatchScrollInternal(entry, normX, normY, hScroll, vScroll)
        }
    }

    @JvmStatic
    fun dispatchPointer(surfaceId: String, normX: Float, normY: Float, action: Int) {
        mainHandler.post {
            val entry = webViews[surfaceId] ?: return@post
            val wv = entry.webView

            if (action == 3) {
                dispatchScrollInternal(entry, normX, normY, 0f, 1f)
                return@post
            }

            if (action == 4) {
                dispatchScrollInternal(entry, normX, normY, 0f, -1f)
                return@post
            }

            val viewW = if (wv.width > 0) wv.width else entry.width
            val viewH = if (wv.height > 0) wv.height else entry.height
            val pxX = (normX.coerceIn(0f, 1f)) * viewW
            val pxY = (normY.coerceIn(0f, 1f)) * viewH
            val now = SystemClock.uptimeMillis()

            try {
                when (action) {
                    0 -> { // ACTION_DOWN
                        if (entry.isHovered) {
                            dispatchMotionEvent(
                                wv, now, now, MotionEvent.ACTION_HOVER_EXIT,
                                entry.lastX, entry.lastY, InputDevice.SOURCE_MOUSE,
                                MotionEvent.TOOL_TYPE_MOUSE, 0f, true
                            )
                            entry.isHovered = false
                        }
                        wv.requestFocus()
                        entry.downTimeMs = now
                        entry.isPressed = true
                        entry.lastX = pxX
                        entry.lastY = pxY
                        dispatchMotionEvent(
                            wv, entry.downTimeMs, now, MotionEvent.ACTION_DOWN,
                            pxX, pxY, InputDevice.SOURCE_TOUCHSCREEN,
                            MotionEvent.TOOL_TYPE_FINGER, 1f, false
                        )
                    }
                    1 -> { // ACTION_UP
                        if (!entry.isPressed) return@post
                        val dt = if (entry.downTimeMs > 0L) entry.downTimeMs else now
                        entry.isPressed = false
                        entry.lastX = pxX
                        entry.lastY = pxY
                        dispatchMotionEvent(
                            wv, dt, now, MotionEvent.ACTION_UP,
                            pxX, pxY, InputDevice.SOURCE_TOUCHSCREEN,
                            MotionEvent.TOOL_TYPE_FINGER, 0f, false
                        )
                    }
                    2 -> { // ACTION_MOVE
                        if (!entry.isPressed) return@post
                        val dt = if (entry.downTimeMs > 0L) entry.downTimeMs else now
                        entry.lastX = pxX
                        entry.lastY = pxY
                        dispatchMotionEvent(
                            wv, dt, now, MotionEvent.ACTION_MOVE,
                            pxX, pxY, InputDevice.SOURCE_TOUCHSCREEN,
                            MotionEvent.TOOL_TYPE_FINGER, 1f, false
                        )
                    }
                    5 -> { // HOVER_MOVE (emits HOVER_ENTER first if needed)
                        if (entry.isPressed) return@post
                        entry.lastX = pxX
                        entry.lastY = pxY
                        if (!entry.isHovered) {
                            entry.isHovered = true
                            dispatchMotionEvent(
                                wv, now, now, MotionEvent.ACTION_HOVER_ENTER,
                                pxX, pxY, InputDevice.SOURCE_MOUSE,
                                MotionEvent.TOOL_TYPE_MOUSE, 0f, true
                            )
                        }
                        dispatchMotionEvent(
                            wv, now, now, MotionEvent.ACTION_HOVER_MOVE,
                            pxX, pxY, InputDevice.SOURCE_MOUSE,
                            MotionEvent.TOOL_TYPE_MOUSE, 0f, true
                        )
                    }
                    6 -> { // HOVER_EXIT
                        if (!entry.isHovered) return@post
                        entry.isHovered = false
                        dispatchMotionEvent(
                            wv, now, now, MotionEvent.ACTION_HOVER_EXIT,
                            entry.lastX, entry.lastY, InputDevice.SOURCE_MOUSE,
                            MotionEvent.TOOL_TYPE_MOUSE, 0f, true
                        )
                    }
                    7 -> { // ACTION_CANCEL
                        if (!entry.isPressed) return@post
                        val dt = if (entry.downTimeMs > 0L) entry.downTimeMs else now
                        entry.isPressed = false
                        dispatchMotionEvent(
                            wv, dt, now, MotionEvent.ACTION_CANCEL,
                            entry.lastX, entry.lastY, InputDevice.SOURCE_TOUCHSCREEN,
                            MotionEvent.TOOL_TYPE_FINGER, 0f, false
                        )
                    }
                    else -> return@post
                }
            } catch (e: Exception) {
                Log.w(TAG, "[$surfaceId] dispatchPointer($action) failed", e)
            }
        }
    }

    @JvmStatic
    fun pollWebEvent(surfaceId: String): String {
        val entry = webViews[surfaceId]
        if (entry == null) return ""
        return entry.eventQueue.poll() ?: ""
    }

    @JvmStatic
    fun webViewState(surfaceId: String): String {
        return surfaceStates[surfaceId] ?: "none"
    }

    @JvmStatic
    fun getLastError(surfaceId: String): String {
        return surfaceErrors[surfaceId] ?: ""
    }

    @JvmStatic
    fun playVideo(surfaceId: String, surface: Surface, urlOrPath: String): Boolean {
        try {
            val mp = MediaPlayer()
            mp.setSurface(surface)
            mp.setDataSource(urlOrPath)
            mp.isLooping = true
            mp.setVolume(1.0f, 1.0f)
            mp.setOnPreparedListener { player ->
                try {
                    player.start()
                } catch (e: Exception) {
                }
            }
            mp.prepareAsync()

            val entry = VideoEntry(mp, surfaceId)
            videoPlayers[surfaceId] = entry
            return true
        } catch (e: Exception) {
            return false
        }
    }

    @JvmStatic
    fun pauseVideo(surfaceId: String) {
        val entry = videoPlayers[surfaceId] ?: return
        try {
            if (entry.player.isPlaying) {
                entry.player.pause()
            }
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun resumeVideo(surfaceId: String) {
        val entry = videoPlayers[surfaceId] ?: return
        try {
            if (!entry.player.isPlaying) {
                entry.player.start()
            }
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun seekVideoMs(surfaceId: String, posMs: Int) {
        val entry = videoPlayers[surfaceId] ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                entry.player.seekTo(posMs.toLong(), MediaPlayer.SEEK_CLOSEST)
            } else {
                entry.player.seekTo(posMs)
            }
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun stopVideo(surfaceId: String) {
        val entry = videoPlayers.remove(surfaceId) ?: return
        try {
            entry.player.stop()
            entry.player.release()
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun openPdf(pdfId: String, filePath: String): Int {
        try {
            val file = File(filePath)
            if (!file.exists() || !file.canRead()) return -1

            val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
            val renderer = PdfRenderer(pfd)
            val pageCount = renderer.pageCount

            pdfRenderers[pdfId] = PdfEntry(renderer, pfd, pageCount)
            return pageCount
        } catch (e: Exception) {
            return -1
        }
    }

    @JvmStatic
    fun renderPdfPagePng(pdfId: String, pageIndex: Int, targetWidth: Int): ByteArray {
        val entry = pdfRenderers[pdfId] ?: return ByteArray(0)
        try {
            if (pageIndex < 0 || pageIndex >= entry.pageCount) return ByteArray(0)

            val page = entry.renderer.openPage(pageIndex)
            val pageWidth = page.width
            val pageHeight = page.height

            val scale: Float = targetWidth.toFloat() / pageWidth.toFloat()
            val outWidth = targetWidth
            val outHeight = (pageHeight * scale).toInt().coerceAtLeast(1)

            val bitmap = Bitmap.createBitmap(outWidth, outHeight, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)

            val canvas = Canvas(bitmap)
            val dest = Rect(0, 0, outWidth, outHeight)
            page.render(bitmap, dest, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            page.close()

            val baos = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, baos)
            bitmap.recycle()

            return baos.toByteArray()
        } catch (e: Exception) {
            return ByteArray(0)
        }
    }

    @JvmStatic
    fun closePdf(pdfId: String) {
        val entry = pdfRenderers.remove(pdfId) ?: return
        try {
            entry.renderer.close()
            entry.fileDescriptor.close()
        } catch (e: Exception) {
        }
    }

    // ------------------------------------------------------------------
    // On-device Speech-to-Text (optional Sherpa-ONNX Parakeet TDT 0.6B v3)
    // ------------------------------------------------------------------
    // Uses reflection only, so compilation never requires the optional sherpa-onnx
    // AAR: when it is absent, `isOnDeviceSttAvailable()` returns false and
    // `transcribePcm16()` returns "" (the Godot SttClient then falls back to LAN/cloud).
    // Model files are expected in:
    //   /storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models/parakeet-v3/
    //   (encoder.int8.onnx, decoder.int8.onnx, joiner.int8.onnx, tokens.txt)

    private const val PARAKEET_MODEL_SUBDIR: String = "models/parakeet-v3"
    private const val PARAKEET_FALLBACK_MODEL_DIR: String =
        "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models/parakeet-v3"
    private const val SHERPA_OFFLINE_RECOGNIZER_CLASS: String =
        "com.k2fsa.sherpa.onnx.OfflineRecognizer"

    private val sttLock = Any()
    private var offlineRecognizer: Any? = null
    private var offlineRecognizerModelDir: String = ""

    @JvmStatic
    fun getOnDeviceSttModelDir(): String {
        return try {
            val external = getContext()?.getExternalFilesDir(null)
            if (external != null) {
                File(external, PARAKEET_MODEL_SUBDIR).absolutePath
            } else {
                PARAKEET_FALLBACK_MODEL_DIR
            }
        } catch (e: Exception) {
            PARAKEET_FALLBACK_MODEL_DIR
        }
    }

    private fun findSherpaModelFile(dir: File, baseName: String): File? {
        val candidates = listOf("$baseName.int8.onnx", "$baseName.onnx")
        for (name in candidates) {
            val f = File(dir, name)
            if (f.isFile && f.length() > 0L) return f
        }
        return null
    }

    private fun resolveParakeetFiles(dir: File): Map<String, File>? {
        if (!dir.isDirectory) return null
        val tokens = File(dir, "tokens.txt")
        if (!tokens.isFile || tokens.length() <= 0L) return null
        val encoder = findSherpaModelFile(dir, "encoder") ?: return null
        val decoder = findSherpaModelFile(dir, "decoder") ?: return null
        val joiner = findSherpaModelFile(dir, "joiner") ?: return null
        return mapOf(
            "encoder" to encoder,
            "decoder" to decoder,
            "joiner" to joiner,
            "tokens" to tokens
        )
    }

    @JvmStatic
    fun isOnDeviceSttAvailable(): Boolean {
        return try {
            val files = resolveParakeetFiles(File(getOnDeviceSttModelDir()))
            if (files == null) return false
            Class.forName(SHERPA_OFFLINE_RECOGNIZER_CLASS)
            true
        } catch (e: Throwable) {
            false
        }
    }

    private fun findMethodNamed(target: Any, name: String, argCount: Int? = null): java.lang.reflect.Method? {
        val methods = try {
            target.javaClass.methods.filter { it.name == name }
        } catch (e: Throwable) {
            return null
        }
        if (methods.isEmpty()) return null
        if (argCount != null) {
            val exact = methods.firstOrNull { it.parameterTypes.size == argCount }
            if (exact != null) return exact
        }
        return methods.minByOrNull { it.parameterTypes.size }
    }

    private fun defaultArgFor(type: Class<*>): Any? {
        return when (type) {
            java.lang.Boolean.TYPE -> false
            java.lang.Byte.TYPE -> 0.toByte()
            java.lang.Short.TYPE -> 0.toShort()
            java.lang.Integer.TYPE -> 0
            java.lang.Long.TYPE -> 0L
            java.lang.Float.TYPE -> 0f
            java.lang.Double.TYPE -> 0.0
            java.lang.Character.TYPE -> '\u0000'
            else -> null
        }
    }

    private fun invokeWithDefaults(target: Any, method: java.lang.reflect.Method, args: Array<Any?>): Any? {
        val types = method.parameterTypes
        val fullArgs = arrayOfNulls<Any>(types.size)
        for (i in types.indices) {
            val provided: Any? = if (i < args.size) args[i] else null
            fullArgs[i] = provided ?: defaultArgFor(types[i])
        }
        method.isAccessible = true
        return method.invoke(target, *fullArgs)
    }

    private fun setOptionalProperty(target: Any, setterName: String, fieldName: String, value: Any?) {
        try {
            val method = target.javaClass.methods.firstOrNull { m ->
                m.name == setterName && m.parameterTypes.size == 1
            }
            if (method != null) {
                val pType = method.parameterTypes[0]
                val compatible = value == null ||
                    pType.isInstance(value) ||
                    (pType == java.lang.Integer.TYPE && value is Int) ||
                    (pType == java.lang.Float.TYPE && value is Float) ||
                    (pType == java.lang.Boolean.TYPE && value is Boolean)
                if (compatible) {
                    method.isAccessible = true
                    method.invoke(target, value)
                    return
                }
            }
        } catch (e: Throwable) {
        }
        try {
            val field = target.javaClass.getDeclaredField(fieldName)
            field.isAccessible = true
            field.set(target, value)
        } catch (e: Throwable) {
        }
    }

    private fun buildOfflineRecognizerConfig(files: Map<String, File>): Any? {
        val transducerCls = Class.forName("com.k2fsa.sherpa.onnx.OfflineTransducerModelConfig")
        val transducer = transducerCls.getDeclaredConstructor().newInstance()
        setOptionalProperty(transducer, "setEncoderFilename", "encoderFilename", files["encoder"]!!.absolutePath)
        setOptionalProperty(transducer, "setDecoderFilename", "decoderFilename", files["decoder"]!!.absolutePath)
        setOptionalProperty(transducer, "setJoinerFilename", "joinerFilename", files["joiner"]!!.absolutePath)

        val modelCfgCls = Class.forName("com.k2fsa.sherpa.onnx.OfflineModelConfig")
        val modelCfg = modelCfgCls.getDeclaredConstructor().newInstance()
        setOptionalProperty(modelCfg, "setTransducer", "transducer", transducer)
        setOptionalProperty(modelCfg, "setTokens", "tokens", files["tokens"]!!.absolutePath)
        setOptionalProperty(modelCfg, "setNumThreads", "numThreads", 2)
        setOptionalProperty(modelCfg, "setProvider", "provider", "cpu")
        setOptionalProperty(modelCfg, "setDebug", "debug", false)

        val recCfgCls = Class.forName("com.k2fsa.sherpa.onnx.OfflineRecognizerConfig")
        val recCfg = recCfgCls.getDeclaredConstructor().newInstance()
        setOptionalProperty(recCfg, "setModelConfig", "modelConfig", modelCfg)
        setOptionalProperty(recCfg, "setDecodingMethod", "decodingMethod", "greedy_search")
        return recCfg
    }

    private fun createOfflineRecognizer(recCfg: Any): Any? {
        val cls = Class.forName(SHERPA_OFFLINE_RECOGNIZER_CLASS)
        val cfgCls = recCfg.javaClass
        val ctors = try {
            cls.constructors.sortedBy { it.parameterTypes.size }
        } catch (e: Throwable) {
            return null
        }
        for (ctor in ctors) {
            try {
                val types = ctor.parameterTypes
                if (types.isEmpty() || !types[0].isAssignableFrom(cfgCls)) continue
                if (types.any { it.name.endsWith("DefaultConstructorMarker") }) continue
                val args = arrayOfNulls<Any>(types.size)
                args[0] = recCfg
                for (i in 1 until types.size) {
                    args[i] = defaultArgFor(types[i])
                }
                ctor.isAccessible = true
                return ctor.newInstance(*args)
            } catch (e: Throwable) {
                // Try the next constructor overload.
            }
        }
        return null
    }

    private fun ensureOfflineRecognizer(files: Map<String, File>, modelDir: String): Any? {
        val existing = offlineRecognizer
        if (existing != null && offlineRecognizerModelDir == modelDir) return existing
        try {
            val recCfg = buildOfflineRecognizerConfig(files) ?: return null
            val created = createOfflineRecognizer(recCfg) ?: return null
            offlineRecognizer = created
            offlineRecognizerModelDir = modelDir
            return created
        } catch (e: Throwable) {
            return null
        }
    }

    private fun extractRecognizerText(result: Any): String {
        try {
            val getText = findMethodNamed(result, "getText", 0)
            if (getText != null) {
                val v = invokeWithDefaults(result, getText, emptyArray())
                if (v is String) return v.trim()
            }
        } catch (e: Throwable) {
        }
        try {
            val field = result.javaClass.getDeclaredField("text")
            field.isAccessible = true
            val v = field.get(result)
            if (v is String) return v.trim()
        } catch (e: Throwable) {
        }
        return ""
    }

    @JvmStatic
    fun transcribePcm16(pcmBytes: ByteArray, sampleRate: Int): String {
        if (pcmBytes.isEmpty()) return ""
        val rate = if (sampleRate > 0) sampleRate else 16000
        synchronized(sttLock) {
            try {
                val modelDir = getOnDeviceSttModelDir()
                val files = resolveParakeetFiles(File(modelDir)) ?: return ""
                val recognizer = ensureOfflineRecognizer(files, modelDir) ?: return ""
                val sampleCount = pcmBytes.size / 2
                if (sampleCount <= 0) return ""
                val samples = FloatArray(sampleCount)
                for (i in 0 until sampleCount) {
                    val lo = pcmBytes[i * 2].toInt() and 0xFF
                    val hi = pcmBytes[i * 2 + 1].toInt()
                    val s = (hi shl 8) or lo
                    samples[i] = s.toShort().toFloat() / 32768.0f
                }
                val createStream = findMethodNamed(recognizer, "createStream", 0) ?: return ""
                val stream = invokeWithDefaults(recognizer, createStream, emptyArray()) ?: return ""
                try {
                    val accept = findMethodNamed(stream, "acceptWaveform", 2) ?: return ""
                    invokeWithDefaults(stream, accept, arrayOf(samples, rate))
                    val decode = findMethodNamed(recognizer, "decode", 1) ?: return ""
                    invokeWithDefaults(recognizer, decode, arrayOf(stream))
                    val getResult = findMethodNamed(recognizer, "getResult", 1) ?: return ""
                    val result = invokeWithDefaults(recognizer, getResult, arrayOf(stream)) ?: return ""
                    return extractRecognizerText(result)
                } finally {
                    try {
                        val releaseStream = findMethodNamed(stream, "release", 0)
                        if (releaseStream != null) invokeWithDefaults(stream, releaseStream, emptyArray())
                    } catch (e: Throwable) {
                    }
                }
            } catch (e: Throwable) {
                return ""
            }
        }
        return ""
    }

    // ------------------------------------------------------------------
    // Text / key injection for Android WebViews (dictation & typing)
    // ------------------------------------------------------------------

    private fun resolveWebViewEntry(surfaceId: Int): WebViewEntry? {
        val direct = webViews[surfaceId.toString()]
        if (direct != null) return direct
        return webViews.values.firstOrNull {
            it.surfaceId == "panel_$surfaceId" ||
                it.surfaceId.endsWith("_$surfaceId") ||
                it.surfaceId.endsWith(":$surfaceId")
        }
    }

    private fun injectTextIntoEntry(entry: WebViewEntry, text: String) {
        try {
            val quoted = JSONObject.quote(text)
            val js = """
                (function(t){
                  var el = document.activeElement;
                  var editable = function(n){ return n && (n.tagName === 'INPUT' || n.tagName === 'TEXTAREA' || n.isContentEditable); };
                  if (!editable(el)) { el = document.querySelector('input, textarea, [contenteditable="true"]'); }
                  if (!el) { return; }
                  try { el.focus(); } catch (e) {}
                  if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') {
                    var start = (typeof el.selectionStart === 'number') ? el.selectionStart : el.value.length;
                    var end = (typeof el.selectionEnd === 'number') ? el.selectionEnd : el.value.length;
                    el.value = el.value.substring(0, start) + t + el.value.substring(end);
                    var pos = start + t.length;
                    try { el.setSelectionRange(pos, pos); } catch (e) {}
                    el.dispatchEvent(new Event('input', { bubbles: true }));
                    el.dispatchEvent(new Event('change', { bubbles: true }));
                  } else if (el.isContentEditable) {
                    document.execCommand('insertText', false, t);
                  }
                })($quoted);
            """.trimIndent()
            entry.webView.evaluateJavascript(js, null)
        } catch (e: Exception) {
        }
    }

    private fun injectKeyIntoEntry(entry: WebViewEntry, keyCode: Int) {
        try {
            val keySpec = when (keyCode) {
                KeyEvent.KEYCODE_DEL -> "Backspace" to 8
                KeyEvent.KEYCODE_FORWARD_DEL -> "Delete" to 46
                KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> "Enter" to 13
                KeyEvent.KEYCODE_TAB -> "Tab" to 9
                KeyEvent.KEYCODE_ESCAPE -> "Escape" to 27
                KeyEvent.KEYCODE_DPAD_LEFT -> "ArrowLeft" to 37
                KeyEvent.KEYCODE_DPAD_UP -> "ArrowUp" to 38
                KeyEvent.KEYCODE_DPAD_RIGHT -> "ArrowRight" to 39
                KeyEvent.KEYCODE_DPAD_DOWN -> "ArrowDown" to 40
                KeyEvent.KEYCODE_MOVE_HOME -> "Home" to 36
                KeyEvent.KEYCODE_MOVE_END -> "End" to 35
                else -> KeyEvent.keyCodeToString(keyCode).removePrefix("KEYCODE_").lowercase() to 0
            }
            val keyName: String = keySpec.first
            val jsCode: Int = keySpec.second
            val js = """
                (function(key, code){
                  var el = document.activeElement;
                  var editable = function(n){ return n && (n.tagName === 'INPUT' || n.tagName === 'TEXTAREA' || n.isContentEditable); };
                  if (!editable(el)) { el = document.querySelector('input, textarea, [contenteditable="true"]'); }
                  if (!el) { return; }
                  if (key === 'Backspace' || key === 'Delete') {
                    if (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA') {
                      var start = (typeof el.selectionStart === 'number') ? el.selectionStart : el.value.length;
                      var end = (typeof el.selectionEnd === 'number') ? el.selectionEnd : el.value.length;
                      if (start === end) {
                        if (key === 'Backspace' && start > 0) { start = start - 1; }
                        else if (key === 'Delete' && end < el.value.length) { end = end + 1; }
                        else { start = -1; }
                      }
                      if (start >= 0) {
                        el.value = el.value.substring(0, start) + el.value.substring(end);
                        try { el.setSelectionRange(start, start); } catch (e) {}
                        el.dispatchEvent(new Event('input', { bubbles: true }));
                      }
                    } else if (el.isContentEditable) {
                      document.execCommand(key === 'Backspace' ? 'delete' : 'forwardDelete', false, null);
                    }
                    return;
                  }
                  if (key === 'Enter' && el.tagName === 'TEXTAREA') {
                    var s = (typeof el.selectionStart === 'number') ? el.selectionStart : el.value.length;
                    var e = (typeof el.selectionEnd === 'number') ? el.selectionEnd : el.value.length;
                    el.value = el.value.substring(0, s) + '\n' + el.value.substring(e);
                    try { el.setSelectionRange(s + 1, s + 1); } catch (err) {}
                    el.dispatchEvent(new Event('input', { bubbles: true }));
                  }
                  var down = new KeyboardEvent('keydown', { key: key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true });
                  el.dispatchEvent(down);
                  el.dispatchEvent(new KeyboardEvent('keypress', { key: key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true }));
                  el.dispatchEvent(new KeyboardEvent('keyup', { key: key, code: key, keyCode: code, which: code, bubbles: true, cancelable: true }));
                  if (key === 'Enter' && el.form) { try { if (el.form.requestSubmit) { el.form.requestSubmit(); } else { el.form.submit(); } } catch (err) {} }
                })(${JSONObject.quote(keyName)}, $jsCode);
            """.trimIndent()
            entry.webView.evaluateJavascript(js, null)
        } catch (e: Exception) {
        }
    }

    @JvmStatic
    fun dispatchTextInputById(surfaceId: String, text: String) {
        if (text.isEmpty()) return
        mainHandler.post {
            val entry = webViews[surfaceId] ?: return@post
            injectTextIntoEntry(entry, text)
        }
    }

    @JvmStatic
    fun dispatchKeyEventById(surfaceId: String, keyCode: Int) {
        mainHandler.post {
            val entry = webViews[surfaceId] ?: return@post
            injectKeyIntoEntry(entry, keyCode)
        }
    }

    @JvmStatic
    fun dispatchTextInput(surfaceId: Int, text: String) {
        if (text.isEmpty()) return
        mainHandler.post {
            val entry = resolveWebViewEntry(surfaceId) ?: return@post
            injectTextIntoEntry(entry, text)
        }
    }

    @JvmStatic
    fun dispatchKeyEvent(surfaceId: Int, keyCode: Int) {
        mainHandler.post {
            val entry = resolveWebViewEntry(surfaceId) ?: return@post
            injectKeyIntoEntry(entry, keyCode)
        }
    }

    @JvmStatic
    fun releaseSurface(surfaceId: String) {
        val drawRunnable = drawRunnables.remove(surfaceId)
        if (drawRunnable != null) {
            mainHandler.removeCallbacks(drawRunnable)
        }

        val webEntry = webViews.remove(surfaceId)
        if (webEntry != null) {
            mainHandler.post {
                try {
                    webEntry.webView.stopLoading()
                    webEntry.webView.onPause()
                    webEntry.webView.destroy()
                } catch (e: Exception) {
                }
                try {
                    webEntry.presentation?.dismiss()
                } catch (e: Exception) {
                }
                try {
                    webEntry.virtualDisplay?.release()
                } catch (e: Exception) {
                }
            }
        }

        val videoEntry = videoPlayers.remove(surfaceId)
        if (videoEntry != null) {
            try {
                videoEntry.player.stop()
                videoEntry.player.release()
            } catch (e: Exception) {
            }
        }

        val pdfEntry = pdfRenderers.remove(surfaceId)
        if (pdfEntry != null) {
            try {
                pdfEntry.renderer.close()
                pdfEntry.fileDescriptor.close()
            } catch (e: Exception) {
            }
        }

        surfaceStates.remove(surfaceId)
        surfaceErrors.remove(surfaceId)
        pendingLoads.remove(surfaceId)
    }
}
