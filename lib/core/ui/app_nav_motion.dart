import 'package:flutter/cupertino.dart' show CupertinoSheetRoute;
import 'package:flutter/material.dart';

/// Remembers the title of each page so that a pushed page can label its back
/// button with the previous page's title ("‹ Servers"), like iOS.
///
/// Add [AppRouteTitles.createObserver] to `MaterialApp.navigatorObservers` (done in
/// `LedgerApp`). Without the observer (for example a bare test app) the back
/// button simply reads "Back". `AppScaffold` registers its title
/// automatically; nothing to do in pages.
abstract final class AppRouteTitles {
  static final _titles = Expando<String>('AppRouteTitles.title');
  static final _previous = Expando<Route<dynamic>>('AppRouteTitles.previous');
  static final _next = Expando<Route<dynamic>>('AppRouteTitles.next');

  /// Creates an observer recording the route stack. Use one per `Navigator`
  /// (`MaterialApp.navigatorObservers`).
  static NavigatorObserver createObserver() => _TitleObserver();

  /// Title registered for the page that is below [route], if any.
  static String? previousTitle(Route<dynamic> route) {
    final previous = _previous[route];
    return previous == null ? null : _titles[previous];
  }

  /// The route most recently pushed on top of [route] (it stays set while
  /// that route is being popped, so a reversing transition keeps its kind).
  /// `null` without the observer.
  static Route<dynamic>? nextOf(Route<dynamic> route) => _next[route];

  /// Whether [route] is covered by a sheet (`showAppModal` /
  /// `showCupertinoSheet`) rather than by a full-screen page.
  static bool coveredBySheet(Route<dynamic> route) =>
      _next[route] is CupertinoSheetRoute;

  /// Registers [title] as the title of the route that owns [context].
  static void register(BuildContext context, String title) {
    final route = ModalRoute.of(context);
    if (route != null) _titles[route] = title;
  }
}

class _TitleObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    AppRouteTitles._previous[route] = previousRoute;
    if (previousRoute != null) AppRouteTitles._next[previousRoute] = route;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute != null && oldRoute != null) {
      final below = AppRouteTitles._previous[oldRoute];
      AppRouteTitles._previous[newRoute] = below;
      if (below != null) AppRouteTitles._next[below] = newRoute;
    }
  }
}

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
/// A page covered by a *sheet* (`showAppModal`) keeps its items: the sheet
/// rises over a page that stays visible behind it, so nothing fades. This
/// needs the `AppRouteTitles` navigator observer; without it every covering
/// route counts as a page.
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
          route != null && AppRouteTitles.coveredBySheet(route)
              ? 0
              : cover.value,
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
