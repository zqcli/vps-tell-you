import 'package:flutter/material.dart';

/// The pages behind an [AppTabBar]: created lazily on first selection, kept
/// alive (scroll position, text input) while hidden, and switched like UIKit
/// does – no slide, at most a very short cross-dissolve ([fade], 120 ms).
///
/// * Each page gets its own [PrimaryScrollController]; [AppTabPagesState.scrollToTop]
///   animates it to the top (iOS: tapping the selected tab).
/// * Hidden pages are `Offstage` with their tickers muted.
/// * `pageBuilder` is called once per page (until [cacheKey] changes), so
///   switching tabs hands the framework identical widget instances and the
///   pages are not rebuilt. Page `i` is wrapped in `ValueKey('tab-page-$i')`.
/// * With Reduce Motion switching and returning to the top are instant.
class AppTabPages extends StatefulWidget {
  const AppTabPages({
    super.key,
    required this.selected,
    required this.count,
    required this.pageBuilder,
    this.cacheKey,
    this.fade = const Duration(milliseconds: 120),
  });

  final int selected;
  final int count;
  final Widget Function(int index) pageBuilder;

  /// Built pages are reused until this value changes.
  final Object? cacheKey;
  final Duration fade;

  @override
  State<AppTabPages> createState() => AppTabPagesState();
}

class AppTabPagesState extends State<AppTabPages>
    with SingleTickerProviderStateMixin {
  final _visited = <int>{};
  final _pages = <int, Widget>{};
  late final List<ScrollController> _scroll;
  late final AnimationController _fade;

  /// Page that is still visible below the incoming one during the fade.
  int? _leaving;

  @override
  void initState() {
    super.initState();
    _scroll = List.generate(widget.count, (_) => ScrollController());
    _visited.add(widget.selected);
    _fade = AnimationController(vsync: this, duration: widget.fade, value: 1)
      ..addStatusListener(_fadeStatus);
  }

  void _fadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _leaving != null && mounted) {
      setState(() => _leaving = null);
    }
  }

  @override
  void didUpdateWidget(AppTabPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey) _pages.clear();
    if (oldWidget.selected != widget.selected) {
      _visited.add(widget.selected);
      if (MediaQuery.disableAnimationsOf(context) ||
          widget.fade == Duration.zero) {
        _leaving = null;
        _fade.value = 1;
      } else {
        _leaving = oldWidget.selected;
        _fade.duration = widget.fade;
        _fade.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    for (final controller in _scroll) {
      controller.dispose();
    }
    super.dispose();
  }

  /// Returns page [index] to its top, instantly with Reduce Motion.
  /// Returns `false` when there was nothing to do.
  bool scrollToTop(int index) {
    final scroll = _scroll[index];
    if (!scroll.hasClients || scroll.offset <= 0) return false;
    if (MediaQuery.disableAnimationsOf(context)) {
      scroll.jumpTo(0);
    } else {
      scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
    return true;
  }

  Widget _page(int index) => _pages[index] ??= widget.pageBuilder(index);

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    // The incoming page is painted last (on top) while it fades in.
    final order = [
      for (var i = 0; i < widget.count; i++)
        if (_visited.contains(i) && i != selected) i,
      selected,
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final i in order)
          Offstage(
            key: ValueKey('tab-page-$i'),
            offstage: i != selected && i != _leaving,
            child: FadeTransition(
              opacity: i == selected ? _fade : kAlwaysCompleteAnimation,
              child: TickerMode(
                enabled: i == selected,
                child: PrimaryScrollController(
                  controller: _scroll[i],
                  child: _page(i),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
