import 'dart:async';

import 'package:flutter/foundation.dart';

/// The ad formats that can be preloaded. Each is its own lane in the
/// `AdPreloadCoordinator`: one format failing, hanging or backing off never
/// holds up another.
enum PreloadFormat {
  /// The shared interstitial zone.
  interstitial,

  /// The shared banner zone.
  banner,

  /// The language screen / onboarding native ad.
  oldNative,

  /// The rewarded zone.
  rewarded,

  /// The startup app-open ad. Loaded on demand on the splash; never preloaded.
  appOpen;

  /// Whether a new ad is requested right after one of this format is used.
  /// The old native is a one-off first-run ad, so it isn't re-armed.
  bool get refillsAfterUse => this != PreloadFormat.oldNative;

  String get logName => name;
}

/// State of one warmed ad, as reported by its driver.
enum PreloadStatus {
  /// Nothing cached or in flight — never warmed, already taken by a widget /
  /// shown, or expired.
  none,
  loading,
  loaded,

  /// The last warm request failed. Replaced by the next request.
  failed,
}

/// The moments of the user's journey a [PreloadStep] can wait for.
enum PreloadMoment {
  /// The startup app-open ad played or was skipped
  /// ([AdPreloadSignals.startupAdReleased]).
  startup,

  /// New users: the first of (the onboarding native *and* the interstitial
  /// have loaded), [onboardingLate] or [home]. Formats whose preloading is
  /// off count as loaded.
  warm,

  /// The user is near the end of onboarding
  /// ([AdPreloadSignals.onboardingLate]).
  onboardingLate,

  /// Home showed its first frame ([AdPreloadSignals.homeReached]).
  home,
}

/// "[delay] after [moment]".
@immutable
class PreloadTime {
  const PreloadTime(this.moment, [this.delay = Duration.zero]);

  final PreloadMoment moment;
  final Duration delay;

  /// When this time falls, given the moments seen so far; `null` while
  /// [moment] hasn't happened.
  DateTime? resolve(Map<PreloadMoment, DateTime> moments) =>
      moments[moment]?.add(delay);

  @override
  String toString() => '${moment.name}+${delay.inMilliseconds}ms';
}

/// One entry of a [PreloadPlan]: from [at] on, [format] may preload (up to
/// [slots] ads of a pool; `null` = the whole pool).
///
/// [fallback] only counts while [at]'s moment hasn't happened — e.g. "10 s
/// after Home, or 25 s after startup if Home never shows" — so a user who
/// does reach Home is never moved earlier by it.
@immutable
class PreloadStep {
  const PreloadStep(
    this.format, {
    this.at = const PreloadTime(PreloadMoment.startup),
    this.fallback,
    this.slots,
  });

  final PreloadFormat format;
  final PreloadTime at;
  final PreloadTime? fallback;
  final int? slots;

  /// When this step is released, or `null` while it can't be known yet.
  DateTime? dueAt(Map<PreloadMoment, DateTime> moments) {
    final primary = at.resolve(moments);
    if (primary != null) return primary;
    return fallback?.resolve(moments);
  }

  @override
  String toString() =>
      '${format.name}@$at${fallback == null ? '' : '|$fallback'}'
      '${slots == null ? '' : '[$slots]'}';
}

/// The order in which formats start preloading along the user's journey.
///
/// Steps are listed by priority: when several formats are waiting for the
/// coordinator's start limiter, the earlier step goes first. A format can
/// appear twice (a pool first warms a few ads, the rest later).
@immutable
class PreloadPlan {
  const PreloadPlan(this.steps, {this.deadlineAtOnboardingLate = false});

  final List<PreloadStep> steps;

  /// At [PreloadMoment.onboardingLate], an interstitial that isn't loaded yet
  /// has its backoff cut short and is tried at once.
  final bool deadlineAtOnboardingLate;

  /// New users: rewarded starts this long after Home.
  static const Duration newUserHomeDelay = Duration(seconds: 7);

  /// Returning users: the interstitial starts this long after Home...
  static const Duration returningInterstitialDelay = Duration(seconds: 10);

  /// ...and the rewarded
  /// this long.
  static const Duration returningRewardedDelay = Duration(seconds: 20);

  /// Returning users who never reach Home (deep link, ...): the full-screen
  /// group starts this long after the startup ad instead.
  static const Duration returningFallback = Duration(seconds: 25);

  static PreloadPlan forJourney({required bool freshInstall}) =>
      freshInstall ? newUser : returningUser;

  /// A first run: the onboarding native, then the interstitial shown when
  /// onboarding ends. The banners and natives Home needs follow once both
  /// are in (or onboarding is nearly over), and the rest only after Home.
  static const PreloadPlan newUser = PreloadPlan([
    PreloadStep(PreloadFormat.oldNative),
    PreloadStep(PreloadFormat.interstitial),
    PreloadStep(PreloadFormat.banner, at: PreloadTime(PreloadMoment.warm)),
    PreloadStep(
      PreloadFormat.rewarded,
      at: PreloadTime(PreloadMoment.home, newUserHomeDelay),
    ),
  ], deadlineAtOnboardingLate: true);

  /// Everyone else: what Home shows first (banners, natives), the
  /// full-screen formats after the user has settled in.
  static const PreloadPlan returningUser = PreloadPlan([
    PreloadStep(PreloadFormat.banner),
    PreloadStep(
      PreloadFormat.interstitial,
      at: PreloadTime(PreloadMoment.home, returningInterstitialDelay),
      fallback: PreloadTime(PreloadMoment.startup, returningFallback),
    ),
    PreloadStep(
      PreloadFormat.rewarded,
      at: PreloadTime(PreloadMoment.home, returningRewardedDelay),
      fallback: PreloadTime(PreloadMoment.startup, returningFallback),
    ),
  ]);
}

/// Lightweight, dependency-free signals between the ad surfaces, the screens
/// and the preload coordinator, so none of them has to import the others.
abstract final class AdPreloadSignals {
  static final StreamController<PreloadFormat> _used =
      StreamController<PreloadFormat>.broadcast(sync: true);

  /// Fires when an ad of a format was actually put to use — shown (an
  /// interstitial that played) or displayed in a slot (a banner / native that
  /// loaded in its widget, whether adopted from the preload or loaded on
  /// demand). Re-arms that format's preload.
  static Stream<PreloadFormat> get used => _used.stream;

  static void markUsed(PreloadFormat format) {
    if (!_used.isClosed) _used.add(format);
  }

  static final StreamController<PreloadFormat> _requested =
      StreamController<PreloadFormat>.broadcast(sync: true);

  /// Fires when a widget started its own request for a format instead of
  /// adopting a warmed ad (a host mounted with nothing warm). The coordinator
  /// holds that format's lane back meanwhile, so the same ad is not requested
  /// twice.
  static Stream<PreloadFormat> get requested => _requested.stream;

  static void markRequested(PreloadFormat format) {
    if (!_requested.isClosed) _requested.add(format);
  }

  /// `true` once the startup app-open ad has started playing or has
  /// definitively been skipped. Nothing preloads before it (the startup ad
  /// has the network to itself).
  static final ValueNotifier<bool> startupAdReleased = ValueNotifier(false);

  /// `true` when this launch goes through first-run onboarding (set by the
  /// splash screen). Picks the new-user [PreloadPlan].
  static final ValueNotifier<bool> freshInstall = ValueNotifier(false);

  /// `true` once a first-run user is near the end of onboarding: on slide
  /// [onboardingReleaseSlide] or later, or past the slides. The
  /// post-onboarding interstitial is moments away.
  static final ValueNotifier<bool> onboardingLate = ValueNotifier(false);

  /// `true` once Home has shown its first frame.
  static final ValueNotifier<bool> homeReached = ValueNotifier(false);

  /// Default for [onboardingReleaseSlide]: the last of Fluenta's 3 slides (Animal-Ringtone: 4 of 6).
  static const int defaultOnboardingReleaseSlide = 2;

  /// The 0-based onboarding slide from which [onboardingLate] is set —
  /// remote-tunable (`onboardingReleaseSlide`), wired by `adPreloadProvider`.
  static int Function() onboardingReleaseSlide = _defaultReleaseSlide;

  static int _defaultReleaseSlide() => defaultOnboardingReleaseSlide;

  /// The onboarding screen reports each slide (0-based) the user reaches.
  static void onboardingSlideReached(int slide) {
    if (slide >= 0 && slide >= onboardingReleaseSlide()) {
      onboardingLate.value = true;
    }
  }

  @visibleForTesting
  static void resetSignals() {
    startupAdReleased.value = false;
    freshInstall.value = false;
    onboardingLate.value = false;
    homeReached.value = false;
    onboardingReleaseSlide = _defaultReleaseSlide;
  }
}
