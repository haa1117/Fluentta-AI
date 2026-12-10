import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:admost_flutter_plugin/admost.dart';
import 'package:fluentta_ai/core/crash/crash_reporter.dart';
import 'package:fluentta_ai/core/ads/ad_connectivity_service.dart';
import 'package:fluentta_ai/core/ads/ad_network_status.dart';
import 'package:fluentta_ai/core/ads/ad_placement.dart';
import 'package:fluentta_ai/core/ads/ad_preload_coordinator.dart';
import 'package:fluentta_ai/core/ads/ad_preload_drivers.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/admost_config.dart';
import 'package:fluentta_ai/core/ads/full_screen_ad_slot.dart';
import 'package:fluentta_ai/core/consent/consent_service.dart';
import 'package:fluentta_ai/core/network/network_status.dart';
import 'package:fluentta_ai/core/remote_config/app_remote_config.dart';
import 'package:fluentta_ai/core/storage/local_storage.dart';
import 'package:fluentta_ai/data/models/ads_remote_config.dart';
import 'package:fluentta_ai/data/repositories/ads_config_repository.dart';
import 'package:fluentta_ai/widgets/ads/ad_loading_overlay.dart';

/// Central AdMost manager: singleton init + retry, Firestore toggles,
/// preloading, show-rate / min-interval gating, and full-screen display.
class AdMostService extends ChangeNotifier {
  AdMostService._();

  static final AdMostService instance = AdMostService._();

  final AdsConfigRepository _configRepository = AdsConfigRepository();
  final Random _random = Random();

  LocalStorage? _localStorage;
  AdsRemoteConfig _config = AdsRemoteConfig.defaults();
  bool _initialized = false;

  /// [_config] holds real settings (saved or fetched), not the defaults.
  bool _configKnown = false;

  /// The user declined ad consent, so no slot will ever fill.
  bool _consentDenied = false;

  final Map<AdPlacement, DateTime> _lastShownAt = {};
  final Map<AdPlacement, bool> _showRateDecisions = {};
  DateTime? _lastFullscreenShownAt;

  /// Maximum time any ad request (banner, native, interstitial, rewarded)
  /// may take before we give up and continue without it.
  static const adLoadTimeout = Duration(seconds: 10);

  static const _rewardedCooldown = Duration(seconds: 30);
  static const _interstitialCooldown = Duration(seconds: 40);

  /// How far ahead of the interstitial cooldown's end its refill is requested.
  static const _interstitialRefillLead = Duration(seconds: 15);

  static const _initTimeout = Duration(seconds: 12);

  /// The whole startup ad sequence (consent, SDK start, ad load) must finish
  /// within this; the splash never waits longer.
  static const startupBudget = Duration(seconds: 20);

  /// Longest wait for the startup app-open ad itself.
  static const _appOpenLoadTimeout = Duration(seconds: 12);

  final _interstitial = FullScreenAdSlot(
    format: PreloadFormat.interstitial,
    zoneId: AdMostConfig.interstitialZoneId,
  );
  final _appOpen = FullScreenAdSlot(
    format: PreloadFormat.appOpen,
    zoneId: AdMostConfig.appOpenZoneId,
  );
  final _rewarded = FullScreenAdSlot(
    format: PreloadFormat.rewarded,
    zoneId: AdMostConfig.rewardedZoneId,
  );

  late final _preloader = AdPreloadCoordinator(
    drivers: {
      PreloadFormat.oldNative: InlinePreloadDriver(
        zoneId: AdMostConfig.nativeZoneId,
        isNative: true,
      ),
      PreloadFormat.banner: InlinePreloadDriver(
        zoneId: AdMostConfig.bannerZoneId,
        isNative: false,
      ),
      PreloadFormat.interstitial: FullScreenPreloadDriver(
        _interstitial,
        refillDelay: _interstitialRefillDelay,
      ),
      PreloadFormat.rewarded: FullScreenPreloadDriver(_rewarded),
    },
    enabled: _formatEnabled,
    ready: _canPreload,
    startGap: () => _config.preloadStartGap,
  );

  // SDK init + retry: 5, 10, 20, 40 s, then every 60 s, and at once when
  // connectivity comes back or the app returns to the foreground.
  static const _initRetrySeconds = [5, 10, 20, 40, 60];
  bool _sdkReady = false;
  bool _starting = false;
  int _initFailures = 0;
  Timer? _initRetryTimer;
  AppLifecycleListener? _lifecycle;
  final _connectivity = AdConnectivityService();

  AdsRemoteConfig get config => _config;
  bool get isInitialized => _initialized;

  bool get _isPremiumUser => _localStorage?.isPremium ?? false;

  /// Learns which slots are on before consent and the SDK are done, so their
  /// shimmer shows with the screen. Requests no ad. Call before `runApp`.
  void prepareSlots({required LocalStorage localStorage}) {
    if (kIsWeb || !AdMostConfig.isConfigured) return;
    _localStorage = localStorage;
    unawaited(() async {
      final config =
          await _configRepository.fetchSaved() ??
          await _configRepository.fetch();
      if (_initialized) return;
      _applyConfig(config);
      notifyListeners();
    }());
  }

  /// Takes [config]; a show-rate roll stands until its rate changes, so a
  /// slot already on screen isn't rolled away.
  void _applyConfig(AdsRemoteConfig config) {
    _showRateDecisions.removeWhere(
      (placement, _) =>
          config.settingsFor(placement).showRate !=
          _config.settingsFor(placement).showRate,
    );
    _config = config;
    _configKnown = true;
  }

  Future<void> initialize({required LocalStorage localStorage}) async {
    if (kIsWeb || _initialized || _lifecycle != null) return;

    _localStorage = localStorage;

    // UMP consent + iOS ATT must finish before the first ad request.
    final canRequestAds = await ConsentService.instance.gatherConsent();
    if (!canRequestAds) {
      // Retry if the user later changes their choice in Privacy Settings.
      ConsentService.instance.addListener(_retryAfterConsentChange);
      _consentDenied = true;
      notifyListeners();
      return;
    }
    _consentDenied = false;

    if (!AdMostConfig.isConfigured) {
      debugPrint('AdMostService: no AdMost IDs for this build — ads are off.');
      AdPreloadSignals.startupAdReleased.value = true;
      return;
    }

    _lifecycle ??= AppLifecycleListener(onResume: _retryStart);
    AdPreloadSignals.onboardingReleaseSlide =
        () => _config.onboardingReleaseSlide;
    _watchConnectivity();
    await _start();
  }

  /// Every ad request needs *verified* internet, not just an interface.
  void _watchConnectivity() {
    AdNetworkStatus.bind(
      isOnline: () =>
          NetworkStatus.lastKnownOnline &&
          _connectivity.current.isVerifiedOnline,
      recheck: _connectivity.recheckNow,
    );
    _connectivity.stream.listen((_) {
      if (_initialized) {
        notifyListeners();
        _preloader.onSignal();
      } else if (AdNetworkStatus.isOnline) {
        _retryStart();
      }
    });
    unawaited(_connectivity.start());
  }

  /// Retries a start that failed, unless it makes no sense right now.
  void _retryStart() {
    final state = WidgetsBinding.instance.lifecycleState;
    final foreground = state == null || state == AppLifecycleState.resumed;
    // _lifecycle is only set once consent allows ads.
    if (_lifecycle == null || _isPremiumUser || !foreground) return;
    unawaited(_start());
  }

  Future<void> _start() async {
    if (_initialized || _starting) return;
    _starting = true;
    _initRetryTimer?.cancel();
    try {
      if (!await _initSdk()) {
        final i = min(_initFailures++, _initRetrySeconds.length - 1);
        _initRetryTimer = Timer(
          Duration(seconds: _initRetrySeconds[i]),
          _retryStart,
        );
        notifyListeners();
        return;
      }
      await _onSdkReady();
    } finally {
      _starting = false;
    }
  }

  Future<bool> _initSdk() async {
    if (_sdkReady) return true;
    if (!AdNetworkStatus.isOnline && !await AdNetworkStatus.recheck()) {
      return false; // connectivity coming back retries
    }
    try {
      // Ask for consent state only here: UMP has finished by now.
      final consent = ConsentService.instance;
      final consented = !consent.gdprApplies || consent.gdprConsented;
      Admost.setCustomVendors({'ADMOST': consented});
      Admost.setCanRequestAds(true);

      final call = Admost.initialize(
        appId: AdMostConfig.appId,
        userConsent: consented ? '1' : '0',
        subjectToGDPR: consent.gdprApplies ? '1' : '0',
      );
      // The native init keeps going after we stop waiting; if it finishes
      // late, use it instead of waiting for the next retry.
      unawaited(
        call.then((ok) {
          if (!ok || _sdkReady) return;
          _sdkReady = true;
          if (!_starting) unawaited(_start());
        }),
      );
      final ok = await call.timeout(_initTimeout, onTimeout: () => false);
      if (!ok) {
        // Always logged — otherwise ads would be off for no visible reason.
        debugPrint(
          'AdMostService: init failed: ${Admost.lastInitErrorCode ?? 'timeout'}',
        );
      }
      return ok;
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'AdMostService: init');
      debugPrint('AdMostService: init failed: $error\n$stack');
      return false;
    }
  }

  Future<void> _onSdkReady() async {
    _applyConfig(await _configRepository.fetch());

    if (kDebugMode) {
      debugPrint('AdMost initialized. masterEnabled=${_config.masterEnabled}');
      debugPrint('Using test zones: ${AdMostConfig.useTestIds}');
      for (final placement in AdPlacement.values) {
        final settings = _config.settingsFor(placement);
        debugPrint(
          '${placement.firestoreKey}: enabled=${settings.enabled}, '
          'showRate=${settings.showRate}',
        );
      }
    }

    _configRepository.startListening((updated) {
      _applyConfig(updated);
      notifyListeners();
      _preloader.reconcile();
    });

    _initialized = true;
    notifyListeners();
    _preloader.start();
  }

  void _retryAfterConsentChange() {
    final storage = _localStorage;
    if (_initialized || storage == null) return;
    if (!ConsentService.instance.canRequestAds) return;
    ConsentService.instance.removeListener(_retryAfterConsentChange);
    unawaited(initialize(localStorage: storage));
  }

  /// Call when Pro status changes (purchase, restore, debug toggle, logout).
  void refreshAfterEntitlementsChange() {
    if (!_initialized) {
      notifyListeners();
      _retryStart();
      return;
    }

    _showRateDecisions.clear();
    notifyListeners();
    _preloader.reconcile();
  }

  void disposeService() {
    _configRepository.dispose();
    _preloader.dispose();
    _initialized = false;
  }

  /// Whether this placement should render an ad slot (Firestore + premium + rate).
  ///
  /// [requireOnline] is false for rewarded CTAs that should stay visible offline
  /// so we can prompt the learner to connect, then play the ad.
  bool shouldDisplay(AdPlacement placement, {bool requireOnline = true}) {
    if (kIsWeb || !_initialized) return false;
    return _isAllowed(placement, requireOnline: requireOnline);
  }

  /// Whether a banner / native slot takes its place on screen. Unlike
  /// [shouldDisplay] it doesn't wait for the SDK: the slot shows its shimmer
  /// meanwhile.
  bool shouldShowSlot(AdPlacement placement) {
    if (kIsWeb || !AdMostConfig.isConfigured) return false;
    if (!_configKnown || _consentDenied) return false;
    return _isAllowed(placement);
  }

  bool _isAllowed(AdPlacement placement, {bool requireOnline = true}) {
    if (requireOnline && !NetworkStatus.lastKnownOnline) return false;
    if (!AppRemoteConfig.instance.adsMasterEnabled) return false;
    if (!_config.masterEnabled) return false;
    if (_isPremiumUser) return false;

    final settings = _config.settingsFor(placement);
    if (!settings.enabled) return false;

    if (!kDebugMode) {
      final showAllowed = _showRateDecisions.putIfAbsent(
        placement,
        () => _passesShowRate(settings.showRate),
      );
      if (!showAllowed) return false;
    }

    if (placement.isInterstitial || placement.isRewarded) {
      if (!_passesFullscreenCooldown(placement)) return false;
      if (!_passesMinInterval(placement, settings.minIntervalSeconds)) {
        return false;
      }
    }

    return true;
  }

  /// Debug helper — why a placement is hidden.
  String displayBlockReason(AdPlacement placement) {
    if (kIsWeb) return 'web platform';
    if (!_initialized) return 'not initialized';
    if (!NetworkStatus.lastKnownOnline) return 'offline';
    if (!AppRemoteConfig.instance.adsMasterEnabled) {
      return 'remote_config ads_master_enabled=false';
    }
    if (!_config.masterEnabled) return 'masterEnabled=false';
    if (_isPremiumUser) return 'premium user';

    final settings = _config.settingsFor(placement);
    if (!settings.enabled) return 'placement disabled in Firestore';

    final showAllowed = _showRateDecisions[placement];
    if (showAllowed == false) return 'showRate blocked';

    if (placement.isInterstitial || placement.isRewarded) {
      if (!_passesFullscreenCooldown(placement)) {
        return placement.isRewarded
            ? '30s rewarded cooldown'
            : '40s interstitial cooldown';
      }
      if (!_passesMinInterval(placement, settings.minIntervalSeconds)) {
        return 'minInterval active';
      }
    }

    return 'allowed';
  }

  void recordImpression(AdPlacement placement) {
    _lastShownAt[placement] = DateTime.now();
    // The app-open ad shares the interstitials' cooldown.
    if (placement.isInterstitial ||
        placement.isRewarded ||
        placement.isAppOpen) {
      _lastFullscreenShownAt = DateTime.now();
    }
  }

  /// Shows a rewarded ad when allowed. Returns true if user earned reward.
  Future<bool> showRewarded(
    AdPlacement placement, {
    required VoidCallback onReward,
  }) async {
    if (!shouldDisplay(placement)) return false;

    AdLoadingOverlay.show();
    try {
      if (!await _rewarded.ensureLoaded(adLoadTimeout)) return false;
    } finally {
      AdLoadingOverlay.hide();
    }

    return _rewarded.show(
      placement.firestoreKey,
      onEarned: () {
        recordImpression(placement);
        onReward();
      },
    );
  }

  /// Whether the splash should try the app-open ad. True while the remote
  /// config is still unknown.
  bool get mayShowAppOpen {
    if (kIsWeb || !AdMostConfig.isConfigured || _consentDenied) return false;
    if (AdMostConfig.appOpenZoneId.isEmpty) return false;
    if (!_configKnown) return !_isPremiumUser;
    return _isAllowed(AdPlacement.appOpenStartup);
  }

  /// Waits until ads can be requested; `false` as soon as that is ruled out.
  Future<bool> _untilReadyForAppOpen(Duration timeout) async {
    bool? verdict() {
      if (!mayShowAppOpen) return false;
      if (_initialized) return true;
      return _initFailures > 0 ? false : null;
    }

    final done = Completer<bool>();
    void check() {
      final result = verdict();
      if (result != null && !done.isCompleted) done.complete(result);
    }

    addListener(check);
    check();
    try {
      return await done.future.timeout(timeout, onTimeout: () => false);
    } finally {
      removeListener(check);
    }
  }

  /// Shows the startup app-open ad on the splash, loading it on demand.
  /// Resolves once it has closed, or with `false` when there is none to show.
  ///
  /// [readyToShow] runs once the ad is loaded, so the splash can finish its
  /// own work; [onBeforeShow] fires right before the ad covers the screen. An
  /// ad that loaded while the app was away is shown when the user is back.
  Future<bool> showStartupAppOpen({
    required Future<void> Function() readyToShow,
    required VoidCallback onBeforeShow,
  }) async {
    const placement = AdPlacement.appOpenStartup;
    final deadline = DateTime.now().add(startupBudget);
    Duration remaining() => deadline.difference(DateTime.now());

    if (!await _untilReadyForAppOpen(remaining())) return false;
    if (!shouldDisplay(placement)) return false;

    final left = remaining();
    if (left < const Duration(seconds: 1)) return false;
    final loaded = await _appOpen.ensureLoaded(
      left < _appOpenLoadTimeout ? left : _appOpenLoadTimeout,
      retry: false,
    );
    if (!loaded) return false;

    await readyToShow();
    await FullScreenAdSlot.untilForeground();
    // The account sync may have just revealed a premium user.
    if (!shouldDisplay(placement)) return false;

    onBeforeShow();
    return _appOpen.show(
      placement.firestoreKey,
      onDismissed: () => recordImpression(placement),
    );
  }

  /// PRD 4.4 / 8.2 — show an interstitial after every 3rd lesson completion
  /// (free tier only). The min-interval gate on the placement still applies.
  Future<void> maybeShowLessonInterstitial() async {
    final storage = _localStorage;
    if (storage == null || _isPremiumUser) return;

    const lessonsPerInterstitial = 3;
    final count = storage.lessonsSinceInterstitial + 1;
    if (count < lessonsPerInterstitial) {
      await storage.setLessonsSinceInterstitial(count);
      return;
    }

    // showInterstitial shows the blocking loading overlay and waits up to
    // [adLoadTimeout] if the ad isn't cached yet.
    if (await showInterstitial(AdPlacement.lessonInterstitial)) {
      await storage.setLessonsSinceInterstitial(0);
    } else {
      // Keep the tally so we retry after the next lesson.
      await storage.setLessonsSinceInterstitial(count);
    }
  }

  /// Shows a preloaded interstitial. Returns when dismissed or if show fails.
  Future<bool> showInterstitial(AdPlacement placement) async {
    if (!shouldDisplay(placement)) return false;

    AdLoadingOverlay.show();
    final bool loaded;
    try {
      loaded = await _interstitial.ensureLoaded(adLoadTimeout);
    } finally {
      AdLoadingOverlay.hide();
    }

    if (!loaded) return false;

    final shown = _interstitial.show(
      placement.firestoreKey,
      onDismissed: () => recordImpression(placement),
    );
    return shown.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        if (kDebugMode) {
          debugPrint('Interstitial show timed out [$placement]');
        }
        return false;
      },
    );
  }

  /// Whether [format] may preload: its Firestore switch and any placement on.
  bool _formatEnabled(PreloadFormat format) {
    final switchedOn = switch (format) {
      PreloadFormat.oldNative => _config.oldNativePreloading,
      PreloadFormat.banner => _config.bannerPreloading,
      PreloadFormat.interstitial => _config.interstitialPreloading,
      PreloadFormat.rewarded => _config.rewardedPreloading,
      PreloadFormat.appOpen => false,
    };
    if (!switchedOn) return false;
    return AdPlacement.values.any((placement) {
      final matches = switch (format) {
        PreloadFormat.oldNative => placement.isNative,
        PreloadFormat.banner => placement.isBanner,
        PreloadFormat.interstitial => placement.isInterstitial,
        PreloadFormat.rewarded => placement.isRewarded,
        PreloadFormat.appOpen => placement.isAppOpen,
      };
      return matches && _config.settingsFor(placement).enabled;
    });
  }

  bool _canPreload() {
    final state = WidgetsBinding.instance.lifecycleState;
    final foreground =
        state == null ||
        state == AppLifecycleState.resumed ||
        FullScreenAdSlot.isShowingAd;
    return foreground &&
        _initialized &&
        !_isPremiumUser &&
        AdNetworkStatus.isOnline &&
        AppRemoteConfig.instance.adsMasterEnabled &&
        _config.masterEnabled;
  }

  /// No point requesting an interstitial that can't be shown yet: the refill
  /// lands shortly before the cooldown ends.
  Duration _interstitialRefillDelay() {
    final last = _lastFullscreenShownAt;
    if (last == null) return Duration.zero;
    final delay =
        _interstitialCooldown -
        DateTime.now().difference(last) -
        _interstitialRefillLead;
    return delay.isNegative ? Duration.zero : delay;
  }

  bool _passesShowRate(double rate) {
    if (rate >= 1) return true;
    if (rate <= 0) return false;
    return _random.nextDouble() <= rate;
  }

  Duration _cooldownFor(AdPlacement placement) {
    if (placement.isRewarded) return _rewardedCooldown;
    return _interstitialCooldown;
  }

  bool _passesFullscreenCooldown(AdPlacement placement) {
    final last = _lastFullscreenShownAt;
    if (last == null) return true;
    return DateTime.now().difference(last) >= _cooldownFor(placement);
  }

  bool _passesMinInterval(AdPlacement placement, int minSeconds) {
    if (minSeconds <= 0) return true;
    final last = _lastShownAt[placement];
    if (last == null) return true;
    return DateTime.now().difference(last).inSeconds >= minSeconds;
  }
}
