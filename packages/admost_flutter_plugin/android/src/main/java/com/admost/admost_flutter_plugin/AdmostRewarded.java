package com.admost.admost_flutter_plugin;

import android.app.Activity;
import android.util.Log;

import java.util.HashMap;

import admost.sdk.AdMostInterstitial;
import admost.sdk.listener.AdMostAdListener;
import admost.sdk.listener.AdMostFullScreenCallBack;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.MethodChannel.MethodCallHandler;
import io.flutter.plugin.common.MethodChannel.Result;

public class AdmostRewarded implements MethodCallHandler {

    private Activity activity;
    private BinaryMessenger messenger;
    private HashMap<Integer, AdMostInterstitial> rewardeds = new HashMap<Integer,AdMostInterstitial>();

    public AdmostRewarded(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        this.messenger = messenger;
    }

    /** Repoint at a recreated host Activity without losing loaded ads. */
    void setActivity(Activity activity) {
        this.activity = activity;
    }

    @Override
    public void onMethodCall(MethodCall call, Result result) {
        int id = call.argument("id");
        AdMostInterstitial rewarded = rewardeds.get(id);
        if (call.method.equals("load")) {

            if (rewarded != null) {
                rewarded.refreshAd(false);
                // Dart awaits this result before wiring its listener; leaving it
                // unanswered strands the future (iOS already replies here).
                result.success(null);
                return;
            }

            String zoneId = call.argument("zoneId");
            final MethodChannel methodChannel = new MethodChannel(messenger, "admost_flutter/rewarded_" + id);
            AdMostInterstitial newRewarded = new AdMostInterstitial(activity, zoneId, new AdMostFullScreenCallBack() {
                @Override
                public void onDismiss(String message) {
                    // It indicates that the interstitial ad is closed by clicking cross button/back button
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("message", message);
                    methodChannel.invokeMethod(AdmostAdEvents.dismissed, arguments);
                }

                @Override
                public void onFail(int errorCode) {
                    // It indicates that the interstitial ad received no-fill response from all of its placements.
                    // Therefore, the ad can not be shown.
                    // Warning: Attempting to load a new ad from the onFail() methods is strongly discouraged.
                    // If you must load an ad from onFail() ensure to limit ad load retries to avoid continuous
                    // failed ad requests in situations such as limited network connectivity.
                    if (errorCode == 301 || errorCode == 302 || errorCode == 305) {
                        HashMap<String, Object> arguments = new HashMap<>();
                        arguments.put("errorCode", errorCode);
                        arguments.put("errorMessage", AdmostErrors.nameFor(errorCode));
                        methodChannel.invokeMethod(AdmostAdEvents.failedToShow, arguments);
                    } else {
                        HashMap<String, Object> arguments = new HashMap<>();
                        arguments.put("errorCode", errorCode);
                        arguments.put("errorMessage", AdmostErrors.nameFor(errorCode));
                        methodChannel.invokeMethod(AdmostAdEvents.failedToLoad, arguments);
                    }
                }

                @Override
                public void onReady(String network, int ecpm) {
                    // It indicates that the interstitial ad is loaded and ready to show.
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", network);
                    arguments.put("ecpm", ecpm);
                    methodChannel.invokeMethod(AdmostAdEvents.loaded, arguments);
                }

                @Override
                public void onShown(String network) {
                    // It indicates that the loaded interstitial ad is shown to the user.
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", network);
                    methodChannel.invokeMethod(AdmostAdEvents.opened, arguments);
                }

                @Override
                public void onClicked(String s) {
                    // It indicates that the interstitial ad is clicked.
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", s);
                    methodChannel.invokeMethod(AdmostAdEvents.clicked, arguments);
                }

                @Override
                public void onStatusChanged(int i) {
                    //It indicates that capping status is changed.
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("status", i);
                    methodChannel.invokeMethod(AdmostAdEvents.statusChanged, arguments);
                }

                @Override
                public void onComplete(String s) {
                    // If you are using interstitial, this callback will not be triggered.
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", s);
                    methodChannel.invokeMethod(AdmostAdEvents.completed, arguments);
                }

                @Override
                public void onAdRevenuePaid(AdMostFullScreenCallBack.AdMostImpressionData impressionData) {
                    HashMap<String, Object> arguments = new HashMap<>();
                    arguments.put("network", impressionData.Network);
                    arguments.put("revenue", impressionData.Revenue);
                    arguments.put("currency", impressionData.Currency);
                    methodChannel.invokeMethod(AdmostAdEvents.onAdRevenuePaid, arguments);
                    Log.i("Callmethod","onAdRevenuePaid");
                }

            });

            newRewarded.refreshAd(false);
            rewardeds.put(id,newRewarded);
            result.success(null);

        } else if (call.method.equals("setListener")) {
            // Callback is attached at construction; reply so Dart's invoke
            // completes instead of hanging.
            result.success(null);
        } else if (call.method.equals("show")) {
            if (rewarded != null && rewarded.isLoaded()) {
                String tag = call.argument("tag");
                if(tag != null){
                    rewarded.show(tag);
                }else{
                    rewarded.show();
                }
            } else {
                Log.e("ADMOST", "not loaded yet");
            }
            result.success(null);
        } else if (call.method.equals("isLoaded")) {
            result.success(rewarded != null && rewarded.isLoaded());
        } else if (call.method.equals("dispose")) {
            // See AdmostIntersitital.dispose — upstream Android leaked these.
            if (rewarded != null) {
                rewarded.destroy();
            }
            rewardeds.remove(id);
            result.success(null);
        } else {
            result.notImplemented();
        }
    }
}
