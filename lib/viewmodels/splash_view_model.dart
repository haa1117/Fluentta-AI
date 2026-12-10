import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:fluentta_ai/core/crash/crash_reporter.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/admost_service.dart';
import 'package:fluentta_ai/core/network/network_status.dart';
import 'package:fluentta_ai/data/repositories/auth_repository.dart';

class SplashViewModel extends ChangeNotifier {
  SplashViewModel(this._authRepository);

  final AuthRepository _authRepository;

  // Just enough time to register the brand, not a fixed stall.
  static const _minSplash = Duration(milliseconds: 800);
  // Don't let a slow network hold the app hostage — proceed with local state.
  static const _syncTimeout = Duration(milliseconds: 2500);

  bool _isNavigating = false;
  bool get isNavigating => _isNavigating;

  final Stopwatch _stopwatch = Stopwatch()..start();
  int get elapsedMs => _stopwatch.elapsedMilliseconds;

  Future<void> initializeAndNavigate(VoidCallback onComplete) async {
    if (_isNavigating) return;
    _isNavigating = true;

    var left = false;
    void leave() {
      if (left) return;
      left = true;
      onComplete();
    }

    try {
      final offline = !NetworkStatus.lastKnownOnline;
      final ready = Future.wait<void>([
        Future<void>.delayed(_minSplash),
        if (!offline)
          _authRepository.syncCurrentUser().timeout(
                _syncTimeout,
                onTimeout: () {},
              ),
      ]);

      if (!offline && AdMostService.instance.mayShowAppOpen) {
        // The app moves on right before the ad covers the splash, so closing
        // it lands on the real screen.
        await AdMostService.instance
            .showStartupAppOpen(
              readyToShow: () => ready,
              onBeforeShow: leave,
            )
            .timeout(AdMostService.startupBudget, onTimeout: () => false);
      }
      await ready;
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'Splash init continued with local state');
      if (kDebugMode) {
        debugPrint('Splash init continued with local state: $error\n$stack');
      }
    } finally {
      // The startup ad is out of the way — preloading may begin.
      AdPreloadSignals.startupAdReleased.value = true;
      leave();
    }
  }
}
