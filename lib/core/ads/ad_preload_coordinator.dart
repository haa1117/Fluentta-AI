import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:fluentta_ai/core/crash/crash_reporter.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/ad_network_status.dart';
import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';

/// One format's connection to its ad stack — what the coordinator needs to
/// look at and nudge, without knowing about AdMost.
abstract interface class PreloadDriver {
  /// State of the warmed ad right now. For a pool, `loaded` only when every
  /// one of its first [slots] ads (`null` = all of them) is ready.
  Future<PreloadStatus> status({int? slots});

  /// State of the ad the last successful [start] requested — what the
  /// coordinator waits on and reports to [AdRequestThrottle]. For a format
  /// that keeps one ad this is just [status]; for a pool, it is the one ad
  /// being warmed.
  Future<PreloadStatus> startedStatus();

  /// Requests one warm ad (for a pool: the next empty one of its first
  /// [slots]). `false` when nothing was requested (ads can't show right now,
  /// one is already warm, or [AdRequestThrottle] refused the zone) — not a
  /// failure.
  Future<bool> start({int? slots});

  /// A warmed ad older than this is refreshed. `null` = never goes stale
  /// (or the driver handles staleness itself).
  Duration? get maxAge;

  /// How many ads this format keeps warm at once. [start] warms one at a
  /// time; the coordinator asks again, one request after another, until
  /// [status] reports everything loaded.
  int get capacity;

  /// The AdMost zone this format requests, for [AdRequestThrottle]. `null`
  /// (test doubles) skips the throttle bookkeeping; empty = no zone.
  String? get zoneId;

  /// The throttle floor [start] passes to [AdRequestThrottle.tryAcquire]
  /// (`null` = its default [AdRequestThrottle.minInterval]), so the
  /// coordinator waits exactly as long as the throttle would.
  Duration? get requestInterval;

  /// How long after an ad of this format was used the next one is requested.
  /// Zero for the formats a screen needs again at once; the full-screen
  /// interstitials wait out their post-ad cooldown, since one can't be shown
  /// during it anyway.
  Duration get refillDelay;
}

/// Time source and timers for the coordinator, so tests can run it on
/// virtual time.
abstract interface class PreloadClock {
  DateTime now();
  Timer timer(Duration delay, void Function() callback);
}

class SystemPreloadClock implements PreloadClock {
  const SystemPreloadClock();

  @override
  DateTime now() => DateTime.now();

  @override
  Timer timer(Duration delay, void Function() callback) =>
      Timer(delay, callback);
}

/// Paces the *starts* of preload requests across every format: at most one
/// request starts per [gap], and waiting starts go in priority order (lowest
/// number first, then first come).
///
/// Only starts are paced: a turn ends the moment its `start()` call returns
/// — never when the ad finishes loading — and a turn that didn't send a
/// request (refused, nothing to do) frees the next one at once. How often
/// one zone is asked is [AdRequestThrottle]'s business, not this.
class PreloadStartLimiter {
  PreloadStartLimiter({
    required Duration Function() gap,
    PreloadClock clock = const SystemPreloadClock(),
    this.turnTimeout = const Duration(seconds: 2),
  }) : _gap = gap,
       _clock = clock;

  final Duration Function() _gap;
  final PreloadClock _clock;

  /// A turn whose `start()` never returns is treated as a start after this
  /// long, so one hung format can't stall the others.
  final Duration turnTimeout;

  final List<_Waiter> _queue = [];
  PreloadStartTurn? _current;
  DateTime? _lastStart;
  Timer? _timer;
  int _seq = 0;
  bool _closed = false;

  Duration get gap => _gap();

  /// When the last request started (`null`: none yet).
  DateTime? get lastStart => _lastStart;

  /// Waits for a turn. [priority] is read each time the queue is served, so
  /// a waiter can be moved up while it waits. `null` once [close]d.
  Future<PreloadStartTurn?> acquire(int Function() priority) {
    if (_closed) return Future.value();
    final waiter = _Waiter(priority, _seq++);
    _queue.add(waiter);
    _serve();
    return waiter.completer.future;
  }

  void _serve() {
    if (_closed || _current != null || _queue.isEmpty) return;
    final last = _lastStart;
    if (last != null) {
      final next = last.add(gap);
      final now = _clock.now();
      if (now.isBefore(next)) {
        _timer ??= _clock.timer(next.difference(now), () {
          _timer = null;
          _serve();
        });
        return;
      }
    }
    var best = _queue.first;
    var bestPriority = best.priority();
    for (final w in _queue.skip(1)) {
      final p = w.priority();
      if (p < bestPriority || (p == bestPriority && w.seq < best.seq)) {
        best = w;
        bestPriority = p;
      }
    }
    _queue.remove(best);
    final turn = PreloadStartTurn._(this, _clock.now());
    _current = turn;
    // A hung start counts as a start made when its turn began.
    turn._timeout = _clock.timer(
      turnTimeout,
      () => _end(turn, started: true, at: turn.grantedAt),
    );
    best.completer.complete(turn);
  }

  void _end(PreloadStartTurn turn, {required bool started, DateTime? at}) {
    if (!identical(_current, turn)) return;
    turn._timeout?.cancel();
    _current = null;
    if (started) _lastStart = at ?? _clock.now();
    _serve();
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
    _current?._timeout?.cancel();
    _current = null;
    for (final w in _queue) {
      w.completer.complete();
    }
    _queue.clear();
  }
}

/// One turn of the [PreloadStartLimiter]: end it with [release].
class PreloadStartTurn {
  PreloadStartTurn._(this._limiter, this.grantedAt);

  final PreloadStartLimiter _limiter;
  final DateTime grantedAt;
  Timer? _timeout;

  /// [started]: a request actually went out (the next one waits the gap).
  void release({required bool started}) =>
      _limiter._end(this, started: started);
}

class _Waiter {
  _Waiter(this.priority, this.seq);
  final int Function() priority;
  final int seq;
  final Completer<PreloadStartTurn?> completer = Completer();
}

class _Tier {
  const _Tier(this.slots, this.priority);
  final int? slots;
  final int priority;
}

/// One format's lane: its own retries, backoff and wake-ups.
class _Lane {
  _Lane(this.format, this.driver);

  final PreloadFormat format;
  final PreloadDriver driver;

  /// Released plan steps, by priority.
  final List<_Tier> tiers = [];

  /// Released outside the plan (the ad was used, or the onboarding deadline).
  bool forced = false;

  /// The next start goes to the front of the queue.
  bool front = false;

  /// Loaded at least once (the new-user `warm` moment).
  bool everLoaded = false;

  /// The last state this lane saw its ad in.
  PreloadStatus? lastStatus;

  /// A request this lane started whose outcome isn't reported yet.
  bool pending = false;

  DateTime? warmedAt;
  DateTime? notBefore;
  Timer? wake;
  Future<void>? running;
  bool rerun = false;

  bool get released => tiers.isNotEmpty || forced;
}

/// Preloads ads along the user's journey without flooding AdMost.
///
///  * **Lanes.** Every [PreloadFormat] runs on its own: its own outcome,
///    retries and backoff. A format failing, hanging or backing off never
///    delays another.
///  * **Start limiter.** At most one request starts per [startGap] across
///    all formats, in plan order ([PreloadStartLimiter]).
///  * **Plan.** Nothing starts before the startup app-open ad is out of the
///    way; then formats are released per [PreloadPlan.forJourney] (new user
///    or returning), each from its moment on ([AdPreloadSignals]).
///  * **Retries.** A failed request is reported to [AdRequestThrottle]
///    ([AdRequestThrottle.recordSuccess] / `recordFailure`, once per request
///    the coordinator started) and retried when the throttle next allows the
///    zone: 5, 10, 20, 40, then every 60 s while it keeps failing. A start
///    the throttle refused is retried at [AdRequestThrottle.waitFor].
///  * **Refills.** An ad that was used is replaced — at once, or after
///    [PreloadDriver.refillDelay] for the interstitials. The one-off
///    language native is not re-armed.
///  * **Gates.** A format only preloads while its Firestore flag is on
///    ([enabled]) and the app can show ads ([ready]); the app-open zone also
///    waits for the startup ad ([AdPreloadSignals.startupAdReleased]). When
///    [ready] turns false every lane goes quiet; it resumes on the next
///    signal.
class AdPreloadCoordinator with WidgetsBindingObserver {
  AdPreloadCoordinator({
    required this.drivers,
    required this.enabled,
    required this.ready,
    Duration Function()? startGap,
    this.pollInterval = const Duration(milliseconds: 500),
    this.settleTimeout = const Duration(seconds: 20),
    this.reconcileInterval = const Duration(seconds: 15),
    this.startupGrace = const Duration(seconds: 35),
    this.busyRecheck = const Duration(seconds: 2),
    PreloadClock clock = const SystemPreloadClock(),
  }) : _startGap = startGap ?? (() => defaultStartGap),
       _clock = clock {
    _limiter = PreloadStartLimiter(gap: _startGap, clock: _clock);
    for (final entry in drivers.entries) {
      _lanes[entry.key] = _Lane(entry.key, entry.value);
    }
  }

  /// Default minimum gap between two preload request starts.
  static const Duration defaultStartGap = Duration(milliseconds: 800);

  /// A lane never wakes sooner than this after deciding to wait.
  static const Duration minWake = Duration(milliseconds: 500);

  final Map<PreloadFormat, PreloadDriver> drivers;

  /// Firestore's switch for the format (flag *and* its placement being on).
  final bool Function(PreloadFormat format) enabled;

  /// Premium / offline / SDK / consent / foreground / global-kill-switch
  /// conditions that apply to every format. Not met means "not now", never a
  /// failure.
  final bool Function() ready;

  /// How often a started preload is checked for an outcome.
  final Duration pollInterval;

  /// How long a lane watches one started preload before checking back later
  /// (the ad keeps loading meanwhile).
  final Duration settleTimeout;

  /// Safety-net pass over every lane.
  final Duration reconcileInterval;

  /// If the startup app-open ad hasn't reported in by then, preloading
  /// starts anyway.
  final Duration startupGrace;

  /// How soon a lane looks again while an ad it didn't request (a widget's)
  /// is loading on its zone.
  final Duration busyRecheck;

  final Duration Function() _startGap;
  final PreloadClock _clock;
  late final PreloadStartLimiter _limiter;

  final Map<PreloadFormat, _Lane> _lanes = {};
  final Map<PreloadMoment, DateTime> _moments = {};
  final Set<PreloadStep> _released = {};

  bool _started = false;
  bool _deadlineHandled = false;
  Timer? _tick;
  Timer? _planTimer;
  Timer? _graceTimer;
  StreamSubscription<PreloadFormat>? _usedSub;
  StreamSubscription<PreloadFormat>? _requestedSub;

  static List<ValueNotifier<bool>> get _journeySignals => [
    AdPreloadSignals.startupAdReleased,
    AdPreloadSignals.freshInstall,
    AdPreloadSignals.onboardingLate,
    AdPreloadSignals.homeReached,
  ];

  /// The moments of the journey seen so far (for tests and logs).
  @visibleForTesting
  Map<PreloadMoment, DateTime> get moments => Map.unmodifiable(_moments);

  /// Whether [format] has been released by the plan (or by use).
  @visibleForTesting
  bool isReleased(PreloadFormat format) => _lanes[format]?.released ?? false;

  /// Begins watching config, journey signals and app lifecycle.
  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    for (final signal in _journeySignals) {
      signal.addListener(_onSignal);
    }
    _usedSub = AdPreloadSignals.used.listen(used);
    _requestedSub = AdPreloadSignals.requested.listen(widgetRequested);
    _scheduleTick();
    _graceTimer = _clock.timer(startupGrace, () {
      AdPreloadSignals.startupAdReleased.value = true;
    });
    _onSignal();
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    _tick?.cancel();
    _planTimer?.cancel();
    _graceTimer?.cancel();
    for (final lane in _lanes.values) {
      lane.wake?.cancel();
      lane.wake = null;
    }
    _limiter.close();
    unawaited(_usedSub?.cancel());
    unawaited(_requestedSub?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    for (final signal in _journeySignals) {
      signal.removeListener(_onSignal);
    }
  }

  /// Anything that can change whether preloading is allowed — premium,
  /// connectivity, SDK readiness, lifecycle — calls this.
  void onSignal() => _onSignal();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _onSignal();

  void _onSignal() => reconcile();

  void _scheduleTick() {
    _tick = _clock.timer(reconcileInterval, () {
      if (!_started) return;
      reconcile();
      _scheduleTick();
    });
  }

  /// Releases whatever the plan allows by now and nudges every released
  /// lane. Cheap to call often: a lane that is loaded, busy or waiting out a
  /// backoff just re-arms its wake-up.
  void reconcile() {
    if (!_started) return;
    _evaluatePlan();
    if (!ready()) return;
    for (final lane in _lanes.values) {
      if (lane.released) _kick(lane);
    }
  }

  /// Makes sure [format]'s lane is running now (if it may); completes when
  /// this pass of the lane ends.
  Future<void> fill(PreloadFormat format) {
    final lane = _lanes[format];
    if (lane == null) return Future.value();
    _kick(lane);
    return lane.running ?? Future.value();
  }

  /// An ad of [format] was put to use: for the formats that re-arm, the next
  /// one is requested at once, or after the driver's refill delay.
  void used(PreloadFormat format) {
    final lane = _lanes[format];
    if (lane == null || !_started) return;
    // A single ad that was used had loaded, even if this lane was still
    // watching it.
    if (lane.pending && lane.driver.capacity == 1) {
      _report(lane, PreloadStatus.loaded);
    }
    lane
      ..warmedAt = null
      ..lastStatus = PreloadStatus.none;
    if (!format.refillsAfterUse) {
      // A one-off ad (the first-run native): it was used, so do not warm
      // another for the rest of this session's journey.
      lane.notBefore = _clock.now().add(_oneOffRest);
      return;
    }
    lane.forced = true;
    final delay = lane.driver.refillDelay;
    lane.notBefore = delay > Duration.zero ? _clock.now().add(delay) : null;
    if (delay > Duration.zero) {
      _log('${format.logName} used — refill in ${delay.inMilliseconds}ms');
    }
    _kick(lane);
  }

  /// How long a lane holds back after a widget started its own request for
  /// the format (see [AdPreloadSignals.requested]) — long enough for that
  /// request to come back.
  static const Duration _widgetRequestHold = Duration(seconds: 20);

  /// How long a one-off format rests once its ad was used.
  static const Duration _oneOffRest = Duration(minutes: 10);

  /// A widget mounted with nothing warm and started its own request for
  /// [format]: hold that lane back so the same ad is not requested again.
  @visibleForTesting
  void widgetRequested(PreloadFormat format) {
    final lane = _lanes[format];
    if (lane == null || !_started) return;
    final until = _clock.now().add(_widgetRequestHold);
    final current = lane.notBefore;
    if (current == null || current.isBefore(until)) lane.notBefore = until;
    _log('${format.logName} requested by a widget — lane holds');
  }

  // ---------------------------------------------------------------------------
  // Plan
  // ---------------------------------------------------------------------------

  bool _laneSkippable(PreloadFormat format) {
    final lane = _lanes[format];
    return lane == null || !enabled(format);
  }

  void _observeMoments() {
    final now = _clock.now();
    if (AdPreloadSignals.startupAdReleased.value) {
      _moments.putIfAbsent(PreloadMoment.startup, () => now);
    }
    if (AdPreloadSignals.onboardingLate.value) {
      _moments.putIfAbsent(PreloadMoment.onboardingLate, () => now);
    }
    if (AdPreloadSignals.homeReached.value) {
      _moments.putIfAbsent(PreloadMoment.home, () => now);
    }
    if (!_moments.containsKey(PreloadMoment.warm) &&
        _moments.containsKey(PreloadMoment.startup)) {
      final warmed = [
        PreloadFormat.oldNative,
        PreloadFormat.interstitial,
      ].every((f) => _laneSkippable(f) || _lanes[f]!.everLoaded);
      if (warmed ||
          _moments.containsKey(PreloadMoment.onboardingLate) ||
          _moments.containsKey(PreloadMoment.home)) {
        _moments[PreloadMoment.warm] = now;
      }
    }
  }

  void _evaluatePlan() {
    if (!_started) return;
    _observeMoments();
    // Nothing competes with the startup app-open ad.
    if (!_moments.containsKey(PreloadMoment.startup)) return;
    final plan = PreloadPlan.forJourney(
      freshInstall: AdPreloadSignals.freshInstall.value,
    );
    final now = _clock.now();
    final canRun = ready();

    // Before anything released at the same moment, so the interstitial gets
    // the front of the queue.
    if (plan.deadlineAtOnboardingLate &&
        !_deadlineHandled &&
        canRun &&
        _moments.containsKey(PreloadMoment.onboardingLate)) {
      _deadlineHandled = true;
      _onboardingDeadline();
    }

    DateTime? next;
    for (var i = 0; i < plan.steps.length; i++) {
      final step = plan.steps[i];
      if (_released.contains(step)) continue;
      final lane = _lanes[step.format];
      if (lane == null) continue;
      final due = step.dueAt(_moments);
      if (due == null) continue;
      if (due.isAfter(now)) {
        if (next == null || due.isBefore(next)) next = due;
        continue;
      }
      _released.add(step);
      lane.tiers
        ..add(_Tier(step.slots, i))
        ..sort((a, b) => a.priority.compareTo(b.priority));
      _log('released $step');
      if (canRun) _kick(lane);
    }
    _planTimer?.cancel();
    _planTimer = next == null
        ? null
        : _clock.timer(next.difference(now), _evaluatePlan);
  }

  /// The post-onboarding interstitial is moments away: if it isn't loaded,
  /// cut its backoff short and try it at the front of the queue.
  void _onboardingDeadline() {
    final lane = _lanes[PreloadFormat.interstitial];
    if (lane == null || !enabled(PreloadFormat.interstitial)) return;
    if (lane.lastStatus == PreloadStatus.loaded) return;
    final zone = lane.driver.zoneId;
    if (zone != null && zone.isNotEmpty) AdRequestThrottle.expedite(zone);
    _log('onboarding deadline — interstitial not loaded: expedite');
    lane
      ..forced = true
      ..front = true
      ..notBefore = null;
    _kick(lane);
  }

  // ---------------------------------------------------------------------------
  // Lanes
  // ---------------------------------------------------------------------------

  bool _canRun(_Lane lane) =>
      _started &&
      lane.released &&
      ready() &&
      enabled(lane.format) &&
      AdPreloadSignals.startupAdReleased.value;

  List<_Tier> _tiersOf(_Lane lane) {
    if (lane.tiers.isNotEmpty) return lane.tiers;
    final plan = PreloadPlan.forJourney(
      freshInstall: AdPreloadSignals.freshInstall.value,
    );
    final i = plan.steps.indexWhere((s) => s.format == lane.format);
    return [_Tier(null, i < 0 ? plan.steps.length : i)];
  }

  void _kick(_Lane lane) {
    if (!_started) return;
    if (lane.running != null) {
      lane.rerun = true;
      return;
    }
    lane.wake?.cancel();
    lane.wake = null;
    lane.running = _runGuarded(lane).whenComplete(() {
      lane.running = null;
      if (lane.rerun) {
        lane.rerun = false;
        _kick(lane);
      }
    });
  }

  Future<void> _runGuarded(_Lane lane) async {
    try {
      await _run(lane);
    } catch (e, stack) {
      CrashReporter.reportHandled(e, stack, 'Ad preload lane');
      _log('${lane.format.logName} lane error: $e');
      _arm(lane, busyRecheck);
    }
  }

  /// Arms the lane's next look, at least [minWake] from now.
  void _arm(_Lane lane, Duration delay) {
    if (!_started) return;
    final d = delay < minWake ? minWake : delay;
    lane.wake?.cancel();
    lane.wake = _clock.timer(d, () {
      lane.wake = null;
      _kick(lane);
    });
  }

  /// How long [AdRequestThrottle] would make this lane's next start wait.
  Duration _throttleWait(_Lane lane) {
    final zone = lane.driver.zoneId;
    if (zone == null || zone.isEmpty) return Duration.zero;
    return AdRequestThrottle.waitFor(
      zone,
      interval: lane.driver.requestInterval,
    );
  }

  Duration _waitBeforeStart(_Lane lane) {
    var wait = _throttleWait(lane);
    final notBefore = lane.notBefore;
    if (notBefore != null) {
      final left = notBefore.difference(_clock.now());
      if (left > wait) wait = left;
    }
    return wait;
  }

  bool _stale(_Lane lane) {
    final warmedAt = lane.warmedAt;
    final maxAge = lane.driver.maxAge;
    return warmedAt != null &&
        maxAge != null &&
        _clock.now().difference(warmedAt) >= maxAge;
  }

  Future<void> _run(_Lane lane) async {
    final driver = lane.driver;
    while (true) {
      if (!_canRun(lane)) return;

      if (lane.pending) {
        final outcome = await _settle(driver);
        if (!_started) return;
        if (outcome == PreloadStatus.loading) {
          _arm(lane, settleTimeout); // still going — check back later
          return;
        }
        if (!lane.pending) continue; // reported meanwhile (used)
        _report(lane, outcome);
        if (outcome == PreloadStatus.failed) {
          final wait = _throttleWait(lane);
          _log(
            '${lane.format.logName} preload failed — next try in '
            '${(wait < minWake ? minWake : wait).inMilliseconds}ms',
          );
          _arm(lane, wait);
          return;
        }
        continue;
      }

      _Tier? need;
      for (final tier in _tiersOf(lane)) {
        var status = await driver.status(slots: tier.slots);
        if (status == PreloadStatus.loaded && _stale(lane)) {
          status = PreloadStatus.none;
        }
        lane.lastStatus = status;
        if (status == PreloadStatus.loaded) {
          if (!lane.everLoaded) {
            lane.everLoaded = true;
            _evaluatePlan();
          }
          continue;
        }
        if (status == PreloadStatus.loading) {
          // Someone else's request (a widget's) — let it finish.
          _arm(lane, busyRecheck);
          return;
        }
        need = tier;
        break;
      }
      if (need == null || !_canRun(lane)) return; // all warm

      final wait = _waitBeforeStart(lane);
      if (wait > Duration.zero) {
        _arm(lane, wait);
        return;
      }

      final tier = need;
      final turn = await _limiter.acquire(
        () => lane.front ? -2 : tier.priority,
      );
      if (turn == null) return; // disposed
      var started = false;
      try {
        if (_canRun(lane) && _waitBeforeStart(lane) <= Duration.zero) {
          lane.front = false;
          started = await driver.start(slots: tier.slots);
        }
      } finally {
        turn.release(started: started);
      }
      if (!_started) return;
      if (!started) {
        final wait = _waitBeforeStart(lane);
        if (wait > Duration.zero) _arm(lane, wait);
        // Otherwise nothing could be requested right now (not ready, ad
        // already there...): the next signal or pass picks it up.
        return;
      }
      lane
        ..pending = true
        ..lastStatus = PreloadStatus.loading
        ..warmedAt = _clock.now();
      _log('${lane.format.logName} preload started');
    }
  }

  /// Exactly one report per request this coordinator started.
  void _report(_Lane lane, PreloadStatus outcome) {
    lane
      ..pending = false
      ..lastStatus = outcome;
    final zone = lane.driver.zoneId;
    final hasZone = zone != null && zone.isNotEmpty;
    switch (outcome) {
      case PreloadStatus.loaded:
        if (hasZone) AdRequestThrottle.recordSuccess(zone);
        if (!lane.everLoaded) {
          lane.everLoaded = true;
          _evaluatePlan();
        }
      case PreloadStatus.failed:
        // A failure while offline says nothing about the zone.
        if (hasZone && AdNetworkStatus.isOnline) {
          AdRequestThrottle.recordFailure(zone);
        }
      case PreloadStatus.none:
      case PreloadStatus.loading:
        break; // taken by a widget before we looked — no outcome to report
    }
  }

  /// Waits for the started request to finish (or [settleTimeout]).
  Future<PreloadStatus> _settle(PreloadDriver driver) async {
    final deadline = _clock.now().add(settleTimeout);
    while (true) {
      final status = await driver.startedStatus();
      if (status != PreloadStatus.loading) return status;
      if (!_started || !_clock.now().isBefore(deadline)) return status;
      await _sleep(pollInterval);
    }
  }

  Future<void> _sleep(Duration d) {
    final done = Completer<void>();
    _clock.timer(d, done.complete);
    return done.future;
  }

  void _log(String message) => debugPrint('[AD_PRELOAD] $message');
}
