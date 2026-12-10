import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class Admost {
  /// Starts Admost mediation and analytics functions, it must be called at the very beginning of the application life cycle
  /// appId : Application id got from Admost dashboard
  String? appId;
  String? userConsent;
  String? subjectToGDPR;
  String? subjectToCCPA;

  Admost._internal();
  static final Admost _sharedInstance = Admost._internal();

  static Future<bool> initialize(
      {required String appId,
      String? userConsent,
      String? subjectToGDPR,
      String? subjectToCCPA}) async {
    MethodChannel channel = const MethodChannel('admost_flutter');
    _sharedInstance.appId = appId;
    Map<String, String> config = {
      "appId": appId,
    };
    if (userConsent != null) {
      config["userConsent"] = userConsent;
    }
    if (subjectToGDPR != null) {
      config["subjectToGDPR"] = subjectToGDPR;
    }
    if (subjectToCCPA != null) {
      config["subjectToCCPA"] = subjectToCCPA;
    }

    lastInitErrorCode = null;
    try {
      final bool? result =
          (await channel.invokeMethod<bool>('initialize', config));
      if (result != true) lastInitErrorCode = 'returned_false';
      return result ?? false;
    } on PlatformException catch (e) {
      // FORK ADDITION: keep the native onInitFailed code (or the exception
      // code) so the app can report *why* init failed.
      lastInitErrorCode = e.code;
      debugPrint("<ADMOST> initialize erorr: $e");
      return false;
    } catch (e) {
      lastInitErrorCode = e.runtimeType.toString();
      debugPrint("<ADMOST> initialize erorr: $e");
      return false;
    }
  }

  /// FORK ADDITION. Why the last [initialize] call returned `false`: the
  /// native `onInitFailed` code, `returned_false`, or the exception type.
  /// `null` after a successful call.
  static String? lastInitErrorCode;

  /// Opens up test screen for ad network testing, available only for testers
  /// To be tester, Google Advertising Id has to be entered in the Admost Dashboard Testers screen
  Admost.startTestSuite(String appId) {
    Map<String, String> config = {"appId": appId};
    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('startTestSuite', config);
  }

  Admost.setCanRequestAds(bool value) {
    Map<String, bool> config = {"canRequestAds": value};
    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('setCanRequestAds', config);
  }

  Admost.setCustomVendors(Map<String, bool> vendors) {
    Map<String, Map<String, bool>> config = {"vendors": vendors};
    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('setCustomVendors', config);
  }

  static void trackIAPForIOS(
      String identifier, String currencyCode, double amount,
      {List<String>? tags}) {
    Map<String, dynamic> config = {
      "identifier": identifier,
      "currencyCode": currencyCode,
      "amount": amount,
      "tags": tags,
    };

    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('trackIAP', config);
  }

  static void trackIAPForAndroid(
      String originalJSON, String signature, String currencyCode, double price,
      {List<String>? tags}) {
    Map<String, dynamic> config = {
      "originalJSON": originalJSON,
      "signature": signature,
      "currencyCode": currencyCode,
      "price": price,
      "tags": tags,
    };

    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('trackIAP', config);
  }

  static void setUserId(String userId) {
    Map<String, String> config = {"userId": userId};
    MethodChannel channel = const MethodChannel('admost_flutter');
    channel.invokeMethod('setUserId', config);
  }

  /// Possible return values : "CCPA" , "GDPR" , "None"
  static Future<String?> get isPrivacyConsentRequired async {
    MethodChannel channel = const MethodChannel('admost_flutter');
    final String? status =
        (await channel.invokeMethod<String>('isPrivacyConsentRequired'));
    return status;
  }
}
