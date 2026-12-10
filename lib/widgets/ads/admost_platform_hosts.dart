import 'package:admost_flutter_plugin/admost_ad_events.dart';
import 'package:admost_flutter_plugin/admost_banner.dart';
import 'package:admost_flutter_plugin/admost_banner_size.dart';
import 'package:admost_flutter_plugin/admost_native_ad.dart';
import 'package:flutter/widgets.dart';
import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';

typedef AdMostListener =
    void Function(AdmostAdEvent event, Map<String, dynamic> args);

/// Keeps [AdmostBanner] alive across parent rebuilds: the plugin assigns a
/// new key to its platform view on every build, which would destroy the ad.
///
/// Building a host starts a zone request (or adopts a warmed ad), so callers
/// build it only once `AdMountGate` allows it.
class AdMostBannerHost extends StatefulWidget {
  const AdMostBannerHost({
    super.key,
    required this.zoneId,
    required this.tag,
    required this.listener,
  });

  final String zoneId;
  final String tag;
  final AdMostListener listener;

  @override
  State<AdMostBannerHost> createState() => _AdMostBannerHostState();
}

class _AdMostBannerHostState extends State<AdMostBannerHost> {
  late final AdmostBanner _banner;

  @override
  void initState() {
    super.initState();
    AdRequestThrottle.note(widget.zoneId, tag: widget.tag);
    _banner = AdmostBanner(
      adUnitId: widget.zoneId,
      adSize: AdmostBannerSize.BANNER,
      tag: widget.tag,
      listener: widget.listener,
    );
  }

  @override
  Widget build(BuildContext context) => _banner;
}

/// Same lifecycle fix as [AdMostBannerHost], for [AdmostNativeAd].
class AdMostNativeHost extends StatefulWidget {
  const AdMostNativeHost({
    super.key,
    required this.zoneId,
    required this.tag,
    required this.listener,
  });

  static const String xibNameForIOS = 'AMRNativeAdBaseView250';

  final String zoneId;
  final String tag;
  final AdMostListener listener;

  @override
  State<AdMostNativeHost> createState() => _AdMostNativeHostState();
}

class _AdMostNativeHostState extends State<AdMostNativeHost> {
  late final AdmostNativeAd _nativeAd;

  @override
  void initState() {
    super.initState();
    AdRequestThrottle.note(widget.zoneId, tag: widget.tag);
    _nativeAd = AdmostNativeAd(
      adUnitId: widget.zoneId,
      adSize: AdmostBannerSize.MEDIUM_RECTANGLE,
      xibNameForIOS: AdMostNativeHost.xibNameForIOS,
      tag: widget.tag,
      listener: widget.listener,
    );
  }

  @override
  Widget build(BuildContext context) => _nativeAd;
}
