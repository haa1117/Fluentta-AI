import 'package:admost_flutter_plugin/admost_banner_preloader.dart';
import 'package:admost_flutter_plugin/admost_banner_size.dart';
import 'package:fluentta_ai/core/ads/ad_preload_coordinator.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';
import 'package:fluentta_ai/core/ads/full_screen_ad_slot.dart';
import 'package:fluentta_ai/widgets/ads/admost_platform_hosts.dart';

/// A banner or native ad warmed natively under its zone and the shared
/// [tag], so whichever slot mounts next adopts it.
class InlinePreloadDriver implements PreloadDriver {
  const InlinePreloadDriver({required this.zoneId, required this.isNative});

  static const String tag = 'preload';

  @override
  final String zoneId;
  final bool isNative;

  @override
  Future<PreloadStatus> status({int? slots}) async =>
      switch (await AdmostBannerPreloader.preloadStatus(
        adUnitId: zoneId,
        tag: tag,
      )) {
        BannerPreloadStatus.none => PreloadStatus.none,
        BannerPreloadStatus.loading => PreloadStatus.loading,
        BannerPreloadStatus.loaded => PreloadStatus.loaded,
        BannerPreloadStatus.failed => PreloadStatus.failed,
      };

  @override
  Future<PreloadStatus> startedStatus() => status();

  @override
  int get capacity => 1;

  @override
  Future<bool> start({int? slots}) async {
    if (!AdRequestThrottle.tryAcquire(
      zoneId,
      tag: tag,
      interval: requestInterval,
    )) {
      return false;
    }
    return request();
  }

  /// Warms one ad without asking the throttle — for callers that already
  /// have their turn.
  Future<bool> request() => isNative
      ? AdmostBannerPreloader.preloadNative(
          adUnitId: zoneId,
          adSize: AdmostBannerSize.MEDIUM_RECTANGLE,
          tag: tag,
          xibNameForIOS: AdMostNativeHost.xibNameForIOS,
        )
      : AdmostBannerPreloader.preloadBanner(
          adUnitId: zoneId,
          adSize: AdmostBannerSize.BANNER,
          tag: tag,
        );

  /// The native cache drops entries at 50 minutes, and only when asked to
  /// preload again — so ask just past that mark.
  @override
  Duration? get maxAge => const Duration(minutes: 51);

  /// Banner slots appear on every screen: a healthy zone is refilled fast.
  @override
  Duration? get requestInterval =>
      isNative ? null : AdRequestThrottle.healthyInterval;

  @override
  Duration get refillDelay => Duration.zero;
}

/// The interstitial / rewarded zones.
class FullScreenPreloadDriver implements PreloadDriver {
  const FullScreenPreloadDriver(this.slot, {Duration Function()? refillDelay})
    : _refillDelay = refillDelay;

  final FullScreenAdSlot slot;
  final Duration Function()? _refillDelay;

  @override
  String get zoneId => slot.zoneId;

  @override
  Future<PreloadStatus> status({int? slots}) => slot.status();

  @override
  Future<PreloadStatus> startedStatus() => status();

  @override
  int get capacity => 1;

  @override
  Future<bool> start({int? slots}) => slot.startPreload();

  @override
  Duration? get maxAge => null;

  @override
  Duration? get requestInterval => null;

  @override
  Duration get refillDelay => _refillDelay?.call() ?? Duration.zero;
}
