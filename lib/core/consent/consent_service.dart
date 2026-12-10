import 'dart:async';
import 'dart:io';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:fluentta_ai/core/crash/crash_reporter.dart';

/// Collects ad consent: Google UMP (GDPR / US state laws) first, then Apple's
/// App Tracking Transparency prompt on iOS. Ads must not be requested until
/// [gatherConsent] resolves to true.
class ConsentService extends ChangeNotifier {
  ConsentService._();

  static final ConsentService instance = ConsentService._();

  /// Google UMP, called natively (MainActivity.kt / AppDelegate.swift).
  static const _channel = MethodChannel('fluenta/consent');

  Future<bool>? _gathering;
  bool _canRequestAds = false;
  bool _privacyOptionsRequired = false;
  bool _gdprApplies = false;
  bool _gdprConsented = false;

  bool get canRequestAds => _canRequestAds;

  /// The TCF answers UMP stored, for the ad SDK's own consent flags.
  bool get gdprApplies => _gdprApplies;
  bool get gdprConsented => _gdprConsented;

  /// True when the user's region requires a "Privacy settings" entry point.
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Runs the consent flow once per app session and returns whether ads may
  /// be requested.
  Future<bool> gatherConsent() => _gathering ??= _gather();

  Future<bool> _gather() async {
    if (!_isMobile) {
      _canRequestAds = true;
      return true;
    }

    // The UMP form and the ATT alert both need a visible screen.
    await WidgetsBinding.instance.endOfFrame;

    await _runUmp();
    await _requestTrackingAuthorization();
    await _refreshState();
    return _canRequestAds;
  }

  /// Refreshes consent info and shows the UMP form if the region needs it.
  Future<void> _runUmp() async {
    try {
      final error = await _channel.invokeMethod<String>('gatherConsent');
      if (error != null && kDebugMode) debugPrint('UMP: $error');
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'UMP consent flow');
      if (kDebugMode) debugPrint('UMP consent flow failed: $error');
    }
  }

  Future<void> _requestTrackingAuthorization() async {
    if (kIsWeb || !Platform.isIOS) return;
    try {
      final status = await AppTrackingTransparency.trackingAuthorizationStatus;
      if (status != TrackingStatus.notDetermined) return;
      // iOS only shows the alert once the app is fully active.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await AppTrackingTransparency.requestTrackingAuthorization();
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'ATT request');
      if (kDebugMode) debugPrint('ATT request failed: $error');
    }
  }

  Future<void> _refreshState() async {
    try {
      final state = await _channel.invokeMapMethod<String, Object?>('state');
      _canRequestAds = state?['canRequestAds'] as bool? ?? false;
      _privacyOptionsRequired =
          state?['privacyOptionsRequired'] as bool? ?? false;
      _gdprApplies = state?['gdprApplies'] as bool? ?? false;
      _gdprConsented =
          (state?['purposeConsents'] as String? ?? '').startsWith('1');
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'UMP state refresh');
      if (kDebugMode) debugPrint('UMP state refresh failed: $error');
    }
    notifyListeners();
  }

  /// Opens the UMP privacy options form (Profile → Privacy Settings).
  Future<void> showPrivacyOptions() async {
    try {
      await _channel.invokeMethod<void>('showPrivacyOptions');
    } catch (error, stack) {
      CrashReporter.reportHandled(error, stack, 'Privacy options form');
      if (kDebugMode) debugPrint('Privacy options form failed: $error');
    }
    await _refreshState();
  }
}
