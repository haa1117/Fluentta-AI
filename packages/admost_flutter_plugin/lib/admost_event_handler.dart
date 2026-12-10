import 'package:flutter/services.dart';

import 'admost_ad_events.dart';
export 'admost_ad_events.dart';

abstract class AdmostEventHandler {
  final Function(AdmostAdEvent, Map<String, dynamic>)? _listener;

  AdmostEventHandler(Function(AdmostAdEvent, Map<String, dynamic>)? listener)
      : _listener = listener;

  Future<dynamic> handleEvent(MethodCall call) async {
    Map<String, dynamic> args = <String, dynamic>{};
    if (call.arguments != null) {
        args = Map.from(call.arguments);
    }
    switch (call.method) {
      case 'loaded':
        _listener!(AdmostAdEvent.loaded, args);
        break;
      case 'opened':
        _listener!(AdmostAdEvent.opened, args);
        break;
      case 'failedToLoad':
        _listener!(AdmostAdEvent.failedToLoad, args);
        break;
      case 'failedToShow':
        _listener!(AdmostAdEvent.failedToShow, args);
        break;
      case 'clicked':
        _listener!(AdmostAdEvent.clicked, args);
        break;
      case 'dismissed':
        _listener!(AdmostAdEvent.dismissed, args);
        break;
      case 'completed':
        _listener!(AdmostAdEvent.completed, args);
        break;
      case 'statusChanged':
        _listener!(AdmostAdEvent.statusChanged, args);
        break;
      case 'onAdRevenuePaid':
        _listener!(AdmostAdEvent.onAdRevenuePaid, args);
        break;
    }

    return null;
  }
}
