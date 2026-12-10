import 'dart:async';

import 'package:flutter/foundation.dart';

/// Whether an ad request may go out right now: only while the device has
/// *verified* internet access (`ConnectivityService` reaches a known host —
/// an interface being up is not enough).
///
/// Every ad request checks this first — the SDK init, every full-screen load
/// (through `AdRequestThrottle.tryAcquire`), the preloads, and the banner /
/// native slots — so an offline device never sends one. Until the app has
/// bound a source ([bind]) and the first check has answered, it is `false`.
abstract final class AdNetworkStatus {
  static bool Function() _isOnline = () => false;
  static Future<bool> Function() _recheck = () async => false;

  /// Shortest gap between two re-checks caused by ad connection errors, so a
  /// burst of failing slots costs one check, not one each.
  static const Duration recheckFloor = Duration(seconds: 10);
  static DateTime? _lastErrorRecheck;

  /// Wires in the app's connectivity source: [isOnline] reads the latest
  /// verified state synchronously, [recheck] verifies it again now.
  static void bind({
    required bool Function() isOnline,
    required Future<bool> Function() recheck,
  }) {
    _isOnline = isOnline;
    _recheck = recheck;
  }

  static bool get isOnline => _isOnline();

  /// Verifies connectivity now and returns the result.
  static Future<bool> recheck() => _recheck();

  /// An ad request failed with a connection error. The device may have lost
  /// internet without its Wi‑Fi / mobile interface changing (which is all the
  /// platform reports), so verify again — if it really is offline, every
  /// further ad request stops until it is back.
  static void reportConnectionError() {
    final now = DateTime.now();
    final last = _lastErrorRecheck;
    if (last != null && now.difference(last) < recheckFloor) return;
    _lastErrorRecheck = now;
    debugPrint('[AD_NETWORK] connection error — re-checking internet');
    unawaited(_recheck());
  }

  @visibleForTesting
  static void reset() {
    _isOnline = () => false;
    _recheck = () async => false;
    _lastErrorRecheck = null;
  }
}
