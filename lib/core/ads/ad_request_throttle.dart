import 'package:flutter/foundation.dart';

import 'package:fluentta_ai/core/ads/ad_network_status.dart';

/// The single gate every AdMost zone request passes through — full-screen
/// preloads and on-demand loads, banner / native preloads, and the banner /
/// native widgets that are about to mount a platform view (which starts its
/// own request the moment it mounts).
///
/// AdMost rate-limits repeated S2S bidding requests per zone and answers the
/// excess with `Too many S2S bidding request for zone`, which surfaces to us
/// as a plain `AD_ERROR_NO_FILL`. A zone in that state keeps failing, so a
/// flood of requests suppresses fills instead of finding one. The gate keeps
/// each zone's traffic low and self-correcting:
///
///  * **One state per zone.** Tags are ignored: the five native pool tags,
///    the fallback tag and an on-demand tag all share the one zone, so they
///    share one floor and one failure count. (Keying by zone + tag let
///    several tags hit the same zone at once.)
///  * **A floor between requests** ([minInterval], or a caller's shorter
///    `interval` for a healthy zone that is being filled in a row).
///  * **Escalating backoff while a zone keeps failing** — [backoffFor]:
///    5, 10, 20, 40, then 60 s. Any success resets it
///    ([recordSuccess]). The floor never undercuts the backoff, so a caller's
///    short `interval` only ever speeds up a zone that is answering.
///  * **A rest after an explicit rate-limit answer** ([backOff]).
///  * **No request at all while offline** ([AdNetworkStatus]).
///
/// Callers that are refused should wait [waitFor] rather than poll.
abstract final class AdRequestThrottle {
  /// Default floor between two requests to one zone. AdMost's limiter works
  /// on a few-second window; 6 s clears it with margin.
  static const Duration minInterval = Duration(seconds: 6);

  /// A shorter floor for slots that mount a banner / native widget or fill a
  /// pool on a zone that is answering (no failures in a row). Ignored while
  /// the zone is failing: the backoff governs then.
  static const Duration healthyInterval = Duration(seconds: 2);

  /// How long a zone rests after AdMost answered `AD_ERROR_TOO_MANY_REQUEST`.
  static const Duration rateLimitBackoff = Duration(seconds: 10);

  /// Wait after the n-th failure in a row (1-based): 5, 10, 20, 40, then 60 s.
  static const List<Duration> _backoffSteps = [
    Duration(seconds: 5),
    Duration(seconds: 10),
    Duration(seconds: 20),
    Duration(seconds: 40),
    Duration(seconds: 60),
  ];

  /// The wait that follows [failures] failures in a row (`0` ⇒ none).
  static Duration backoffFor(int failures) {
    if (failures <= 0) return Duration.zero;
    final i = failures - 1;
    return i < _backoffSteps.length ? _backoffSteps[i] : _backoffSteps.last;
  }

  static final Map<String, _ZoneState> _zones = <String, _ZoneState>{};

  /// Overridable clock, for tests.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static _ZoneState _zone(String zoneId) =>
      _zones.putIfAbsent(zoneId, _ZoneState.new);

  /// Records a request for [zoneId] and returns whether it may proceed —
  /// never while offline, while the zone rests after a rate-limit answer, or
  /// inside the zone's floor / failure backoff.
  ///
  /// [tag] only labels debug output: the state is per zone. [interval]
  /// overrides the default [minInterval] floor for callers that deliberately
  /// go faster on a healthy zone; it never shortens a failure backoff.
  ///
  /// [onDemand] is for a request a user is waiting on right now (a load
  /// behind a "loading ad" popup, the startup app-open): it ignores the
  /// failure backoff — an empty zone is still worth one try for someone
  /// waiting — but still honours the floor and an explicit rate-limit rest.
  static bool tryAcquire(
    String zoneId, {
    String? tag,
    Duration? interval,
    bool onDemand = false,
  }) {
    if (!AdNetworkStatus.isOnline) {
      if (!kReleaseMode) {
        debugPrint('[AD_THROTTLE] dropped request for $zoneId — offline');
      }
      return false;
    }
    final wait = waitFor(zoneId, interval: interval, onDemand: onDemand);
    if (wait > Duration.zero) {
      if (!kReleaseMode) {
        debugPrint(
          '[AD_THROTTLE] dropped request for $zoneId'
          '${tag == null ? '' : ' ($tag)'} — wait ${wait.inMilliseconds}ms '
          '(failures=${_zone(zoneId).failures})',
        );
      }
      return false;
    }
    _zone(zoneId).lastRequest = now();
    return true;
  }

  /// How long until [tryAcquire] would accept a request for [zoneId] (zero
  /// when it would accept one now). Offline is not counted: it has no
  /// predictable end.
  static Duration waitFor(
    String zoneId, {
    Duration? interval,
    bool onDemand = false,
  }) {
    final z = _zones[zoneId];
    if (z == null) return Duration.zero;
    final t = now();
    var wait = Duration.zero;

    final restUntil = z.restUntil;
    if (restUntil != null && restUntil.isAfter(t)) {
      wait = restUntil.difference(t);
    }

    final last = z.lastRequest;
    if (last != null) {
      final floor = interval ?? minInterval;
      final until = last.add(floor);
      if (until.isAfter(t)) {
        final w = until.difference(t);
        if (w > wait) wait = w;
      }
    }

    final failedAt = z.lastFailure;
    if (!onDemand && failedAt != null && z.failures > 0) {
      final until = failedAt.add(backoffFor(z.failures));
      if (until.isAfter(t)) {
        final w = until.difference(t);
        if (w > wait) wait = w;
      }
    }
    return wait;
  }

  /// Records that a request went out without gating it — used by paths that
  /// start loading unconditionally (a banner platform view on mount).
  static void note(String zoneId, {String? tag}) {
    _zone(zoneId).lastRequest = now();
  }

  /// Clears the floor for a zone, e.g. after an ad was consumed and the next
  /// one should be warmed immediately. A failure backoff or a rate-limit
  /// rest is kept: those protect the zone, not the caller.
  static void clear(String zoneId, {String? tag}) {
    _zones[zoneId]?.lastRequest = null;
  }

  /// AdMost answered [zoneId] with `AD_ERROR_TOO_MANY_REQUEST`: rest the
  /// whole zone for [duration] so the next request lands after its limiter
  /// has cleared instead of being rejected again.
  static void backOff(String zoneId, [Duration duration = rateLimitBackoff]) {
    _zone(zoneId).restUntil = now().add(duration);
    debugPrint(
      '[AD_THROTTLE] $zoneId rate-limited — resting ${duration.inSeconds}s',
    );
  }

  /// Cuts a zone's failure backoff short, once: the zone is treated as having
  /// failed only once more, so it may be asked again after the first backoff
  /// step. For a request that is about to matter (e.g. the interstitial the
  /// user is moments from needing) when waiting out a long backoff would
  /// lose it. The floor and an explicit rate-limit rest still apply.
  static void expedite(String zoneId) {
    final z = _zones[zoneId];
    if (z == null || z.failures <= 1) return;
    z.failures = 1;
  }

  /// A request to [zoneId] came back with an ad: the zone is answering, so
  /// the failure backoff is reset.
  static void recordSuccess(String zoneId) {
    final z = _zones[zoneId];
    if (z == null) return;
    z.failures = 0;
    z.lastFailure = null;
  }

  /// A request to [zoneId] came back empty or failed: the next one waits
  /// [backoffFor] the new failure count. Call once per finished request.
  static void recordFailure(String zoneId) {
    final z = _zone(zoneId);
    if (z.failures < _backoffSteps.length + 3) z.failures++;
    z.lastFailure = now();
    if (!kReleaseMode) {
      debugPrint(
        '[AD_THROTTLE] $zoneId failure #${z.failures} — next request in '
        '${backoffFor(z.failures).inSeconds}s',
      );
    }
  }

  /// Failures in a row for [zoneId] (zero when it is answering).
  static int failuresFor(String zoneId) => _zones[zoneId]?.failures ?? 0;

  /// Whether [zoneId] has no failure in a row — the condition for using a
  /// shorter [healthyInterval] floor.
  static bool isHealthy(String zoneId) => failuresFor(zoneId) == 0;

  @visibleForTesting
  static void resetAll() {
    _zones.clear();
    now = DateTime.now;
  }
}

class _ZoneState {
  DateTime? lastRequest;
  DateTime? lastFailure;
  DateTime? restUntil;
  int failures = 0;
}
