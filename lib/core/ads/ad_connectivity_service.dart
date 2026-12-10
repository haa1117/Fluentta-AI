import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:http/http.dart' as http;


/// Internet monitor for the ad layer.
///
/// Listens to platform interface changes via [Connectivity], then verifies
/// real internet access with a lightweight HEAD request so Wi‑Fi-without-
/// internet and airplane mode both surface as offline. Debounces rapid
/// flaps to keep the offline dialog from flickering.
class AdConnectivityService {
  AdConnectivityService({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;
  final _controller = StreamController<AdConnectivityStatus>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _debounceTimer;

  /// While offline, how often to check again. The platform only reports
  /// interface changes, so internet coming back on the same Wi‑Fi (or the
  /// router recovering) would otherwise go unnoticed.
  static const Duration offlineRecheckInterval = Duration(seconds: 15);
  Timer? _offlineRecheckTimer;
  AdConnectivityStatus _status = const AdConnectivityStatus(hasInternet: true);

  Stream<AdConnectivityStatus> get stream async* {
    yield _status;
    yield* _controller.stream;
  }

  AdConnectivityStatus get current => _status;

  /// Starts listening — called once from `AdMostService`.
  Future<void> start() async {
    if (_subscription != null) return;
    _subscription = _connectivity.onConnectivityChanged.listen((_) {
      unawaited(_refreshStatus());
    });
    // The very first probe races the native network stack while it's still
    // warming up on cold start, so a lone failure here is not trustworthy.
    // Retry once immediately, and debounce the result like any other
    // transition so a fast follow-up "online" reading from
    // onConnectivityChanged can supersede it before the UI ever reacts.
    var hasInternet = await _probeInternet();
    if (!hasInternet) {
      hasInternet = await _probeInternet();
    }
    _scheduleEmit(hasInternet);
  }

  /// Immediate recheck for the offline dialog's Retry button.
  Future<bool> recheckNow() async {
    _debounceTimer?.cancel();
    await _refreshStatus(debounce: false);
    return _status.hasInternet;
  }

  Future<void> _refreshStatus({bool debounce = true}) async {
    final hasInternet = await _probeInternet();
    if (debounce) {
      _scheduleEmit(hasInternet);
    } else {
      _emit(hasInternet);
    }
  }

  Future<bool> _probeInternet() async {
    try {
      final interfaces = await _connectivity.checkConnectivity();
      final hasInterface =
          interfaces.isNotEmpty &&
          interfaces.any((r) => r != ConnectivityResult.none);
      if (!hasInterface) return false;
      return await _verifyInternetAccess();
    } catch (err) {
      debugPrint('[AdConnectivityService] probe failed: $err');
      return false;
    }
  }

  /// Hosts that prove the device can reach the internet. Probed in parallel
  /// and the first answer wins, so one slow, blocked or down host (a single
  /// `generate_204` endpoint was the only check before) can no longer report
  /// "offline" for a device that is perfectly connected.
  static final List<Uri> _probeUrls = [
    Uri.parse('https://clients3.google.com/generate_204'),
    Uri.parse('https://cp.cloudflare.com/generate_204'),
    Uri.parse('https://www.gstatic.com/generate_204'),
  ];
  static const Duration _probeTimeout = Duration(seconds: 5);

  Future<bool> _verifyInternetAccess() async {
    if (await _probeOnce()) return true;
    // A lone failure right after a network handover (Wi‑Fi ↔ mobile data) or
    // on a flaky link is common — look once more before calling it offline.
    await Future<void>.delayed(const Duration(milliseconds: 700));
    return _probeOnce();
  }

  Future<bool> _probeOnce() {
    final result = Completer<bool>();
    var pending = _probeUrls.length;
    void settle(bool ok) {
      if (result.isCompleted) return;
      if (ok) {
        result.complete(true);
      } else if (--pending == 0) {
        result.complete(false);
      }
    }

    for (final url in _probeUrls) {
      http
          .head(url)
          .timeout(_probeTimeout)
          // Any HTTP answer at all means the network path works; only a
          // transport failure or timeout counts against it.
          .then((response) => settle(response.statusCode < 600))
          .catchError((_) => settle(false));
    }
    return result.future;
  }

  void _scheduleEmit(bool hasInternet) {
    _debounceTimer?.cancel();
    final goingOnline = hasInternet && !_status.hasInternet;
    final delay = goingOnline
        ? const Duration(milliseconds: 400)
        : const Duration(milliseconds: 800);
    _debounceTimer = Timer(delay, () => _emit(hasInternet));
  }

  void _emit(bool hasInternet) {
    _syncOfflineRecheck(hasInternet);
    if (_status.hasInternet == hasInternet && _status.isInitialized) return;
    _status = AdConnectivityStatus(hasInternet: hasInternet, isInitialized: true);
    _controller.add(_status);
    debugPrint('[AdConnectivityService] hasInternet=$hasInternet');
  }

  void _syncOfflineRecheck(bool hasInternet) {
    if (hasInternet) {
      _offlineRecheckTimer?.cancel();
      _offlineRecheckTimer = null;
      return;
    }
    _offlineRecheckTimer ??= Timer.periodic(
      offlineRecheckInterval,
      (_) {
        // Not while the app is hidden; the next tick after it returns checks.
        if (!_appHidden) unawaited(_refreshStatus(debounce: false));
      },
    );
  }

  bool get _appHidden {
    try {
      final state = WidgetsBinding.instance.lifecycleState;
      return state == AppLifecycleState.hidden ||
          state == AppLifecycleState.paused;
    } catch (_) {
      return false; // no binding (a plain unit test)
    }
  }

  void dispose() {
    _offlineRecheckTimer?.cancel();
    _debounceTimer?.cancel();
    _subscription?.cancel();
    _controller.close();
  }
}

/// Snapshot emitted by [AdConnectivityService] — the single source of truth for
/// whether the device currently has usable internet access (not merely a
/// Wi‑Fi/mobile interface without upstream connectivity).
class AdConnectivityStatus {
  const AdConnectivityStatus({
    required this.hasInternet,
    this.isInitialized = false,
  });

  final bool hasInternet;
  final bool isInitialized;

  /// Internet access confirmed by an actual check. [hasInternet] alone starts
  /// out `true` before the first check has answered; anything that must not
  /// touch the network unverified (ad requests) uses this instead.
  bool get isVerifiedOnline => isInitialized && hasInternet;

  AdConnectivityStatus copyWith({bool? hasInternet, bool? isInitialized}) {
    return AdConnectivityStatus(
      hasInternet: hasInternet ?? this.hasInternet,
      isInitialized: isInitialized ?? this.isInitialized,
    );
  }
}
