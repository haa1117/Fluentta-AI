import 'dart:async';
import 'dart:math' as math;

import 'package:admost_flutter_plugin/admost_ad_events.dart';
import 'package:flutter/material.dart';
import 'package:fluentta_ai/core/ads/ad_mount_gate.dart';
import 'package:fluentta_ai/core/ads/ad_network_status.dart';
import 'package:fluentta_ai/core/ads/ad_placement.dart';
import 'package:fluentta_ai/core/ads/ad_preload_drivers.dart';
import 'package:fluentta_ai/core/ads/ad_preload_types.dart';
import 'package:fluentta_ai/core/ads/ad_request_throttle.dart';
import 'package:fluentta_ai/core/ads/admost_config.dart';
import 'package:fluentta_ai/core/ads/admost_service.dart';
import 'package:fluentta_ai/core/ads/cover_grace.dart';
import 'package:fluentta_ai/core/ads/full_screen_ad_slot.dart';
import 'package:fluentta_ai/widgets/ads/ad_shimmer.dart';
import 'package:fluentta_ai/widgets/ads/admost_platform_hosts.dart';

/// Standard banner slot — wire on Home, Learn, Setup, Role Play screens.
class AdBannerWidget extends StatelessWidget {
  const AdBannerWidget({
    super.key,
    required this.placement,
    this.fallbackHeight = 50,
  });

  final AdPlacement placement;
  final double fallbackHeight;

  static const double _width = 320;
  static const double _height = 50;

  @override
  Widget build(BuildContext context) {
    return _AdMostSlot(
      placement: placement,
      isNative: false,
      height: _height,
      shimmerHeight: fallbackHeight,
    );
  }
}

/// Native template slot — used on lesson complete and similar screens.
class AdNativeWidget extends StatelessWidget {
  const AdNativeWidget({super.key, required this.placement, this.height});

  final AdPlacement placement;
  final double? height;

  /// AdMost's native template is a fixed 250 high; a shorter slot would crop
  /// the ad.
  static const double _adHeight = 250;

  @override
  Widget build(BuildContext context) {
    final slotHeight = math.max(height ?? _adHeight, _adHeight);
    return _AdMostSlot(
      placement: placement,
      isNative: true,
      height: slotHeight,
      shimmerHeight: slotHeight,
    );
  }
}

/// One AdMost platform-view ad. Mounting the view starts a request that
/// cannot be called back, so it adopts a preloaded ad when there is one and
/// otherwise waits its turn at the [AdMountGate]. A failed load is retried
/// after 5, 10, 20, 40, then every 60 s.
class _AdMostSlot extends StatefulWidget {
  const _AdMostSlot({
    required this.placement,
    required this.isNative,
    required this.height,
    required this.shimmerHeight,
  });

  final AdPlacement placement;
  final bool isNative;
  final double height;
  final double shimmerHeight;

  @override
  State<_AdMostSlot> createState() => _AdMostSlotState();
}

class _AdMostSlotState extends State<_AdMostSlot> {
  static const _tag = InlinePreloadDriver.tag;

  bool _isLoaded = false;

  /// The last load failed and its retry is still waiting.
  bool _failed = false;

  int _attempt = 0;
  Timer? _retryTimer;

  /// A new generation is a fresh view, so it takes its turn again.
  int _generation = 0;

  /// The current generation may mount its view.
  bool _mayMount = false;

  /// A mount decision is in progress.
  bool _deciding = false;

  /// Banner only: the unit's size. A zone with adaptive banners on fills with
  /// a screen-wide ad that is larger than the standard 320×50.
  static const _standardSize = Size(AdBannerWidget._width, AdBannerWidget._height);
  Size _bannerSize = _standardSize;

  /// The view was built in the last build.
  bool _hostLive = false;

  final _waiter = AdMountWaiter();
  late final _coverGrace = CoverGrace(
    onExpired: () {
      if (mounted) setState(() {});
    },
  );
  late final _driver = InlinePreloadDriver(
    zoneId: widget.isNative
        ? AdMostConfig.nativeZoneId
        : AdMostConfig.bannerZoneId,
    isNative: widget.isNative,
  );

  String get _zoneId => _driver.zoneId;
  PreloadFormat get _format =>
      widget.isNative ? PreloadFormat.oldNative : PreloadFormat.banner;
  @override
  void initState() {
    super.initState();
    AdMostService.instance.addListener(_onServiceUpdated);
  }

  @override
  void dispose() {
    AdMostService.instance.removeListener(_onServiceUpdated);
    _retryTimer?.cancel();
    _waiter.cancel();
    _coverGrace.dispose();
    super.dispose();
  }

  void _onServiceUpdated() {
    if (!mounted) return;
    setState(() {});
  }

  void _scheduleRetry() {
    final seconds = math.min(5 * math.pow(2, math.min(_attempt, 4)), 60);
    _attempt += 1;
    _failed = true;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: seconds.toInt()), () {
      if (mounted) setState(() => _failed = false);
    });
  }

  Future<void> _decideMount(int generation) async {
    final status = await _driver.status();
    if (!mounted) return;
    if (generation != _generation) {
      setState(() => _deciding = false);
      return;
    }
    // The warm ad is shared by every slot: claim it so a second slot deciding
    // in the same frame goes through the gate instead.
    final adoptsWarm =
        (status == PreloadStatus.loaded || status == PreloadStatus.loading) &&
        WarmAdClaims.tryClaim(_zoneId, _tag);
    _waiter.wait(
      _zoneId,
      adoptsWarm: adoptsWarm,
      onTurn: () async {
        if (!mounted) return;
        // A failed warm entry would only replay its failure: replace it with
        // a fresh request, which the view then adopts.
        if (status == PreloadStatus.failed && generation == _generation) {
          await _driver.request();
          if (!mounted) return;
        }
        if (!adoptsWarm) AdPreloadSignals.markRequested(_format);
        setState(() {
          _deciding = false;
          _mayMount = generation == _generation;
        });
      },
    );
  }

  void _onEvent(AdmostAdEvent event, Map<String, dynamic> args) {
    if (!mounted) return;
    if (event == AdmostAdEvent.loaded && !widget.isNative) {
      final size = _sizeFrom(args);
      // An auto-refresh may bring an ad of another size.
      if (size != _bannerSize) setState(() => _bannerSize = size);
    }
    if (_isLoaded) return; // auto-refreshes don't count
    switch (event) {
      case AdmostAdEvent.loaded:
        AdRequestThrottle.recordSuccess(_zoneId);
        _retryTimer?.cancel();
        setState(() {
          _isLoaded = true;
          _failed = false;
        });
        AdMostService.instance.recordImpression(widget.placement);
        AdPreloadSignals.markUsed(_format);
      case AdmostAdEvent.failedToLoad:
        // Always logged — a release-build failure is otherwise invisible.
        debugPrint(
          '[ADMOST] ${_format.name} load failed [${widget.placement.name}]: '
          '${args['errorCode']} ${args['errorMessage']}',
        );
        FullScreenAdSlot.recordLoadFailure(_zoneId, args);
        setState(_scheduleRetry);
      default:
        break;
    }
  }

  static Size _sizeFrom(Map<String, dynamic> args) {
    double side(String key) => (args[key] as num?)?.toDouble() ?? 0;
    return Size(
      math.max(side('width'), _standardSize.width),
      math.max(side('height'), _standardSize.height),
    );
  }

  /// A view that goes away (failure, premium, offline, placement off) takes
  /// its generation with it; an unused turn is given back.
  void _settleHost(bool mountHost) {
    if (mountHost) {
      _hostLive = true;
      return;
    }
    if (_hostLive) {
      _hostLive = false;
      _generation++;
      _isLoaded = false;
      _bannerSize = _standardSize;
    }
    _mayMount = false;
  }

  @override
  Widget build(BuildContext context) {
    final service = AdMostService.instance;
    final visible = service.shouldShowSlot(widget.placement);
    // A dialog, sheet or page on top. A filled native stays under it; anything
    // else keeps its view through a short cover, gives it up after the grace,
    // and never mounts a new one while covered.
    final covered =
        !(ModalRoute.of(context)?.isCurrent ?? true) &&
        !(widget.isNative && _isLoaded);
    _coverGrace.update(covered);
    final canMount =
        visible &&
        service.isInitialized &&
        (AdNetworkStatus.isOnline || _isLoaded) &&
        !_failed &&
        (!covered || (_hostLive && !_coverGrace.expired));
    if (canMount && !_mayMount && !_deciding) {
      _deciding = true;
      unawaited(_decideMount(_generation));
    }
    final mountHost = canMount && _mayMount;
    _settleHost(mountHost);

    if (!visible) return const SizedBox.shrink();

    if (!widget.isNative) {
      // The whole ad is always visible: shown at its own size, or scaled down
      // when the slot is narrower. The tree stays the same shape throughout,
      // so a new size never recreates the ad view.
      return SizedBox(
        width: double.infinity,
        height: _isLoaded ? null : widget.shimmerHeight,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: _bannerSize.width),
            child: AspectRatio(
              aspectRatio: _bannerSize.aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (mountHost) _buildHost(),
                  if (!_isLoaded) const BannerAdShimmer(),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      height: _isLoaded ? widget.height : widget.shimmerHeight,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (mountHost) _buildHost(),
          if (!_isLoaded) NativeAdShimmer(height: widget.shimmerHeight),
        ],
      ),
    );
  }

  Widget _buildHost() {
    final key = ValueKey('$_zoneId-$_generation');
    if (widget.isNative) {
      return AdMostNativeHost(
        key: key,
        zoneId: _zoneId,
        tag: _tag,
        listener: _onEvent,
      );
    }
    return FittedBox(
      key: key,
      child: SizedBox.fromSize(
        size: _bannerSize,
        child: AdMostBannerHost(zoneId: _zoneId, tag: _tag, listener: _onEvent),
      ),
    );
  }
}
