import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoActionSheet;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculation_share.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/finance_widgets.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/finance/fx_rate_service.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/finance/valuation_draft.dart';
import 'package:vps_tell_you/home_shell.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations_zh.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/refresh_failure_notice.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_row.dart';

import 'palette_contrast_test.dart' show contrast;
import 'support/form_test_helpers.dart' show pickDate;
import 'support/legacy_ledger_fixture.dart' show openRawLedger;
import 'support/reminder_platform.dart';

const _publicRates = {
  'USD': '7',
  'EUR': '8',
  'HKD': '0.9',
  'GBP': '9',
  'JPY': '0.049',
  'CAD': '5.1',
  'AUD': '4.6',
  'SGD': '5.2',
  'TWD': '0.21',
};

class _PublicRates implements FxRateSource {
  bool offline = false;
  int calls = 0;
  Completer<FxFetchResult>? pending;

  FxFetchResult result(LedgerDate today) => FxFetchResult(
    ratesToCny: _publicRates,
    rateDate: today.addDays(-1),
    sourceHost: 'rates.example',
  );

  @override
  Future<FxFetchResult> fetchLatest({
    required LedgerDate today,
    LedgerDate? minDate,
  }) async {
    calls++;
    if (offline) throw const FxFetchException('offline');
    if (pending case final gate?) return gate.future;
    return result(today);
  }
}

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late _PublicRates source;
  var now = DateTime(2026, 1, 1, 12);
  DateTime clock() => now;
  setUp(() async {
    now = DateTime(2026, 1, 1, 12);
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('v2-finance-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.db',
      clock: clock,
    );
    source = _PublicRates();
    ledger = LedgerController(
      store,
      fxRateSource: source,
      clock: clock,
      reminderPlatform: FakeReminderPlatform()..supported = false,
    );
    await store.saveServer(
      ServerRecord(
        id: 'annual',
        name: 'Annual',
        vendor: 'Vendor',
        createdAt: clock(),
        updatedAt: clock(),
        billing: BillingKind.prepaid,
        currency: 'USD',
        amountMinor: 4999,
        startDate: const LedgerDate(2026, 1, 1),
        dueDate: const LedgerDate(2027, 1, 1),
      ),
      isNew: true,
    );
    await store.saveFx(const FxSettings(displayCurrency: 'USD'));
    await ledger.refresh();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> mount(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(MaterialApp(theme: appTheme(), home: child));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String id, String value) async {
    await tester.ensureVisible(key(id));
    await tester.pumpAndSettle();
    await tester.enterText(key(id), value);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'basic and transfer inputs update the same live valuation without writing',
    (tester) async {
      final before = (await store.exportLedgerBackup()).encode();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('估值'));
      expect(find.byWidgetPredicate((w) => w is AppSubTabs), findsOneWidget);
      expect(
        tester.getTopLeft(key('calc-reference')).dy,
        lessThan(tester.getTopLeft(key('calc-live-hero')).dy),
      );
      expect(key('calc-due'), findsOneWidget);
      expect(key('calc-start'), findsNothing);
      expect(key('calc-asof'), findsNothing);
      expect(key('quote-mode'), findsNothing);
      await tap(tester, key('calc-more-dates-toggle'));
      expect(key('calc-start'), findsOneWidget);
      expect(key('calc-asof'), findsOneWidget);
      await tap(tester, key('calc-more-dates-toggle'));
      expect(key('calc-start'), findsNothing);
      final calculator = tester.state(find.byType(LiveCalculatorBody));
      final amount = key('calc-live-amount');
      expect(amount, findsNothing);
      await enter(tester, 'calc-price', '20.01');
      expect(tester.widget<Text>(amount).data, r'$20.01');
      await tap(tester, key('calc-transfer-toggle'));
      await enter(tester, 'quote-offer', '25.00');
      await enter(tester, 'quote-fee', '1.01');
      final settlement = key('quote-settlement');
      Finder result(String text) =>
          find.descendant(of: settlement, matching: find.textContaining(text));
      expect(result(r'$26.01'), findsOneWidget);
      expect(result(r'$25.00'), findsNWidgets(2));
      expect(result(r'+$4.99'), findsOneWidget);
      await tap(tester, key('calc-transfer-toggle'));
      await enter(tester, 'calc-price', '30.01');
      expect(tester.widget<Text>(amount).data, r'$30.01');
      await tap(tester, key('calc-transfer-toggle'));
      expect(result('折价'), findsOneWidget);
      expect(result(r'$-5.01'), findsOneWidget);
      await enter(tester, 'quote-offer', '');
      expect(settlement, findsNothing);
      expect(tester.state(find.byType(LiveCalculatorBody)), same(calculator));
      expect((await store.exportLedgerBackup()).encode(), before);
    },
  );

  final zh = AppLocalizationsZh();
  for (final p in [AppPalette.light, AppPalette.dark]) {
    test(
      '${p.isDark ? 'dark' : 'light'} hero text meets AA on its actual backgrounds',
      () {
        void check(Color ink, Color bg) {
          expect(
            contrast(Color.alphaBlend(ink, bg), bg),
            greaterThanOrEqualTo(4.5),
            reason: '$ink on $bg',
          );
        }

        for (final bg in [p.heroBg, p.heroBgEnd]) {
          if (!p.isDark) expect(bg.computeLuminance(), greaterThan(.8));
          for (final ink in [
            p.heroFg,
            p.heroMuted,
            p.heroAccent,
            p.heroDanger,
          ]) {
            check(ink, bg);
          }
        }
        check(p.heroBadgeFg, p.heroBadgeBg);
        check(p.heroFg, p.heroSurface);
        check(p.heroMuted, p.heroSurface);
        check(p.heroDanger, p.heroSurface);
      },
    );
  }

  Future<void> openRates(WidgetTester tester) async {
    await mount(tester, FinancePage(controller: ledger));
    await tap(tester, key('finance-fx'));
    expect(find.byType(FxPage), findsOneWidget);
  }

  Future<void> scrollRates(WidgetTester tester, String id, double delta) async {
    await tester.scrollUntilVisible(
      key(id),
      delta,
      scrollable: find
          .descendant(
            of: find.byType(FxPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  String rateText(WidgetTester tester, String code) => tester
      .widget<FinanceFieldRow>(key('fx-${code.toLowerCase()}'))
      .controller
      .text;

  void expectSyncLocked(WidgetTester tester) {
    expect(ledger.fxSyncState, FxSyncState.syncing);
    for (final id in ['fx-usd', 'fx-eur']) {
      final field = find.descendant(
        of: key(id),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field).enabled, isFalse);
    }
    final date = find.descendant(
      of: key('fx-date'),
      matching: find.byType(AppFormRow),
    );
    expect(tester.widget<AppFormRow>(date).onTap, isNull);
    final save = find.ancestor(
      of: find.text(zh.save),
      matching: find.byType(AppNavButton),
    );
    expect(tester.widget<AppNavButton>(save).onPressed, isNull);
  }

  void expectSyncError(WidgetTester tester, String message) {
    expect(tester.widget<Text>(key('fx-sync-error')).data, message);
    expect(
      find.descendant(of: find.byType(SnackBar), matching: find.text(message)),
      findsWidgets,
    );
  }

  testWidgets(
    'dirty rate refresh needs consent, locks inputs, then resets the draft',
    (tester) async {
      await openRates(tester);
      await enter(tester, 'fx-usd', '6.88');
      await tap(tester, key('fx-refresh-now'));
      expect(find.text(zh.v2FxDiscardDraftConfirm), findsOneWidget);
      await tap(
        tester,
        find.descendant(
          of: find.byType(CupertinoActionSheet),
          matching: find.text(zh.financeCancel),
        ),
      );
      expect(source.calls, 0);
      expect(rateText(tester, 'USD'), '6.88');
      source.pending = Completer<FxFetchResult>();
      await tap(tester, key('fx-refresh-now'));
      await tester.tap(key('fx-refresh-confirm'));
      await tester.pump();
      await tester.pump();
      expect(source.calls, 1);
      expectSyncLocked(tester);
      source.pending!.complete(source.result(ledger.today));
      await tester.pumpAndSettle();
      expect(key('fx-rates-preview'), findsOneWidget);
      await scrollRates(tester, 'fx-manual-toggle', 200);
      await tap(tester, key('fx-manual-toggle'));
      expect(rateText(tester, 'USD'), '7');
      expect(rateText(tester, 'EUR'), '8');
      await tap(tester, find.text(zh.financeCancel));
      expect(find.byType(FxPage), findsNothing);
      expect(key('finance-fx').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'confirmed refresh failure keeps the unsaved draft and reports no cache',
    (tester) async {
      source.offline = true;
      await openRates(tester);
      await enter(tester, 'fx-usd', '6.88');
      await tap(tester, key('fx-refresh-now'));
      await tap(tester, key('fx-refresh-confirm'));
      expect(source.calls, 1);
      expectSyncError(tester, zh.v2FxRefreshFailedNoCache);
      expect(rateText(tester, 'USD'), '6.88');
      expect((await store.fxSettings()).ratesToCny, isEmpty);
    },
  );

  testWidgets(
    'opening during launch refresh synchronizes all fields before a single manual edit',
    (tester) async {
      await mount(tester, FinancePage(controller: ledger));
      source.pending = Completer<FxFetchResult>();
      final launch = ledger.startFxAutoUpdate();
      await tester.tap(key('finance-fx'));
      await tester.pump();
      await tester.pump();
      expectSyncLocked(tester);
      source.pending!.complete(source.result(ledger.today));
      await launch;
      await tester.pumpAndSettle();
      expect(
        tester.widget<AppSection>(key('fx-rates-preview')).children,
        hasLength(9),
      );
      await scrollRates(tester, 'fx-manual-toggle', 200);
      await tap(tester, key('fx-manual-toggle'));
      for (final entry in _publicRates.entries) {
        expect(rateText(tester, entry.key), entry.value, reason: entry.key);
      }
      await enter(tester, 'fx-usd', '6.88');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tap(tester, find.text(zh.save));
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      final saved = await store.fxSettings();
      expect(saved.ratesToCny, {..._publicRates, 'USD': '6.88'});
      expect(saved.rateDate, ledger.today.addDays(-1));
    },
  );

  testWidgets('an external update preserves a dirty manual rate', (
    tester,
  ) async {
    await openRates(tester);
    await enter(tester, 'fx-usd', '6.88');
    await ledger.startFxAutoUpdate();
    await tester.pumpAndSettle();
    expect(ledger.fx.ratesToCny, _publicRates);
    expect(rateText(tester, 'USD'), '6.88');
    await tap(tester, key('fx-refresh-now'));
    expect(find.text(zh.v2FxDiscardDraftConfirm), findsOneWidget);
    expect(source.calls, 1);
  });

  testWidgets(
    'saving a stale manual draft requires explicit overwrite consent',
    (tester) async {
      await openRates(tester);
      await enter(tester, 'fx-usd', '6.88');
      await ledger.startFxAutoUpdate();
      await tester.pumpAndSettle();
      expect(ledger.fx.ratesToCny, _publicRates);
      expect(rateText(tester, 'USD'), '6.88');
      await tap(tester, find.text(zh.save));
      expect(find.text(zh.v2FxSaveConflictConfirm), findsOneWidget);
      await tap(
        tester,
        find.descendant(
          of: find.byType(CupertinoActionSheet),
          matching: find.text(zh.financeCancel),
        ),
      );
      expect(rateText(tester, 'USD'), '6.88');
      expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      expect(ledger.fx.ratesToCny, _publicRates);
      final cached = await store.fxSettings();
      expect(cached.ratesToCny, _publicRates);
      expect(cached.rateDate, ledger.today.addDays(-1));
      expect((await store.preferences())['fx_rate_origin'], 'public');
      await tap(tester, find.text(zh.save));
      expect(find.text(zh.v2FxSaveConflictConfirm), findsOneWidget);
      await tap(tester, key('fx-save-conflict-confirm'));
      expect(find.byType(FxPage), findsNothing);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect(ledger.fx.ratesToCny, {'USD': '6.88'});
      final saved = await store.fxSettings();
      expect(saved.ratesToCny, {'USD': '6.88'});
      expect(saved.rateDate, ledger.today);
      expect(source.calls, 1);
    },
  );

  testWidgets('reopening after manual save shows no stale no-cache error', (
    tester,
  ) async {
    source.offline = true;
    await openRates(tester);
    await tap(tester, key('fx-refresh-now'));
    expectSyncError(tester, zh.v2FxRefreshFailedNoCache);
    expect(ledger.fxFailureKind, FxSyncFailureKind.networkNoCache);
    await enter(tester, 'fx-usd', '6.88');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tap(tester, find.text(zh.save));
    expect(find.byType(FxPage), findsNothing);
    expect(ledger.fxFailureKind, FxSyncFailureKind.none);
    await tap(tester, key('finance-fx'));
    expect(key('fx-sync-error'), findsNothing);
    expect(find.text(zh.v2FxRefreshFailedNoCache), findsNothing);
    expect(
      tester.widget<Text>(key('fx-sync-status')).data,
      zh.v2FxStatusLine(zh.v2FxSourceManual, ledger.today.toString()),
    );
    expect(rateText(tester, 'USD'), '6.88');
    expect(source.calls, 1);
  });

  for (final fails in [false, true]) {
    testWidgets(
      'a superseded request silently yields to newly saved rates (fails=$fails)',
      (tester) async {
        await openRates(tester);
        source.pending = Completer<FxFetchResult>();
        await tester.tap(key('fx-refresh-now'));
        await tester.pump();
        expect(ledger.fxSyncState, FxSyncState.syncing);
        await ledger.saveFx(
          FxSettings(usdToCny: '6.88', rateDate: ledger.today),
        );
        if (fails) {
          source.pending!.completeError(const FxFetchException('offline'));
        } else {
          source.pending!.complete(source.result(ledger.today));
        }
        await tester.pumpAndSettle();
        expect(ledger.fxSyncState, FxSyncState.ready);
        expect(ledger.fxFailureKind, FxSyncFailureKind.none);
        expect(ledger.fxLastError, isNull);
        expect(rateText(tester, 'USD'), '6.88');
        expect(find.byType(SnackBar), findsNothing);
        expect(key('fx-sync-error'), findsNothing);
      },
    );
  }

  testWidgets(
    'an invalid collapsed draft reopens for validation without writing',
    (tester) async {
      await openRates(tester);
      await enter(tester, 'fx-usd', '0');
      await tap(tester, key('fx-manual-toggle'));
      expect(key('fx-usd'), findsNothing);
      await tap(tester, find.text(zh.save));
      expect(rateText(tester, 'USD'), '0');
      expect(find.text(zh.financeRateError), findsOneWidget);
      expect((await store.fxSettings()).ratesToCny, isEmpty);
    },
  );

  testWidgets(
    'committed rates show a reload error and recover via the visible retry',
    (tester) async {
      final db = await openRawLedger('${directory.path}/ledger.db');
      await db.execute(
        '''CREATE TRIGGER corrupt_read AFTER INSERT ON app_preferences
      WHEN NEW.key='fx_source_host' BEGIN INSERT INTO fx_rates VALUES ('BAD', X'FF'); END''',
      );
      await openRates(tester);
      await tap(tester, key('fx-refresh-now'));
      expectSyncError(tester, zh.v2FxSavedReloadFailed);
      expect(ledger.refreshFailed, isTrue);
      await db.delete('fx_rates', where: "currency='BAD'");
      final notice = find.descendant(
        of: find.byType(FxPage),
        matching: find.byType(RefreshFailureNotice),
      );
      await tap(
        tester,
        find.descendant(of: notice, matching: find.text(zh.serverReload)),
      );
      expect(source.calls, 1);
      expect(ledger.refreshFailed, isFalse);
      expect(ledger.fx.ratesToCny, _publicRates);
      expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      expect(notice, findsNothing);
      expect(key('fx-sync-error'), findsNothing);
      expect(key('fx-rates-preview'), findsOneWidget);
    },
  );

  testWidgets(
    'public refresh persists every rate, previews it and leaves no dirty draft',
    (tester) async {
      await openRates(tester);
      await tap(tester, key('fx-refresh-now'));
      expect(source.calls, 1);
      expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      expect((await store.fxSettings()).ratesToCny, _publicRates);
      expect(
        tester.widget<Text>(key('fx-sync-status')).data,
        zh.v2FxStatusLine(zh.v2FxSourcePublic, '2025-12-31'),
      );
      final preview = tester.widget<AppSection>(key('fx-rates-preview'));
      expect(preview.children, hasLength(9));
      expect(
        {
          for (final row in preview.children.cast<AppKeyValueRow>())
            row.label: row.value,
        },
        {
          for (final entry in _publicRates.entries)
            '1 ${entry.key}': '¥${entry.value}',
        },
      );
      expect(key('fx-usd'), findsNothing);
      await tap(tester, find.text(zh.financeCancel));
      expect(find.byType(FxPage), findsNothing);
      expect(key('finance-fx').hitTestable(), findsOneWidget);
      await tap(tester, key('finance-fx'));
      await scrollRates(tester, 'fx-manual-toggle', 200);
      await tap(tester, key('fx-manual-toggle'));
      for (final code in ['USD', 'EUR']) {
        final field = find.descendant(
          of: key('fx-${code.toLowerCase()}'),
          matching: find.byType(EditableText),
        );
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(field).controller.text,
          _publicRates[code],
        );
      }
      expect(source.calls, 1);
    },
  );

  testWidgets(
    'failed public refresh shows an error without replacing cached rates',
    (tester) async {
      final cached = {..._publicRates, 'USD': '6.99'};
      await ledger.saveFx(
        FxSettings(ratesToCny: cached, rateDate: ledger.today),
      );
      source.offline = true;
      await openRates(tester);
      await tap(tester, key('fx-refresh-now'));
      expect(source.calls, 1);
      expectSyncError(tester, zh.v2FxRefreshFailed);
      expect(ledger.fxOrigin, FxRateOrigin.manual);
      expect(ledger.fx.ratesToCny, cached);
      final stored = await store.fxSettings();
      expect(stored.ratesToCny, cached);
      expect(stored.rateDate, ledger.today);
    },
  );

  testWidgets(
    'FX switches persist before save and currency changes preserve public provenance',
    (tester) async {
      await openRates(tester);
      await tap(tester, key('fx-refresh-now'));
      final synced = ledger.fxLastSyncedAt;
      await tap(tester, key('fx-display-mode'));
      await tap(tester, key('fx-mode-converted_only'));
      expect(ledger.currencyDisplayMode, CurrencyDisplayMode.convertedOnly);
      expect((await store.preferences())['fx_display_mode'], 'converted_only');
      await tap(tester, key('fx-auto-update'));
      expect(ledger.fxAutoUpdate, isFalse);
      expect((await store.preferences())['fx_auto_update'], 'false');
      await scrollRates(tester, 'fx-currency', -200);
      await tap(tester, key('fx-currency'));
      await tap(tester, key('fx-currency-CNY'));
      await tap(tester, find.text(zh.save));
      expect(find.byType(FxPage), findsNothing);
      final saved = await store.fxSettings();
      expect(saved.displayCurrency, 'CNY');
      expect(saved.ratesToCny, _publicRates);
      expect(ledger.fxOrigin, FxRateOrigin.publicAuto);
      expect(ledger.fxLastSyncedAt, synced);
      expect(ledger.fxSourceHost, 'rates.example');
      expect((await store.preferences())['fx_rate_origin'], 'public');
    },
  );

  List<String> captureClipboard(WidgetTester tester) {
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return clipboard;
  }

  for (final locale in ['zh', 'en']) {
    for (final origin in FxRateOrigin.values) {
      testWidgets(
        '$locale overview, clipboard and PNG share use ${origin.name} rates',
        (tester) async {
          final clipboard = captureClipboard(tester);
          final l10n = lookupAppLocalizations(Locale(locale));
          await ledger.saveFx(const FxSettings());
          final String expected;
          switch (origin) {
            case FxRateOrigin.none:
              expected = l10n.v2FxSourceNone;
            case FxRateOrigin.manual:
              await ledger.saveFx(
                FxSettings(usdToCny: '6.88', rateDate: ledger.today),
              );
              expected = l10n.v2FxOverviewSource(
                l10n.v2FxSourceManual,
                '2026-01-01',
              );
            case FxRateOrigin.publicAuto:
              expect(await ledger.refreshFxRates(), isTrue);
              expected = l10n.v2FxOverviewSource(
                l10n.v2FxSourcePublic,
                '2025-12-31',
              );
          }
          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(),
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: FinancePage(controller: ledger),
            ),
          );
          await tester.pumpAndSettle();
          final status = key('finance-fx-status');
          if (origin == FxRateOrigin.none) {
            expect(status, findsNothing);
            await tap(tester, key('finance-health-toggle'));
            expect(key('finance-fix-fx'), findsOneWidget);
          } else {
            expect(tester.widget<Text>(status).data, expected);
          }
          await tap(tester, find.text(l10n.v2LedgerTabValuation));
          await tap(tester, key('calc-reference'));
          await tap(tester, key('calc-reference-annual'));
          await tap(tester, key('calc-copy-result'));
          expect(clipboard.single.split('\n'), contains(expected));
          await tester.ensureVisible(key('calc-share-png'));
          await tester.pumpAndSettle();
          await tester.tap(key('calc-share-png'));
          await tester.pump();
          await tester.pump(kThemeAnimationDuration);
          final preview = tester.widget<CalculationPreview>(
            find.byType(CalculationPreview),
          );
          expect(preview.data.fxSource, expected);
          expect(preview.data.plainText, clipboard.single);
        },
      );
    }
    for (final withRate in [true, false]) {
      testWidgets(
        '$locale server prices in all display modes withRate=$withRate',
        (tester) async {
          await ledger.saveFx(
            withRate
                ? FxSettings(usdToCny: '7', rateDate: ledger.today)
                : const FxSettings(),
          );
          final l10n = lookupAppLocalizations(Locale(locale));
          final english = locale == 'en';
          final original = english ? '49.99 USD' : r'$49.99';
          final converted = english ? '349.93 CNY' : '¥349.93';
          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(),
              locale: Locale(locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: ListenableBuilder(
                  listenable: ledger,
                  builder: (_, _) => ServerRow(
                    record: ledger.records.single,
                    controller: ledger,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final mode in CurrencyDisplayMode.values) {
            await ledger.setCurrencyDisplayMode(mode);
            await tester.pumpAndSettle();
            final converts =
                withRate && mode != CurrencyDisplayMode.originalOnly;
            final showsBoth =
                withRate && mode == CurrencyDisplayMode.convertedWithOriginal;
            final primary = converts
                ? '${l10n.r25CostApprox} $converted'
                : original;
            expect(
              find.text(l10n.billingAnnualAmount(primary)),
              findsOneWidget,
              reason: mode.name,
            );
            expect(
              find.text(original),
              showsBoth ? findsOneWidget : findsNothing,
            );
            expect(find.textContaining('0.00'), findsNothing);
            if (english) expect(find.textContaining(r'$'), findsNothing);
            await tap(tester, find.text('Annual'));
            expect(find.byType(ServerDetail), findsOneWidget);
            final price = key('server-detail-price');
            await tester.scrollUntilVisible(
              price,
              180,
              scrollable: find.byType(Scrollable).first,
            );
            expect(
              tester.widget<Text>(price).data,
              converts ? '${l10n.r25CostApprox} ¥349.93' : r'$49.99',
            );
            final secondary = key('server-detail-price-original');
            if (showsBoth) {
              expect(tester.widget<Text>(secondary).data, r'$49.99 USD');
            } else {
              expect(secondary, findsNothing);
            }
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
          expect(ledger.records.single.amountMinor, 4999);
          expect(ledger.records.single.currency, 'USD');
        },
      );
    }
  }
  Future<void> visible(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
  }

  Future<void> shortenTerm() async {
    await store.saveServer(
      ServerRecord.fromMap({
        ...ledger.byId('annual')!.toMap(),
        'name': 'Short term',
        'cycle_months': 1,
        'amount_minor': 3100,
        'due_date': '2026-01-20',
      }),
      isNew: false,
    );
    await ledger.refresh();
  }

  testWidgets(
    'unchanged due date keeps a short reference period; real edit rebuilds the exported basis',
    (tester) async {
      await shortenTerm();
      final clipboard = captureClipboard(tester);
      await mount(
        tester,
        CalculatorPage(controller: ledger, server: ledger.byId('annual')),
      );
      final basis = find.text(zh.financeReferenceBasis('Short term'));
      await visible(tester, basis);
      await tap(tester, key('calc-due'));
      await tap(tester, key('date-sheet-done'));
      await visible(tester, basis);
      expect(tester.widget<Text>(key('calc-live-amount')).data, r'$31.00');
      await tap(tester, key('calc-copy-result'));
      expect(clipboard.single, contains(zh.financeKnownPeriodsBasis('no')));
      await pickDate(tester, key('calc-due'), DateTime(2026, 1, 21));
      expect(basis, findsNothing);
      await visible(tester, find.text(zh.financeIndependentRebuilt));
      expect(tester.widget<Text>(key('calc-live-amount')).data, r'$20.00');
      await tap(tester, key('calc-copy-result'));
      expect(clipboard, hasLength(2));
      expect(clipboard.last, contains(zh.financeIndependentBasis));
      expect(
        clipboard.last,
        isNot(contains(zh.financeKnownPeriodsBasis('no'))),
      );
    },
  );

  testWidgets(
    'reference selection uses fresh price, dates and periods from one refresh',
    (tester) async {
      await mount(tester, CalculatorPage(controller: ledger));
      await tap(tester, key('calc-reference'));
      expect(find.text('Annual'), findsOneWidget);
      await shortenTerm();
      await tester.pumpAndSettle();
      await tap(tester, key('calc-reference-annual'));
      await visible(tester, find.text(zh.financeReferenceBasis('Short term')));
      expect(
        find.descendant(of: key('calc-price'), matching: find.text('31.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: key('calc-due'), matching: find.text('2026-01-20')),
        findsOneWidget,
      );
      expect(key('calc-cycle-1'), findsOneWidget);
      expect(tester.widget<Text>(key('calc-live-amount')).data, r'$31.00');
    },
  );

  testWidgets(
    'archiving while reference picker is open leaves independent trial intact',
    (tester) async {
      await mount(tester, CalculatorPage(controller: ledger));
      await enter(tester, 'calc-price', '25.00');
      await tap(tester, key('calc-reference'));
      await store.archive(ledger.byId('annual')!);
      await ledger.refresh();
      await tester.pumpAndSettle();
      await tap(tester, key('calc-reference-annual'));
      expect(find.text(zh.serverRecordUnavailable), findsOneWidget);
      expect(
        find.descendant(of: key('calc-price'), matching: find.text('25.00')),
        findsOneWidget,
      );
      expect(tester.widget<Text>(key('calc-live-amount')).data, r'$25.00');
      expect(find.text(zh.financeReferenceBasis('Annual')), findsNothing);
    },
  );

  testWidgets(
    'dated reference with absent periods discloses missing history, not a date range error',
    (tester) async {
      // A partially loaded ledger may have a valid due date without a service period.
      ledger.periods = [];
      await mount(tester, CalculatorPage(controller: ledger));
      await tap(tester, key('calc-reference'));
      await tap(tester, key('calc-reference-annual'));
      await visible(tester, find.text(zh.financeMissingPeriodsError));
      expect(find.text(zh.financeDateRangeError), findsNothing);
      expect(key('calc-live-amount'), findsNothing);
    },
  );

  testWidgets(
    'currency changes clear monetary drafts, preserve percent and explicitly denominated fees',
    (tester) async {
      await store.saveFx(
        FxSettings(
          displayCurrency: 'USD',
          usdToCny: '7',
          rateDate: ledger.today,
        ),
      );
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('估值'));
      await enter(tester, 'calc-price', '20');
      final toggle = key('calc-transfer-toggle');
      Future<void> mode(String label) => tap(
        tester,
        find.descendant(of: key('quote-mode'), matching: find.text(label)),
      );
      Future<void> change(String currency) async {
        await tester.scrollUntilVisible(
          key('finance-currency-pill'),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tap(tester, key('finance-currency-pill'));
        await tap(tester, key('ledger-currency-$currency'));
      }

      Future<void> checkDraft(String field, String expected) async {
        final input = find.descendant(
          of: key(field),
          matching: find.byType(EditableText),
        );
        await visible(tester, input);
        expect(tester.widget<EditableText>(input).controller.text, expected);
      }

      Future<void> checkReset(String from, String to) async {
        await visible(
          tester,
          find.descendant(
            of: key('quote-currency-reset'),
            matching: find.text(zh.v2CalcQuoteCurrencyReset(from, to)),
          ),
        );
        expect(key('quote-settlement'), findsNothing);
      }

      await tap(tester, toggle);
      await enter(tester, 'quote-offer', '100');
      await enter(tester, 'quote-fee', '1');
      await mode(zh.r3FinanceQuoteModePremium);
      await enter(tester, 'quote-premium', '5');
      await mode(zh.r3FinanceQuoteModePercent);
      await enter(tester, 'quote-percent', '10');
      await visible(tester, find.text(r'$22.00').first);
      await tap(tester, toggle);
      await change('CNY');
      await tap(tester, toggle);
      await checkDraft('quote-percent', '10');
      await visible(tester, find.text('¥154.00').first);
      await visible(tester, find.text('¥161.00'));
      await checkDraft('quote-fee', '1');
      await visible(
        tester,
        find.descendant(
          of: key('quote-fee-currency'),
          matching: find.text('USD'),
        ),
      );
      await mode(zh.r3FinanceQuoteModePremium);
      await checkDraft('quote-premium', '');
      await checkReset('USD', 'CNY');
      await mode(zh.r3FinanceQuoteModeOffer);
      await checkDraft('quote-offer', '');
      await checkReset('USD', 'CNY');
      await enter(tester, 'quote-offer', '180');
      expect(key('quote-currency-reset'), findsNothing);
      await visible(tester, find.text('¥187.00'));
      await change('EUR');
      await checkDraft('quote-offer', '');
      await checkReset('CNY', 'EUR');
      await mode(zh.r3FinanceQuoteModePercent);
      await checkDraft('quote-percent', '10');
      await visible(
        tester,
        find.descendant(
          of: key('quote-error'),
          matching: find.text(zh.financeQuoteFxError),
        ),
      );
      expect(key('quote-settlement'), findsNothing);
      await checkDraft('quote-fee', '1');
      await visible(
        tester,
        find.descendant(
          of: key('quote-fee-currency'),
          matching: find.text('USD'),
        ),
      );
    },
  );

  testWidgets(
    'multi-cycle reference fills the exact total before explicit confirmation',
    (tester) async {
      await mount(
        tester,
        PaymentForm(controller: ledger, server: ledger.records.single),
      );
      expect(key('pay-confirm'), findsNothing);
      await tap(tester, key('pay-count'));
      await tap(tester, key('pay-count-3'));
      final amount = find.descendant(
        of: key('pay-amount'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(amount).controller.text, isEmpty);
      await tap(tester, key('pay-fill-reference'));
      expect(tester.widget<EditableText>(amount).controller.text, '149.97');
      expect(ledger.payments, isEmpty);
      expect(find.text('确认已付款 · 续至 2030-01-01'), findsOneWidget);
      await tap(tester, key('save-payment'));
      final payment = (await store.payments()).single;
      expect(payment.amount.minor, 14997);
      expect(payment.amount.currency, 'USD');
      expect(payment.cycleCount, 3);
      expect(payment.from, const LedgerDate(2027, 1, 1));
      expect(payment.until, const LedgerDate(2030, 1, 1));
      expect(ledger.byId('annual')!.dueDate, payment.until);
      expect(ledger.byId('annual')!.amountMinor, 4999);
    },
  );

  testWidgets(
    'ten currencies persist through FX editor and inline ledger switches',
    (tester) async {
      const rates = {
        'USD': '7.12345678',
        'EUR': '8',
        'HKD': '0.9',
        'GBP': '9',
        'JPY': '0.04912345',
        'CAD': '5.1',
        'AUD': '4.6',
        'SGD': '5.2',
        'TWD': '0.21',
      };
      expect(Money.currencies, unorderedEquals(['CNY', ...rates.keys]));
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, key('finance-fx'));
      await tap(tester, key('fx-currency'));
      await tap(tester, key('fx-currency-TWD'));
      expect(key('fx-jpy'), findsNothing);
      await tap(tester, key('fx-other-toggle'));
      for (final entry in rates.entries) {
        await enter(tester, 'fx-${entry.key.toLowerCase()}', entry.value);
      }
      await tap(tester, find.text('保存'));
      await tester.scrollUntilVisible(
        key('finance-currency-pill'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      final saved = await store.fxSettings();
      expect(saved.displayCurrency, 'TWD');
      expect(saved.ratesToCny, rates);
      expect(saved.rateDate, ledger.today);
      for (final code in Money.currencies) {
        expect(
          key('finance-currency-pill'),
          findsOneWidget,
          reason: 'switch to $code',
        );
        await tap(tester, key('finance-currency-pill'));
        await tap(tester, key('ledger-currency-$code'));
        final current = await store.fxSettings();
        expect(current.displayCurrency, code);
        expect(current.ratesToCny, rates);
        expect(current.rateDate, saved.rateDate);
        expect(ledger.fx.displayCurrency, code);
      }
      expect(ledger.records.single.amountMinor, 4999);
      expect(ledger.records.single.currency, 'USD');
    },
  );

  testWidgets(
    'partial-zero totals keep partial marker and visible coverage; calendar separates events and amounts',
    (tester) async {
      await store.saveFx(const FxSettings(displayCurrency: 'CNY'));
      await store.saveServer(
        ServerRecord(
          id: 'free-cny',
          name: 'Free CNY',
          vendor: 'Local',
          billing: BillingKind.prepaid,
          currency: 'CNY',
          amountMinor: 0,
          cycleMonths: 1,
          startDate: const LedgerDate(2026, 1, 1),
          dueDate: const LedgerDate(2026, 1, 20),
          createdAt: clock().toUtc(),
          updatedAt: clock().toUtc(),
        ),
        isNew: true,
      );
      await store.saveServer(
        ServerRecord(
          id: 'usd-due',
          name: 'USD Due',
          vendor: 'Remote',
          billing: BillingKind.prepaid,
          currency: 'USD',
          amountMinor: 1200,
          cycleMonths: 1,
          startDate: const LedgerDate(2026, 1, 1),
          dueDate: const LedgerDate(2026, 1, 25),
          createdAt: clock().toUtc(),
          updatedAt: clock().toUtc(),
        ),
        isNew: true,
      );
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      final strip = find.byType(AppMetricStrip);
      expect(tester.widget<AppMetricStrip>(strip).metrics, hasLength(2));
      expect(
        find.descendant(of: strip, matching: find.text('¥0.00*')),
        findsNWidgets(2),
      );
      final valueNote = find.descendant(
        of: key('finance-summary'),
        matching: find.textContaining('剩余价值 · 计入 1/3'),
      );
      expect(tester.widget<Text>(valueNote).data, contains('USD 61.99'));
      await tap(tester, find.text('日历'));
      await tester.ensureVisible(key('calendar-summary'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026 年 1 月'), findsWidgets);
      expect(find.textContaining('2 笔'), findsWidgets);
      expect(find.textContaining('USD 12.00'), findsWidgets);
    },
  );

  Future<void> addServer(
    String id,
    LedgerDate? due, {
    String currency = 'USD',
    String? group,
  }) async {
    await store.saveServer(
      ServerRecord(
        id: id,
        name: id,
        vendor: 'Vendor',
        groupId: group,
        createdAt: clock(),
        updatedAt: clock(),
        billing: BillingKind.prepaid,
        currency: currency,
        amountMinor: 1250,
        cycleMonths: 12,
        startDate: due?.addMonths(-12),
        dueDate: due,
      ),
      isNew: true,
    );
  }

  testWidgets(
    '320pt 2x embedded calendar switches months, filters days and exposes all gaps',
    (tester) async {
      tester.view.physicalSize = const Size(320, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const due = LedgerDate(2026, 1, 12);
      await addServer('expired', ledger.today.addDays(-1));
      await addServer('undated', null);
      await addServer('known', due);
      await addServer('missing', due, currency: 'EUR');
      await addServer('later', due.addDays(3));
      await ledger.refresh();
      await mount(
        tester,
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 844),
            textScaler: TextScaler.linear(2),
          ),
          child: FinancePage(controller: ledger),
        ),
      );
      await tap(tester, find.text('日历'));
      expect(key('ledger-renewal-calendar'), findsOneWidget);
      expect(key('calendar-month-strip'), findsOneWidget);
      expect(
        find.descendant(
          of: key('calendar-overdue-banner'),
          matching: find.text('1 台服务器待复核或已逾期'),
        ),
        findsOneWidget,
      );
      for (var i = 0; i < 6; i++) {
        await tap(tester, key('calendar-month-$i'));
        expect(key('renewal-day-${due.addMonths(i)}'), findsOneWidget);
      }
      await tap(tester, key('calendar-today'));
      final day = key('renewal-day-$due');
      expect(
        find.descendant(of: day, matching: find.text('×2')),
        findsOneWidget,
      );
      final card = key('calendar-summary');
      Future<void> check(String part) async {
        final text = find.descendant(
          of: card,
          matching: find.textContaining(part),
        );
        await tester.ensureVisible(text);
        await tester.pumpAndSettle();
        expect(
          tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse,
          reason: part,
        );
        expect(tester.getRect(text).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(text).right, lessThanOrEqualTo(320));
        expect(tester.takeException(), isNull);
      }

      await check(r'$25.00 USD');
      await check('计入 2/3 · 1 项缺汇率');
      await check('EUR 12.50');
      await check('未计入计费方式或日期未知的服务');
      await tap(tester, day);
      await check('2026-01-12 · 2 笔续费');
      await check(r'$12.50 USD');
      await check('计入 1/2 · 1 项缺汇率');
      await check('EUR 12.50');
      await check('未计入计费方式或日期未知的服务');
      await tester.scrollUntilVisible(
        key('calendar-event-missing-$due'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(key('calendar-event-known-$due'), findsOneWidget);
      expect(key('calendar-event-missing-$due'), findsOneWidget);
      expect(key('calendar-event-later-2026-01-15'), findsNothing);
      await tester.scrollUntilVisible(
        key('calendar-clear-day'),
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, key('calendar-clear-day'));
      await check(r'$25.00 USD');
      await tester.scrollUntilVisible(
        key('calendar-event-later-2026-01-15'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        key('calendar-event-later-2026-01-15').hitTestable(),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'quick payment records an account bill and limits server picks to the selected group',
    (tester) async {
      await store.saveGroup('Production');
      final group = (await store.groups()).single.id;
      await addServer('scoped', const LedgerDate(2026, 1, 20), group: group);
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('付款'));
      final record = key('finance-record-payment');
      await tap(tester, record);
      expect(key('pay-quick-annual'), findsOneWidget);
      await tap(tester, key('pay-quick-account'));
      await enter(tester, 'pay-account', 'Cloud bill');
      await enter(tester, 'pay-amount', '7.50');
      await tap(tester, key('save-payment'));
      expect(ledger.payments.single.isAccount, isTrue);
      expect(ledger.payments.single.amount.minor, 750);
      expect(find.text('Cloud bill'), findsOneWidget);
      await tester.drag(find.byType(SnackBar), const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await tap(tester, key('finance-group-pill'));
      await tap(tester, key('finance-group-$group'));
      expect(find.text('Cloud bill'), findsNothing);
      await tap(tester, record);
      expect(key('pay-quick-account'), findsNothing);
      expect(key('pay-quick-annual'), findsNothing);
      await tap(tester, key('pay-quick-scoped'));
      final form = tester.widget<PaymentForm>(find.byType(PaymentForm));
      expect(form.groupId, group);
      expect(form.server!.id, 'scoped');
      await tap(tester, key('save-payment'));
      expect(
        ledger.payments.where((p) => p.serverId == 'scoped'),
        hasLength(1),
      );
      expect(
        find.descendant(
          of: key('metric-paid'),
          matching: find.text(r'$12.50 USD'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'quick payment rechecks group membership after the picker opens',
    (tester) async {
      await store.saveGroup('Production');
      final group = (await store.groups()).single.id;
      await addServer('moving', const LedgerDate(2026, 1, 20), group: group);
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('付款'));
      await tap(tester, key('finance-group-pill'));
      await tap(tester, key('finance-group-$group'));
      await tap(tester, key('finance-record-payment'));
      final moving = ledger.byId('moving')!;
      await store.saveServer(
        ServerRecord.fromMap({...moving.toMap(), 'group_id': null}),
        isNew: false,
      );
      await ledger.refresh();
      await tester.pumpAndSettle();
      expect(ledger.byId('moving')!.groupId, isNull);
      await tap(tester, key('pay-quick-moving'));
      expect(find.text('记录暂不可用，请返回重试'), findsOneWidget);
      expect(find.byType(PaymentForm), findsNothing);
      expect(await store.payments(), isEmpty);
    },
  );

  testWidgets(
    'calendar marks known portion and unknown eligibility even when month has events',
    (tester) async {
      await store.saveFx(const FxSettings(displayCurrency: 'CNY'));
      await store.saveServer(
        ServerRecord(
          id: 'known-jan',
          name: 'Known Jan',
          vendor: 'Local',
          billing: BillingKind.prepaid,
          currency: 'CNY',
          amountMinor: 10000,
          cycleMonths: 1,
          startDate: const LedgerDate(2026, 1, 1),
          dueDate: const LedgerDate(2026, 1, 20),
          createdAt: clock().toUtc(),
          updatedAt: clock().toUtc(),
        ),
        isNew: true,
      );
      await store.saveServer(
        ServerRecord(
          id: 'undated-prepaid',
          name: 'Undated Prepaid',
          vendor: 'Local',
          billing: BillingKind.prepaid,
          currency: 'CNY',
          amountMinor: 5000,
          cycleMonths: 1,
          createdAt: clock().toUtc(),
          updatedAt: clock().toUtc(),
        ),
        isNew: true,
      );
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('日历'));
      expect(find.textContaining('已知部分'), findsWidgets);
      expect(find.textContaining('未计入计费方式或日期未知的服务'), findsWidgets);
    },
  );

  for (final (width, scale) in [(390.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
      'voided payment has a readable status and stays out of totals at $width/$scale',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await store.recordAccountPayment(
          id: 'valid',
          accountLabel: 'Valid',
          amount: const Money('USD', 500),
          paidDate: ledger.today,
        );
        final voided = await store.recordAccountPayment(
          id: 'removed',
          accountLabel: 'Removed',
          amount: const Money('USD', 2800),
          paidDate: ledger.today,
        );
        await store.deletePayment(original: voided);
        await ledger.refresh();
        await mount(
          tester,
          MediaQuery(
            data: MediaQueryData(
              size: Size(width, 844),
              textScaler: TextScaler.linear(scale),
            ),
            child: FinancePage(controller: ledger),
          ),
        );
        await tap(tester, find.text('付款'));
        final row = key('ledger-payment-removed');
        expect(row, findsNothing);
        await tap(tester, find.text(zh.v2PayShowVoided));
        final pill = find.descendant(
          of: row,
          matching: find.byType(StatusPill),
        );
        final status = find.descendant(
          of: pill,
          matching: find.text(zh.uiFinanceVoidedPill),
        );
        await visible(tester, status);
        expect(
          tester.renderObject<RenderParagraph>(status).didExceedMaxLines,
          isFalse,
        );
        expect(
          tester.getSemantics(status).label,
          contains(zh.uiFinanceVoidedPill),
        );
        expect(
          find.descendant(
            of: key('ledger-payment-valid'),
            matching: find.byType(StatusPill),
          ),
          findsNothing,
        );
        await visible(
          tester,
          find.descendant(
            of: key('metric-paid'),
            matching: find.text(r'$5.00 USD'),
          ),
        );
        expect(
          find.text(zh.v2PayPeriodSummary(zh.r3FinancePeriodMonth, 1)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'payments tab excludes future-dated entries and propagates showVoided to PaymentListPage',
    (tester) async {
      await store.recordAccountPayment(
        id: 'today-pay',
        accountLabel: 'Today Pay',
        amount: const Money('CNY', 1000),
        paidDate: const LedgerDate(2026, 1, 1),
      );
      await store.recordAccountPayment(
        id: 'old-pay',
        accountLabel: 'Old Pay',
        amount: const Money('USD', 2500),
        paidDate: const LedgerDate(2025, 11, 15),
      );
      final voided = await store.recordAccountPayment(
        id: 'voided-pay',
        accountLabel: 'Voided Pay',
        amount: const Money('CNY', 2000),
        paidDate: const LedgerDate(2025, 12, 28),
      );
      await store.deletePayment(original: voided);
      // Record a payment at a later date then roll clock back to test window boundary.
      now = DateTime(2026, 2, 1, 12);
      await store.recordAccountPayment(
        id: 'future-pay',
        accountLabel: 'Future Pay',
        amount: const Money('CNY', 3000),
        paidDate: const LedgerDate(2026, 1, 15),
      );
      now = DateTime(2026, 1, 1, 12);
      await ledger.refresh();
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, find.text('付款').first);
      expect(find.text('Today Pay'), findsOneWidget);
      expect(find.text('Future Pay'), findsNothing);
      expect(find.text('Voided Pay'), findsNothing);
      Finder paid(String text) => find.descendant(
        of: key('finance-payments-summary'),
        matching: find.textContaining(text),
      );
      expect(paid('近 30 天实付 · 1 笔'), findsOneWidget);
      expect(paid('CNY 10.00'), findsOneWidget);
      expect(paid('计入 0/1'), findsOneWidget);
      expect(find.text('Old Pay'), findsNothing);
      for (final period in ['近 90 天', '全部时间']) {
        await tap(tester, find.text(period));
        expect(paid('$period实付 · 2 笔 · 已知部分'), findsOneWidget);
        expect(paid(r'$25.00 USD'), findsOneWidget);
        expect(paid('计入 1/2 · 1 项缺汇率'), findsOneWidget);
        expect(paid('CNY 10.00'), findsOneWidget);
        expect(find.text('Old Pay'), findsOneWidget);
        expect(find.text('Future Pay'), findsNothing);
      }
      await tap(tester, find.text('近 30 天'));
      await tap(tester, find.text('显示已撤销'));
      expect(paid('近 30 天实付 · 1 笔'), findsOneWidget);
      expect(find.text('Voided Pay'), findsOneWidget);
      await tap(tester, find.text('查看全部'));
      expect(find.byType(PaymentListPage), findsOneWidget);
      expect(
        tester
            .widget<PaymentListPage>(find.byType(PaymentListPage))
            .initialShowVoided,
        isTrue,
      );
      expect(find.text('Voided Pay'), findsOneWidget);
      expect(find.text('Future Pay'), findsNothing);
      // Even selecting All period excludes future-dated entries consistently.
      await tap(tester, key('payment-period'));
      await tap(tester, key('payment-period-all'));
      expect(find.text('Today Pay'), findsOneWidget);
      expect(find.text('Future Pay'), findsNothing);
    },
  );

  testWidgets(
    'valuation draft persists across ledger sub-tabs and monthly KPI jumps to overview',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await store.saveServer(
        ServerRecord(
          id: 's1',
          name: 'Tokyo Node',
          vendor: 'Vendor',
          createdAt: clock(),
          updatedAt: clock(),
          billing: BillingKind.prepaid,
          currency: 'CNY',
          amountMinor: 12000,
          cycleMonths: 12,
          startDate: ledger.today,
          dueDate: ledger.today.addMonths(12),
        ),
        isNew: true,
      );
      await ledger.refresh();
      await mount(tester, HomeShell(controller: ledger));
      final l10n = AppLocalizationsZh();
      Finder tabBarItem(String label) => find.descendant(
        of: find.byType(AppTabBar),
        matching: find.text(label),
      );

      // Open Ledger -> Valuation and enter a custom valuation + transfer draft.
      await tap(tester, tabBarItem(l10n.v2TabLedger));
      await tap(tester, find.text(l10n.v2LedgerTabValuation));
      await enter(tester, 'calc-price', '240');
      await tap(tester, key('calc-transfer-toggle'));
      await enter(tester, 'quote-offer', '200');
      expect(find.byKey(const ValueKey('calc-live-amount')), findsOneWidget);

      // Switching to Calendar and Payments must not discard the Valuation draft.
      await tap(tester, find.text(l10n.v2LedgerTabCalendar));
      await tap(tester, find.text(l10n.v2LedgerTabPayments));
      await tap(tester, find.text(l10n.v2LedgerTabValuation));
      await tester.ensureVisible(key('calc-price'));
      expect(
        tester.widget<TextField>(key('calc-price')).controller?.text,
        '240',
      );
      await tester.ensureVisible(key('quote-offer'));
      expect(
        tester.widget<TextField>(key('quote-offer')).controller?.text,
        '200',
      );

      // Return to Servers tab and tap the monthly-cost KPI -> lands on Overview!
      await tap(tester, tabBarItem(l10n.servers));
      await tap(tester, find.text(l10n.r20ServersMonthlyCost));
      expect(find.byKey(const ValueKey('finance-summary')), findsOneWidget);

      // Returning to Valuation still keeps the previously entered draft.
      await tap(tester, find.text(l10n.v2LedgerTabValuation));
      await tester.ensureVisible(key('calc-price'));
      expect(
        tester.widget<TextField>(key('calc-price')).controller?.text,
        '240',
      );
    },
  );

  test('fxFailureMessage distinguishes stale mirror and local save failures', () {
    final zh = lookupAppLocalizations(const Locale('zh'));
    final en = lookupAppLocalizations(const Locale('en'));
    expect(fxFailureMessage(zh, FxSyncFailureKind.staleMirror), zh.v2FxStaleMirror);
    expect(fxFailureMessage(en, FxSyncFailureKind.staleMirror), en.v2FxStaleMirror);
    expect(fxFailureMessage(zh, FxSyncFailureKind.saveFailed), zh.v2FxSaveFailed);
    expect(fxFailureMessage(en, FxSyncFailureKind.saveFailed), en.v2FxSaveFailed);
  });

  testWidgets(
    'calculator handles 1200-period, >1200-period, and low-year boundaries without throwing in build',
    (tester) async {
      final zh = lookupAppLocalizations(const Locale('zh'));
      final draft = ValuationDraft(ledger);
      addTearDown(draft.dispose);
      draft.price.text = '10';
      draft.setCycle(1);

      // Exactly 1,200 monthly periods (2026-01-01 to 2126-01-01): valid.
      draft.setAsOfDate('2026-01-01');
      draft.setDueDate('2126-01-01');
      final atLimit = draft.evaluateValuation();
      expect(atLimit.live, isNotNull);
      expect(atLimit.problem, isNull);

      await mount(
        tester,
        Scaffold(
          body: SingleChildScrollView(
            child: LiveCalculatorBody(controller: ledger, draft: draft),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('calc-live-amount')), findsOneWidget);

      // 1,201 monthly periods (36,525 days <= 36,600): surfaces domain problem
      // without crashing build().
      draft.setDueDate('2126-01-02');
      final overLimit = draft.evaluateValuation();
      expect(overLimit.live, isNull);
      expect(overLimit.problem!(zh), zh.financeTrialRangeError);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(zh.financeTrialRangeError), findsOneWidget);

      // Year-1 lower bound where subtracting one period falls below year 1:
      // surfaces financePeriodRangeError cleanly without crashing build().
      draft.setAsOfDate('0001-01-02');
      draft.setDueDate('0001-01-10');
      final underMinYear = draft.evaluateValuation();
      expect(underMinYear.live, isNull);
      expect(underMinYear.problem!(zh), zh.financePeriodRangeError);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text(zh.financePeriodRangeError), findsOneWidget);
    },
  );
}
