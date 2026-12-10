import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';


/// The status values for app tracking authorization.
///
/// After a device receives an authorization request to approve access to app-related
/// data that can be used for tracking the user or the device, the returned value is
/// either:
///
/// - ``AppTrackingTransparency/ATTrackingManager/AuthorizationStatus/authorized``, or
/// - ``AppTrackingTransparency/ATTrackingManager/AuthorizationStatus/denied``.
///
/// Before a device receives an authorization request to approve access to app-related
/// data that can be used for tracking the user or the device, the returned value is:
/// ``AppTrackingTransparency/ATTrackingManager/AuthorizationStatus/notDetermined``.
///
/// If authorization to use app tracking data is restricted, the value is: ``AppTrackingTransparency/ATTrackingManager/AuthorizationStatus/restricted``.
enum AdmostTrackingAuthorizationStatus {
  /// The value that returns when the app can’t determine the user’s
  /// authorization status for access to app-related data for tracking the
  /// user or the device.
  ///
  /// - Note: If you check the authorization status on a platform that doesn't support it,
  /// the result is always `AuthorizationStatus.notDetermined`.
  notDetermined,

  /// The value that returns if authorization to access app-related data for
  /// tracking the user or the device has a restricted status.
  ///
  /// A restricted condition means the device does not prompt for tracking
  /// authorization when a request is made, nor is it displayed when the
  /// corresponding permission description is triggered. On restricted devices, the
  /// setting to allow apps to request tracking is disabled and cannot be changed.
  restricted,

  /// The value that returns if the user denies authorization to access
  /// app-related data for tracking the user or the device.
  ///
  /// The end user has denied the authorization request to access app-related
  /// data that can be used for tracking the user or the device.
  denied,

  /// The value that returns if the user authorizes access to app-related data for
  /// tracking the user or the device.
  ///
  /// This setting allows users to opt in or out of allowing apps to request user
  /// consent to access app-related data for tracking the user or the device. End
  /// users can revoke permission at any time through the device's privacy settings.
  authorized
}

class AdmostATTrackingManager {
  static const MethodChannel _channel = MethodChannel('admost_flutter');

  static Future<AdmostTrackingAuthorizationStatus>
      getTrackingAuthorizationStatus() async {
    if (Platform.isIOS) {
      final int? status =
          await _channel.invokeMethod<int?>('getTrackingAuthorizationStatus');
      return AdmostTrackingAuthorizationStatus.values[status ?? 0];
    }
    return AdmostTrackingAuthorizationStatus.authorized;
  }

  static Future<AdmostTrackingAuthorizationStatus>
      requestTrackingAuthorization() async {
    if (Platform.isIOS) {
      final int? status =
          await (_channel.invokeMethod<int?>('requestTrackingAuthorization'));
      return AdmostTrackingAuthorizationStatus.values[status ?? 0];
    }
    return AdmostTrackingAuthorizationStatus.authorized;
  }
}
