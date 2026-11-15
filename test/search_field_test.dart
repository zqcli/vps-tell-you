import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';

Future<void> pumpField(
  WidgetTester tester,
  Widget child, {
  String locale = 'en',
  double width = 390,
  double scale = 1,
  bool reduceMotion = false,
  AppGlassStyle? glass,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: appTheme(brightness: brightness),
      locale: Locale(locale),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduceMotion,
        ),
        child: glass == null ? c! : AppGlassScope(style: glass, child: c!),
      ),
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final cancel = find.byKey(const ValueKey('search-cancel'));
  Finder slide() => find.descendant(
    of: find.descendant(
      of: find.byType(AppSearchField),
      matching: find.byType(AnimatedSwitcher),
    ),
    matching: find.byType(SlideTransition),
  );
  FocusNode node(WidgetTester t) =>
      t.widget<EditableText>(find.byType(EditableText)).focusNode;

  Widget page(TextEditingController c, List<String> log, {Widget? extra}) =>
      AppScaffold(
        title: 'Page',
        children: [
          AppSearchField(
            controller: c,
            placeholder: 'Search',
            onChanged: log.add,
          ),
          ?extra,
          const SizedBox(height: 600),
        ],
      );

  for (final glass in AppGlassStyle.values) {
    testWidgets('Cancel clears, notifies onChanged(\'\') and unfocuses '
        '(${glass.name})', (tester) async {
      final c = TextEditingController();
      final log = <String>[];
      await pumpField(tester, page(c, log), glass: glass);
      expect(cancel, findsNothing);
      await tester.tap(find.byType(CupertinoSearchTextField));
      await tester.pumpAndSettle();
      expect(cancel, findsOneWidget);
      await tester.enterText(find.byType(EditableText), 'abc');
      await tester.pumpAndSettle();
      expect(log.last, 'abc');
      await tester.tap(cancel);
      await tester.pumpAndSettle();
      expect(c.text, isEmpty);
      expect(log.last, '');
      expect(node(tester).hasFocus, isFalse);
      expect(cancel, findsNothing);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'frosted search uses the grouped surface (${brightness.name})',
      (tester) async {
        await pumpField(
          tester,
          page(TextEditingController(), []),
          glass: AppGlassStyle.frosted,
          brightness: brightness,
        );
        final field = tester.widget<CupertinoSearchTextField>(
          find.byType(CupertinoSearchTextField),
        );
        expect(field.backgroundColor, AppPalette.of(brightness).surface);
      },
    );
  }

  testWidgets('Cancel is plain accent text, not a capsule', (tester) async {
    await pumpField(tester, page(TextEditingController(), []));
    await tester.tap(find.byType(CupertinoSearchTextField));
    await tester.pumpAndSettle();
    final text = tester.widget<Text>(
      find.descendant(of: cancel, matching: find.byType(Text)),
    );
    expect(text.style!.color, AppPalette.light.primary);
    expect(
      find.descendant(of: cancel, matching: find.byType(DecoratedBox)),
      findsNothing,
    );
  });

  testWidgets('the field shrinks to make room for Cancel', (tester) async {
    await pumpField(tester, page(TextEditingController(), []));
    final before = tester.getSize(find.byType(CupertinoSearchTextField)).width;
    await tester.tap(find.byType(CupertinoSearchTextField));
    await tester.pumpAndSettle();
    final after = tester.getSize(find.byType(CupertinoSearchTextField)).width;
    expect(after, lessThan(before));
  });

  testWidgets('Reduce Motion: no slide, the button still appears', (
    tester,
  ) async {
    await pumpField(
      tester,
      page(TextEditingController(), []),
      reduceMotion: true,
    );
    await tester.tap(find.byType(CupertinoSearchTextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(slide(), findsNothing);
    await tester.pumpAndSettle();
    expect(cancel, findsOneWidget);
  });

  testWidgets('without Reduce Motion the button slides in', (tester) async {
    await pumpField(tester, page(TextEditingController(), []));
    await tester.tap(find.byType(CupertinoSearchTextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(slide(), findsWidgets);
  });

  testWidgets('a non-empty query keeps Cancel visible without focus', (
    tester,
  ) async {
    final c = TextEditingController(text: 'abc');
    await pumpField(tester, page(c, []));
    expect(cancel, findsOneWidget);
  });

  testWidgets('tapping a row on the page is not swallowed by the page tap', (
    tester,
  ) async {
    var taps = 0;
    await pumpField(
      tester,
      page(
        TextEditingController(),
        [],
        extra: AppSection(
          children: [AppRow(title: 'Row', onTap: () => taps++)],
        ),
      ),
    );
    await tester.tap(find.byType(CupertinoSearchTextField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Row'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  for (final locale in ['zh', 'en']) {
    testWidgets('Cancel fits at 320 px, 2x text ($locale)', (tester) async {
      await pumpField(
        tester,
        page(TextEditingController(), []),
        locale: locale,
        width: 320,
        scale: 2,
      );
      await tester.tap(find.byType(CupertinoSearchTextField));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(cancel, findsOneWidget);
      final field = tester.getRect(find.byType(CupertinoSearchTextField));
      final button = tester.getRect(cancel);
      expect(field.right, lessThanOrEqualTo(button.left + 1));
      expect(button.right, lessThanOrEqualTo(320));
      expect(field.width, greaterThan(100));
    });
  }
}
