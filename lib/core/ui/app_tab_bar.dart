import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../app_palette.dart';
import 'app_glass.dart';

/// One destination of an [AppTabBar].
class AppTabItem {
  const AppTabItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  /// Glyph while the tab is not selected.
  final IconData icon;

  /// Glyph while the tab is selected (usually the filled variant).
  final IconData selectedIcon;
  final String label;
}

/// iOS 26/27 tab bar: a floating glass capsule (iOS ≥ 26, see [AppGlass]) or a
/// flat blurred bar, with a *lens* that marks the selected tab.
///
/// * The lens is a pill that slides to the new tab on a spring: its leading
///   edge moves on a stiffer spring than the trailing one, so it stretches
///   along the direction of travel, overshoots slightly and settles (~0.4 s).
/// * Press and drag across the bar to scrub the lens between tabs. Every tab
///   that is passed gives a selection haptic; the tab under the finger is
///   selected on release. While pressed the lens "lifts" (grows, gets a rim).
/// * Icon and label colours follow the lens continuously (accent under the
///   lens, neutral elsewhere).
/// * With Reduce Motion (`MediaQuery.disableAnimations`) the lens jumps – no
///   spring, stretch or lift.
///
/// The animation is driven by controllers that only repaint this bar; the
/// parent is not rebuilt per frame. Tabs are keyed `ValueKey('tab-$i')`.
///
/// [onSelect] is also called for the already selected tab (re-tap), so the
/// owner can scroll its page to the top.
class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  final List<AppTabItem> items;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  State<AppTabBar> createState() => AppTabBarState();
}

class AppTabBarState extends State<AppTabBar> with TickerProviderStateMixin {
  // Leading edges move on the fast spring, trailing ones on the slow spring.
  static final _fast = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 300,
    ratio: .72,
  );
  static final _slow = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 170,
    ratio: .86,
  );
  static final _liftSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 420,
    ratio: .6,
  );

  /// Finger travel before a press turns into a scrub.
  static const _scrubSlop = 6.0;

  // Edges of the lens in tab-index units (left edge of the lens = `_start`,
  // left edge of its last tab = `_end`), unbounded so springs may overshoot.
  late final AnimationController _start;
  late final AnimationController _end;
  late final AnimationController _lift;

  final _stripKey = GlobalKey();
  Size get _stripSize =>
      (_stripKey.currentContext?.findRenderObject() as RenderBox?)?.size ??
      Size.zero;

  int? _pointer;
  double _downX = 0;
  bool _dragging = false;
  int _hover = 0;

  @override
  void initState() {
    super.initState();
    final at = widget.selected.toDouble();
    _start = AnimationController.unbounded(vsync: this, value: at);
    _end = AnimationController.unbounded(vsync: this, value: at);
    _lift = AnimationController.unbounded(vsync: this, value: 0);
  }

  @override
  void didUpdateWidget(AppTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected && !_dragging) {
      _springTo(widget.selected.toDouble());
    }
  }

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    _lift.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  // --- test hooks ----------------------------------------------------------

  /// Current rectangle of the lens in the local coordinates of the tab strip.
  @visibleForTesting
  Rect get lensRect => _lensRect(
    _stripSize,
    widget.items.length,
    _start.value,
    _end.value,
    _lift.value,
    Directionality.of(context) == TextDirection.rtl,
  );

  /// Whether the lens is raised (finger down).
  @visibleForTesting
  bool get isLifted => _lift.value > .5;

  /// Whether a scrub gesture is in progress.
  @visibleForTesting
  bool get isScrubbing => _dragging;

  // --- motion --------------------------------------------------------------

  void _springTo(double target) {
    if (_reduceMotion) {
      _start
        ..stop()
        ..value = target;
      _end
        ..stop()
        ..value = target;
      return;
    }
    final centre = (_start.value + _end.value) / 2;
    final forward = target >= centre;
    _spring(_end, target, forward ? _fast : _slow);
    _spring(_start, target, forward ? _slow : _fast);
  }

  void _spring(AnimationController c, double to, SpringDescription spec) {
    if ((c.value - to).abs() < 1e-4 && c.velocity.abs() < 1e-3) {
      c
        ..stop()
        ..value = to;
      return;
    }
    c.animateWith(SpringSimulation(spec, c.value, to, c.velocity));
  }

  void _setLift(double to) {
    if (_reduceMotion) {
      _lift
        ..stop()
        ..value = 0;
      return;
    }
    _lift.animateWith(
      SpringSimulation(_liftSpring, _lift.value, to, _lift.velocity),
    );
  }

  // --- gestures ------------------------------------------------------------

  double get _stripWidth => _stripSize.width;
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  /// Tab index (clamped) under local x.
  int _indexAt(double dx) {
    final n = widget.items.length;
    final width = _stripWidth;
    if (width <= 0) return widget.selected;
    var i = (dx / (width / n)).floor();
    if (_rtl) i = n - 1 - i;
    return i.clamp(0, n - 1);
  }

  /// Fractional lens centre (in tab-index units) for a finger at [dx].
  double _centreAt(double dx) {
    final n = widget.items.length;
    final width = _stripWidth;
    if (width <= 0) return widget.selected.toDouble();
    var f = dx / (width / n) - .5;
    if (_rtl) f = (n - 1) - f;
    return f.clamp(0.0, n - 1.0);
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _downX = e.localPosition.dx;
    _dragging = false;
    _hover = widget.selected;
    // Pressing the lens lifts it, like touching a UISegmentedControl thumb.
    if (_indexAt(_downX) == widget.selected) _setLift(1);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final dx = e.localPosition.dx;
    if (!_dragging) {
      if ((dx - _downX).abs() <= _scrubSlop) return;
      _dragging = true;
      _setLift(1);
    }
    final index = _indexAt(dx);
    if (index != _hover) {
      _hover = index;
      HapticFeedback.selectionClick();
    }
    final target = _centreAt(dx);
    final current = (_start.value + _end.value) / 2;
    if ((target - current).abs() > .002) _springTo(target);
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    final inside = _stripSize.contains(e.localPosition);
    if (_dragging) {
      _dragging = false;
      _setLift(0);
      _springTo(_hover.toDouble());
      if (_hover != widget.selected) widget.onSelect(_hover);
      return;
    }
    _setLift(0);
    if (inside) _tap(_indexAt(e.localPosition.dx));
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _dragging = false;
    _setLift(0);
    _springTo(widget.selected.toDouble());
  }

  void _tap(int index) {
    if (index != widget.selected) HapticFeedback.selectionClick();
    widget.onSelect(index);
  }

  // --- painting ------------------------------------------------------------

  static Rect _lensRect(
    Size size,
    int count,
    double start,
    double end,
    double lift,
    bool rtl,
  ) {
    if (count == 0 || size.isEmpty) return Rect.zero;
    final tabWidth = size.width / count;
    var x0 = start * tabWidth;
    var x1 = (end + 1) * tabWidth;
    if (rtl) {
      final flipped = size.width - x1;
      x1 = size.width - x0;
      x0 = flipped;
    }
    final grow = 3 * lift.clamp(0.0, 1.3);
    return Rect.fromLTRB(
      (x0 - grow).clamp(-4.0, size.width + 4),
      -grow,
      (x1 + grow).clamp(-4.0, size.width + 4),
      size.height + grow,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final liquid = context.glassStyle.isLiquid;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final idle = p.isDark ? p.text3 : const Color(0xFF8E939E);
    final items = widget.items;
    final lens = Listenable.merge([_start, _end]);

    Widget cell(int i) => AnimatedBuilder(
      animation: lens,
      builder: (context, _) {
        // 1 under the centre of the lens, 0 one tab away.
        final w = (1 - ((_start.value + _end.value) / 2 - i).abs()).clamp(
          0.0,
          1.0,
        );
        final color = Color.lerp(idle, p.primary, w)!;
        return Padding(
          padding: EdgeInsets.symmetric(
            vertical: liquid ? 4 : 2,
            horizontal: 2,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                w > .5 ? items[i].selectedIcon : items[i].icon,
                size: 26,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                items[i].label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        );
      },
    );

    final strip = Listener(
      key: _stripKey,
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: RepaintBoundary(
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                key: const ValueKey('tab-lens'),
                painter: _LensPainter(
                  start: _start,
                  end: _end,
                  lift: _lift,
                  count: items.length,
                  rtl: rtl,
                  palette: p,
                  liquid: liquid,
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: KeyedSubtree(
                      key: ValueKey('tab-$i'),
                      child: Semantics(
                        selected: widget.selected == i,
                        button: true,
                        enabled: true,
                        onTap: () => _tap(i),
                        child: cell(i),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    final scaled = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: strip,
    );
    if (liquid) {
      // iOS 26: a capsule floating above the home indicator, inset from the
      // edges. The transparent margin is part of this widget, so the
      // Scaffold's `extendBody` inset still covers it and nothing scrolls
      // out of reach beneath the bar.
      final bottom = MediaQuery.paddingOf(context).bottom;
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, bottom > 12 ? bottom - 12 : 8),
        child: AppGlass(
          kind: AppGlassKind.floating,
          borderRadius: AppGlass.capsule,
          child: Padding(padding: const EdgeInsets.all(4), child: scaled),
        ),
      );
    }
    return AppGlass(
      edge: AppGlassEdge.top,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 4),
          child: scaled,
        ),
      ),
    );
  }
}

/// Paints the lens; repaints on every animation tick without rebuilding.
class _LensPainter extends CustomPainter {
  _LensPainter({
    required this.start,
    required this.end,
    required this.lift,
    required this.count,
    required this.rtl,
    required this.palette,
    required this.liquid,
  }) : super(repaint: Listenable.merge([start, end, lift]));

  final Animation<double> start, end, lift;
  final int count;
  final bool rtl;
  final AppPalette palette;
  final bool liquid;

  @override
  void paint(Canvas canvas, Size size) {
    final lifted = lift.value.clamp(0.0, 1.0);
    final rect = AppTabBarState._lensRect(
      size,
      count,
      start.value,
      end.value,
      lift.value,
      rtl,
    );
    if (rect.isEmpty) return;
    final dark = palette.isDark;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(rect.shortestSide / 2),
    );

    Color rest;
    Color raised;
    if (liquid) {
      // iOS 26: a neutral glass thumb that turns clearer and brighter while
      // it is held.
      rest = dark
          ? Colors.white.withValues(alpha: .13)
          : const Color(0xFF787880).withValues(alpha: .16);
      raised = dark
          ? Colors.white.withValues(alpha: .22)
          : Colors.white.withValues(alpha: .62);
    } else {
      rest = palette.primary.withValues(alpha: dark ? .20 : .11);
      raised = palette.primary.withValues(alpha: dark ? .30 : .18);
    }

    if (lifted > 0.01) {
      canvas.drawRRect(
        rrect.shift(const Offset(0, 2)),
        Paint()
          ..color = Colors.black.withValues(alpha: (dark ? .30 : .12) * lifted)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawRRect(rrect, Paint()..color = Color.lerp(rest, raised, lifted)!);
    if (liquid && lifted > 0.01) {
      canvas.drawRRect(
        rrect.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: (dark ? .45 : .95) * lifted),
              Colors.white.withValues(alpha: 0.05 * lifted),
              Colors.white.withValues(alpha: (dark ? .18 : .5) * lifted),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_LensPainter old) =>
      old.count != count ||
      old.rtl != rtl ||
      old.palette != palette ||
      old.liquid != liquid;
}
