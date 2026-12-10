import 'package:flutter/material.dart';
import 'package:fluentta_ai/core/constants/app_fonts.dart';
import 'package:fluentta_ai/core/theme/app_colors.dart';

/// Loading placeholder of a banner slot: the centered 320×50 unit.
class BannerAdShimmer extends StatelessWidget {
  const BannerAdShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Container(
        width: 320,
        height: 50,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: isDark ? AppColors.surfaceBgDarkColor : AppColors.adBackground,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isDark ? AppColors.borderDarkColor : AppColors.borderLight,
          ),
        ),
        child: const BannerAdShimmerContent(),
      ),
    );
  }
}

/// Loading placeholder of a native slot: a framed card of [height].
class NativeAdShimmer extends StatelessWidget {
  const NativeAdShimmer({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.scaffoldBackground(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppColors.borderDarkColor : AppColors.borderLight,
        ),
      ),
      child: NativeAdShimmerContent(height: height),
    );
  }
}

/// Shimmer tone for ad placeholders: a tinted neutral, so the sweep reads
/// clearly in both light and dark theme.
class _AdShimmerTone {
  const _AdShimmerTone({
    required this.base,
    required this.highlight,
    required this.chipBg,
    required this.chipFg,
  });

  factory _AdShimmerTone.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // The screen's own background with a quiet brand lift, so the sweep reads
    // as part of the screen rather than a gray card dropped on top of it.
    final canvas = AppColors.scaffoldBackground(context);
    return _AdShimmerTone(
      base: Color.alphaBlend(AppColors.primaryColor.withValues(alpha: 0.08), canvas),
      highlight: Color.alphaBlend(
        AppColors.primaryColor.withValues(alpha: 0.22),
        canvas,
      ),
      chipBg: Color.alphaBlend(
        AppColors.primaryColor.withValues(alpha: 0.12),
        canvas,
      ),
      chipFg: isDark ? AppColors.textSecondaryDark : AppColors.textSecondary,
    );
  }

  final Color base;
  final Color highlight;
  final Color chipBg;
  final Color chipFg;
}

/// A single shimmer "bone" — a solid block that [_ShimmerSweep] animates.
Widget _bar({double? width, required double height, double radius = 4}) {
  return Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Small "Ad" badge overlaid on a shimmering slot so a still-loading ad slot reads
/// as an ad placeholder rather than generic loading content.
class _AdChip extends StatelessWidget {
  const _AdChip({required this.tone});

  final _AdShimmerTone tone;

  @override
  Widget build(BuildContext context) {
    return PositionedDirectional(
      top: 8,
      start: 8,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: tone.chipBg,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: tone.chipFg.withValues(alpha: 0.25)),
        ),
        child: Text(
          'Ad',
          style: TextStyle(
            fontFamily: AppFonts.plusJakartaSans,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.3,
            color: tone.chipFg,
          ),
        ),
      ),
    );
  }
}

/// Animates a moving highlight band across [child]'s white "bone" shapes —
/// the same visual effect the `shimmer` pub package's `Shimmer.fromColors`
/// produces (a left-to-right gradient sweep, continuously repeating),
/// reproduced by hand so this app doesn't pick up a new dependency for it.
class _ShimmerSweep extends StatefulWidget {
  const _ShimmerSweep({
    required this.tone,
    required this.period,
    required this.child,
  });

  final _AdShimmerTone tone;
  final Duration period;
  final Widget child;

  @override
  State<_ShimmerSweep> createState() => _ShimmerSweepState();
}

class _ShimmerSweepState extends State<_ShimmerSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.period)
      ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(-1 + (_controller.value * 3), 0),
              end: Alignment(0 + (_controller.value * 3), 0),
              colors: [
                widget.tone.base,
                widget.tone.highlight,
                widget.tone.base,
              ],
              stops: const [0.0, 0.5, 1.0],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// Banner-shaped shimmer content (thumbnail + two text lines + a button
/// block) plus the "Ad" chip — what a banner slot shows while its banner
/// hasn't loaded yet. Matches a standard 320×50 banner's rough content
/// layout so the placeholder reads as "an ad is about to appear here"
/// rather than a blank loading box.
class BannerAdShimmerContent extends StatelessWidget {
  const BannerAdShimmerContent({super.key, this.width, this.height = 50});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tone = _AdShimmerTone.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _ShimmerSweep(
            tone: tone,
            period: const Duration(milliseconds: 1000),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  _bar(width: 36, height: 36, radius: 6),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bar(width: double.infinity, height: 10, radius: 3),
                        const SizedBox(height: 6),
                        _bar(width: 110, height: 8, radius: 3),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  _bar(width: 60, height: 26, radius: 6),
                ],
              ),
            ),
          ),
          _AdChip(tone: tone),
        ],
      ),
    );
  }
}

/// Native-tile-shaped shimmer content (a large image block over an icon +
/// two text lines + a button footer) plus the "Ad" chip — what
/// a native slot shows while its native ad hasn't loaded yet.
class NativeAdShimmerContent extends StatelessWidget {
  const NativeAdShimmerContent({super.key, this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final tone = _AdShimmerTone.of(context);
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned.fill(
            child: _ShimmerSweep(
              tone: tone,
              period: const Duration(milliseconds: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Expanded(
                    flex: 11,
                    child: ColoredBox(color: Colors.white),
                  ),
                  Expanded(
                    flex: 9,
                    child: ClipRect(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _bar(width: 28, height: 28, radius: 14),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      _bar(
                                        width: double.infinity,
                                        height: 9,
                                        radius: 3,
                                      ),
                                      const SizedBox(height: 4),
                                      _bar(width: 90, height: 7, radius: 3),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            _bar(width: double.infinity, height: 7, radius: 3),
                            const Spacer(),
                            Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: _bar(width: 88, height: 26, radius: 8),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _AdChip(tone: tone),
        ],
      ),
    );
  }
}
