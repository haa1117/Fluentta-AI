package com.admost.admost_flutter_plugin;

import admost.sdk.base.AdMost;

/**
 * FORK ADDITION.
 *
 * <p>iOS reports {@code errorMessage} as {@code AMRError.errorDescription} — a
 * human-readable string. Android's {@code onFail(int)} callbacks only hand back
 * a code, and upstream put that same integer in {@code errorMessage}, so Dart
 * received {@code errorMessage: 400} and every analytics event read
 * "message=400". This maps the code to the SDK's own constant name so both
 * platforms deliver a string, and so a frequency cap is distinguishable from a
 * genuine no-fill in logs.
 */
final class AdmostErrors {

    private AdmostErrors() { }

    static String nameFor(int errorCode) {
        if (errorCode == AdMost.AD_ERROR_FREQ_CAP) return "AD_ERROR_FREQ_CAP";
        if (errorCode == AdMost.AD_ERROR_FREQ_CAP_ON_SHOWN) return "AD_ERROR_FREQ_CAP_ON_SHOWN";
        if (errorCode == AdMost.AD_ERROR_TAG_PASSIVE) return "AD_ERROR_TAG_PASSIVE";
        if (errorCode == AdMost.AD_ERROR_ZONE_PASSIVE) return "AD_ERROR_ZONE_PASSIVE";
        if (errorCode == AdMost.AD_ERROR_ZONE_TIMEOUT) return "AD_ERROR_ZONE_TIMEOUT";
        if (errorCode == AdMost.AD_ERROR_FAILED_TO_SHOW) return "AD_ERROR_FAILED_TO_SHOW";
        if (errorCode == AdMost.AD_ERROR_DEVICE_SCORE_IS_TOO_LOW) return "AD_ERROR_DEVICE_SCORE_IS_TOO_LOW";
        if (errorCode == AdMost.AD_ERROR_INITIALIZATION) return "AD_ERROR_INITIALIZATION";
        if (errorCode == AdMost.AD_ERROR_BLOCKED_AD) return "AD_ERROR_BLOCKED_AD";
        if (errorCode == AdMost.AD_ERROR_NO_FILL) return "AD_ERROR_NO_FILL";
        if (errorCode == AdMost.AD_ERROR_WATERFALL_EMPTY) return "AD_ERROR_WATERFALL_EMPTY";
        if (errorCode == AdMost.AD_ERROR_INCOMPATIBLE_APP_ZONE_ID) return "AD_ERROR_INCOMPATIBLE_APP_ZONE_ID";
        if (errorCode == AdMost.AD_ERROR_CONNECTION) return "AD_ERROR_CONNECTION";
        if (errorCode == AdMost.AD_ERROR_TOO_MANY_REQUEST) return "AD_ERROR_TOO_MANY_REQUEST";
        return "AD_ERROR_" + errorCode;
    }
}
