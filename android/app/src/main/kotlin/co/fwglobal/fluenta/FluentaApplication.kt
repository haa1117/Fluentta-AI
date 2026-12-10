package co.fwglobal.fluenta

import android.app.Application
import android.content.Context
import android.util.Log
import java.lang.reflect.Field
import java.lang.reflect.Modifier

/**
 * Android 8 WebView crashes while copying an HTTP error into
 * [android.webkit.WebResourceResponse] when the reason phrase is empty, which
 * HTTP/2 allows. The copy only happens because
 * [androidx.webkit.WebViewClientCompat] advertises `RECEIVE_HTTP_ERROR`, which
 * Unity Ads (AdMost mediation) opts into. Drop the feature before any provider
 * creates a WebView.
 */
class FluentaApplication : Application() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        dropHttpErrorWebViewFeature()
    }

    private fun dropHttpErrorWebViewFeature() {
        try {
            val clazz = Class.forName("androidx.webkit.WebViewClientCompat")
            val field = clazz.getDeclaredField("sSupportedFeatures")
            field.isAccessible = true
            clearFinal(field)
            val current = field.get(null) as? Array<*> ?: return
            val filtered = current.mapNotNull { it as? String }
                .filter { it != "RECEIVE_HTTP_ERROR" }
                .toTypedArray()
            field.set(null, filtered)
        } catch (e: Exception) {
            Log.w("WebViewReasonPhrase", "Could not disable RECEIVE_HTTP_ERROR", e)
        }
    }

    private fun clearFinal(field: Field) {
        val flags = Field::class.java.getDeclaredField("accessFlags")
        flags.isAccessible = true
        flags.setInt(field, field.modifiers and Modifier.FINAL.inv())
    }
}
