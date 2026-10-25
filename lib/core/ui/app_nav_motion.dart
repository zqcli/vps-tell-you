import 'package:flutter/material.dart';

/// Lets the toolbar items of a page (back button, action capsules) take part
/// in route transitions the way iOS 26/27 does:
///
/// * the page that is **entering** fades and scales its items in during the
///   second part of the push (so the back button "arrives" with the page);
/// * the page that is **being covered** fades and scales its items out in the
///   first half of the push;
/// * both follow the route animations, so an interactive edge swipe drags
///   them along and cancelling the swipe restores them – no hard pop.
///
/// With Reduce Motion only the opacity changes.
class AppBarItemsTransition extends StatelessWidget {
  const AppBarItemsTransition({super.key, required this.child});

  final Widget child;

  /// Opacity and scale for route animation values [enter] (0 → 1 while the
  /// page arrives) and [cover] (0 → 1 while another page is pushed above).
  static (double opacity, double scale) valuesFor(
    double enter,
    double cover, {
    bool reduceMotion = false,
  }) {
    final inT = Curves.easeOut.transform(
      const Interval(.3, 1).transform(enter),
    );
    final outT = Curves.easeIn.transform(
      const Interval(0, .55).transform(cover),
    );
    final opacity = inT * (1 - outT);
    final scale = reduceMotion ? 1.0 : (.8 + .2 * inT) * (1 - .1 * outT);
    return (opacity, scale);
  }

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final enter = route?.animation ?? kAlwaysCompleteAnimation;
    final cover = route?.secondaryAnimation ?? kAlwaysDismissedAnimation;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([enter, cover]),
      child: child,
      builder: (context, child) {
        final (opacity, scale) = valuesFor(
          enter.value,
          cover.value,
          reduceMotion: reduce,
        );
        return IgnorePointer(
          ignoring: opacity < .2,
          child: Opacity(
            opacity: opacity,
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }
}
