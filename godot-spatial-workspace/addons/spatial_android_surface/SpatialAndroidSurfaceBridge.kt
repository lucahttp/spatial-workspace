package com.godot.game

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.view.MotionEvent
import android.view.Surface
import android.view.View.MeasureSpec
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.PermissionRequest
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentLinkedQueue

object SpatialAndroidSurfaceBridge {
    private var appContextRef: Context? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val webViews = ConcurrentHashMap<String, WebViewEntry>()
    private val videoPlayers = ConcurrentHashMap<String, VideoEntry>()
    private val pdfRenderers = ConcurrentHashMap<String, PdfEntry>()
    private val drawRunnables = ConcurrentHashMap<String, Runnable>()
    private val surfaceStates = ConcurrentHashMap<String, String>()

    private const val DRAW_INTERVAL_MS: Long = 33L
    private const val SCROLL_DELTA_PX: Int = 140

    @JvmStatic
    fun isAvailable(): Boolean = true

    @JvmStatic
    fun setAppContext(ctx: Context) {
        appContextRef = ctx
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
        val flipY: Boolean,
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

    @JvmStatic
    @SuppressLint("SetJavaScriptEnabled", "JavascriptInterface", "WebViewApiAvailability")
    fun attachWebView(surfaceId: String, surface: Surface, width: Int, height: Int, flipY: Boolean): Boolean {
        val ctx = getContext() ?: return false
        if (!surface.isValid) return false

        surfaceStates[surfaceId] = "pending"

        mainHandler.post {
            try {
                val webView = WebView(ctx)
                val entry = WebViewEntry(webView, surfaceId, flipY)

                webView.webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(view: WebView?, request: WebResourceRequest?): Boolean {
                        return false
                    }
                    override fun onPageStarted(view: WebView?, url: String?, favicon: Bitmap?) {
                        entry.eventQueue.offer(jsonUrlEvent(url))
                    }
                }

                webView.webChromeClient = object : WebChromeClient() {
                    override fun onPermissionRequest(request: PermissionRequest?) {
                        request?.grant(request.resources)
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
                settings.allowFileAccess = true
                settings.allowContentAccess = true
                settings.allowFileAccessFromFileURLs = true
                settings.allowUniversalAccessFromFileURLs = true
                settings.cacheMode = WebSettings.LOAD_DEFAULT

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    settings.forceDark = WebSettings.FORCE_DARK_OFF
                }

                CookieManager.getInstance().setAcceptCookie(true)
                CookieManager.getInstance().setAcceptThirdPartyCookies(webView, true)

                webView.addJavascriptInterface(object {
                    @JavascriptInterface
                    fun postEvent(jsonStr: String) {
                        entry.eventQueue.offer(jsonStr)
                    }
                }, "SpatialBridge")

                val ws = MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY)
                val hs = MeasureSpec.makeMeasureSpec(height, MeasureSpec.EXACTLY)
                webView.measure(ws, hs)
                webView.layout(0, 0, width, height)

                webViews[surfaceId] = entry

                val drawRunnable = object : Runnable {
                    override fun run() {
                        val currentEntry = webViews[surfaceId]
                        if (currentEntry == null) return
                        val wv = currentEntry.webView

                        if (!surface.isValid) return

                        try {
                            var canvas: Canvas? = null
                            try {
                                canvas = surface.lockHardwareCanvas()
                            } catch (e: Exception) {
                                try {
                                    canvas = surface.lockCanvas(null)
                                } catch (e2: Exception) {
                                }
                            }

                            if (canvas != null) {
                                try {
                                    canvas.save()
                                    if (currentEntry.flipY) {
                                        canvas.translate(0f, canvas.height.toFloat())
                                        canvas.scale(1f, -1f)
                                    }
                                    wv.draw(canvas)
                                } finally {
                                    canvas.restore()
                                }

                                try {
                                    surface.unlockCanvasAndPost(canvas)
                                } catch (e: Exception) {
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

                surfaceStates[surfaceId] = "ready"
            } catch (e: Exception) {
                surfaceStates[surfaceId] = "failed"
            }
        }

        return true
    }

    private fun jsonUrlEvent(url: String?): String {
        val safe = url?.replace("\"", "\\\"") ?: ""
        return "{\"type\":\"url_changed\",\"url\":\"$safe\"}"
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

    @JvmStatic
    fun dispatchPointer(surfaceId: String, normX: Float, normY: Float, action: Int) {
        mainHandler.post {
            val entry = webViews[surfaceId] ?: return@post
            val wv = entry.webView

            if (action == 3) {
                try {
                    wv.scrollBy(0, -SCROLL_DELTA_PX)
                } catch (e: Exception) {
                }
                return@post
            }

            if (action == 4) {
                try {
                    wv.scrollBy(0, SCROLL_DELTA_PX)
                } catch (e: Exception) {
                }
                return@post
            }

            val pxX = normX * wv.width
            val pxY = normY * wv.height

            val motionAction = when (action) {
                0 -> MotionEvent.ACTION_DOWN
                1 -> MotionEvent.ACTION_UP
                2 -> MotionEvent.ACTION_MOVE
                else -> return@post
            }

            try {
                val now = SystemClock.uptimeMillis()
                val event = MotionEvent.obtain(now, now, motionAction, pxX, pxY, 0)
                wv.dispatchTouchEvent(event)
                event.recycle()
            } catch (e: Exception) {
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
                    webEntry.webView.destroy()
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
    }
}
