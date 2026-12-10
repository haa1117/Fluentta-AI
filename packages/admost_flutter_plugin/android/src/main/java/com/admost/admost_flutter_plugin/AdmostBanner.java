package com.admost.admost_flutter_plugin;

import android.app.Activity;
import android.content.Context;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.util.Log;
import android.view.View;
import android.view.ViewGroup;
import java.util.HashMap;

import admost.sdk.AdMostManager;
import admost.sdk.AdMostView;
import admost.sdk.AdMostViewBinder;
import admost.sdk.base.AdMostBannerHeight;
import admost.sdk.base.AdMostLog;
import admost.sdk.listener.AdMostBannerCallBack;
import admost.sdk.listener.AdMostFullScreenCallBack;
import admost.sdk.listener.AdMostViewListener;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.platform.PlatformView;

public class AdmostBanner implements PlatformView, MethodChannel.MethodCallHandler  {

    // FORK: ads currently held by a platform view, so they can be paused while
    // the app is in the background. Main thread only.
    private static final java.util.Set<AdMostView> liveViews = new java.util.HashSet<>();

    static void pauseAll() {
        for (AdMostView view : liveViews) view.pause();
    }

    static void resumeAll() {
        for (AdMostView view : liveViews) view.resume();
    }

    private void destroyAd() {
        liveViews.remove(adView);
        adView.destroy();
    }

    private MethodChannel channel;
    private AdMostView adView;
    // FORK: set when this view adopted a warmed ad from AdmostBannerCache.
    // Its recorded outcome is replayed to Dart once the listener is attached.
    private AdmostBannerCache.Entry adopted;

    // FORK: revenue the SDK reports before Dart attaches its listener
    // (`setListener`), sent on once it does. The SDK only reports revenue to
    // an AdMostBannerCallBack, so the initial listener is one.
    private final java.util.List<HashMap<String, Object>> earlyRevenue =
            new java.util.ArrayList<>();

    private AdMostBannerCallBack initialListener() {
        return new AdMostBannerCallBack() {
            @Override
            public void onAdRevenuePaid(
                    AdMostFullScreenCallBack.AdMostImpressionData impressionData) {
                HashMap<String, Object> arguments = new HashMap<>();
                arguments.put("network", impressionData.Network);
                arguments.put("revenue", impressionData.Revenue);
                arguments.put("currency", impressionData.Currency);
                synchronized (earlyRevenue) {
                    earlyRevenue.add(arguments);
                }
            }
        };
    }

    public AdmostBanner(Activity activity, BinaryMessenger messenger, int id, HashMap args) {
        AdMostLog.i("adMostBanner id : " + id);

        channel = new MethodChannel(messenger, "admost_flutter/banner_" + id);
        channel.setMethodCallHandler(this);

        int adSize = getSize((HashMap) args.get("adSize"));
        String adUnitId = (String) args.get("adUnitId");
        String tag = (String) args.get("tag");

        // FORK: adopt a warmed ad if Dart preloaded this zone/tag.
        AdmostBannerCache.Entry warm = AdmostBannerCache.getInstance().take(adUnitId, tag);
        if (warm != null && warm.adView != null) {
            adopted = warm;
            adView = warm.adView;
            liveViews.add(adView);
            return;
        }

        adView = new AdMostView(activity, adUnitId, adSize, initialListener(), null);
        liveViews.add(adView);
        if(tag!=null){
            adView.load(tag);
        }else{
            adView.load();
        }
    }

     public AdmostBanner(Activity activity, BinaryMessenger messenger,  int id, HashMap args, AdMostViewBinder binder) {
        AdMostLog.i("adMostNativeBanner id : " + id);

        channel = new MethodChannel(messenger, "admost_flutter/banner_" + id);
        channel.setMethodCallHandler(this);

        String adUnitId = (String) args.get("adUnitId");
        String tag = (String) args.get("tag");

        // FORK: adopt a warmed native ad if Dart preloaded this zone/tag.
        AdmostBannerCache.Entry warm = AdmostBannerCache.getInstance().take(adUnitId, tag);
        if (warm != null && warm.adView != null) {
            adopted = warm;
            adView = warm.adView;
            liveViews.add(adView);
            return;
        }

        adView = new AdMostView(activity, adUnitId, initialListener(), binder);
        liveViews.add(adView);
        if(tag != null){
            adView.load(tag);
        }else{
            adView.load();
        }
    }

    // FORK: the filled ad's real size in dp. A zone with adaptive banners on
    // fills with a screen-wide ad, larger than the 320x50 that was asked for.
    private void putAdSize(HashMap<String, Object> arguments) {
        admost.sdk.model.AdMostAdSize size = adView.getAdSize();
        if (size == null) return;
        arguments.put("width", size.getWidth());
        arguments.put("height", size.getHeight());
    }

    private int getSize(HashMap size) {
        String name = (String) size.get("name");
        if (name.equals("BANNER")) {
            return AdMostBannerHeight.AD_BANNER;
        } else if (name.equals("MEDIUM_RECTANGLE")) {
            return AdMostBannerHeight.AD_MEDIUM_RECTANGLE;
        } else {
            return AdMostBannerHeight.AD_LEADERBOARD;
        }
    }

    @Override
    public void onMethodCall(MethodCall methodCall, MethodChannel.Result result) {
        if (methodCall.method.equals("setListener")) {
            adView.setListener(new AdMostBannerCallBack() {
                @Override
                public void onReady(String s, int i, View view) {
                    HashMap<String,Object> arguments = new HashMap<>();
                    arguments.put("network", s);
                    arguments.put("ecpm", i);
                    putAdSize(arguments);
                    // Upstream passed null here, so a freshly loaded banner
                    // reported no network/ecpm to Dart while an adopted
                    // (preloaded) one did — iOS always sends both.
                    channel.invokeMethod(AdmostAdEvents.loaded, arguments);
                }

                @Override
                public void onFail(int i) {
                    HashMap<String,Object> arguments = new HashMap<>();
                    arguments.put("errorCode", i);
                    arguments.put("errorMessage", AdmostErrors.nameFor(i));
                    channel.invokeMethod(AdmostAdEvents.failedToLoad, arguments);
                }

                @Override
                public void onClick(String s) {
                    HashMap<String,Object> arguments = new HashMap<>();
                    arguments.put("network", s);
                    channel.invokeMethod(AdmostAdEvents.clicked, arguments);
                }

                @Override
                public void onAdRevenuePaid(AdMostFullScreenCallBack.AdMostImpressionData impressionData) {
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", impressionData.Network);
                    arguments.put("revenue", impressionData.Revenue);
                    arguments.put("currency", impressionData.Currency);
                    channel.invokeMethod(AdmostAdEvents.onAdRevenuePaid, arguments);
                    Log.i("Callmethod","onAdRevenuePaid");
                }
            });

            synchronized (earlyRevenue) {
                for (HashMap<String, Object> revenue : earlyRevenue) {
                    channel.invokeMethod(AdmostAdEvents.onAdRevenuePaid, revenue);
                }
                earlyRevenue.clear();
            }

            // FORK: this view adopted a warmed ad whose load already finished
            // while it sat in the cache, so the SDK will not call us again —
            // replay the recorded outcome now that Dart's listener is live.
            AdmostBannerCache.Entry replay = adopted;
            adopted = null;
            if (replay != null) {
                if (replay.isLoaded) {
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", replay.network);
                    arguments.put("ecpm", replay.ecpm);
                    putAdSize(arguments);
                    channel.invokeMethod(AdmostAdEvents.loaded, arguments);
                } else if (replay.isFailed) {
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("errorCode", replay.errorCode);
                    arguments.put("errorMessage", AdmostErrors.nameFor(replay.errorCode));
                    channel.invokeMethod(AdmostAdEvents.failedToLoad, arguments);
                }
                // Still in flight: setListener above replaced the cache's
                // listener, so the normal callbacks land on this view.

                // Revenue the SDK paid while the ad was in the cache: logged
                // now, under this view's placement (after `loaded`, as it
                // would have arrived).
                synchronized (replay.revenues) {
                    for (HashMap<String, Object> revenue : replay.revenues) {
                        channel.invokeMethod(AdmostAdEvents.onAdRevenuePaid, revenue);
                    }
                    replay.revenues.clear();
                }
            }
        } else if (methodCall.method.equals("dispose")) {
            destroyAd();
            //channel.setMethodCallHandler(null);
        }
    }

    // FORK: the AdMost SDK's own native-ad layout (compiled into the AAR,
    // not this repo — e.g. admost_native_250.xml) sets an opaque background
    // (commonly @color/AMRNativeBackground, #ffffff) on an inner container
    // view. That container is only inflated once the SDK actually has ad
    // data to render, i.e. AFTER getView() has already been called and the
    // platform view mounted — so a one-time background sweep at getView()
    // time can miss it entirely. Left alone, that opaque child paints over
    // whatever Flutter draws underneath (the Dart-side shimmer placeholder
    // in the same Stack) regardless of widget z-order, since a platform
    // view composites as its own surface layer.
    //
    // Fix: recursively clear any solid background on the view and all its
    // current descendants, AND install a hierarchy-change listener on every
    // ViewGroup found so a child added later (the lazily-inflated native
    // template) is stripped the instant it's attached, before it can ever
    // paint an opaque frame.
    private static void clearOpaqueBackgrounds(View view) {
        if (view == null) return;
        if (view.getBackground() instanceof ColorDrawable) {
            view.setBackgroundColor(Color.TRANSPARENT);
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            group.setOnHierarchyChangeListener(new ViewGroup.OnHierarchyChangeListener() {
                @Override
                public void onChildViewAdded(View parent, View child) {
                    clearOpaqueBackgrounds(child);
                }

                @Override
                public void onChildViewRemoved(View parent, View child) {
                }
            });
            for (int i = 0; i < group.getChildCount(); i++) {
                clearOpaqueBackgrounds(group.getChildAt(i));
            }
        }
    }

    @Override
    public View getView() {
        View view = adView.getView();
        clearOpaqueBackgrounds(view);
        return view;
    }

    @Override
    public void dispose() {
        destroyAd();
        //channel.setMethodCallHandler(null);
    }
}