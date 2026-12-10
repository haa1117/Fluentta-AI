import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'admost_banner_size.dart';

/// Outcome of a warmed banner/native ad, see [AdmostBannerPreloader.preloadStatus].
enum BannerPreloadStatus { none, loading, loaded, failed }

/// FORK ADDITION (not in upstream admost_flutter_plugin 1.3.12).
///
/// Upstream binds `AMRBanner` creation and `loadBanner` to the platform view's
/// view getter, so a banner or native ad cannot begin loading until its widget
/// is mounted. This preloader warms a zone ahead of time; the warmed ad is held
/// natively and adopted by [AdmostBanner] / [AdmostNativeAd] when the widget
/// eventually mounts, so the slot fills immediately instead of starting a fresh
/// request.
///
/// Warmed ads are dropped after 50 minutes to stay inside AdMob's ~1 hour
/// creative-freshness window.
/// Static-only: the plugin targets Dart >=2.12, so this uses a private
/// constructor rather than the 3.0 `abstract final class` modifier.
class AdmostBannerPreloader {
  AdmostBannerPreloader._();

  static const MethodChannel _channel = MethodChannel('admost_flutter');

  /// Starts warming [adUnitId]. [tag] must match the tag the widget will use,
  /// otherwise the widget will not find the warmed ad.
  ///
  /// Calling this repeatedly for the same zone/tag is safe — a request already
  /// in flight or already warm is left alone rather than duplicated.
  static Future<bool> preloadBanner({
    required String adUnitId,
    required AdmostBannerSize adSize,
    String? tag,
  }) {
    return _preload(
      adUnitId: adUnitId,
      adSize: adSize,
      tag: tag,
      isNative: false,
    );
  }

  /// Native/MREC equivalent of [preloadBanner]. [xibNameForIOS] must match the
  /// value the widget will use.
  static Future<bool> preloadNative({
    required String adUnitId,
    required AdmostBannerSize adSize,
    String? tag,
    String? xibNameForIOS,
  }) {
    return _preload(
      adUnitId: adUnitId,
      adSize: adSize,
      tag: tag,
      isNative: true,
      xibNameForIOS: xibNameForIOS,
    );
  }

  /// State of the warmed ad for this zone/tag: `none` (nothing cached — never
  /// warmed, already adopted by a widget, or expired), `loading`, `loaded`, or
  /// `failed`. A `failed` entry is replaced by the next [preloadBanner].
  static Future<BannerPreloadStatus> preloadStatus({
    required String adUnitId,
    String? tag,
  }) async {
    if (!_supported) return BannerPreloadStatus.none;
    try {
      final result = await _channel.invokeMethod<String>(
        'bannerPreloadStatus',
        {'adUnitId': adUnitId, 'tag': tag},
      );
      switch (result) {
        case 'loading':
          return BannerPreloadStatus.loading;
        case 'loaded':
          return BannerPreloadStatus.loaded;
        case 'failed':
          return BannerPreloadStatus.failed;
      }
      return BannerPreloadStatus.none;
    } on PlatformException {
      return BannerPreloadStatus.none;
    } on MissingPluginException {
      return BannerPreloadStatus.none;
    }
  }

  /// Whether a warmed (or in-flight) ad exists for this zone/tag.
  static Future<bool> isPreloaded({
    required String adUnitId,
    String? tag,
  }) async {
    if (!_supported) return false;
    try {
      final result = await _channel.invokeMethod<bool>('isBannerPreloaded', {
        'adUnitId': adUnitId,
        'tag': tag,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> _preload({
    required String adUnitId,
    required AdmostBannerSize adSize,
    required bool isNative,
    String? tag,
    String? xibNameForIOS,
  }) async {
    if (!_supported) return false;
    try {
      final result = await _channel.invokeMethod<bool>('preloadBanner', {
        'adUnitId': adUnitId,
        'adSize': adSize.toMap,
        'isNativeAd': isNative ? 'true' : 'false',
        'tag': tag,
        'xibName': xibNameForIOS,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      // Running against an unforked native side — callers fall back to the
      // normal load-on-mount path, which still works.
      return false;
    }
  }

  // `defaultTargetPlatform` rather than `dart:io`'s `Platform`: identical on a
  // device, but tests can override it, and it never throws on web.
  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);
}
