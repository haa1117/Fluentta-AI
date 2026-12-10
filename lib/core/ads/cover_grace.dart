import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:fluentta_ai/core/ads/ad_mount_gate.dart';

Timer _realTimer(Duration delay, void Function() fire) => Timer(delay, fire);

/// Decides when a banner / native widget that something covers (a dialog, a
/// sheet, the tutorial, another page on top) should tear its AdMost view
/// down.
///
/// Tearing down at once and building a fresh view on uncover cost a new zone
/// request for every quick dialog or sheet. Keeping a view attached for a long
/// time while nobody can see it is wasteful too (AdMost auto-refreshes an
/// attached banner whether or not it is visible). So a cover only tears the
/// view down once it has lasted [coverGrace]:
///
///  * a shorter cover leaves the mounted ad untouched — no new view, no new
///    request, no shimmer;
///  * once a cover outlasts it, [expired] turns true and [onExpired] runs
///    (the widget rebuilds and drops its host); when the cover goes the
///    widget builds a fresh host, which adopts a warm ad or waits at the
///    [AdMountGate].
///
/// Feed it the widget's covered state on every build ([update]); it is
/// idempotent. Pure apart from the injectable timer.
class CoverGrace {
  CoverGrace({
    required this.onExpired,
    this.grace = coverGrace,
    AdTimerFactory? timer,
  }) : _createTimer = timer ?? _realTimer;

  /// How long a cover may last before the ad under it is torn down.
  static const Duration coverGrace = Duration(seconds: 8);

  /// Called once when a cover outlasts [grace] (typically `setState`).
  final VoidCallback onExpired;
  final Duration grace;
  final AdTimerFactory _createTimer;

  Timer? _timer;
  bool _covered = false;
  bool _expired = false;
  bool _disposed = false;

  /// Covered right now (as last passed to [update]).
  bool get isCovered => _covered;

  /// The current cover has outlasted [grace]: the ad under it should be torn
  /// down. False again as soon as the cover goes.
  bool get expired => _expired;

  /// Whether a cover is running inside its grace period.
  @visibleForTesting
  bool get isPending => _timer != null;

  /// Reports whether the widget is covered now.
  void update(bool covered) {
    if (_disposed || covered == _covered) return;
    _covered = covered;
    if (covered) {
      _timer = _createTimer(grace, _fire);
    } else {
      _timer?.cancel();
      _timer = null;
      _expired = false;
    }
  }

  void _fire() {
    _timer = null;
    if (_disposed || !_covered) return;
    _expired = true;
    onExpired();
  }

  /// Cancels a pending grace timer; [onExpired] is never called after this.
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
