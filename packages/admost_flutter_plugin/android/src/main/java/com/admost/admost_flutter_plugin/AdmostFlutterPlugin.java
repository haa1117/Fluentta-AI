package com.admost.admost_flutter_plugin;

import android.app.Activity;
import android.app.Application;
import android.os.Bundle;
import android.util.Log;

import androidx.annotation.NonNull;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Map;

import admost.sdk.base.AdMost;
import admost.sdk.base.AdMostConfiguration;
import admost.sdk.base.AdMostLog;
import admost.sdk.listener.AdMostInitListener;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;
import io.flutter.plugin.common.PluginRegistry;
import io.flutter.plugin.platform.PlatformViewRegistry;

/**
 * FlutterAdmostPlugin
 */
public class AdmostFlutterPlugin implements FlutterPlugin, ActivityAware, MethodCallHandler {
    /**
     * Plugin registration.
     */
    private Activity activity;
    private BinaryMessenger messenger;
    private PlatformViewRegistry platformViewRegistry;

    // Registered once per engine. Re-registering on every Activity attach would
    // orphan the loaded-ad maps below and silently drop the banner factory
    // (registerViewFactory ignores a duplicate type), leaving banners bound to
    // a dead Activity.
    private boolean registered = false;
    private AdmostIntersitital interstitialHandler;
    private AdmostRewarded rewardedHandler;
    private AdmostBannerFactory bannerFactory;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        this.messenger = binding.getBinaryMessenger();
        this.platformViewRegistry = binding.getPlatformViewRegistry();
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) { }

    private void initPlugin() {
        if (registered) {
            // Activity was recreated — repoint the existing handlers instead of
            // rebuilding them, so ads already loaded stay usable.
            interstitialHandler.setActivity(activity);
            rewardedHandler.setActivity(activity);
            bannerFactory.setActivity(activity);
            return;
        }
        registered = true;

        final MethodChannel channel = new MethodChannel(messenger, "admost_flutter");
        channel.setMethodCallHandler(this);

        interstitialHandler = new AdmostIntersitital(activity, messenger);
        final MethodChannel interstitialChannel = new MethodChannel(messenger, "admost_flutter/interstitial");
        interstitialChannel.setMethodCallHandler(interstitialHandler);

        rewardedHandler = new AdmostRewarded(activity, messenger);
        final MethodChannel rewardChannel = new MethodChannel(messenger, "admost_flutter/rewarded");
        rewardChannel.setMethodCallHandler(rewardedHandler);

        final MethodChannel remoteConfigChannel = new MethodChannel(messenger, "admost_flutter/remote_config");
        remoteConfigChannel.setMethodCallHandler(new android.src.main.java.com.admost.admost_flutter_plugin.AdmostRemoteConfig(activity, messenger));

        bannerFactory = new AdmostBannerFactory(messenger, activity);
        platformViewRegistry.registerViewFactory("admost_flutter/banner", bannerFactory);
    }

    // FORK: banner and native ads keep working (video, animation, web content)
    // behind a hidden activity unless they are told to pause.
    private final Application.ActivityLifecycleCallbacks adPauser =
            new Application.ActivityLifecycleCallbacks() {
                @Override
                public void onActivityStopped(@NonNull Activity stopped) {
                    if (stopped == activity) AdmostBanner.pauseAll();
                }

                @Override
                public void onActivityStarted(@NonNull Activity started) {
                    if (started == activity) AdmostBanner.resumeAll();
                }

                @Override
                public void onActivityCreated(@NonNull Activity a, Bundle state) { }

                @Override
                public void onActivityResumed(@NonNull Activity a) { }

                @Override
                public void onActivityPaused(@NonNull Activity a) { }

                @Override
                public void onActivitySaveInstanceState(@NonNull Activity a, @NonNull Bundle state) { }

                @Override
                public void onActivityDestroyed(@NonNull Activity a) { }
            };

    private void watchActivity(Activity attached) {
        activity = attached;
        attached.getApplication().registerActivityLifecycleCallbacks(adPauser);
    }

    private void unwatchActivity() {
        if (activity != null) {
            activity.getApplication().unregisterActivityLifecycleCallbacks(adPauser);
        }
    }

    @Override
    public void onAttachedToActivity(@NonNull ActivityPluginBinding binding) {
        watchActivity(binding.getActivity());
        initPlugin();
    }

    @Override
    public void onDetachedFromActivityForConfigChanges() {
        unwatchActivity();
        AdmostBannerCache.getInstance().clear();
    }

    @Override
    public void onReattachedToActivityForConfigChanges(@NonNull ActivityPluginBinding binding) {
        watchActivity(binding.getActivity());
        initPlugin();
    }

    @Override
    public void onDetachedFromActivity() {
        unwatchActivity();
        AdmostBannerCache.getInstance().clear();
    }

    String subjectToGDPR, subjectToCCPA, userConsent;

    @Override
    public void onMethodCall(MethodCall call, final Result result) {
        if (call.method.equals("initialize")) {
            String appId = call.argument("appId");
            AdMostConfiguration.Builder configuration = new AdMostConfiguration.Builder(activity, appId);
            if (call.hasArgument("subjectToGDPR") && call.argument("subjectToGDPR") != null) {
                subjectToGDPR = call.argument("subjectToGDPR");
                configuration.setSubjectToGDPR(subjectToGDPR.equals("1"));
            }
            if (call.hasArgument("subjectToCCPA") && call.argument("subjectToCCPA") != null) {
                subjectToCCPA = call.argument("subjectToCCPA");
                configuration.setSubjectToCCPA(subjectToCCPA.equals("1"));
            }
            if (call.hasArgument("userConsent") && call.argument("userConsent") != null) {
                userConsent = call.argument("userConsent");
                configuration.setUserConsent(userConsent.equals("1"));
            }
            AdMost.getInstance().init(configuration.build(), new AdMostInitListener() {
                private boolean replied = false;

                @Override
                public void onInitCompleted() {
                    if (!replied) {
                        replied = true;
                        result.success(true);
                    }
                }

                @Override
                public void onInitFailed(int i) {
                    if (!replied) {
                        replied = true;
                        result.error(i + "", "init failed", null);
                    }
                }
            });
        } else if (call.method.equals("startTestSuite")) {
            AdMost.getInstance().startTestSuite();
            result.success(null);
        } else if (call.method.equals("setCanRequestAds")) {
            Boolean canRequestAds = call.argument("canRequestAds");
            AdMost.getInstance().setCanRequestAds(canRequestAds);
            result.success(null);
        } else if (call.method.equals("setCustomVendors")) {
            HashMap<String, Boolean> vendors = call.argument("vendors");
            AdMost.getInstance().setCustomVendors(vendors);
            result.success(null);
        } else if (call.method.equals("isPrivacyConsentRequired")) {
            AdMost.getInstance().setPrivacyConsentListener(activity, new AdMost.PrivacyConsentListener() {
                @Override
                public void isPrivacyConsentRequired(String s) {
                    result.success(s);
                }
            });
        } else if (call.method.equals("trackIAP")) {
            try {
                String originalJSON = call.argument("originalJSON");
                String signature = call.argument("signature");
                String currencyCode = call.argument("currencyCode");
                Double price = call.argument("price");
                ArrayList<String> tags = call.argument("tags");

                String[] tagsToSend = null;
                if (tags != null) {
                    tagsToSend = tags.toArray(new String[0]);
                }
                trackIAP(originalJSON, signature, currencyCode, price, tagsToSend);
                result.success(null);

            } catch (Exception ex) {
                ex.printStackTrace();
                Log.w("ADMOST", "argument exception");
                result.error("TRACK_IAP", "argument exception", ex.getMessage());
            }

        } else if (call.method.equals("setUserId")) {
            String userId = call.argument("userId");
            AdMost.getInstance().setUserId(userId);
            result.success(null);
        } else if (call.method.equals("preloadBanner")) {
            // FORK ADDITION (not in upstream 1.3.12). Warms a banner/native
            // zone before its widget mounts; AdmostBanner adopts the warmed ad
            // when the platform view is finally created.
            String adUnitId = call.argument("adUnitId");
            String tag = call.argument("tag");
            String isNativeAd = call.argument("isNativeAd");
            HashMap adSize = call.argument("adSize");
            AdmostBannerCache.getInstance().preload(
                    activity,
                    adUnitId,
                    tag,
                    "true".equals(isNativeAd),
                    adSize);
            result.success(true);
        } else if (call.method.equals("bannerPreloadStatus")) {
            // FORK ADDITION: "none" | "loading" | "loaded" | "failed".
            String adUnitId = call.argument("adUnitId");
            String tag = call.argument("tag");
            result.success(AdmostBannerCache.getInstance().status(adUnitId, tag));
        } else if (call.method.equals("isBannerPreloaded")) {
            // FORK ADDITION: true when a warm (or in-flight) entry exists.
            String adUnitId = call.argument("adUnitId");
            String tag = call.argument("tag");
            result.success(AdmostBannerCache.getInstance().hasEntry(adUnitId, tag));
        } else {
            result.notImplemented();
        }

    }

    private void trackIAP(String originalJSON, String signature, String isoCurrencyCode, Double price, final String[] tags) {
        double localizedPriceDoubleInMicros = price * 1000000;
        final String toSendSku = "{\"price_amount_micros\":" + localizedPriceDoubleInMicros + ",\"price_currency_code\":\"" + isoCurrencyCode + "\"}";
        if (originalJSON.length() > 0 && signature.length() > 0) {
            AdMost.getInstance().trackIAP(originalJSON, signature, toSendSku, tags, false);
        } else {
            Log.w("ADMOST", "Something wrong with your data");
        }
    }

}
