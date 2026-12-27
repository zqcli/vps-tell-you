import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/home_shell.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';

/// Round 20, Track M: iOS 26/27 tab-bar lens, tab switching and navigation
/// bar motion.

const _items = [
  AppTabItem(icon: Icons.dns_outlined, selectedIcon: Icons.dns, label: 'One'),
  AppTabItem(
    icon: Icons.bar_chart,
    selectedIcon: Icons.bar_chart,
    label: 'Two',
  ),
  AppTabItem(
    icon: Icons.build_outlined,
    selectedIcon: Icons.build,
    label: 'Three',
  ),
  AppTabItem(
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
    label: 'Four',
  ),
];

Future<void> mount(
  WidgetTester tester,
  Widget home, {
  AppGlassStyle glass = AppGlassStyle.liquid,
  bool reduceMotion = false,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(brightness: brightness),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      navigatorObservers: [AppRouteTitles.createObserver()],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: AppGlassScope(style: glass, child: child!),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

List<String> captureHaptics(WidgetTester tester) {
  final calls = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        calls.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return calls;
}

const _selection = 'HapticFeedbackType.selectionClick';

/// Tab bar + pages the way [HomeShell] wires them, with counters.
class _Harness extends StatefulWidget {
  const _Harness({this.onSelect});
  final void Function(int)? onSelect;
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int tab = 0;
  int shellBuilds = 0;
  final built = <int>[];
  final pagesKey = GlobalKey<AppTabPagesState>();

  @override
  Widget build(BuildContext context) {
    shellBuilds++;
    return Scaffold(
      extendBody: true,
      body: AppTabPages(
        key: pagesKey,
        selected: tab,
        count: 4,
        pageBuilder: (i) {
          built.add(i);
          return AppScaffold(
            title: 'Page $i',
            children: [
              for (var n = 0; n < 40; n++)
                SizedBox(height: 60, child: Text('row $i-$n')),
            ],
          );
        },
      ),
      bottomNavigationBar: AppTabBar(
        items: _items,
        selected: tab,
        onSelect: (i) {
          widget.onSelect?.call(i);
          if (i == tab) {
            pagesKey.currentState?.scrollToTop(i);
          } else {
            setState(() => tab = i);
          }
        },
      ),
    );
  }
}

AppTabBarState barOf(WidgetTester tester) =>
    tester.state<AppTabBarState>(find.byType(AppTabBar));

/// Lens in global coordinates.
Rect lens(WidgetTester tester) =>
    barOf(tester).lensRect
        .shift(tester.getTopLeft(find.byKey(const ValueKey('tab-lens'))));

Rect tab(WidgetTester tester, int i) =>
    tester.getRect(find.byKey(ValueKey('tab-$i')));

double offsetOf(WidgetTester tester, int page) {
  final scrollable = find
      .descendant(
        of: find.byKey(ValueKey('tab-page-$page')),
        matching: find.byType(Scrollable),
      )
      .first;
  return tester.state<ScrollableState>(scrollable).position.pixels;
}

void main() {
  group('tab bar lens', () {
    for (final glass in AppGlassStyle.values) {
      testWidgets('tap slides without stretching or overshoot ($glass)', (
        tester,
      ) async {
        final haptics = captureHaptics(tester);
        await mount(tester, const _Harness(), glass: glass);
        // At rest the compact marker is centred on the selected icon, while
        // the full tab remains the hit target.
        final markerWidth = lens(tester).width;
        expect(lens(tester).center.dx, closeTo(tab(tester, 0).center.dx, .01));
        expect(markerWidth, lessThan(tab(tester, 0).width));
        expect(lens(tester).bottom, lessThan(tab(tester, 0).bottom));

        await tester.tap(find.byKey(const ValueKey('tab-2')));
        expect(haptics, [_selection]);
        var maxRight = 0.0, maxWidth = 0.0;
        var frames = 0;
        do {
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
          final r = lens(tester);
          if (r.right > maxRight) maxRight = r.right;
          if (r.width > maxWidth) maxWidth = r.width;
        } while (tester.binding.hasScheduledFrame && frames < 200);

        final target = tab(tester, 2);
        expect(lens(tester).center.dx, closeTo(target.center.dx, .5));
        expect(lens(tester).width, closeTo(markerWidth, .5));
        expect(maxWidth, closeTo(markerWidth, .01));
        expect(maxRight, closeTo(target.center.dx + markerWidth / 2, .01));
        expect(frames, lessThanOrEqualTo(14));
        expect(haptics, [_selection], reason: 'one haptic per change');
      });
    }

    testWidgets('selection follows the route from the first frame', (
      tester,
    ) async {
      await mount(tester, const _Harness());
      Color colorOf(String label) =>
          tester.widget<Text>(find.text(label)).style!.color!;
      final p = tester.element(find.byType(AppTabBar)).palette;
      expect(colorOf('One'), p.primary, reason: 'pure accent at rest');
      expect(colorOf('Two'), isNot(p.primary));
      await tester.tap(find.byKey(const ValueKey('tab-3')));
      for (final ms in [0, 40, 60, 96]) {
        await tester.pump(Duration(milliseconds: ms));
        for (var i = 0; i < _items.length; i++) {
          final item = _items[i];
          final style = tester.widget<Text>(find.text(item.label)).style!;
          expect(style.color, i == 3 ? p.primary : p.text2);
          expect(style.fontWeight, i == 3 ? FontWeight.w600 : FontWeight.w400);
          final icon = tester.widget<Icon>(
            find.byIcon(i == 3 ? item.selectedIcon : item.icon),
          );
          expect(icon.color, style.color);
          expect(
            tester
                .widget<Semantics>(find.byKey(ValueKey('tab-$i')))
                .properties
                .selected,
            i == 3,
          );
        }
        if (ms == 40) {
          expect(
            lens(tester).center.dx,
            inExclusiveRange(
              tab(tester, 0).center.dx,
              tab(tester, 3).center.dx,
            ),
          );
        }
      }
      expect(barOf(tester).isAnimating, isFalse);
    });

    testWidgets(
      'dragging across the bar scrubs the lens and selects on release',
      (tester) async {
        final haptics = captureHaptics(tester);
        final selected = <int>[];
        await mount(tester, _Harness(onSelect: selected.add));
        final start = tab(tester, 0).center;
        final gesture = await tester.startGesture(start);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(lens(tester), tab(tester, 0).deflate(2));
        expect(haptics, isEmpty, reason: 'no haptic for a plain press');

        final end = tab(tester, 3).center;
        var x = start.dx;
        while (x < end.dx) {
          x = (x + 14).clamp(start.dx, end.dx);
          await gesture.moveTo(Offset(x, start.dy));
          await tester.pump(const Duration(milliseconds: 16));
          if (x > start.dx + 40) {
            // While held the lens follows the finger closely (no 0.4 s lag).
            expect((lens(tester).center.dx - x).abs(), lessThan(40));
          }
        }
        expect(barOf(tester).isScrubbing, isTrue);
        expect(haptics, [_selection, _selection, _selection]);
        expect(selected, isEmpty, reason: 'nothing is selected before release');
        expect(find.byIcon(Icons.dns), findsOneWidget);
        expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('One')).style!.fontWeight,
          FontWeight.w600,
        );
        expect(
          tester.widget<Text>(find.text('Four')).style!.color,
          tester.element(find.byType(AppTabBar)).palette.text2,
        );
        expect(lens(tester).center.dx, closeTo(end.dx, 1));

        await gesture.up();
        await tester.pumpAndSettle();
        expect(selected, [3]);
        expect(haptics.length, 3, reason: 'release adds no haptic');
        expect(lens(tester).center.dx, closeTo(tab(tester, 3).center.dx, .5));
        expect(find.byKey(const ValueKey('tab-page-3')), findsOneWidget);
        expect(barOf(tester).isAnimating, isFalse);
      },
    );

    testWidgets('cancel and outside release reset only the preview', (
      tester,
    ) async {
      final selected = <int>[];
      await mount(tester, _Harness(onSelect: selected.add));
      for (final cancel in [true, false]) {
        final gesture = await tester.startGesture(tab(tester, 0).center);
        await gesture.moveTo(tab(tester, 3).center);
        await tester.pump();
        expect(lens(tester).center.dx, closeTo(tab(tester, 3).center.dx, .01));
        if (cancel) {
          await gesture.cancel();
        } else {
          await gesture.moveBy(const Offset(0, -100));
          await gesture.up();
        }
        await tester.pumpAndSettle();
        expect(selected, isEmpty);
        expect(lens(tester).center.dx, closeTo(tab(tester, 0).center.dx, .01));
      }
    });

    testWidgets('scrub back to the start tab selects nothing', (tester) async {
      final selected = <int>[];
      await mount(tester, _Harness(onSelect: selected.add));
      final gesture = await tester.startGesture(tab(tester, 0).center);
      await gesture.moveTo(tab(tester, 2).center);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveTo(tab(tester, 0).center);
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      expect(lens(tester).center.dx, closeTo(tab(tester, 0).center.dx, .5));
    });

    testWidgets(
      're-tapping the selected tab keeps the lens and gives no haptic',
      (tester) async {
        final haptics = captureHaptics(tester);
        final selected = <int>[];
        await mount(tester, _Harness(onSelect: selected.add));
        await tester.tap(find.byKey(const ValueKey('tab-0')));
        await tester.pumpAndSettle();
        expect(selected, [0]);
        expect(haptics, isEmpty);
        expect(lens(tester).center.dx, closeTo(tab(tester, 0).center.dx, .01));
      },
    );

    testWidgets('Reduce Motion: the lens jumps, no spring or lift', (
      tester,
    ) async {
      await mount(tester, const _Harness(), reduceMotion: true);
      await tester.tap(find.byKey(const ValueKey('tab-3')));
      await tester.pump(); // rebuild only – no animation frames needed
      expect(lens(tester).center.dx, closeTo(tab(tester, 3).center.dx, .01));
      expect(lens(tester).width, lessThan(tab(tester, 3).width));
      final gesture = await tester.startGesture(tab(tester, 3).center);
      await tester.pump();
      expect(barOf(tester).isAnimating, isFalse);
      await gesture.up();
    });

    testWidgets('RTL: the lens sits under the mirrored tab', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => AppGlassScope(
            style: AppGlassStyle.liquid,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
          home: const _Harness(),
        ),
      );
      await tester.pumpAndSettle();
      expect(lens(tester).center.dx, closeTo(tab(tester, 0).center.dx, .01));
      await tester.tap(find.byKey(const ValueKey('tab-1')));
      await tester.pumpAndSettle();
      expect(lens(tester).center.dx, closeTo(tab(tester, 1).center.dx, .5));
      expect(tab(tester, 1).left, lessThan(tab(tester, 0).left));
    });
  });

  group('tab pages', () {
    testWidgets(
      'state is kept, pages are built once and not rebuilt by the lens',
      (tester) async {
        await mount(tester, const _Harness());
        final state = tester.state<_HarnessState>(find.byType(_Harness));
        await tester.drag(
          find
              .descendant(
                of: find.byKey(const ValueKey('tab-page-0')),
                matching: find.byType(Scrollable),
              )
              .first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        final before = offsetOf(tester, 0);
        expect(before, greaterThan(200));

        final buildsBefore = state.shellBuilds;
        await tester.tap(find.byKey(const ValueKey('tab-1')));
        var frames = 0;
        do {
          await tester.pump(const Duration(milliseconds: 16));
          frames++;
        } while (tester.binding.hasScheduledFrame && frames < 200);
        // One shell rebuild; the 180 ms slide repaints only the bar.
        expect(frames, inInclusiveRange(11, 14));
        expect(state.shellBuilds - buildsBefore, 1);

        await tester.tap(find.byKey(const ValueKey('tab-0')));
        await tester.pumpAndSettle();
        expect(offsetOf(tester, 0), before, reason: 'scroll position kept');
        expect(state.built, [0, 1], reason: 'each page is built once');
      },
    );

    testWidgets('switching is a ≤150 ms cross-dissolve, no slide', (
      tester,
    ) async {
      await mount(tester, const _Harness());
      final page0 = tester.getTopLeft(find.byKey(const ValueKey('tab-page-0')));
      await tester.tap(find.byKey(const ValueKey('tab-1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      Offstage offstage(int i) =>
          tester.widget<Offstage>(find.byKey(ValueKey('tab-page-$i')));
      // Both pages are painted while the new one fades in on top ...
      expect(offstage(0).offstage, isFalse);
      expect(offstage(1).offstage, isFalse);
      final fade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: find.byKey(const ValueKey('tab-page-1')),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, inExclusiveRange(0, 1));
      // ... without moving.
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('tab-page-1'))),
        page0,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(offstage(0).offstage, isTrue);
      expect(fade.opacity.value, 1);
    });

    testWidgets('Reduce Motion: instant switch without dissolve', (
      tester,
    ) async {
      await mount(tester, const _Harness(), reduceMotion: true);
      await tester.tap(find.byKey(const ValueKey('tab-1')));
      await tester.pump();
      expect(
        tester
            .widget<Offstage>(find.byKey(const ValueKey('tab-page-0')))
            .offstage,
        isTrue,
      );
    });

    for (final reduceMotion in [false, true]) {
      testWidgets(
        'selected tab returns to top ${reduceMotion ? 'instantly with Reduce Motion' : 'over 300ms'}',
        (tester) async {
          await mount(tester, const _Harness(), reduceMotion: reduceMotion);
          final scrollable = find
              .descendant(
                of: find.byKey(const ValueKey('tab-page-0')),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.drag(scrollable, const Offset(0, -400));
          await tester.pumpAndSettle();
          final position = tester.state<ScrollableState>(scrollable).position;
          final before = position.pixels;
          expect(before, greaterThan(300));
          await tester.tap(find.byKey(const ValueKey('tab-0')));
          await tester.pump();
          if (reduceMotion) {
            expect(position.pixels, 0);
            expect(
              position.isScrollingNotifier.value,
              isFalse,
              reason: 'Reduce Motion must not start a driven scroll',
            );
          } else {
            expect(position.pixels, before);
            expect(position.isScrollingNotifier.value, isTrue);
            await tester.pump(const Duration(milliseconds: 150));
            expect(position.pixels, greaterThan(0));
            expect(position.pixels, lessThan(before));
            await tester.pump(const Duration(milliseconds: 150));
            expect(position.pixels, 0);
          }
          await tester.pumpAndSettle();
          expect(position.pixels, 0);
          expect(position.isScrollingNotifier.value, isFalse);
        },
      );
    }
  });

  group('HomeShell', () {
    late Directory directory;
    late LedgerStore store;
    late LedgerController controller;
    setUp(() async {
      sqfliteFfiInit();
      directory = await Directory.systemTemp.createTemp('vps-motion-');
      store = await LedgerStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/ledger.db',
      );
      controller = LedgerController(store);
      await controller.refresh();
    });
    tearDown(() async {
      controller.dispose();
      await store.close();
      await directory.delete(recursive: true);
    });

    testWidgets('tabs keep scroll state; re-tap scrolls to top', (
      tester,
    ) async {
      await mount(tester, HomeShell(controller: controller));
      await tester.tap(find.byKey(const ValueKey('tab-3')));
      await tester.pumpAndSettle();
      expect(lens(tester).center.dx, closeTo(tab(tester, 3).center.dx, .5));
      await tester.drag(
        find
            .descendant(
              of: find.byKey(const ValueKey('tab-page-3')),
              matching: find.byType(Scrollable),
            )
            .first,
        const Offset(0, -500),
      );
      await tester.pumpAndSettle();
      final scrolled = offsetOf(tester, 3);
      expect(scrolled, greaterThan(100));

      await tester.tap(find.byKey(const ValueKey('tab-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tab-3')));
      await tester.pumpAndSettle();
      expect(offsetOf(tester, 3), scrolled);

      await tester.tap(find.byKey(const ValueKey('tab-3')));
      await tester.pumpAndSettle();
      expect(offsetOf(tester, 3), 0);
    });
  });

  group('navigation bar', () {
    Widget home() => Builder(
      builder: (context) => AppScaffold(
        title: 'Home',
        actions: [
          AppNavButton.icon(
            Icons.add,
            key: const ValueKey('home-add'),
            primary: true,
            onPressed: () {},
          ),
        ],
        children: [
          AppRow(
            key: const ValueKey('push'),
            title: 'Open',
            chevron: true,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AppScaffold(
                  title: 'Detail',
                  children: [for (var i = 0; i < 40; i++) AppRow(title: 'd$i')],
                ),
              ),
            ),
          ),
          for (var i = 0; i < 40; i++) AppRow(title: 'r$i'),
        ],
      ),
    );

    double opacityOfTitle(WidgetTester tester, int index) {
      final text = find.text('Home').at(index);
      return tester
          .widget<Opacity>(
            find.ancestor(of: text, matching: find.byType(Opacity)).first,
          )
          .opacity;
    }

    for (final reduce in [false, true]) {
      testWidgets(
        'forward and reverse scroll keep one readable heading, reduce=$reduce',
        (tester) async {
          await mount(tester, home(), reduceMotion: reduce);
          final position = tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position;
          final heading = find.bySemanticsLabel('Home');
          final id = tester.getSemantics(heading).id;
          for (final offset in [
            0,
            12,
            16,
            17,
            18,
            19,
            20,
            21,
            24,
            32,
            24,
            21,
            18,
            16,
            12,
            0,
          ]) {
            position.jumpTo(offset.toDouble());
            await tester.pump();
            final large = opacityOfTitle(tester, 0);
            final small = opacityOfTitle(tester, 1);
            expect(large + small, closeTo(1, .001));
            if (reduce) expect(large, anyOf(0.0, 1.0));
            expect(heading, findsOneWidget);
            final node = tester.getSemantics(heading);
            expect(node.id, id);
            expect(node.getSemanticsData().flagsCollection.isHeader, isTrue);
          }
        },
      );
    }

    testWidgets('grouped, bare and primary targets own their 44 pt edges', (
      tester,
    ) async {
      final hits = <int>[];
      await mount(
        tester,
        AppScaffold(
          title: 'Home',
          actions: [
            for (var i = 0; i < 4; i++)
              AppNavButton.icon(
                Icons.add,
                key: ValueKey('item-$i'),
                bare: i == 2,
                primary: i == 3,
                tooltip: 'action $i',
                onPressed: () => hits.add(i),
              ),
          ],
        ),
      );
      for (var i = 0; i < 4; i++) {
        final button = find.byKey(ValueKey('item-$i'));
        final rect = tester.getRect(button);
        expect(rect.size, const Size.square(44));
        expect(tester.getSemantics(button).rect.size, const Size.square(44));
        for (final point in [
          rect.topLeft + const Offset(1, 1),
          rect.bottomRight - const Offset(1, 1),
        ]) {
          await tester.tapAt(point);
          expect(hits, [i]);
          hits.clear();
        }
      }
    });

    double edge(WidgetTester tester) =>
        tester.widget<AppScrollEdge>(find.byType(AppScrollEdge).first).amount;

    testWidgets(
      'large-title action stays aligned and tappable as it collapses',
      (tester) async {
        var taps = 0;
        await mount(
          tester,
          AppScaffold(
            title: 'Servers',
            actions: [
              AppNavButton.icon(
                Icons.add,
                key: const ValueKey('aligned-add'),
                primary: true,
                onPressed: () => taps++,
              ),
            ],
            children: [for (var i = 0; i < 30; i++) AppRow(title: 'row $i')],
          ),
        );
        final add = find.byKey(const ValueKey('aligned-add'));
        final title = tester.getRect(find.text('Servers').first);
        final expanded = tester.getRect(add);
        expect((title.center.dy - expanded.center.dy).abs(), lessThan(10));
        expect(title.right, lessThan(expanded.left));
        await tester.tap(add);
        expect(taps, 1);

        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(200);
        await tester.pumpAndSettle();
        expect(tester.getRect(add).center.dy, lessThan(expanded.center.dy));
        await tester.tap(add);
        expect(taps, 2);
      },
    );

    for (final direction in TextDirection.values) {
      testWidgets('large-title action remains tappable through collapse at '
          '320px and 2x text ($direction)', (tester) async {
        var taps = 0;
        await mount(
          tester,
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: Directionality(
                textDirection: direction,
                child: AppScaffold(
                  title: 'Servers',
                  actions: [
                    AppNavButton.icon(
                      Icons.add,
                      key: const ValueKey('aligned-add'),
                      primary: true,
                      onPressed: () => taps++,
                    ),
                  ],
                  children: [
                    for (var i = 0; i < 30; i++) AppRow(title: 'row $i'),
                  ],
                ),
              ),
            ),
          ),
        );
        tester.view.physicalSize = const Size(320, 844);
        await tester.pumpAndSettle();

        final add = find.byKey(const ValueKey('aligned-add'));
        final title = tester.getRect(find.text('Servers').first);
        final expanded = tester.getRect(add);
        if (direction == TextDirection.rtl) {
          expect(expanded.right, lessThan(title.left));
        } else {
          expect(title.right, lessThan(expanded.left));
        }

        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        var previousY = expanded.center.dy;
        var expectedTaps = 0;
        for (final offset in [0.0, 20.0, 40.0, 60.0, 200.0]) {
          position.jumpTo(offset);
          await tester.pumpAndSettle();
          final rect = tester.getRect(add);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
          expect(rect.center.dy, lessThanOrEqualTo(previousY));
          previousY = rect.center.dy;
          await tester.tap(add);
          expect(taps, ++expectedTaps, reason: 'action at offset $offset');
          expect(tester.takeException(), isNull);
        }
      });
    }

    for (final glass in AppGlassStyle.values) {
      testWidgets('large title collapses into the inline title ($glass)', (
        tester,
      ) async {
        await mount(tester, home(), glass: glass);
        // Large title (0) visible, inline title (1) hidden, no edge effect.
        expect(opacityOfTitle(tester, 0), 1);
        expect(opacityOfTitle(tester, 1), 0);
        expect(edge(tester), 0);

        void jump(double to) => tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(to);
        jump(18);
        await tester.pump();
        final mid = opacityOfTitle(tester, 1);
        expect(mid, inExclusiveRange(0, 1), reason: 'continuous, not toggled');
        expect(opacityOfTitle(tester, 0), inExclusiveRange(0, 1));

        jump(400);
        await tester.pumpAndSettle();
        expect(opacityOfTitle(tester, 0), 0);
        expect(opacityOfTitle(tester, 1), 1);
        expect(edge(tester), 1);

        // Scrolling back restores the large title.
        jump(0);
        await tester.pumpAndSettle();
        expect(opacityOfTitle(tester, 0), 1);
        expect(edge(tester), 0);
      });
    }

    testWidgets(
      'root large title removes empty top toolbar band and uses a round primary button',
      (tester) async {
        await mount(
          tester,
          MediaQuery(
            data: const MediaQueryData(
              size: Size(440, 956),
              padding: EdgeInsets.only(top: 62, bottom: 34),
            ),
            child: AppScaffold(
              title: 'Servers',
              actions: [
                AppNavButton.icon(
                  Icons.add,
                  key: const ValueKey('round-add'),
                  primary: true,
                  onPressed: () {},
                ),
              ],
              children: const [SizedBox(height: 200)],
            ),
          ),
        );
        final title = tester.getRect(find.text('Servers').first);
        final capsule = tester.getRect(
          find
              .descendant(
                of: find.byKey(const ValueKey('round-add')),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        // No 44 pt dead band between Dynamic Island (62) and the large title.
        expect(title.top - 62, lessThan(26));
        // Primary "+" capsule is a true circle (36×36), not a squashed oval.
        expect(capsule.width, closeTo(capsule.height, .5));
        expect(capsule.width, closeTo(36, .5));
        // Aligned with the 16 pt page grid.
        expect(390 - capsule.right, closeTo(16, 1));
      },
    );

    testWidgets(
      'pushed large-title page aligns back button and trailing actions on one row',
      (tester) async {
        await mount(
          tester,
          Builder(
            builder: (context) => AppScaffold(
              title: 'Settings',
              children: [
                AppRow(
                  key: const ValueKey('open-sub'),
                  title: 'Providers',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AppScaffold(
                        title: 'Providers',
                        actions: [
                          AppNavButton.icon(
                            Icons.add,
                            key: const ValueKey('sub-add'),
                            primary: true,
                            onPressed: () {},
                          ),
                        ],
                        children: const [SizedBox(height: 200)],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('open-sub')));
        await tester.pumpAndSettle();
        final back = tester.getRect(find.byKey(const ValueKey('app-nav-back')));
        final add = tester.getRect(find.byKey(const ValueKey('sub-add')));
        final title = tester.getRect(find.text('Providers').first);
        expect((back.center.dy - add.center.dy).abs(), lessThan(2));
        expect(title.top, greaterThanOrEqualTo(back.bottom - 2));
      },
    );

    testWidgets(
      'revealTitleOnScroll reaches full opacity even with zero top inset',
      (tester) async {
        await mount(
          tester,
          AppScaffold(
            title: 'HK-01',
            largeTitle: false,
            revealTitleOnScroll: true,
            children: [for (var i = 0; i < 30; i++) AppRow(title: 'row $i')],
          ),
        );
        double titleOpacity() => tester
            .widget<Opacity>(
              find
                  .ancestor(
                    of: find.text('HK-01'),
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        expect(titleOpacity(), 0);
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .jumpTo(120);
        await tester.pumpAndSettle();
        expect(titleOpacity(), 1);
      },
    );

    testWidgets(
      'tab lens wraps both icon and label without slicing label text',
      (tester) async {
        await mount(tester, const _Harness(), glass: AppGlassStyle.liquid);
        final lensBox = lens(tester);
        final iconBox = tester.getRect(find.byIcon(Icons.dns));
        final labelBox = tester.getRect(find.text('One'));
        expect(lensBox.top, lessThanOrEqualTo(iconBox.top));
        expect(lensBox.bottom, greaterThanOrEqualTo(labelBox.bottom));
      },
    );

    testWidgets(
      'showAppSheet close button fits cleanly inside header without clipping',
      (tester) async {
        await mount(
          tester,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: AppButton(
                  label: 'Open',
                  onPressed: () => showAppSheet<void>(
                    context,
                    title: 'Filter',
                    builder: (_) => const SizedBox(height: 120),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final close = find.byKey(const ValueKey('app-sheet-close'));
        final stack = find
            .ancestor(of: close, matching: find.byType(Stack))
            .first;
        final closeRect = tester.getRect(close);
        final stackRect = tester.getRect(stack);
        expect(closeRect.size, const Size.square(44));
        expect(
          tester.getSize(
            find.descendant(of: close, matching: find.byType(Container)),
          ),
          const Size.square(30),
        );
        expect(closeRect.top, greaterThanOrEqualTo(stackRect.top - .5));
        expect(closeRect.bottom, lessThanOrEqualTo(stackRect.bottom + .5));
      },
    );

    testWidgets(
      'scroll-edge amount follows the offset while content passes under',
      (tester) async {
        await mount(tester, home());
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position;
        final seen = <double>[];
        for (var i = 0; i < 12; i++) {
          position.jumpTo(14.0 + i * 4);
          await tester.pump();
          seen.add(edge(tester));
        }
        expect(seen.last, 1);
        expect(
          seen.where((a) => a > 0 && a < 1),
          isNotEmpty,
          reason: 'ramps through intermediate values',
        );
        expect(seen, orderedEquals([...seen]..sort()));
      },
    );

    test('route-driven item motion', () {
      final arriving = AppBarItemsTransition.valuesFor(0, 0);
      expect(arriving.$1, 0);
      expect(arriving.$2, lessThan(1));
      final mid = AppBarItemsTransition.valuesFor(.6, 0);
      expect(mid.$1, inExclusiveRange(0, 1));
      final settled = AppBarItemsTransition.valuesFor(1, 0);
      expect(settled, (1.0, 1.0));
      final covered = AppBarItemsTransition.valuesFor(1, 1);
      expect(covered.$1, 0);
      final reduced = AppBarItemsTransition.valuesFor(
        .6,
        .3,
        reduceMotion: true,
      );
      expect(reduced.$2, 1);
    });

    testWidgets(
      'push: back button arrives with the page, covered capsule fades',
      (tester) async {
        await mount(tester, home());
        expect(find.byKey(const ValueKey('app-nav-back')), findsNothing);
        double itemOpacity(Finder item) => tester
            .widget<Opacity>(
              find
                  .descendant(
                    of: find
                        .ancestor(
                          of: item,
                          matching: find.byType(AppBarItemsTransition),
                        )
                        .first,
                    matching: find.byType(Opacity),
                  )
                  .first,
            )
            .opacity;
        expect(itemOpacity(find.byKey(const ValueKey('home-add'))), 1);

        await tester.tap(find.byKey(const ValueKey('push')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final back = find.byKey(const ValueKey('app-nav-back'));
        expect(back, findsOneWidget);
        expect(
          itemOpacity(back),
          lessThan(1),
          reason: 'back is still fading in',
        );
        expect(
          itemOpacity(find.byKey(const ValueKey('home-add'))),
          lessThan(1),
          reason: 'outgoing capsule fades out during the push',
        );
        await tester.pumpAndSettle();
        expect(itemOpacity(back), 1);

        // Pop restores the page below, no hard cut.
        await tester.tap(back);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(
          itemOpacity(find.byKey(const ValueKey('home-add'))),
          lessThan(1),
        );
        await tester.pumpAndSettle();
        expect(itemOpacity(find.byKey(const ValueKey('home-add'))), 1);
        expect(find.byKey(const ValueKey('app-nav-back')), findsNothing);
      },
    );

    testWidgets('edge swipe drags the page and cancelling restores the items', (
      tester,
    ) async {
      await mount(tester, home());
      await tester.tap(find.byKey(const ValueKey('push')));
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(const Offset(4, 400));
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(20, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final back = find.byKey(const ValueKey('app-nav-back'));
      final opacity = tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find
                      .ancestor(
                        of: back,
                        matching: find.byType(AppBarItemsTransition),
                      )
                      .first,
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      expect(opacity, lessThan(1), reason: 'items follow the swipe');
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(-20, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('app-nav-back')), findsOneWidget);
    });

    testWidgets('Reduce Motion: items only change opacity', (tester) async {
      await mount(tester, home(), reduceMotion: true);
      await tester.tap(find.byKey(const ValueKey('push')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final back = find.byKey(const ValueKey('app-nav-back'));
      final transform = tester.widget<Transform>(
        find
            .descendant(
              of: find
                  .ancestor(
                    of: back,
                    matching: find.byType(AppBarItemsTransition),
                  )
                  .first,
              matching: find.byType(Transform),
            )
            .first,
      );
      expect(transform.transform.getMaxScaleOnAxis(), 1);
    });

    testWidgets('a page covered by a sheet keeps its toolbar items', (
      tester,
    ) async {
      await mount(
        tester,
        Builder(
          builder: (context) => AppScaffold(
            title: 'Home',
            actions: [
              AppNavButton.icon(
                Icons.add,
                key: const ValueKey('home-add'),
                primary: true,
                onPressed: () {},
              ),
            ],
            children: [
              AppRow(
                key: const ValueKey('sheet'),
                title: 'Sheet',
                onTap: () => showAppModal<void>(
                  context,
                  builder: (_) => const AppScaffold.modal(title: 'Form'),
                ),
              ),
            ],
          ),
        ),
      );
      double addOpacity() => tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find
                      .ancestor(
                        of: find.byKey(const ValueKey('home-add')),
                        matching: find.byType(AppBarItemsTransition),
                      )
                      .first,
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      await tester.tap(find.byKey(const ValueKey('sheet')));
      await tester.pump();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(addOpacity(), 1, reason: 'no fade behind a rising sheet');
      }
      await tester.pumpAndSettle();
      expect(find.text('Form'), findsOneWidget);
    });
  });

  group('bar title space', () {
    // The test font (Ahem) is 1 em per glyph: Cancel = 102 px, Save = 68 px.
    Future<void> modal(WidgetTester tester, String title) =>
        mount(tester, AppScaffold.modal(title: title, onAction: () {}));

    RenderParagraph paragraph(WidgetTester tester, String title) =>
        tester.renderObject<RenderParagraph>(find.text(title));

    testWidgets('a title wider than the centred slot slides, not truncates', (
      tester,
    ) async {
      // 8 glyphs ≈ 138 px: more than the centred slot (≈127 px) but within
      // the space between the two buttons (≈154 px).
      await modal(tester, 'AAAAAAAA');
      final box = paragraph(tester, 'AAAAAAAA');
      expect(box.didExceedMaxLines, isFalse);
      expect(box.text.style!.fontSize, 17, reason: 'not shrunk');
      final title = tester.getRect(find.text('AAAAAAAA'));
      expect(title.width, greaterThan(130));
      expect(
        title.left,
        greaterThanOrEqualTo(tester.getRect(find.text('Cancel')).right),
      );
      expect(
        title.right,
        lessThanOrEqualTo(tester.getRect(find.text('Save')).left),
      );
      expect(
        title.center.dx,
        greaterThan(195),
        reason: 'Cancel is the wider button: slid toward Save',
      );
    });

    testWidgets('a longer title shrinks before it is cut', (tester) async {
      await modal(tester, 'AAAAAAAAA'); // ≈ 155 px at 17 pt
      final box = paragraph(tester, 'AAAAAAAAA');
      expect(box.didExceedMaxLines, isFalse);
      expect(box.text.style!.fontSize, lessThan(17));
      expect(box.text.style!.fontSize, greaterThanOrEqualTo(14));
      final title = tester.getRect(find.text('AAAAAAAAA'));
      expect(
        title.left,
        greaterThanOrEqualTo(tester.getRect(find.text('Cancel')).right),
      );
      expect(
        title.right,
        lessThanOrEqualTo(tester.getRect(find.text('Save')).left),
      );
    });

    testWidgets('only a really long title is ellipsised', (tester) async {
      await modal(tester, 'A' * 30);
      expect(paragraph(tester, 'A' * 30).didExceedMaxLines, isTrue);
    });

    testWidgets('a short title stays centred', (tester) async {
      await modal(tester, 'Add');
      final centre = tester.getCenter(find.text('Add')).dx;
      expect(centre, closeTo(195, .5));
    });
  });
}
