import 'package:flutter/material.dart';

import '../app_palette.dart';
import 'app_glass.dart';

/// iOS 26 "scroll edge effect" for the top of a page: the bar background
/// that fades in *as content scrolls under it*.
///
/// [amount] (0…1) is driven by the scroll offset, so nothing toggles:
///
/// * glass on ([AppGlassStyle.liquid]): blur and tint grow with [amount] and
///   a soft dim fades out just below the bar (the "soft" edge style);
/// * glass off: the classic translucent bar background and hairline fade in.
///
/// Fill the bar's box with it (`Positioned.fill`); the soft edge paints
/// [softEdge] px *below* the box, so the parent must not clip.
/// `MediaQuery.highContrast` gives an opaque bar with a hairline.
class AppScrollEdge extends StatelessWidget {
  const AppScrollEdge({super.key, required this.amount, this.softEdge = 14});

  /// 0 = content not under the bar, 1 = fully scrolled under.
  final double amount;

  /// Height of the dim below the bar (glass on only).
  final double softEdge;

  @override
  Widget build(BuildContext context) {
    final a = amount.clamp(0.0, 1.0);
    if (a <= 0.004) return const SizedBox.expand();
    final p = context.palette;
    final style = context.glassStyle;

    if (MediaQuery.highContrastOf(context)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Color.alphaBlend(p.barBg, p.bg).withValues(alpha: a),
          border: Border(
            bottom: BorderSide(color: p.text3.withValues(alpha: a), width: 1),
          ),
        ),
        child: const SizedBox.expand(),
      );
    }

    if (style.isLiquid) {
      final tint = AppGlass.liquidBarTint(p);
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: BackdropFilter(
              filter: AppGlass.backdropFilterFor(style, a),
              child: ColoredBox(
                color: tint.withValues(alpha: tint.a * a),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          if (softEdge > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: -softEdge,
              height: softEdge,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        tint.withValues(alpha: tint.a * a * .8),
                        tint.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return ClipRect(
      child: BackdropFilter(
        filter: AppGlass.backdropFilterFor(style, a),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.barBg.withValues(alpha: p.barBg.a * a),
            border: Border(
              bottom: BorderSide(
                color: p.separator.withValues(alpha: p.separator.a * a),
                width: .5,
              ),
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}
