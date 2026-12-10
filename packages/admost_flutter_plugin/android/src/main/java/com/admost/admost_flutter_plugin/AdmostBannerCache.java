package com.admost.admost_flutter_plugin;

import android.app.Activity;
import android.view.View;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;

import admost.sdk.AdMostView;
import admost.sdk.AdMostViewBinder;
import admost.sdk.base.AdMostBannerHeight;
import admost.sdk.listener.AdMostBannerCallBack;
import admost.sdk.listener.AdMostFullScreenCallBack;

/**
 * FORK ADDITION (not in upstream admost_flutter_plugin 1.3.12).
 *
 * <p>Upstream builds the {@link AdMostView} and calls {@code load()} inside
 * {@link AdmostBanner}'s constructor, so a banner/native ad cannot start
 * loading until its Flutter widget is mounted. This cache decouples the two:
 * Dart can warm a zone ahead of time and the platform view adopts the warmed
 * ad when it is finally created.
 *
 * <p>Entries older than {@link #TTL_MS} are dropped, keeping preloaded
 * creatives inside AdMob's ~1 hour freshness window.
 */
public final class AdmostBannerCache {

    /** Stay under AdMob's ~1h creative expiry. */
    private static final long TTL_MS = 50 * 60 * 1000L;

    private static AdmostBannerCache instance;

    private final Map<String, Entry> entries = new HashMap<>();

    private AdmostBannerCache() { }

    public static synchronized AdmostBannerCache getInstance() {
        if (instance == null) {
            instance = new AdmostBannerCache();
        }
        return instance;
    }

    /** A warmed ad plus whatever the SDK already reported about it. */
    public static final class Entry {
        public AdMostView adView;
        public boolean isLoaded;
        public boolean isFailed;
        public String network;
        public int ecpm;
        public int errorCode;
        public final long createdAt = System.currentTimeMillis();

        /**
         * Revenue the SDK reported while the ad sat here (a network can count
         * its impression before any widget adopts the ad). Replayed to Dart by
         * the adopting view, so the revenue is logged for its placement.
         */
        public final List<HashMap<String, Object>> revenues = new ArrayList<>();
    }

    private static String key(String zoneId, String tag) {
        return (zoneId == null ? "" : zoneId) + "|" + (tag == null ? "" : tag);
    }

    /**
     * Starts warming {@code zoneId}. A request already in flight or already
     * warm for the same zone/tag is left alone rather than duplicated.
     */
    public synchronized void preload(
            Activity activity,
            String zoneId,
            String tag,
            boolean isNative,
            HashMap adSize) {
        if (activity == null || zoneId == null || zoneId.isEmpty()) return;

        purgeExpired();

        final String cacheKey = key(zoneId, tag);
        final Entry existing = entries.get(cacheKey);
        if (existing != null) {
            if (!existing.isFailed) return;
            // A warm ad that failed to load is useless; replace it so a
            // retry can actually run instead of being ignored forever.
            if (existing.adView != null) {
                existing.adView.destroy();
            }
            entries.remove(cacheKey);
        }

        final Entry entry = new Entry();

        // The cache is the listener until a platform view adopts the entry, so
        // a load that finishes with no widget on screen is still recorded.
        // It must be an AdMostBannerCallBack: the SDK only reports revenue
        // (onAdRevenuePaid) to a listener of that type, and drops it for a
        // plain AdMostViewListener.
        AdMostBannerCallBack listener = new AdMostBannerCallBack() {
            @Override
            public void onReady(String network, int ecpm, View view) {
                entry.isLoaded = true;
                entry.isFailed = false;
                entry.network = network;
                entry.ecpm = ecpm;
            }

            @Override
            public void onFail(int errorCode) {
                entry.isLoaded = false;
                entry.isFailed = true;
                entry.errorCode = errorCode;
            }

            @Override
            public void onClick(String network) { }

            @Override
            public void onAdRevenuePaid(
                    AdMostFullScreenCallBack.AdMostImpressionData impressionData) {
                HashMap<String, Object> arguments = new HashMap<>();
                arguments.put("network", impressionData.Network);
                arguments.put("revenue", impressionData.Revenue);
                arguments.put("currency", impressionData.Currency);
                synchronized (entry.revenues) {
                    entry.revenues.add(arguments);
                }
            }
        };

        if (isNative) {
            // Must be the same binder AdmostBannerFactory hands to the platform
            // view, so the warmed view is exactly what the widget would have
            // built. A host app that never registers a binder gets null here
            // — and null in the platform view too (AdmostBanner's native
            // constructor), which AdMost renders with its default template —
            // so a missing binder is not a reason to skip warming.
            AdMostViewBinder binder =
                    AdmostFLTNativeAdBinder.getInstance().getBinder();
            entry.adView = new AdMostView(activity, zoneId, listener, binder);
        } else {
            entry.adView = new AdMostView(activity, zoneId, sizeOf(adSize), listener, null);
        }

        entries.put(cacheKey, entry);

        if (tag != null) {
            entry.adView.load(tag);
        } else {
            entry.adView.load();
        }
    }

    /**
     * Hands ownership of a warmed entry to a platform view, removing it from
     * the cache. Returns null when nothing is warm for this zone/tag.
     */
    public synchronized Entry take(String zoneId, String tag) {
        purgeExpired();
        return entries.remove(key(zoneId, tag));
    }

    /** "none", "loading", "loaded" or "failed" for this zone/tag. */
    public synchronized String status(String zoneId, String tag) {
        Entry entry = entries.get(key(zoneId, tag));
        if (entry == null) return "none";
        if (entry.isFailed) return "failed";
        if (entry.isLoaded) return "loaded";
        return "loading";
    }

    /** True when a warm (or in-flight) entry exists for this zone/tag. */
    public synchronized boolean hasEntry(String zoneId, String tag) {
        return entries.containsKey(key(zoneId, tag));
    }

    /**
     * Destroys every warmed ad. They are bound to the Activity that preloaded
     * them, so none may outlive it.
     */
    public synchronized void clear() {
        for (Entry entry : entries.values()) {
            if (entry.adView != null) {
                entry.adView.destroy();
            }
        }
        entries.clear();
    }

    private void purgeExpired() {
        long now = System.currentTimeMillis();
        Iterator<Map.Entry<String, Entry>> it = entries.entrySet().iterator();
        while (it.hasNext()) {
            Entry entry = it.next().getValue();
            if (now - entry.createdAt > TTL_MS) {
                if (entry.adView != null) {
                    entry.adView.destroy();
                }
                it.remove();
            }
        }
    }

    private static int sizeOf(HashMap size) {
        if (size == null) return AdMostBannerHeight.AD_BANNER;
        Object name = size.get("name");
        if ("MEDIUM_RECTANGLE".equals(name)) {
            return AdMostBannerHeight.AD_MEDIUM_RECTANGLE;
        } else if ("BANNER".equals(name)) {
            return AdMostBannerHeight.AD_BANNER;
        }
        return AdMostBannerHeight.AD_LEADERBOARD;
    }
}
