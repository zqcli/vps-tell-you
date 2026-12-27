import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';

/// Round 20: calmer colour system + iOS 26 / 27 interaction details.

Future<void> pump(
  WidgetTester tester,
  Widget home, {
  Brightness brightness = Brightness.light,
  AppGlassStyle? glass,
  bool disableAnimations = false,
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
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: glass == null
            ? child!
            : AppGlassScope(style: glass, child: child!),
      ),
      home: home,
    ),
  );
  await tester.pumpAndSettle();
}

/// Captures `HapticFeedback.*` calls on the platform channel.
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

Color? tileColor(WidgetTester tester) {
  final box = tester.widget<Container>(
    find
        .descendant(
          of: find.byType(AppIconSquare),
          matching: find.byType(Container),
        )
        .first,
  );
  return (box.decoration! as BoxDecoration).color;
}

void main() {
  group('icon tile', () {
    for (final brightness in Brightness.values) {
      testWidgets('default is a soft accent tile with an accent glyph '
          '(${brightness.name})', (tester) async {
        final p = AppPalette.of(brightness);
        await pump(
          tester,
          const Scaffold(body: AppIconSquare(icon: Icons.key)),
          brightness: brightness,
        );
        expect(
          tileColor(tester),
          AppIconSquare.colorsFor(p, AppTints.accent).$1,
        );
        final icon = tester.widget<Icon>(find.byIcon(Icons.key));
        expect(icon.color, p.primary);
        expect(icon.color, isNot(Colors.white));
      });
    }

    testWidgets('red is only used when asked for (destructive)', (
      tester,
    ) async {
      final p = AppPalette.light;
      await pump(
        tester,
        const Scaffold(
          body: AppIconSquare(icon: Icons.delete, color: AppTints.red),
        ),
      );
      expect(tileColor(tester), AppIconSquare.colorsFor(p, AppTints.red).$1);
      expect(tester.widget<Icon>(find.byIcon(Icons.delete)).color, p.red);
    });

    for (final brightness in Brightness.values) {
      testWidgets('grouped rows use neutral line icons and semantic accents '
          '(${brightness.name})', (tester) async {
        final p = AppPalette.of(brightness);
        var taps = 0;
        await pump(
          tester,
          Scaffold(
            body: AppSection(
              children: [
                AppRow(
                  icon: Icons.folder_outlined,
                  title: 'Groups',
                  onTap: () => taps++,
                ),
                AppRow(
                  icon: Icons.key_off_outlined,
                  iconColor: p.amber,
                  title: 'Missing credential',
                ),
                const AppRow(
                  icon: Icons.delete_outline,
                  iconColor: AppTints.red,
                  title: 'Delete',
                ),
              ],
            ),
          ),
          brightness: brightness,
        );
        expect(find.byType(AppIconSquare), findsNothing);
        expect(
          tester.widget<Icon>(find.byIcon(Icons.folder_outlined)).color,
          p.text2,
        );
        expect(
          tester.widget<Icon>(find.byIcon(Icons.key_off_outlined)).color,
          p.amber,
        );
        expect(
          tester.widget<Icon>(find.byIcon(Icons.delete_outline)).color,
          p.red,
        );
        expect(
          tester
              .widget<AppRow>(find.widgetWithText(AppRow, 'Groups'))
              .separatorInset,
          52,
        );
        await tester.tap(find.text('Groups'));
        expect(taps, 1);
      });
    }
  });

  group('expiry pill', () {
    testWidgets('tones follow the due date', (tester) async {
      expect(expiryTone(null), AppTone.neutral);
      expect(expiryTone(200), AppTone.neutral);
      expect(expiryTone(30), AppTone.neutral);
      expect(expiryTone(29), AppTone.amber);
      expect(expiryTone(0), AppTone.amber);
      expect(expiryTone(-1), AppTone.red);
    });

    testWidgets('normal state is plain text without a pill', (tester) async {
      await pump(tester, const Scaffold(body: ExpiryPill('Due in 200 days')));
      expect(find.byType(StatusPill), findsNothing);
      expect(find.text('Due in 200 days'), findsOneWidget);
      // No background decoration anywhere around the text.
      expect(
        find.descendant(
          of: find.byType(ExpiryPill),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      final text = tester.widget<Text>(find.text('Due in 200 days'));
      expect(text.style!.color, AppPalette.light.text2);
    });

    testWidgets('due soon is an amber pill, overdue a red pill, same size', (
      tester,
    ) async {
      final p = AppPalette.light;
      await pump(
        tester,
        const Scaffold(
          body: Column(
            children: [
              ExpiryPill('Due in 200 days', key: ValueKey('n')),
              ExpiryPill(
                'Due in 12 days',
                tone: AppTone.amber,
                key: ValueKey('a'),
              ),
              ExpiryPill(
                'Expired 2 days',
                tone: AppTone.red,
                key: ValueKey('r'),
              ),
            ],
          ),
        ),
      );
      Color? pillColor(String key) {
        final box = tester.widget<Container>(
          find
              .descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(Container),
              )
              .first,
        );
        return (box.decoration! as BoxDecoration).color;
      }

      expect(pillColor('a'), p.amberSoft);
      expect(pillColor('r'), p.redSoft);
      final heights = [
        for (final k in ['n', 'a', 'r'])
          tester.getSize(find.byKey(ValueKey(k))).height,
      ];
      expect(heights.toSet().length, 1, reason: '$heights');
      // Explicit text, not colour alone.
      expect(find.text('Expired 2 days'), findsOneWidget);
    });
  });

  group('navigation bar buttons', () {
    for (final glass in AppGlassStyle.values) {
      testWidgets('secondary actions share one capsule, primary is tinted '
          '(${glass.name})', (tester) async {
        final p = AppPalette.light;
        await pump(
          tester,
          AppScaffold(
            title: 'Servers',
            actions: [
              AppNavButton.icon(
                Icons.business_outlined,
                key: const ValueKey('a'),
                onPressed: () {},
              ),
              AppNavButton.icon(
                Icons.info_outline,
                key: const ValueKey('b'),
                onPressed: () {},
              ),
              AppNavButton.icon(
                Icons.add_rounded,
                key: const ValueKey('add'),
                primary: true,
                onPressed: () {},
              ),
            ],
            children: const [SizedBox(height: 100)],
          ),
          glass: glass,
        );
        // Monochrome glyphs for secondary items, on-accent glyph for primary.
        expect(
          tester.widget<Icon>(find.byIcon(Icons.business_outlined)).color,
          p.text,
        );
        expect(
          tester.widget<Icon>(find.byIcon(Icons.info_outline)).color,
          p.text,
        );
        expect(
          tester.widget<Icon>(find.byIcon(Icons.add_rounded)).color,
          p.onPrimary,
        );
        // A single opaque capsule encloses both secondary actions only.
        final capsule = find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == p.surface &&
              (w.decoration as BoxDecoration).borderRadius == AppGlass.capsule,
        );
        final bounds = tester.getRect(capsule);
        for (final key in ['a', 'b', 'add']) {
          final center = tester.getCenter(find.byKey(ValueKey(key)));
          expect(bounds.contains(center), key != 'add');
        }
        final tint = find.descendant(
          of: find.byKey(const ValueKey('add')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).color == p.primary,
          ),
        );
        expect(tint, findsOneWidget);
      });
    }

    testWidgets('back button is a neutral circle without text', (tester) async {
      await pump(
        tester,
        Builder(
          builder: (context) => AppScaffold(
            title: 'Root',
            children: [
              AppRow(
                key: const ValueKey('push'),
                title: 'Push',
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AppScaffold(
                      title: 'Detail',
                      largeTitle: false,
                      children: const [Text('body')],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('push')));
      await tester.pumpAndSettle();
      final back = find.byKey(const ValueKey('app-nav-back'));
      expect(back, findsOneWidget);
      expect(
        find.descendant(of: back, matching: find.byType(Text)),
        findsNothing,
      );
      final icon = tester.widget<Icon>(
        find.descendant(of: back, matching: find.byType(Icon)),
      );
      expect(icon.color, AppPalette.light.text);
    });

    testWidgets('modal Save is the primary action and greys out when null', (
      tester,
    ) async {
      final p = AppPalette.light;
      await pump(
        tester,
        AppScaffold.modal(title: 'Add', onAction: () {}, children: const []),
      );
      expect(tester.widget<Text>(find.text('Save')).style!.color, p.onPrimary);
      await pump(
        tester,
        AppScaffold.modal(title: 'Add', onAction: null, children: const []),
      );
      expect(tester.widget<Text>(find.text('Save')).style!.color, p.text3);
      expect(tester.widget<Text>(find.text('Cancel')).style!.color, p.text);
    });
  });

  group('haptics', () {
    testWidgets('segment change gives a selection click, a plain tap none', (
      tester,
    ) async {
      final calls = captureHaptics(tester);
      var value = 'a';
      await pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: Column(
              children: [
                AppSegmented<String>(
                  options: const {'a': 'One', 'b': 'Two'},
                  value: value,
                  onChanged: (v) => setState(() => value = v),
                ),
                AppRow(title: 'Plain row', onTap: () {}),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Plain row'));
      await tester.pump();
      expect(calls, isEmpty);
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.selectionClick']);
      // Re-selecting the current segment is not a change.
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
    });

    testWidgets('picker: choosing another value clicks, the same does not', (
      tester,
    ) async {
      final calls = captureHaptics(tester);
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: AppRow(
              title: 'Open',
              onTap: () => showAppPicker<int>(
                context,
                selected: 1,
                options: const [
                  AppPickerOption(value: 1, title: 'Monthly'),
                  AppPickerOption(value: 2, title: 'Yearly'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Monthly'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Yearly'));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.selectionClick']);
    });

    testWidgets('swipe action trigger gives a light impact', (tester) async {
      final calls = captureHaptics(tester);
      var fired = 0;
      await pump(
        tester,
        Scaffold(
          body: AppSwipeRow(
            trailing: [
              AppSwipeAction(
                key: const ValueKey('act'),
                color: AppPalette.light.primary,
                icon: Icons.star_rounded,
                label: 'Fav',
                onTap: () => fired++,
              ),
            ],
            child: const SizedBox(
              width: double.infinity,
              height: 60,
              child: Text('row'),
            ),
          ),
        ),
      );
      await tester.drag(find.text('row'), const Offset(-60, 0));
      await tester.pumpAndSettle();
      expect(calls, isEmpty, reason: 'revealing buttons is not a trigger');
      await tester.tap(find.byKey(const ValueKey('act')));
      await tester.pumpAndSettle();
      expect(fired, 1);
      expect(calls, ['HapticFeedbackType.lightImpact']);
    });

    testWidgets('dangerous confirm: heavy impact before the sheet; '
        'a normal confirm none', (tester) async {
      final calls = captureHaptics(tester);
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                AppRow(
                  title: 'Delete',
                  onTap: () => showAppConfirm(
                    context,
                    title: 'T',
                    message: 'M',
                    action: 'Remove',
                    dangerous: true,
                  ),
                ),
                AppRow(
                  title: 'Ask',
                  onTap: () => showAppConfirm(
                    context,
                    title: 'T',
                    message: 'M',
                    action: 'Go',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pump();
      expect(calls, ['HapticFeedbackType.heavyImpact']);
    });

    testWidgets('modal: a saved result gives a medium impact, cancel none', (
      tester,
    ) async {
      final calls = captureHaptics(tester);
      await pump(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: AppRow(
              title: 'Open',
              onTap: () => showAppModal<bool>(
                context,
                builder: (modalContext) => AppScaffold.modal(
                  title: 'Add',
                  onAction: () => Navigator.pop(modalContext, true),
                  children: const [],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(calls, ['HapticFeedbackType.mediumImpact']);
    });
  });

  group('press feedback', () {
    double buttonScale(WidgetTester tester) => tester
        .widget<AnimatedScale>(
          find.descendant(
            of: find.byType(AppPressable),
            matching: find.byType(AnimatedScale),
          ),
        )
        .scale;

    testWidgets('buttons shrink while pressed and spring back', (tester) async {
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: AppButton(label: 'Go', onPressed: () {}),
          ),
        ),
      );
      expect(buttonScale(tester), 1);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Go')),
      );
      await tester.pump();
      expect(buttonScale(tester), lessThan(1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(buttonScale(tester), 1);
    });

    testWidgets('Reduce Motion disables the press animation', (tester) async {
      var taps = 0;
      await pump(
        tester,
        Scaffold(
          body: Center(
            child: AppButton(label: 'Go', onPressed: () => taps++),
          ),
        ),
        disableAnimations: true,
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Go')),
      );
      await tester.pump();
      expect(buttonScale(tester), 1);
      final anim = tester.widget<AnimatedScale>(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(AnimatedScale),
        ),
      );
      expect(anim.duration, Duration.zero);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1, reason: 'the button still works');
    });

    testWidgets('a disabled button never animates', (tester) async {
      await pump(
        tester,
        const Scaffold(
          body: Center(child: AppButton(label: 'Go', onPressed: null)),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Go')),
      );
      await tester.pump();
      expect(buttonScale(tester), 1);
      await gesture.up();
    });
  });

  group('empty state', () {
    Finder well() => find.descendant(
      of: find.byType(AppEmptyState),
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    Color wellColor(WidgetTester tester) =>
        ((tester.widget<Container>(well()).decoration!) as BoxDecoration)
            .color!;

    testWidgets('nothing yet: neutral glyph in a neutral round well', (
      tester,
    ) async {
      final p = AppPalette.light;
      await pump(
        tester,
        const Scaffold(
          body: AppEmptyState(title: 'No servers', message: 'Add one.'),
        ),
      );
      expect(wellColor(tester), p.fill);
      final icon = tester.widget<Icon>(
        find.descendant(of: well(), matching: find.byType(Icon)),
      );
      expect(icon.icon, AppEmptyKind.nothing.icon);
      expect(icon.color, p.text2);
    });

    testWidgets('no results uses the search glyph, failed is red', (
      tester,
    ) async {
      final p = AppPalette.light;
      await pump(
        tester,
        const Scaffold(
          body: AppEmptyState(kind: AppEmptyKind.noResults, title: 'None'),
        ),
      );
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: well(), matching: find.byType(Icon)),
            )
            .icon,
        Icons.search_off_rounded,
      );
      expect(wellColor(tester), p.fill);
      await pump(
        tester,
        const Scaffold(
          body: AppEmptyState(kind: AppEmptyKind.failed, title: 'Failed'),
        ),
      );
      expect(wellColor(tester), p.redSoft);
      expect(
        tester
            .widget<Icon>(
              find.descendant(of: well(), matching: find.byType(Icon)),
            )
            .color,
        p.red,
      );
    });

    testWidgets('compact is smaller; message-only is allowed; max 2 actions', (
      tester,
    ) async {
      await pump(tester, const Scaffold(body: AppEmptyState(title: 'Big')));
      final big = tester.getSize(well()).width;
      await pump(
        tester,
        const Scaffold(body: AppEmptyState(compact: true, message: 'Only')),
      );
      expect(tester.getSize(well()).width, lessThan(big));
      expect(find.text('Only'), findsOneWidget);
      await pump(
        tester,
        Scaffold(
          body: AppEmptyState(
            title: 'x',
            actions: [
              AppButton(label: 'a', onPressed: () {}),
              AppButton(label: 'b', onPressed: () {}),
              AppButton(label: 'c', onPressed: () {}),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isAssertionError);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets('fits at 320 px, ${scale}x text', (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AppEmptyState(
                  kind: AppEmptyKind.failed,
                  title: 'Could not connect to the server',
                  message: 'Check the address and the network, then retry.',
                  actions: [
                    AppButton(label: 'Retry', onPressed: () {}),
                    AppButton(
                      label: 'Settings',
                      kind: AppButtonKind.plain,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('radius tokens', () {
    test('inner radius is outer minus padding, never below the minimum', () {
      expect(AppRadius.inner(16, 4), 12);
      expect(AppRadius.inner(16, 6), 10);
      expect(AppRadius.inner(16, 18), AppRadius.innerMin);
      expect(AppRadius.inner(16, 0), 16);
      expect(AppRadius.inner(24, 8), 16);
      // Always smaller than (or equal to) the outer shape.
      for (var pad = 0.0; pad < 30; pad += 2) {
        expect(
          AppRadius.inner(AppRadius.card, pad),
          lessThanOrEqualTo(AppRadius.card),
        );
      }
    });

    testWidgets('cards, sections and pills use the tokens', (tester) async {
      await pump(
        tester,
        const Scaffold(
          body: Column(
            children: [
              AppCard(child: Text('card')),
              AppSection(children: [AppRow(title: 'row')]),
              StatusPill('pill', tone: AppTone.amber),
            ],
          ),
        ),
      );
      for (final type in [AppCard, AppSection]) {
        final root = find.byType(type);
        final palette = tester.element(root).palette;
        final card = tester.widget<DecoratedBox>(
          find.descendant(of: root, matching: find.byType(DecoratedBox)).first,
        );
        final decoration = card.decoration as BoxDecoration;
        expect(decoration.borderRadius, BorderRadius.circular(AppRadius.card));
        expect(decoration.border, Border.all(color: palette.border, width: 1));
        expect(decoration.boxShadow, palette.cardShadow);
      }
      final pill = tester.widget<Container>(
        find
            .descendant(
              of: find.byType(StatusPill),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(
        (pill.decoration! as BoxDecoration).borderRadius,
        AppRadius.pillShape,
      );
    });

    testWidgets('avatar and icon tiles derive from their size', (tester) async {
      expect(AppRadius.iconTile(30), closeTo(8.1, .01));
      expect(AppRadius.logoTile(42), closeTo(10.92, .01));
    });
  });
}
