import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'admost_banner_controller.dart';
import 'admost_banner_size.dart';
import 'admost_ad_events.dart';

// `state` lets the host dispose the native view; kept as upstream wrote it.
// ignore: must_be_immutable
class AdmostBanner extends StatefulWidget {
  final String adUnitId;
  final AdmostBannerSize adSize;
  final String? tag;
  final void Function(AdmostAdEvent, Map<String, dynamic>)? listener;
  final void Function(AdmostBannerController?)? onBannerCreated;
  // ignore: library_private_types_in_public_api
  _AdmostBannerState? state;

  AdmostBanner({
    Key? key,
    required this.adUnitId,
    required this.adSize,
    this.listener,
    this.onBannerCreated,
    this.tag
  }) : super(key: key);

  @override
  State<AdmostBanner> createState() => _AdmostBannerState();

  void dispose() {
    state?.dispose();
    state = null;
  }
}

class _AdmostBannerState extends State<AdmostBanner> {
  AdmostBannerController? _controller;

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return SizedBox(
        width: widget.adSize.width >= 0
            ? widget.adSize.width.toDouble()
            : double.infinity,
        height: widget.adSize.height >= 0
            ? widget.adSize.height.toDouble()
            : double.infinity,
        child: AndroidView(
          key: UniqueKey(),
          viewType: 'admost_flutter/banner',
          creationParams: <String, dynamic>{
            "adUnitId": widget.adUnitId,
            "adSize": widget.adSize.toMap,
            'isNativeAd': 'false',
            "tag":widget.tag
          },
          creationParamsCodec: StandardMessageCodec(),
          onPlatformViewCreated: _onPlatformViewCreated,
        ),
      );
    } else if (defaultTargetPlatform == TargetPlatform.iOS) {
      return SizedBox(
        key: UniqueKey(),
        width: widget.adSize.width.toDouble(),
        height: widget.adSize.height.toDouble(),
        child: UiKitView(
          viewType: 'admost_flutter/banner',
          creationParams: <String, dynamic>{
            "adUnitId": widget.adUnitId,
            "adSize": widget.adSize.toMap,
            'isNativeAd': 'false',
            "tag":widget.tag
          },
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

    if (widget.onBannerCreated != null) {
      widget.onBannerCreated!(_controller);
    }
    widget.state = this;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }
}
