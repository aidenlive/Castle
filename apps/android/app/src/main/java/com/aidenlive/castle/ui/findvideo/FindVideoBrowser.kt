package com.aidenlive.castle.ui.findvideo

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.webkit.CookieManager
import android.webkit.JavascriptInterface
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient

/**
 * The Find video WebView (ADR 0011 step 3). It observes, never alters: every request is
 * reported to [FindVideoViewModel.onRequest] and then loaded normally (null response), and
 * an injected script reports media element sources, MediaSource use and EME requests.
 *
 * Web data lives in the app's own WebView store (cookies, storage), cleared from Settings.
 */
object FindVideoBrowser {
    private const val BRIDGE = "CastleFind"

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    fun create(context: Context, vm: FindVideoViewModel, onBackStack: (Boolean) -> Unit): WebView {
        val web = WebView(context)
        web.settings.javaScriptEnabled = true
        web.settings.domStorageEnabled = true
        web.settings.mediaPlaybackRequiresUserGesture = true
        web.settings.allowFileAccess = false
        web.settings.allowContentAccess = false
        val cookies = CookieManager.getInstance()
        cookies.setAcceptCookie(true)
        cookies.setAcceptThirdPartyCookies(web, true)

        val ua = web.settings.userAgentString
        vm.attach(object : BrowserInfo {
            override val userAgent: String? = ua
            override fun cookiesFor(url: String): String? = CookieManager.getInstance().getCookie(url)
        })
        web.addJavascriptInterface(Bridge(vm), BRIDGE)

        web.webViewClient = object : WebViewClient() {
            override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
                val scheme = request.url.scheme
                if (scheme == "http" || scheme == "https") {
                    vm.onRequest(request.url.toString(), request.method, request.requestHeaders.orEmpty())
                }
                return null // load as usual
            }

            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                // Stay on the web: no intent:, market: or app links from inside Find video.
                val scheme = request.url.scheme
                return scheme != "http" && scheme != "https"
            }

            override fun onPageStarted(view: WebView, url: String?, favicon: Bitmap?) {
                if (url != null) vm.onPageStarted(url)
                view.evaluateJavascript(SCRIPT, null)
            }

            override fun onPageFinished(view: WebView, url: String?) {
                view.evaluateJavascript(SCRIPT, null)
            }

            override fun doUpdateVisitedHistory(view: WebView, url: String?, isReload: Boolean) {
                onBackStack(view.canGoBack())
            }
        }
        web.webChromeClient = object : WebChromeClient() {
            override fun onProgressChanged(view: WebView, newProgress: Int) {
                // The script must be in place before the page's player asks for DRM; inject early and often (it is idempotent).
                if (newProgress in 10..90) view.evaluateJavascript(SCRIPT, null)
            }

            override fun onReceivedTitle(view: WebView, title: String?) {
                vm.onTitle(title)
            }
        }
        return web
    }

    /** Called from the page on the WebView's JavaBridge thread. Inputs are untrusted strings. */
    private class Bridge(private val vm: FindVideoViewModel) {
        @JavascriptInterface
        fun media(src: String?, tag: String?) {
            if (src.isNullOrBlank()) return
            vm.onMediaElement(src.trim(), audio = tag.equals("audio", ignoreCase = true))
        }

        @JavascriptInterface
        fun mse() = vm.onMse()

        @JavascriptInterface
        fun eme(@Suppress("UNUSED_PARAMETER") keySystem: String?) = vm.onEme()
    }

    /**
     * Reports `<video>`/`<audio>` `currentSrc`, `src` and `<source>` URLs when they load or
     * play, notes MediaSource object URLs (MSE), and wraps `requestMediaKeySystemAccess`
     * (EME) to mark the page as DRM. Idempotent: a second injection only rescans.
     */
    private val SCRIPT = """
        (function () {
          var B = window.$BRIDGE;
          if (!B) return;
          if (window.__castleFind) { window.__castleFind.scan(); return; }
          var seen = {};
          function send(s, tag) {
            if (!s || typeof s !== 'string') return;
            var k = tag + '|' + s;
            if (seen[k]) return;
            seen[k] = 1;
            try { if (s.indexOf('blob:') === 0) { B.mse(); } else { B.media(s, tag); } } catch (e) {}
          }
          function report(el) {
            try {
              var tag = (el.tagName || '').toLowerCase();
              if (tag !== 'video' && tag !== 'audio') return;
              send(el.currentSrc, tag);
              send(el.src, tag);
              var list = el.querySelectorAll('source');
              for (var i = 0; i < list.length; i++) send(list[i].src, tag);
            } catch (e) {}
          }
          function scan() {
            try {
              var els = document.querySelectorAll('video,audio');
              for (var i = 0; i < els.length; i++) report(els[i]);
            } catch (e) {}
          }
          ['play', 'playing', 'loadedmetadata', 'loadstart'].forEach(function (ev) {
            document.addEventListener(ev, function (e) { report(e.target); }, true);
          });
          try {
            var nav = window.navigator;
            if (nav.requestMediaKeySystemAccess) {
              var orig = nav.requestMediaKeySystemAccess;
              nav.requestMediaKeySystemAccess = function (ks, cfg) {
                try { B.eme(String(ks)); } catch (e) {}
                return orig.apply(nav, arguments);
              };
            }
          } catch (e) {}
          try {
            if (window.MediaSource && window.URL && URL.createObjectURL) {
              var create = URL.createObjectURL;
              URL.createObjectURL = function (o) {
                try { if (o instanceof window.MediaSource) B.mse(); } catch (e) {}
                return create.apply(URL, arguments);
              };
            }
          } catch (e) {}
          window.__castleFind = { scan: scan };
          scan();
          setInterval(scan, 2000);
        })();
    """.trimIndent()
}
