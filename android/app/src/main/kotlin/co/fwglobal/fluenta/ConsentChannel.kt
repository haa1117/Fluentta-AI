package co.fwglobal.fluenta

import android.app.Activity
import android.content.Context
import com.google.android.ump.ConsentInformation
import com.google.android.ump.ConsentRequestParameters
import com.google.android.ump.UserMessagingPlatform
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Google UMP (ad consent) for lib/core/consent/consent_service.dart. */
object ConsentChannel {
    fun register(activity: Activity, messenger: BinaryMessenger) {
        val info = UserMessagingPlatform.getConsentInformation(activity)
        MethodChannel(messenger, "fluenta/consent").setMethodCallHandler { call, result ->
            when (call.method) {
                "gatherConsent" -> info.requestConsentInfoUpdate(
                    activity,
                    ConsentRequestParameters.Builder().build(),
                    {
                        UserMessagingPlatform.loadAndShowConsentFormIfRequired(activity) {
                            result.success(it?.message)
                        }
                    },
                    { result.success(it.message) },
                )
                "state" -> result.success(state(activity, info))
                "showPrivacyOptions" ->
                    UserMessagingPlatform.showPrivacyOptionsForm(activity) {
                        result.success(null)
                    }
                else -> result.notImplemented()
            }
        }
    }

    private fun state(context: Context, info: ConsentInformation): Map<String, Any?> {
        // Where UMP stores the IAB TCF answers.
        val prefs = context.getSharedPreferences(
            "${context.packageName}_preferences",
            Context.MODE_PRIVATE,
        )
        return mapOf(
            "canRequestAds" to info.canRequestAds(),
            "privacyOptionsRequired" to (
                info.privacyOptionsRequirementStatus ==
                    ConsentInformation.PrivacyOptionsRequirementStatus.REQUIRED
                ),
            "gdprApplies" to (prefs.getInt("IABTCF_gdprApplies", 0) == 1),
            "purposeConsents" to prefs.getString("IABTCF_PurposeConsents", ""),
        )
    }
}
