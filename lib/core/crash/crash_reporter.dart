import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Firebase Crashlytics for the whole app. Native crashes are caught by the
/// SDK itself; [install] adds every uncaught Dart error, and [reportHandled]
/// the faults the app recovers from. Nothing here ever throws or blocks.
abstract final class CrashReporter {
  static final Set<String> _sentReasons = {};

  /// `null` when there is nowhere to report to (web, desktop, unit tests).
  static FirebaseCrashlytics? get _crashlytics {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return null;
    if (Firebase.apps.isEmpty) return null;
    return FirebaseCrashlytics.instance;
  }

  /// Catches uncaught errors. Call right after `Firebase.initializeApp`.
  /// Debug builds keep their errors in the console and send nothing.
  static void install() {
    final crashlytics = _crashlytics;
    if (crashlytics == null) return;

    _quietly(crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode));

    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      // A picture that failed to download is not a bug.
      if (details.library == 'image resource service') return;
      // Non-fatal: the app keeps running after a framework error.
      _quietly(crashlytics.recordFlutterError(details));
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      debugPrint('Uncaught error: $error\n$stack');
      if (!_isOffline(error)) {
        _quietly(crashlytics.recordError(error, stack));
      }
      return true;
    };
  }

  /// Records a caught error. [reason] is a short fixed label for the place,
  /// never user data; each is sent once per app run. Being offline is
  /// expected and ignored.
  static void reportHandled(Object error, StackTrace stack, String reason) {
    final crashlytics = _crashlytics;
    if (crashlytics == null || _isOffline(error)) return;
    if (!_sentReasons.add(reason)) return;
    _quietly(crashlytics.recordError(error, stack, reason: reason));
  }

  /// The account's opaque id (never an email), so a report can be traced to
  /// an affected user. `null` on sign-out.
  static void setUserId(String? id) {
    final crashlytics = _crashlytics;
    if (crashlytics != null) _quietly(crashlytics.setUserIdentifier(id ?? ''));
  }

  /// The screen the user is on, attached to the reports that follow.
  static void setScreen(String screen) {
    final crashlytics = _crashlytics;
    if (crashlytics == null) return;
    _quietly(crashlytics.setCustomKey('screen', screen));
    _quietly(crashlytics.log('screen=$screen'));
  }

  static void _quietly(Future<void> call) =>
      unawaited(call.catchError((Object _) {}));

  static bool _isOffline(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException ||
      error is http.ClientException ||
      (error is FirebaseException &&
          const {
            'unavailable',
            'network-request-failed',
            'deadline-exceeded',
          }.contains(error.code));
}
