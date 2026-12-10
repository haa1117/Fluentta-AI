import 'dart:io';

import 'package:flutter/foundation.dart';

/// AdMost (AMR) application + zone IDs (app-only — never in Firestore).
///
/// Debug builds use AdMost's public demo IDs; release/profile builds use the
/// Fluenta IDs. While the Fluenta IDs are empty, those builds show no ads.
///
/// The AdMob app ID in AndroidManifest / Info.plist is unrelated to these: it
/// is read by AdMost's AdMob/AdX adapter and must stay there.
abstract final class AdMostConfig {
  // --- Fluenta — production IDs (AdMost dashboard) ---
  // TODO: fill in from the AdMost dashboard before releasing.
  static const _androidProduction = (
    app: '',
    banner: '',
    native: '',
    interstitial: '',
    appOpen: '',
    rewarded: '',
  );
  static const _iosProduction = (
    app: '',
    banner: '',
    native: '',
    interstitial: '',
    appOpen: '',
    rewarded: '',
  );

  // --- AdMost's public demo IDs (debug only) ---
  // There is no demo app-open zone, so the interstitial one stands in for it.
  static const _androidTest = (
    app: '6cc8e89a-b52a-4e9a-bb8c-579f7ec538fe',
    banner: '9fb970db-7d96-4ef2-ac8c-d88ec22270ff',
    native: '951d398e-b6ec-40a7-bc80-6b4b223418df',
    interstitial: 'f99e409b-f9ab-4a2e-aa9a-4d143e6809ae',
    appOpen: 'f99e409b-f9ab-4a2e-aa9a-4d143e6809ae',
    rewarded: '88cfcfd0-2f8c-4aba-9f36-cc0ac99ab140',
  );
  static const _iosTest = (
    app: '15066ddc-9c18-492c-8185-bea7e4c7f88c',
    banner: 'b4009772-de04-42c4-bbaa-c18da9e4a1ab',
    native: 'c72a4a52-23c5-4c34-9eb1-7bbc4c08c7e4',
    interstitial: '39f74377-5682-436a-9338-9d1c4df410bd',
    appOpen: '39f74377-5682-436a-9338-9d1c4df410bd',
    rewarded: '2bdefd44-5269-4cbc-b93a-373b74a2f067',
  );

  /// Debug → demo IDs. Release/profile → Fluenta production IDs.
  static bool get useTestIds => kDebugMode;

  static final _ids = useTestIds
      ? (Platform.isIOS ? _iosTest : _androidTest)
      : (Platform.isIOS ? _iosProduction : _androidProduction);

  static String get appId => _ids.app;
  static String get bannerZoneId => _ids.banner;
  static String get nativeZoneId => _ids.native;
  static String get interstitialZoneId => _ids.interstitial;
  static String get appOpenZoneId => _ids.appOpen;
  static String get rewardedZoneId => _ids.rewarded;

  static bool get isConfigured => appId.isNotEmpty;
}
