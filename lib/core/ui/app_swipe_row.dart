import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';

import '../app_palette.dart';
import 'app_list.dart';

/// Black-ish or white, whichever reads better (≥ 4.5:1 where possible) on a
/// solid action [background].
Color swipeForegroundFor(Color background) {
  double lum(Color c) {
    double ch(double v) =>
        v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
    return .2126 * ch(c.r) + .7152 * ch(c.g) + .0722 * ch(c.b);
  }

  const ink = Color(0xFF071233);
  double ratio(Color a, Color b) {
    final x = lum(a), y = lum(b);
    return (math.max(x, y) + .05) / (math.min(x, y) + .05);
  }

  return ratio(Colors.white, background) >= ratio(ink, background)
      ? Colors.white
      : ink;
}

/// One button revealed by swiping an [AppSwipeRow]. Use `palette.primary`
/// for the main action (SSH, rename), `amberSolid` for favourite, `red` for
/// destructive and `text2` for quiet actions such as duplicate; the label
/// colour is picked for contrast.
class AppSwipeAction {
  const AppSwipeAction({
    this.key,
    required this.color,
    required this.icon,
    required this.label,
    this.semanticLabel,
    required this.onTap,
  });

  /// Placed on the button's [InkWell].
  final Key? key;
  final Color color;
  final IconData icon;
  final String label;
  final String? semanticLabel;

  /// `null` dims the button and makes it inert.
  final VoidCallback? onTap;
}

/// Row with swipe-to-reveal buttons. Swiping towards the leading edge reveals
/// [trailing], towards the trailing edge [leading] (both mirror in RTL). Only
/// one row stays open; the buttons are only built while the row is swiped or
/// settling, so their colours never bleed through the antialiased corners of
/// a rounded group. While open the content ignores taps and a tap on it
/// closes the row.
class AppSwipeRow extends StatefulWidget implements AppSectionItem {
  const AppSwipeRow({
    super.key,
    this.leading = const [],
    this.trailing = const [],
    this.leadingKey,
    this.trailingKey,
    this.separatorInset = 0,
    required this.child,
  });
  final List<AppSwipeAction> leading, trailing;

  /// Keys of the revealed button groups.
  final Key? leadingKey, trailingKey;
  final Widget child;

  @override
  final double separatorInset;

  @override
  State<AppSwipeRow> createState() => _AppSwipeRowState();
}

class _AppSwipeRowState extends State<AppSwipeRow> {
  double _buttonWidth = 76;
  static _AppSwipeRowState? _open;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Leave room to close the row even with two actions at large text sizes.
    final scale = (MediaQuery.textScalerOf(context).scale(12) / 12).clamp(
      1.0,
      1.35,
    );
    _buttonWidth = 76 * scale;
    if (!_dragging && _extent != 0) {
      _extent = _trailingSide ? _trailingWidth : -_leadingWidth;
    }
  }

  /// Signed distance the content is pushed: positive towards the leading edge
  /// (revealing the trailing buttons), negative towards the trailing edge.
  double _extent = 0;

  /// Which side's buttons are built while the row settles back to zero.
  bool _trailingSide = true;
  bool _dragging = false, _visible = false;

  double get _trailingWidth => widget.trailing.length * _buttonWidth;
  double get _leadingWidth => widget.leading.length * _buttonWidth;

  void _setExtent(double value, {bool drag = false}) {
    if (!mounted) return;
    setState(() {
      if (value != 0) _trailingSide = value > 0;
      if (value != 0 || drag) {
        _visible = true;
      } else if (_extent == 0) {
        _visible = false;
      }
      _extent = value;
      _dragging = drag;
    });
    if (value != 0) {
      if (_open != this) {
        final previous = _open;
        _open = this;
        previous?._setExtent(0);
      }
    } else if (_open == this) {
      _open = null;
    }
  }

  void _close() => _setExtent(0);

  @override
  void didUpdateWidget(AppSwipeRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_extent == 0) return;
    final before = _trailingSide ? oldWidget.trailing : oldWidget.leading;
    final after = _trailingSide ? widget.trailing : widget.leading;
    // Never leave a different action underneath a finger after a refresh.
    if (before.length != after.length ||
        after.asMap().entries.any(
          (e) =>
              before[e.key].key != e.value.key ||
              (before[e.key].onTap == null) != (e.value.onTap == null),
        )) {
      _extent = 0;
      _visible = false;
      if (_open == this) _open = null;
    }
  }

  /// Where a released drag settles: fully open on that side, or closed.
  double get _settled => _extent > _trailingWidth * .45
      ? _trailingWidth
      : _extent < -_leadingWidth * .45
      ? -_leadingWidth
      : 0;

  @override
  void dispose() {
    if (_open == this) _open = null;
    super.dispose();
  }

  Widget _button(AppSwipeAction action) {
    final fg = swipeForegroundFor(action.color);
    return SizedBox(
      width: _buttonWidth,
      child: Opacity(
        opacity: action.onTap == null ? .45 : 1,
        child: Material(
          color: action.color,
          child: InkWell(
            key: action.key,
            onTap: action.onTap == null
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    _close();
                    action.onTap!();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(action.icon, size: 22, color: fg),
                  const SizedBox(height: 3),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      action.label,
                      semanticsLabel: action.semanticLabel,
                      maxLines: 1,
                      textScaler: MediaQuery.textScalerOf(context)
                          .clamp(maxScaleFactor: 1.35),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionsLayer({
    required AlignmentGeometry alignment,
    required bool side,
    required Key? key,
    required List<AppSwipeAction> actions,
  }) => Positioned.fill(
    child: Align(
      alignment: alignment,
      child: !_visible || _trailingSide != side
          ? const SizedBox.shrink()
          : ExcludeSemantics(
              excluding: _extent == 0,
              child: IgnorePointer(
                ignoring: _extent == 0,
                child: SizedBox(
                  key: key,
                  width: actions.length * _buttonWidth,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [for (final action in actions) _button(action)],
                  ),
                ),
              ),
            ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    // Positive logical extent moves the content towards the leading edge.
    final sign = Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;
    final lower = -_leadingWidth;
    final upper = _trailingWidth;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final actions = [...widget.leading, ...widget.trailing];
    if (actions.every((a) => a.onTap == null)) return widget.child;
    return TapRegion(
      enabled: _extent != 0,
      onTapOutside: (_) => _close(),
      child: ClipRect(
        child: Stack(
          children: [
            _actionsLayer(
              alignment: AlignmentDirectional.centerEnd,
              side: true,
              key: widget.trailingKey,
              actions: widget.trailing,
            ),
            _actionsLayer(
              alignment: AlignmentDirectional.centerStart,
              side: false,
              key: widget.leadingKey,
              actions: widget.leading,
            ),
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _setExtent(_extent, drag: true),
              onHorizontalDragUpdate: (details) => _setExtent(
                (_extent + details.delta.dx * sign).clamp(lower, upper),
                drag: true,
              ),
              onHorizontalDragEnd: (details) {
                final velocity = (details.primaryVelocity ?? 0) * sign;
                if (velocity.abs() < 500) {
                  _setExtent(_settled);
                } else if (velocity * _extent <= 0) {
                  _close();
                } else {
                  _setExtent(velocity > 0 ? upper : lower);
                }
              },
              onHorizontalDragCancel: _close,
              child: AnimatedContainer(
                duration: _dragging || reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                onEnd: () {
                  if (_extent == 0 && _visible && mounted) {
                    setState(() => _visible = false);
                  }
                },
                transform: Matrix4.translationValues(_extent * sign, 0, 0),
                child: Material(
                  color: context.palette.surface,
                  child: IgnorePointer(
                    ignoring: _extent != 0,
                    child: Semantics(
                      customSemanticsActions: _extent != 0
                          ? null
                          : {
                              for (final action in actions)
                                if (action.onTap != null)
                                  CustomSemanticsAction(
                                    label: action.semanticLabel ?? action.label,
                                  ): action.onTap!,
                            },
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
            if (_extent != 0)
              PositionedDirectional(
                top: 0,
                bottom: 0,
                start: _extent < 0 ? _leadingWidth : 0,
                end: _extent > 0 ? _trailingWidth : 0,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _close,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
