import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';

/// Creates a one-shot timer. Injectable so tests can drive time by hand.
typedef AdTimerFactory = Timer Function(Duration delay, void Function() fire);

Timer _realTimer(Duration delay, void Function() fire) => Timer(delay, fire);

/// The turnstile every banner / native widget passes before it mounts an
/// AdMost platform view.
///
/// Mounting `AdmostBannerHost` / `AdmostNativeHost` starts a request natively
/// the moment the view is created, and Dart cannot cancel it afterwards, so
/// the throttle has to be consulted *before* the mount, not at it. The gate
/// does that for every mount path (first mount, retry after a failure, the
/// fresh view after a long cover):
///
///  * A widget that will adopt an ad the preload pool already warmed (loaded
///    or still loading) is not asking AdMost for anything new: it goes at
///    once ([reserve] with `adoptsWarm: true` ⇒ [Duration.zero]).
///  * Any other widget waits until [AdRequestThrottle] would accept a
///    request for its zone ([waitFor]: the healthy 2 s floor while the zone
///    answers, the default floor and the failure backoff while it does not)
///    **and** until its turn in a per-zone queue ([spacing] apart), so slots
///    mounting together (a tab switch, a list scrolled past two ads) take
///    turns instead of hitting the zone in one burst.
///  * When the wait is over the widget calls [claim]: the throttle is asked
///    again (another request may have gone out meanwhile, or the zone may
///    have failed) and the widget either mounts now or is queued again.
///    Each wait is bounded by the throttle's longest backoff (60 s), so a
///    slot on a dead zone polls at most once a minute, never in a tight loop.
///
/// A slot granted its turn notes the zone in the throttle straight away, so
/// two slots whose timers fire in the same frame cannot both mount. The host
/// notes it again when the view is created ([AdRequestThrottle.note]).
///
/// Per-widget timing (the timer, re-claiming, cancelling on dispose) lives in
/// [AdMountWaiter].
abstract final class AdMountGate {
  /// The least time between two queued mounts on one zone.
  static const Duration spacing = Duration(seconds: 2);

  /// When the next queued mount on each zone may go.
  static final Map<String, DateTime> _nextFree = <String, DateTime>{};

  /// Overridable clock, for tests (set it together with
  /// `AdRequestThrottle.now` so both move together).
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// How long until [AdRequestThrottle] would accept a mount on [zoneId]:
  /// the short [AdRequestThrottle.healthyInterval] floor while the zone is
  /// answering, the default floor (and the failure backoff) while it fails.
  static Duration waitFor(String zoneId) => AdRequestThrottle.waitFor(
    zoneId,
    interval: AdRequestThrottle.isHealthy(zoneId)
        ? AdRequestThrottle.healthyInterval
        : null,
  );

  /// Takes a turn on [zoneId] and returns how long the caller must wait
  /// before it calls [claim] (or, for [Duration.zero], mounts right away).
  ///
  /// [adoptsWarm]: the widget will adopt an already warmed (or still
  /// loading) preloaded ad — not a new request, so it never waits and takes
  /// no turn.
  static Duration reserve(String zoneId, {required bool adoptsWarm}) {
    if (adoptsWarm) return Duration.zero;
    final t = now();
    final throttleAt = t.add(waitFor(zoneId));
    final queued = _nextFree[zoneId];
    final start = queued != null && queued.isAfter(throttleAt)
        ? queued
        : throttleAt;
    _nextFree[zoneId] = start.add(spacing);
    final wait = start.difference(t);
    if (wait <= Duration.zero) {
      // Mounting now: count it at once so a widget claiming in the same
      // frame waits behind it.
      AdRequestThrottle.note(zoneId);
      return Duration.zero;
    }
    return wait;
  }

  /// Called when a reserved wait is over. [Duration.zero]: mount now (the
  /// request is counted). Otherwise the throttle still refuses — something
  /// else asked the zone meanwhile, or it failed — and the caller has been
  /// queued again: wait the returned time, then [claim] again.
  static Duration claim(String zoneId) {
    if (waitFor(zoneId) <= Duration.zero) {
      AdRequestThrottle.note(zoneId);
      return Duration.zero;
    }
    return reserve(zoneId, adoptsWarm: false);
  }

  @visibleForTesting
  static void resetAll() {
    _nextFree.clear();
    now = DateTime.now;
  }
}

/// One widget's wait at the [AdMountGate]: reserves a turn, re-claims when
/// the timer fires until the zone is free, then calls `onTurn` once.
/// Starting a new wait or [cancel] drops the previous one; call [cancel]
/// from `dispose`.
class AdMountWaiter {
  AdMountWaiter({AdTimerFactory? timer}) : _createTimer = timer ?? _realTimer;

  final AdTimerFactory _createTimer;
  Timer? _timer;
  int _ticket = 0;

  /// Whether a wait is in progress.
  bool get isWaiting => _timer != null;

  /// Waits for [zoneId]'s turn (see [AdMountGate.reserve]) and then calls
  /// [onTurn] — synchronously when there is no wait.
  void wait(
    String zoneId, {
    required bool adoptsWarm,
    required VoidCallback onTurn,
  }) {
    cancel();
    final ticket = _ticket;
    final delay = AdMountGate.reserve(zoneId, adoptsWarm: adoptsWarm);
    if (delay == Duration.zero) {
      onTurn();
      return;
    }
    _schedule(zoneId, delay, ticket, onTurn);
  }

  void _schedule(
    String zoneId,
    Duration delay,
    int ticket,
    VoidCallback onTurn,
  ) {
    _timer = _createTimer(delay, () {
      if (ticket != _ticket) return;
      _timer = null;
      final again = AdMountGate.claim(zoneId);
      if (again == Duration.zero) {
        onTurn();
      } else {
        _schedule(zoneId, again, ticket, onTurn);
      }
    });
  }

  /// Drops the wait in progress, if any; its `onTurn` is never called.
  void cancel() {
    _ticket++;
    _timer?.cancel();
    _timer = null;
  }
}

/// Which warmed (preloaded) ads a slot has just chosen to adopt.
///
/// Two slots that decide in the same frame would both see the same loaded
/// tag; the second one's `take()` then finds nothing and the host starts a
/// fresh request that never went through [AdMountGate] — the burst this
/// layer exists to prevent. A slot therefore claims a tag in the same
/// synchronous step it picks it (Dart is single-threaded, so a check followed
/// by a claim with no `await` between cannot interleave), and other slots
/// skip claimed tags. A claim lapses on its own after [holdFor] — long enough
/// for the host to mount and take the ad — so nothing needs releasing on every
/// path; a slot that gives up releases early with [release].
abstract final class WarmAdClaims {
  static const Duration holdFor = Duration(seconds: 5);

  static final Map<String, DateTime> _claims = <String, DateTime>{};

  /// Overridable clock, for tests.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static String _key(String zoneId, String tag) => '$zoneId|$tag';

  static bool isClaimed(String zoneId, String tag) {
    final until = _claims[_key(zoneId, tag)];
    if (until == null) return false;
    if (until.isAfter(now())) return true;
    _claims.remove(_key(zoneId, tag));
    return false;
  }

  /// Claims [tag] on [zoneId]; `false` when another slot already holds it.
  static bool tryClaim(String zoneId, String tag) {
    if (isClaimed(zoneId, tag)) return false;
    _claims[_key(zoneId, tag)] = now().add(holdFor);
    return true;
  }

  static void release(String zoneId, String? tag) {
    if (tag == null) return;
    _claims.remove(_key(zoneId, tag));
  }

  @visibleForTesting
  static void reset() {
    _claims.clear();
    now = DateTime.now;
  }
}
