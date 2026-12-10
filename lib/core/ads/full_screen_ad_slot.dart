import 'dart:async';

import 'package:admost_flutter_plugin/admost_ad_events.dart';
import 'package:admost_flutter_plugin/admost_interstitial.dart';
import 'package:admost_flutter_plugin/admost_rewarded.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:fluentta_ai/core/ads/ad_error_normalizer.dart';
import 'package:fluentta_ai/core/ads/ad_network_status.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';

typedef _NativeAd = ({
  Future<bool?> Function() isLoaded,
  void Function() load,
  void Function(String tag) show,
});

/// One AdMost full-screen zone (interstitial, app-open or rewarded): loading, retrying
/// and showing. A single long-lived ad object is re-`load()`ed after each
/// use, because its hash code is the id the native side keys on.
class FullScreenAdSlot {
  FullScreenAdSlot({required this.format, required this.zoneId});

  final PreloadFormat format;
  final String zoneId;

  /// A load AdMost never answers is treated as dead after this.
  static const _loadStaleAfter = Duration(seconds: 90);

  /// How long a show may go without its `opened` callback.
  static const _openTimeout = Duration(seconds: 8);

  /// Settling time after the app comes back before an ad is shown over it.
  static const _resumeSettle = Duration(milliseconds: 400);

  /// Most extra on-demand requests one wait may make after its first.
  static const _maxOnDemandRetries = 2;

  /// Whether any full-screen ad is on screen right now.
  static bool isShowingAd = false;

  late final _NativeAd _ad = _createAd();

  bool _loaded = false;
  DateTime? _loadStartedAt;
  bool _loadIsPreload = false;
  bool _preloadFailed = false;

  Completer<bool>? _show;
  bool _opened = false;
  bool _earned = false;
  VoidCallback? _onEarned;
  VoidCallback? _onDismissed;

  _NativeAd _createAd() {
    if (format == PreloadFormat.rewarded) {
      final ad = AdmostRewarded(zoneId: zoneId, listener: _onEvent);
      return (isLoaded: () => ad.isLoaded, load: ad.load, show: ad.show);
    }
    final ad = AdmostInterstitial(zoneId: zoneId, listener: _onEvent);
    return (isLoaded: () => ad.isLoaded, load: ad.load, show: ad.show);
  }

  bool get _loadInFlight {
    final startedAt = _loadStartedAt;
    return startedAt != null &&
        DateTime.now().difference(startedAt) < _loadStaleAfter;
  }

  Future<bool> _checkLoaded() async {
    if (!_loaded && await _ad.isLoaded() == true) _loaded = true;
    return _loaded;
  }

  Future<PreloadStatus> status() async {
    if (_loaded) return PreloadStatus.loaded;
    if (_loadInFlight) return PreloadStatus.loading;
    if (await _checkLoaded()) return PreloadStatus.loaded;
    return _preloadFailed ? PreloadStatus.failed : PreloadStatus.none;
  }

  /// Requests one ad in the background. `false` when nothing went out.
  Future<bool> startPreload() async {
    if (isShowingAd || _loadInFlight || await _checkLoaded()) return false;
    if (isShowingAd || _loadInFlight) return false;
    if (!AdRequestThrottle.tryAcquire(zoneId)) return false;
    _load(preload: true);
    return true;
  }

  /// A load the user is waiting on: ignores the zone's failure backoff.
  bool _startOnDemand() {
    if (_loadInFlight ||
        !AdRequestThrottle.tryAcquire(
          zoneId,
          tag: 'on_demand',
          interval: AdRequestThrottle.healthyInterval,
          onDemand: true,
        )) {
      return false;
    }
    _load(preload: false);
    return true;
  }

  void _load({required bool preload}) {
    _preloadFailed = false;
    _loadStartedAt = DateTime.now();
    _loadIsPreload = preload;
    if (kDebugMode) debugPrint('[ADMOST] loading ${format.name}');
    _ad.load();
  }

  /// Waits until an ad is loaded, requesting one if needed. A request already
  /// on its way is waited on, never doubled. Without [retry] a failed load
  /// ends the wait at once.
  Future<bool> ensureLoaded(Duration timeout, {bool retry = true}) async {
    if (await _checkLoaded()) return true;
    // Offline no request can go out: don't keep the user waiting.
    if (!AdNetworkStatus.isOnline) return false;
    _startOnDemand();
    final deadline = DateTime.now().add(timeout);
    var retries = 0;
    while (DateTime.now().isBefore(deadline)) {
      if (await _checkLoaded()) return true;
      if (!retry && !_loadInFlight) return _checkLoaded();
      if (retries < _maxOnDemandRetries &&
          !_loadInFlight &&
          _startOnDemand()) {
        retries++;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    return false;
  }

  /// Shows the loaded ad. Resolves once it closes: `true` when it was shown
  /// (interstitial) or the reward was earned (rewarded).
  Future<bool> show(
    String tag, {
    VoidCallback? onEarned,
    VoidCallback? onDismissed,
  }) async {
    if (_show != null || isShowingAd) return false;
    final done = _show = Completer<bool>();
    _opened = false;
    _earned = false;
    _onEarned = onEarned;
    _onDismissed = onDismissed;

    await untilForeground();
    if (await _ad.isLoaded() != true) {
      _loaded = false;
      _complete(false);
      return done.future;
    }
    _ad.show(tag);
    Timer(_openTimeout, () {
      if (!_opened && identical(_show, done)) {
        debugPrint('[ADMOST] ${format.name} show timed out');
        _loaded = false;
        _complete(false);
      }
    });
    return done.future;
  }

  static bool get _inForeground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// An ad that loaded while the user was away is shown when they're back —
  /// showing it in the background fails and loses it.
  static Future<void> untilForeground() async {
    if (_inForeground) return;
    final back = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!back.isCompleted) back.complete();
      },
    );
    await back.future;
    listener.dispose();
    await Future<void>.delayed(_resumeSettle);
  }

  void _complete(bool result) {
    final done = _show;
    _show = null;
    if (done != null && !done.isCompleted) done.complete(result);
  }

  void _onEvent(AdmostAdEvent event, Map<String, dynamic> args) {
    switch (event) {
      case AdmostAdEvent.loaded:
        if (!_loadIsPreload) AdRequestThrottle.recordSuccess(zoneId);
        _loaded = true;
        _loadStartedAt = null;
        _loadIsPreload = false;
        _preloadFailed = false;
        if (kDebugMode) {
          debugPrint('[ADMOST] ${format.name} loaded (${args['network']})');
        }
      case AdmostAdEvent.failedToLoad:
        // Always logged — a release-build failure is otherwise invisible.
        debugPrint(
          '[ADMOST] ${format.name} load failed: '
          '${args['errorCode']} ${args['errorMessage']}',
        );
        // A preload's outcome is reported by the coordinator.
        recordLoadFailure(zoneId, args, count: !_loadIsPreload);
        _loaded = false;
        _loadStartedAt = null;
        _preloadFailed = _loadIsPreload;
        _loadIsPreload = false;
      case AdmostAdEvent.opened:
        _opened = true;
        isShowingAd = true;
        AdPreloadSignals.startupAdReleased.value = true;
      case AdmostAdEvent.completed:
        if (format == PreloadFormat.rewarded && !_earned) {
          _earned = true;
          _onEarned?.call();
        }
      case AdmostAdEvent.dismissed:
        isShowingAd = false;
        _loaded = false;
        _loadStartedAt = null;
        _onDismissed?.call();
        _complete(format == PreloadFormat.rewarded ? _earned : true);
        AdPreloadSignals.markUsed(format);
      case AdmostAdEvent.failedToShow:
        debugPrint(
          '[ADMOST] ${format.name} show failed: '
          '${args['errorCode']} ${args['errorMessage']}',
        );
        isShowingAd = false;
        _loaded = false;
        _loadStartedAt = null;
        _complete(false);
      default:
        break;
    }
  }

  /// Reports a failed load to the [AdRequestThrottle]: a rate-limit answer
  /// rests the zone, a connection error re-checks the internet, and any other
  /// failure ([count]) escalates the zone's backoff.
  static void recordLoadFailure(
    String zoneId,
    Map<String, dynamic> args, {
    bool count = true,
  }) {
    final code = args['errorCode']?.toString();
    final message = args['errorMessage']?.toString();
    if (AdErrorNormalizer.errorNameFor(code, message) ==
        AdErrorNormalizer.tooManyRequests) {
      AdRequestThrottle.backOff(zoneId);
    } else if (AdErrorNormalizer.categoryFor(code, message) ==
        AdFailureCategory.network) {
      // Internet may be gone without the interface changing: verify.
      AdNetworkStatus.reportConnectionError();
    } else if (count) {
      AdRequestThrottle.recordFailure(zoneId);
    }
  }
}
