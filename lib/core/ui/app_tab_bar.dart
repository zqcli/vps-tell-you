import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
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

/// Damped spring integrated by hand (a unit-mass oscillator), so the target
/// can change on every frame – during a scrub – without restarting anything
/// and with velocity kept.
class _Spring {
  _Spring(this.x) : target = x;

  double x;
  double v = 0;
  double target;
  double _k = 200;
  double _c = 2 * math.sqrt(200);

  void configure(double stiffness, double ratio) {
    _k = stiffness;
    _c = 2 * ratio * math.sqrt(stiffness);
  }

  bool get settled => (x - target).abs() < 1e-3 && v.abs() < 2e-2;

  void snap() {
    x = target;
    v = 0;
  }

  void step(double dt) {
    // Semi-implicit Euler in small steps: stable for these stiffnesses.
    var left = dt;
    while (left > 0) {
      final h = math.min(left, 1 / 240);
      v += (-_k * (x - target) - _c * v) * h;
      x += v * h;
      left -= h;
    }
  }
}

/// Lens geometry: edges in tab-index units plus the "lift" of a held lens.
/// Notifies once per animation frame; only the bar's painter and its cells
/// listen, nothing above it is rebuilt.
class _LensModel extends ChangeNotifier {
  _LensModel(double at)
    : start = _Spring(at),
      end = _Spring(at),
      lift = _Spring(0);

  final _Spring start, end, lift;

  double get centre => (start.x + end.x) / 2;
  bool get settled => start.settled && end.settled && lift.settled;

  void step(double dt) {
    start.step(dt);
    end.step(dt);
    lift.step(dt);
    if (settled) {
      start.snap();
      end.snap();
      lift.snap();
    }
    notifyListeners();
  }

  void jump() {
    start.snap();
    end.snap();
    lift.snap();
    notifyListeners();
  }
}

class AppTabBarState extends State<AppTabBar>
    with SingleTickerProviderStateMixin {
  // Leading edges move on the fast spring, trailing ones on the slow spring:
  // the lens stretches along the direction of travel, then settles.
  static const _fastStiffness = 300.0, _fastRatio = .72;
  static const _slowStiffness = 170.0, _slowRatio = .86;
  // While the finger holds the lens it follows almost directly.
  static const _trackLead = 3200.0, _trackTrail = 1500.0, _trackRatio = .8;
  static const _liftStiffness = 420.0, _liftRatio = .6;

  /// Finger travel before a press turns into a scrub.
  static const _scrubSlop = 6.0;

  late final _LensModel _lens;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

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
    _lens = _LensModel(widget.selected.toDouble());
    _ticker = createTicker(_onTick);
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
    _ticker.dispose();
    _lens.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  // --- test hooks ----------------------------------------------------------

  /// Current rectangle of the lens in the local coordinates of the tab strip.
  @visibleForTesting
  Rect get lensRect => _lensRect(
    _stripSize,
    widget.items.length,
    _lens.start.x,
    _lens.end.x,
    _lens.lift.x,
    Directionality.of(context) == TextDirection.rtl,
  );

  /// Whether the lens is raised (finger down).
  @visibleForTesting
  bool get isLifted => _lens.lift.x > .5;

  /// Whether a scrub gesture is in progress.
  @visibleForTesting
  bool get isScrubbing => _dragging;

  /// Whether the lens animation is running.
  @visibleForTesting
  bool get isAnimating => _ticker.isActive;

  // --- motion --------------------------------------------------------------

  void _onTick(Duration elapsed) {
    final dt = math.min((elapsed - _last).inMicroseconds / 1e6, .25);
    _last = elapsed;
    _lens.step(dt);
    if (_lens.settled) _ticker.stop();
  }

  void _run() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _springTo(double target, {bool tracking = false}) {
    final centre = _lens.centre;
    final forward = target >= centre;
    _lens.end
      ..target = target
      ..configure(
        tracking
            ? (forward ? _trackLead : _trackTrail)
            : (forward ? _fastStiffness : _slowStiffness),
        tracking ? _trackRatio : (forward ? _fastRatio : _slowRatio),
      );
    _lens.start
      ..target = target
      ..configure(
        tracking
            ? (forward ? _trackTrail : _trackLead)
            : (forward ? _slowStiffness : _fastStiffness),
        tracking ? _trackRatio : (forward ? _slowRatio : _fastRatio),
      );
    if (_reduceMotion) {
      _ticker.stop();
      _lens.jump();
    } else {
      _run();
    }
  }

  void _setLift(double to) {
    _lens.lift
      ..target = to
      ..configure(_liftStiffness, _liftRatio);
    if (_reduceMotion) {
      _lens.lift
        ..target = 0
        ..snap();
      _lens.jump();
    } else {
      _run();
    }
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
    final current = _lens.centre;
    if ((target - current).abs() > .002) _springTo(target, tracking: true);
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
    final lens = _lens;

    Widget cell(int i) => AnimatedBuilder(
      animation: lens,
      builder: (context, _) {
        // 1 under the centre of the lens, 0 one tab away.
        final w = (1 - (_lens.centre - i).abs()).clamp(0.0, 1.0);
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
                  model: _lens,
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
    required this.model,
    required this.count,
    required this.rtl,
    required this.palette,
    required this.liquid,
  }) : super(repaint: model);

  final _LensModel model;
  final int count;
  final bool rtl;
  final AppPalette palette;
  final bool liquid;

  @override
  void paint(Canvas canvas, Size size) {
    final lifted = model.lift.x.clamp(0.0, 1.0);
    final rect = AppTabBarState._lensRect(
      size,
      count,
      model.start.x,
      model.end.x,
      model.lift.x,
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
