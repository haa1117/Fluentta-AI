import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'admost_ad_events.dart';
import 'admost_banner_controller.dart';
import 'admost_banner_size.dart';

// `state` lets the host dispose the native view; kept as upstream wrote it.
// ignore: must_be_immutable
class AdmostNativeAd extends StatefulWidget {
  final String adUnitId;
  final AdmostBannerSize adSize;
  final String? xibNameForIOS;
  final void Function(AdmostAdEvent, Map<String, dynamic>)? listener;
  final void Function(AdmostBannerController?)? onNativeAdCreated;
  final String? tag;
  // ignore: library_private_types_in_public_api
  _AdmostNativeAdState? state;

  AdmostNativeAd({
    Key? key,
    required this.adUnitId,
    required this.adSize,
    this.listener,
    this.onNativeAdCreated,
    this.xibNameForIOS,
    this.tag,
  }) : super(key: key);

  @override
  State<AdmostNativeAd> createState() => _AdmostNativeAdState();

  void dispose() {
    state?.dispose();
    state = null;
  }
}

class _AdmostNativeAdState extends State<AdmostNativeAd> {
  AdmostBannerController? _controller;

  @override
  Widget build(BuildContext context) {
    // This is used in the platform side to register the view.
    final String viewType = 'admost_flutter/banner';

    if (defaultTargetPlatform == TargetPlatform.android) {
      // Pass parameters to the platform side.
      final Map<String, dynamic> creationParamsAndroid = <String, dynamic>{
        'adUnitId': widget.adUnitId,
        'isNativeAd': 'true',
        'tag': widget.tag
      };

      return SizedBox(
        width: widget.adSize.width >= 0
            ? widget.adSize.width.toDouble()
            : double.infinity,
        height: widget.adSize.height >= 0
            ? widget.adSize.height.toDouble()
            : double.infinity,
        child: AndroidView(
          viewType: viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: creationParamsAndroid,
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _onPlatformViewCreated,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      // Pass parameters to the platform side.
      final Map<String, dynamic> creationParamsIOS = <String, dynamic>{
        'adUnitId': widget.adUnitId,
        'adSize': widget.adSize.toMap,
        'xibName': widget.xibNameForIOS,
        'isNativeAd': 'true',
        'tag': widget.tag
      };

      return SizedBox(
        width: widget.adSize.width >= 0
            ? widget.adSize.width.toDouble()
            : double.infinity,
        height: widget.adSize.height >= 0
            ? widget.adSize.height.toDouble()
            : double.infinity,
        child: UiKitView(
          viewType: viewType,
          creationParams: creationParamsIOS,
          creationParamsCodec: StandardMessageCodec(),
          onPlatformViewCreated: _onPlatformViewCreated,
        ),
      );
    } else {
      return Text('$defaultTargetPlatform is not yet supported by the plugin');
    }
  }

  void _onPlatformViewCreated(int id) {
    _controller = AdmostBannerController(id, widget.listener);

    if (widget.onNativeAdCreated != null) {
      widget.onNativeAdCreated!(_controller);
    }
    widget.state = this;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}
