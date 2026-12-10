import 'package:flutter/foundation.dart';

/// Normalized, low-cardinality failure categories for `ad_failed` /
/// `ad_show_failed` analytics — BigQuery must never receive raw SDK error
/// text (unbounded cardinality, defeats aggregation). The numeric/string
/// error code is still sent separately (see `AnalyticsService.logAdFailed`'s
/// `errorCode` param) so per-code debugging isn't lost, just kept out of
/// the primary grouping dimension.
enum AdFailureCategory {
  noFill('no_fill'),
  network('network'),
  timeout('timeout'),
  notReady('not_ready'),
  invalidRequest('invalid_request'),
  internal('internal'),
  adapter('adapter'),
  mediation('mediation'),
  showFailure('show_failure'),
  callbackFailure('callback_failure'),
  unknown('unknown');

  const AdFailureCategory(this.value);

  final String value;
}

/// Maps AdMost's Android error-code catalogue (see `AdmostErrors.nameFor`
/// on the native side, e.g. `AD_ERROR_NO_FILL`, `AD_ERROR_ZONE_TIMEOUT`) and
/// iOS's raw human-readable `AMRError.errorDescription` strings into a
/// small controlled category enum.
///
/// Android hands Dart the numeric code (`errorCode: 400`) plus its constant
/// name (`errorMessage: AD_ERROR_NO_FILL`); [errorNameFor] resolves that pair
/// to the name so a numeric code is never categorised as `unknown`.
abstract final class AdErrorNormalizer {
  /// `errorName` for the app's own load timeout (no AdMost callback came).
  static const appLoadTimeout = 'APP_LOAD_TIMEOUT';

  /// `errorName` for the app's own show timeout (no `opened` callback came).
  static const appShowTimeout = 'APP_SHOW_TIMEOUT';

  /// AdMost's per-zone rate limit (Android code 501).
  static const tooManyRequests = 'AD_ERROR_TOO_MANY_REQUEST';

  /// AdMost Android SDK `AdMost.AD_ERROR_*` constants (amr 3.3.0). Android
  /// only: iOS `AMRError` codes use a different numbering.
  static const _androidCodeNames = {
    300: 'AD_ERROR_FREQ_CAP',
    301: 'AD_ERROR_FREQ_CAP_ON_SHOWN',
    302: 'AD_ERROR_TAG_PASSIVE',
    303: 'AD_ERROR_ZONE_PASSIVE',
    304: 'AD_ERROR_ZONE_TIMEOUT',
    305: 'AD_ERROR_FAILED_TO_SHOW',
    306: 'AD_ERROR_DEVICE_SCORE_IS_TOO_LOW',
    307: 'AD_ERROR_INITIALIZATION',
    308: 'AD_ERROR_BLOCKED_AD',
    400: 'AD_ERROR_NO_FILL',
    401: 'AD_ERROR_WATERFALL_EMPTY',
    402: 'AD_ERROR_INCOMPATIBLE_APP_ZONE_ID',
    500: 'AD_ERROR_CONNECTION',
    501: 'AD_ERROR_TOO_MANY_REQUEST',
  };

  /// The AdMost constant name for a failure (`AD_ERROR_NO_FILL`), or null
  /// when none is known (e.g. iOS, which only sends free-form text). Taken
  /// from [message] when the plugin already sent the name, from [errorCode]
  /// when that is the name, else looked up from a numeric Android code.
  /// [android] defaults to the current platform.
  static String? errorNameFor(
    String? errorCode,
    String? message, {
    bool? android,
  }) {
    final msg = message?.trim().toUpperCase() ?? '';
    if (msg.startsWith('AD_ERROR_')) return msg;
    final code = errorCode?.trim().toUpperCase() ?? '';
    if (code.startsWith('AD_ERROR_')) return code;
    final numeric = int.tryParse(code);
    if (numeric == null) return null;
    final isAndroid =
        android ?? defaultTargetPlatform == TargetPlatform.android;
    if (!isAndroid) return null;
    return _androidCodeNames[numeric] ?? 'AD_ERROR_$numeric';
  }

  static AdFailureCategory categoryFor(
    String? errorCode,
    String? message, {
    bool? android,
  }) {
    final name = errorNameFor(errorCode, message, android: android);
    if (name != null) {
      final byName = _categoryForCode(name);
      if (byName != AdFailureCategory.unknown) return byName;
    }
    final code = errorCode?.toUpperCase() ?? '';
    // A bare number (iOS, or an Android code with no known name) carries no
    // meaning of its own here: fall through to the message text.
    if (code.isNotEmpty && int.tryParse(code) == null) {
      final byCode = _categoryForCode(code);
      if (byCode != AdFailureCategory.unknown) return byCode;
    }
    return _categoryForMessage(message);
  }

  static AdFailureCategory _categoryForCode(String code) {
    if (code.contains('NO_FILL') || code.contains('WATERFALL_EMPTY')) {
      return AdFailureCategory.noFill;
    }
    if (code.contains('TIMEOUT')) return AdFailureCategory.timeout;
    if (code.contains('CONNECTION') || code.contains('TOO_MANY_REQUEST')) {
      return AdFailureCategory.network;
    }
    if (code.contains('FAILED_TO_SHOW')) return AdFailureCategory.showFailure;
    if (code.contains('INITIALIZATION')) return AdFailureCategory.internal;
    if (code.contains('INCOMPATIBLE_APP_ZONE_ID') ||
        code.contains('BLOCKED_AD')) {
      return AdFailureCategory.invalidRequest;
    }
    if (code.contains('FREQ_CAP') ||
        code.contains('TAG_PASSIVE') ||
        code.contains('ZONE_PASSIVE')) {
      return AdFailureCategory.mediation;
    }
    if (code.contains('DEVICE_SCORE')) return AdFailureCategory.internal;
    return AdFailureCategory.unknown;
  }

  static AdFailureCategory _categoryForMessage(String? message) {
    final msg = message?.toLowerCase() ?? '';
    if (msg.isEmpty) return AdFailureCategory.unknown;
    if (msg.contains('no fill') ||
        msg.contains('no ad') ||
        msg.contains('no placement')) {
      return AdFailureCategory.noFill;
    }
    if (msg.contains('timeout') || msg.contains('timed out')) {
      return AdFailureCategory.timeout;
    }
    if (msg.contains('network') ||
        msg.contains('internet') ||
        msg.contains('connection')) {
      return AdFailureCategory.network;
    }
    if (msg.contains('not ready') || msg.contains('not loaded')) {
      return AdFailureCategory.notReady;
    }
    if (msg.contains('adapter')) return AdFailureCategory.adapter;
    if (msg.contains('invalid')) return AdFailureCategory.invalidRequest;
    if (msg.contains('callback')) return AdFailureCategory.callbackFailure;
    return AdFailureCategory.unknown;
  }
}
