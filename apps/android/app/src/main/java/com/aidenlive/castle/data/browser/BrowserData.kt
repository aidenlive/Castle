package com.aidenlive.castle.data.browser

import android.content.Context
import android.webkit.CookieManager
import android.webkit.WebStorage
import android.webkit.WebView
import android.webkit.WebViewDatabase
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.resume

/**
 * Find video's web data (ADR 0011): the app's own WebView store, never the person's browser.
 * Settings → "Clear browser data" removes cookies, site storage, cache and saved logins.
 */
class BrowserData(private val context: Context) {
    suspend fun clear() = withContext(Dispatchers.Main) {
        val cookies = CookieManager.getInstance()
        suspendCancellableCoroutine { cont -> cookies.removeAllCookies { cont.resume(Unit) } }
        cookies.flush()
        WebStorage.getInstance().deleteAllData()
        @Suppress("DEPRECATION")
        WebViewDatabase.getInstance(context).clearHttpAuthUsernamePassword()
        WebViewDatabase.getInstance(context).clearFormData()
        // The HTTP cache is shared by every WebView in the app; any instance clears it.
        WebView(context).apply {
            clearCache(true)
            destroy()
        }
    }
}
