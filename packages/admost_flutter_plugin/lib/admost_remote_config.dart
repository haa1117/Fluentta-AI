import 'package:flutter/services.dart';

class AdMostRemoteConfig {

  static const MethodChannel _channel = MethodChannel('admost_flutter/remote_config');

  static Future<bool?> getBoolean({required String key,
    required bool defaultValue}) async {
    Map<String, Object> config = {
      "key": key,
      "defaultValue": defaultValue
    };
    final bool? status =
        (await _channel.invokeMethod<bool>('getBoolean', config));
    return status;
  }

  static Future<String?> getString({required String key,
    required String defaultValue}) async {
    Map<String, Object> config = {
      "key": key,
      "defaultValue": defaultValue
    };
    final String? status =
    (await _channel.invokeMethod<String>('getString', config));
    return status;
  }

  static Future<num?> getNum({required String key,
    required num defaultValue}) async {
    Map<String, Object> config = {
      "key": key,
      "defaultValue": defaultValue
    };
    final num? status =
    (await _channel.invokeMethod<num>('getNum', config));
    return status;
  }

}
