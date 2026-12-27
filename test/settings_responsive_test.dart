import 'dart:io';

import 'package:vps_tell_you/connections/terminal_scheme.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/locale_preference.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/settings/reminder_scheduler.dart';
import 'package:vps_tell_you/settings/settings_page.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore;
import 'support/reminder_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const fontFamily = 'Settings layout test';
  final fontPath =
      Platform.environment['VPS_I18N_FONT'] ??
      (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
          ? '/Library/Fonts/Arial Unicode.ttf'
          : 'assets/fonts/DejaVuSansMono.ttf');
  var fontLoaded = false;
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late FakeReminderPlatform reminders;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('settings-layout-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite',
    );
    reminders = FakeReminderPlatform()..supported = false;
    ledger = LedgerController(
      store,
      reminderPlatform: reminders,
      security: SecurityController(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      ),
    );
    await ledger.refresh();
    await ledger.reminders.reconcile();
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester,
    String locale,
    double width,
    double scale, {
    double? pageWidth,
  }) async {
    if (!fontLoaded) {
      await tester.runAsync(() async {
        final loader = FontLoader(fontFamily);
        loader.addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
        await loader.load();
        fontLoaded = true;
      });
    }
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final base = appTheme();
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: fontFamily),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: fontFamily),
            child: child!,
          ),
        ),
        home: pageWidth == null
            ? SettingsPage(controller: ledger)
            : Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: pageWidth,
                  child: SettingsPage(controller: ledger),
                ),
              ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String key) async {
    final row = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(
      row,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(row.hitTestable(), findsOneWidget, reason: key);
  }

  void expectTextFits(
    WidgetTester tester,
    Finder finder,
    String text, {
    bool singleLine = false,
    required Rect rowBounds,
  }) {
    expect(finder, findsOneWidget, reason: text);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    expect(paragraph.text.toPlainText(), text);
    expect(paragraph.didExceedMaxLines, isFalse, reason: text);
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    expect(boxes, isNotEmpty, reason: text);
    if (singleLine) expect(boxes.length, 1, reason: text);
    // Flutter includes invisible trailing spaces outside line bounds in a
    // whole-line selection. Check every visible character instead.
    for (var offset = 0; offset < text.length; offset++) {
      if (text[offset].trim().isEmpty) continue;
      final glyphs = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + 1),
      );
      expect(glyphs, isNotEmpty, reason: '$text: character $offset');
      for (final box in glyphs) {
        expect(box.left, greaterThanOrEqualTo(-0.5), reason: text);
        expect(
          box.right,
          lessThanOrEqualTo(paragraph.size.width + 0.5),
          reason: text,
        );
        // Selection boxes can extend fractionally beyond the line height;
        // verify that the entire box remains within the containing row.
        final top = paragraph.localToGlobal(Offset(box.left, box.top)).dy;
        final bottom = paragraph
            .localToGlobal(Offset(box.right, box.bottom))
            .dy;
        expect(top, greaterThanOrEqualTo(rowBounds.top), reason: text);
        expect(bottom, lessThanOrEqualTo(rowBounds.bottom), reason: text);
      }
    }
    // A word that fits the available width should never be split across lines.
    for (final match in RegExp(r'[A-Za-z]+').allMatches(text)) {
      final painter = TextPainter(
        text: TextSpan(text: match.group(0), style: paragraph.text.style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(tester.element(finder)),
      )..layout();
      final fits = painter.width <= paragraph.size.width;
      painter.dispose();
      if (fits) {
        final wordBoxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: match.start, extentOffset: match.end),
        );
        expect(wordBoxes.length, 1, reason: '$text: ${match.group(0)}');
      }
    }
  }

  Future<void> checkRow(
    WidgetTester tester,
    String key,
    String title,
    String value, {
    required bool stacked,
  }) async {
    await reveal(tester, key);
    final row = find.byKey(ValueKey(key));
    final appRow = tester.widget<AppRow>(row);
    final rowBounds = tester.getRect(row);
    expect(appRow.title, title);
    expectTextFits(
      tester,
      find.descendant(of: row, matching: find.text(title)),
      title,
      singleLine: key == 'settings-appearance' || key == 'language-setting',
      rowBounds: rowBounds,
    );
    expectTextFits(
      tester,
      find.descendant(of: row, matching: find.text(value)),
      value,
      rowBounds: rowBounds,
    );
    expect(appRow.value, stacked ? null : value);
    expect(appRow.subtitle, stacked ? value : null);
  }

  for (final locale in ['zh', 'en']) {
    for (final (width, scale, stacked) in <(double, double, bool)>[
      (320, 1, true),
      (320, 2, true),
      (360, 1, false),
      (375, 1, false),
      (390, 1, false),
      (390, 2, true),
      (440, 2, true),
    ]) {
      testWidgets('$locale $width px at ${scale}x keeps settings readable', (
        tester,
      ) async {
        final l10n = lookupAppLocalizations(Locale(locale));
        await mount(tester, locale, width, scale);
        if (!stacked) {
          final rows = tester
              .widget<AppScaffold>(find.byType(AppScaffold))
              .children
              .whereType<AppSection>()
              .expand((section) => section.children)
              .cast<AppRow>();
          expect(rows, hasLength(13));
          final height = tester.getSize(find.byKey(rows.first.key!)).height;
          expect(height, equals(48.0));
          final heights = {
            for (final row in rows)
              row.title: tester.getSize(find.byKey(row.key!)).height,
          };
          expect(
            heights.values,
            everyElement(height),
            reason: heights.toString(),
          );
          for (final row in rows) {
            final finder = find.byKey(row.key!);
            expect(row.subtitle, isNull, reason: row.title);
            for (final text in [row.title, ?row.value]) {
              expectTextFits(
                tester,
                find.descendant(of: finder, matching: find.text(text)),
                text,
                singleLine: true,
                rowBounds: tester.getRect(finder),
              );
            }
          }
        }
        for (final (key, title, value) in <(String, String, String)>[
          ('settings-appearance', l10n.appearance, l10n.followSystem),
          ('language-setting', l10n.language, l10n.languageChinese),
          (
            'settings-terminal',
            l10n.v2TerminalPreferences,
            terminalSchemeChoice.value.name,
          ),
          (
            'settings-notifications',
            l10n.r22DetailNotifications,
            l10n.uiTabsNotifyUnsupported,
          ),
          ('settings-rates', l10n.currenciesReferenceRates, 'CNY'),
        ]) {
          await checkRow(tester, key, title, value, stacked: stacked);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('available page width, not the wider window, controls reflow', (
    tester,
  ) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    await mount(tester, 'en', 390, 1, pageWidth: 320);
    await checkRow(
      tester,
      'settings-appearance',
      l10n.appearance,
      l10n.followSystem,
      stacked: true,
    );
  });

  testWidgets(
    'compact rows keep live values, navigation and persisted options',
    (tester) async {
      const locale = 'en';
      final l10n = lookupAppLocalizations(const Locale(locale));
      await mount(tester, locale, 320, 2);

      await reveal(tester, 'settings-appearance');
      await tester.tap(find.byKey(const ValueKey('settings-appearance')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('appearance-dark')));
      await tester.tap(find.byKey(const ValueKey('appearance-dark')));
      await tester.pumpAndSettle();
      expect(await store.themeMode(), 'dark');
      await checkRow(
        tester,
        'settings-appearance',
        l10n.appearance,
        l10n.darkTheme,
        stacked: true,
      );

      await reveal(tester, 'language-setting');
      await tester.tap(find.byKey(const ValueKey('language-setting')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('language-system')));
      await tester.tap(find.byKey(const ValueKey('language-system')));
      await tester.pumpAndSettle();
      expect(await store.languagePreference(), LocalePreference.system);
      await checkRow(
        tester,
        'language-setting',
        l10n.language,
        l10n.languageSystem,
        stacked: true,
      );

      reminders
        ..supported = true
        ..permissionValue = ReminderPermission.denied;
      await tester.runAsync(() => ledger.reminders.reconcile());
      await tester.pumpAndSettle();
      await checkRow(
        tester,
        'settings-notifications',
        l10n.r22DetailNotifications,
        l10n.uiTabsNotifyDenied,
        stacked: true,
      );
      reminders.permissionValue = ReminderPermission.allowed;
      await tester.runAsync(() => ledger.reminders.reconcile());
      await tester.pumpAndSettle();
      await checkRow(
        tester,
        'settings-notifications',
        l10n.r22DetailNotifications,
        l10n.uiTabsNotifyAllowed,
        stacked: true,
      );

      await tester.runAsync(
        () => ledger.saveFx(const FxSettings(displayCurrency: 'USD')),
      );
      await tester.pumpAndSettle();
      expect((await store.fxSettings()).displayCurrency, 'USD');
      await checkRow(
        tester,
        'settings-rates',
        l10n.currenciesReferenceRates,
        'USD',
        stacked: true,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('compact preference rows remain disabled on refresh failure', (
    tester,
  ) async {
    ledger.refreshFailed = true;
    await mount(tester, 'en', 320, 2);
    for (final key in ['settings-appearance', 'language-setting']) {
      await reveal(tester, key);
      expect(tester.widget<AppRow>(find.byKey(ValueKey(key))).enabled, isFalse);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('appearance-dark')), findsNothing);
    expect(find.byKey(const ValueKey('language-system')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every settings row uses a semantic colored icon square', (
    tester,
  ) async {
    await mount(tester, 'zh', 390, 1);
    final rows = tester
        .widget<AppScaffold>(find.byType(AppScaffold))
        .children
        .whereType<AppSection>()
        .expand((section) => section.children)
        .cast<AppRow>()
        .toList();
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(row.leading, isA<AppIconSquare>(), reason: row.title);
      final icon = row.leading as AppIconSquare;
      expect(icon.color, isNot(AppTints.neutral), reason: row.title);
    }
  });
}
