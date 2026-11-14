import 'package:flutter/material.dart';

/// Springy press feedback for buttons, chips and tappable cards: the child
/// shrinks slightly while a pointer is down and springs back on release, like
/// a UIKit control.
///
/// It only listens to raw pointer events, so it never competes with the
/// child's own tap handling. With Reduce Motion
/// (`MediaQuery.disableAnimationsOf`) nothing moves at all – the child keeps
/// its normal scale and the control's own highlight is the only feedback.
///
/// ```dart
/// AppPressable(child: MyButton(onPressed: save))
/// ```
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = .97,
  });

  final Widget child;

  /// `false` (disabled control) never animates.
  final bool enabled;

  /// Scale while pressed (1 = no change).
  final double pressedScale;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _down = false;

  void _set(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = widget.enabled && !reduce && _down;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: active ? widget.pressedScale : 1,
        duration: reduce
            ? Duration.zero
            : Duration(milliseconds: active ? 90 : 320),
        // Press in quickly, release with a small spring overshoot.
        curve: active ? Curves.easeOut : Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
