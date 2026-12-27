import 'dart:math' as math;

import 'package:flutter/material.dart';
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

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// Floating destinations. Only the background tracks a drag; glyphs, labels
/// and accessibility selection always follow the page shown by the owner.
class AppTabBar extends StatefulWidget {
  const AppTabBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelect,
  });

  final List<AppTabItem> items;
  final int selected;

  /// Includes re-taps so the owner can scroll the current page to the top.
  final ValueChanged<int> onSelect;

  @override
  State<AppTabBar> createState() => AppTabBarState();
}

class AppTabBarState extends State<AppTabBar>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.selected.toDouble(),
  );
  final _stripKey = GlobalKey();
  Size get _stripSize =>
      (_stripKey.currentContext?.findRenderObject() as RenderBox?)?.size ??
      Size.zero;
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;
  int? _pointer;
  double _downX = 0;
  bool _dragging = false;
  int _hover = 0;

  @override
  void didUpdateWidget(AppTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging && widget.selected != oldWidget.selected) _settle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && !_dragging) {
      _position.value = widget.selected.toDouble();
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @visibleForTesting
  Rect get lensRect =>
      _markerRect(_stripSize, widget.items.length, _position.value, _rtl);

  @visibleForTesting
  bool get isScrubbing => _dragging;

  @visibleForTesting
  bool get isAnimating => _position.isAnimating;

  void _settle() {
    final target = widget.selected.toDouble();
    if (MediaQuery.disableAnimationsOf(context) || _position.value == target) {
      _position.value = target;
    } else {
      _position.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    }
  }

  double _indexAt(double dx) {
    final n = widget.items.length;
    final position = dx / _stripSize.width * n - .5;
    return (_rtl ? n - 1 - position : position).clamp(0.0, n - 1.0);
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _downX = e.localPosition.dx;
    _hover = widget.selected;
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final dx = e.localPosition.dx;
    if (!_dragging && (dx - _downX).abs() <= 6) return;
    _dragging = true;
    final position = _indexAt(dx);
    _position.value = position;
    if (position.round() != _hover) {
      _hover = position.round();
      HapticFeedback.selectionClick();
    }
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    final inside = _stripSize.contains(e.localPosition);
    _pointer = null;
    if (_dragging) {
      _dragging = false;
      // Return to the committed page even when the owner declines a change.
      _settle();
      if (inside && _hover != widget.selected) widget.onSelect(_hover);
    } else if (inside) {
      _tap(_indexAt(e.localPosition.dx).round());
    }
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _dragging = false;
    _settle();
  }

  void _tap(int index) {
    if (index != widget.selected) HapticFeedback.selectionClick();
    widget.onSelect(index);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = widget.items;
    final large = MediaQuery.textScalerOf(context).scale(12) > 14;
    Widget cell(int i) {
      final selected = widget.selected == i;
      final color = selected ? p.primary : p.text2;
      return Expanded(
        child: Semantics(
          key: ValueKey('tab-$i'),
          selected: selected,
          button: true,
          enabled: true,
          onTap: () => _tap(i),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  selected ? items[i].selectedIcon : items[i].icon,
                  size: 23,
                  color: color,
                ),
                const SizedBox(height: 2),
                Text(
                  items[i].label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final strip = Listener(
      key: _stripKey,
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('tab-lens'),
          painter: _MarkerPainter(_position, items.length, _rtl, p.primarySoft),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (var i = 0; i < items.length; i++) cell(i)],
            ),
          ),
        ),
      ),
    );
    final bottom = MediaQuery.paddingOf(context).bottom;
    final side = large ? 6.0 : 16.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 6, side, math.max(12.0, bottom - 8.0)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: AppGlass.capsule,
          boxShadow: p.floatingShadow,
        ),
        child: AppGlass(
          kind: AppGlassKind.floating,
          borderRadius: AppGlass.capsule,
          blur: true,
          tint: p.barBg,
          child: Padding(padding: const EdgeInsets.all(4), child: strip),
        ),
      ),
    );
  }
}

Rect _markerRect(Size size, int count, double position, bool rtl) {
  if (count == 0 || size.isEmpty) return Rect.zero;
  final width = size.width / count;
  final index = rtl ? count - 1 - position : position;
  return Rect.fromLTWH(index * width, 0, width, size.height).deflate(2);
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.position, this.count, this.rtl, this.color)
    : super(repaint: position);

  final Animation<double> position;
  final int count;
  final bool rtl;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = _markerRect(size, count, position.value, rtl);
    canvas.drawRRect(AppGlass.capsule.toRRect(rect), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.count != count || old.rtl != rtl || old.color != color;
}
