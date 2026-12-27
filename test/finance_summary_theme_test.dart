import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/app.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/finance/finance_snapshot.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_cards.dart';
import 'package:vps_tell_you/finance/finance_detail_pages.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_widgets.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/reminder_platform.dart';

double _contrast(Color first, Color second) {
  double luminance(Color color) {
    double linear(double channel) => channel <= .04045
        ? channel / 12.92
        : math.pow((channel + .055) / 1.055, 2.4).toDouble();
    return .2126 * linear(color.r) +
        .7152 * linear(color.g) +
        .0722 * linear(color.b);
  }

  final a = luminance(first), b = luminance(second);
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

void main() {
  late DateTime now;
  final summary = find.byKey(const ValueKey('finance-summary'));
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  var fontsLoaded = false;

  setUp(() async {
    now = DateTime(2026, 10, 7, 12);
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('finance-summary-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.db',
      clock: () => now,
    );
    ledger = LedgerController(
      store,
      clock: () => now,
      reminderPlatform: FakeReminderPlatform()..supported = false,
    );
    await ledger.refresh();
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> seed() async {
    for (final item in [
      ('cny', 'CNY', 120000, BillingKind.prepaid),
      ('eur', 'EUR', 2400, BillingKind.prepaid),
      ('metered', 'CNY', 2800, BillingKind.metered),
      ('unknown', 'CNY', null, BillingKind.unknown),
    ]) {
      await store.saveServer(
        ServerRecord(
          id: item.$1,
          name: 'Synthetic ${item.$1}',
          vendor: 'Synthetic provider',
          host: '192.0.2.10',
          billing: item.$4,
          currency: item.$2,
          amountMinor: item.$3,
          cycleMonths: 12,
          startDate: const LedgerDate(2026, 1, 1),
          dueDate: const LedgerDate(2027, 1, 1),
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
    }
    await ledger.refresh();
  }

  Future<void> addPrepaid({
    required String id,
    required String currency,
    required int amount,
    required LedgerDate? due,
    String? groupId,
  }) => store.saveServer(
    ServerRecord(
      id: id,
      name: 'Synthetic $id',
      vendor: 'Synthetic provider',
      billing: BillingKind.prepaid,
      currency: currency,
      amountMinor: amount,
      cycleMonths: 12,
      startDate: due?.addMonths(-12),
      dueDate: due,
      groupId: groupId,
      createdAt: now,
      updatedAt: now,
    ),
    isNew: true,
  );

  Future<void> mount(
    WidgetTester tester, {
    required String language,
    required Brightness brightness,
    double width = 390,
    double scale = 1,
    bool inheritRealFont = false,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (!fontsLoaded) {
      await tester.runAsync(() async {
        final font = FontLoader('Finance summary review');
        font.addFont(
          File(
            Platform.environment['VPS_I18N_FONT'] ??
                'assets/fonts/DejaVuSansMono.ttf',
          ).readAsBytes().then(ByteData.sublistView),
        );
        await font.load();
        if (Platform.environment['FLUTTER_BOOTSTRAP_ROOT'] case final sdk?) {
          final icons = FontLoader('MaterialIcons');
          icons.addFont(
            File(
              '$sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes().then(ByteData.sublistView),
          );
          await icons.load();
        }
        fontsLoaded = true;
      });
    }
    final base = appTheme(brightness: brightness);
    await tester.pumpWidget(
      MaterialApp(
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'Finance summary review'),
        ),
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('finance-summary-evidence'),
            child: inheritRealFont
                ? DefaultTextStyle.merge(
                    style: const TextStyle(
                      fontFamily: 'Finance summary review',
                    ),
                    child: child!,
                  )
                : child,
          ),
        ),
        home: HomeShell(controller: ledger),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tab-1')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await tester.pump();
    }
    await tester.scrollUntilVisible(
      target,
      180,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 50,
    );
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    final output = Platform.environment['VPS_FINANCE_SUMMARY_EVIDENCE_DIR'];
    if (output == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('finance-summary-evidence')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$output/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  Finder keyed(String key) => find.byKey(ValueKey(key));
  Finder metric(String label) =>
      find.descendant(of: summary, matching: find.text(label));
  Finder shortcut(String label) => find
      .ancestor(
        of: find.descendant(
          of: find.byType(AppMetricStrip),
          matching: find.textContaining(label),
        ),
        matching: find.byType(InkWell),
      )
      .first;
  Finder note(String label, String coverage) => find.descendant(
    of: summary,
    matching: find.textContaining('$label · $coverage'),
  );
  Finder slice(String name) => find.ancestor(
    of: find.textContaining(name),
    matching: find.byType(AppRow),
  );
  Future<void> press(WidgetTester tester, Finder target) async {
    await reveal(tester, target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> revealRate(WidgetTester tester, String id) async {
    final field = keyed(id);
    await tester.scrollUntilVisible(
      field,
      180,
      scrollable: find
          .descendant(
            of: find.byType(FxPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(keyed('app-nav-back').hitTestable());
    await tester.pumpAndSettle();
  }

  void checkColors(WidgetTester tester, Brightness brightness) {
    final palette = AppPalette.of(brightness);
    expect(tester.widget(summary), isA<AppHeroCard>());
    final card = tester
        .widgetList<Container>(
          find.descendant(of: summary, matching: find.byType(Container)),
        )
        .map((w) => w.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.gradient != null);
    expect(card.gradient!.colors, [palette.heroBg, palette.heroBgEnd]);
    expect(
      tester.widget<Text>(keyed('metric-monthly')).style!.color,
      palette.heroFg,
    );
    for (final text in tester.widgetList<Text>(
      find.descendant(of: summary, matching: find.byType(Text)),
    )) {
      for (final bg in card.gradient!.colors) {
        expect(
          _contrast(Color.alphaBlend(text.style!.color!, bg), bg),
          greaterThanOrEqualTo(4.5),
          reason: text.data,
        );
      }
    }
  }

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final size in [(390.0, 1.0), (320.0, 2.0)]) {
        testWidgets(
          '$language ${brightness.name} summary is legible at ${size.$1}px/${size.$2}x',
          (tester) async {
            await seed();
            final before = (await store.exportLedgerBackup()).encode();
            await mount(
              tester,
              language: language,
              brightness: brightness,
              width: size.$1,
              scale: size.$2,
            );
            final prefix = '$language-${brightness.name}-${size.$1.toInt()}';
            if (size.$2 == 1) await capture(tester, '$prefix-overview');
            final monthly = find.byKey(const ValueKey('metric-monthly'));
            await reveal(tester, monthly);
            checkColors(tester, brightness);
            final scope = FinanceScope.of(ledger, null);
            final total = scope.monthly;
            expect(total.formatted, '¥128.00');
            expect(
              (total.covered, total.total, total.missingFx, total.unknown),
              (2, 4, 1, 1),
            );
            final remaining = scope.value;
            expect(metric('${remaining.formatted}*'), findsOneWidget);
            expect(
              (
                remaining.covered,
                remaining.unknown,
                remaining.notApplicable,
                remaining.missingFx,
              ),
              (1, 1, 1, 1),
            );
            final l10n = AppLocalizations.of(tester.element(summary));
            expect(find.text(l10n.r22CostIncluded(2, 4)), findsOneWidget);
            final valueRow = shortcut(l10n.uiFinanceTileRemaining);
            await reveal(tester, valueRow);
            expect(
              find.descendant(
                of: valueRow,
                matching: find.text('${remaining.formatted}*'),
              ),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: valueRow,
                matching: find.textContaining(l10n.r21FinanceKnownPart),
              ),
              findsOneWidget,
            );
            final disclosure = note(
              l10n.uiFinanceTileRemaining,
              l10n.financeCoverage(1, 4, 1),
            );
            await reveal(tester, disclosure);
            expect(
              tester.widget<Text>(disclosure).data,
              contains(
                l10n.financeOriginalSubtotals(originalSubtotals(remaining)),
              ),
            );
            expect(
              tester
                  .renderObject<RenderParagraph>(disclosure)
                  .didExceedMaxLines,
              isFalse,
            );
            for (final (target, kind) in [
              (monthly, FinanceMetric.monthly),
              (valueRow, FinanceMetric.value),
            ]) {
              await press(tester, target);
              expect(
                tester
                    .widget<FinanceDetailPage>(find.byType(FinanceDetailPage))
                    .metric,
                kind,
              );
              await capture(tester, '$prefix-${kind.name}');
              await back(tester);
            }

            expect((await store.exportLedgerBackup()).encode(), before);
          },
        );
      }
    }
  }

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets('$language ${brightness.name} complete summary and upcoming '
          'renewals use live amounts', (tester) async {
        for (final item in [
          ('first', 12000, const LedgerDate(2026, 10, 12)),
          ('second', 24000, const LedgerDate(2026, 10, 19)),
          ('third', 36000, const LedgerDate(2026, 10, 28)),
        ]) {
          await addPrepaid(
            id: item.$1,
            currency: 'CNY',
            amount: item.$2,
            due: item.$3,
          );
        }
        await ledger.refresh();
        await mount(tester, language: language, brightness: brightness);
        final monthly = find.byKey(const ValueKey('metric-monthly'));
        expect(tester.widget<Text>(monthly).data, '¥60.00');
        expect(FinanceScope.of(ledger, null).monthly.covered, 3);
        expect(keyed('finance-health-toggle'), findsNothing);
        await press(
          tester,
          find.text(
            AppLocalizations.of(tester.element(summary)).v2LedgerTabCalendar,
          ),
        );
        for (final id in ['first', 'second', 'third']) {
          final row = find.byKey(ValueKey('finance-renewal-$id'));
          await reveal(tester, row);
          expect(row.hitTestable(), findsOneWidget);
          final date = tester.widget<AppDateBlock>(
            find.descendant(of: row, matching: find.byType(AppDateBlock)),
          );
          expect(date.color, AppPalette.of(brightness).amber);
        }
        await capture(tester, '$language-${brightness.name}-complete');
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('$language partial summary exposes coverage and opens the '
        'incomplete-data detail', (tester) async {
      await seed();
      final before = (await store.exportLedgerBackup()).encode();
      await mount(tester, language: language, brightness: Brightness.light);
      final l10n = AppLocalizations.of(tester.element(summary));
      final monthly = find.byKey(const ValueKey('metric-monthly'));
      expect(find.text(l10n.r22CostIncluded(2, 4)), findsOneWidget);
      expect(metric(l10n.r22CostMetered), findsOneWidget);
      expect(
        metric(l10n.financeOriginalSubtotals('CNY 128.00 · EUR 2.00')),
        findsOneWidget,
      );
      expect(tester.widget<Text>(monthly).data, '¥128.00');
      await press(tester, monthly);
      expect(
        find.text(l10n.financeOriginalSubtotals('CNY 128.00 · EUR 2.00')),
        findsOneWidget,
      );
      await back(tester);
      final banner = keyed('finance-fix-data');
      expect(banner, findsNothing);
      await press(tester, keyed('finance-health-toggle'));
      expect(keyed('finance-fix-fx'), findsOneWidget);
      await reveal(tester, banner);
      await tester.tap(banner);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FinanceDetailPage>(find.byType(FinanceDetailPage)).metric,
        FinanceMetric.incomplete,
      );
      expect(find.text('Synthetic unknown'), findsOneWidget);
      expect(find.text('Synthetic eur'), findsNothing);
      expect((await store.exportLedgerBackup()).encode(), before);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'three monthly actions open separate destinations with no writes',
    (tester) async {
      await seed();
      for (final days in [-1, 0]) {
        await addPrepaid(
          id: 'due$days',
          currency: 'CNY',
          amount: 12000,
          due: ledger.today.addDays(days),
        );
      }
      await ledger.refresh();
      final before = (await store.exportLedgerBackup()).encode();
      await mount(tester, language: 'zh', brightness: Brightness.light);
      final l10n = AppLocalizations.of(tester.element(summary));
      expect(find.text(l10n.v2LedgerHealthIssues(3)), findsOneWidget);
      await press(tester, keyed('finance-health-toggle'));
      for (final (key, count) in [
        ('finance-fix-data', 1),
        ('finance-fix-review', 2),
        ('finance-fix-fx', 1),
      ]) {
        final target = find.byKey(ValueKey(key));
        await reveal(tester, target);
        expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
        if (key != 'finance-fix-fx') {
          expect(
            find.descendant(
              of: target,
              matching: find.text(l10n.r22CostServers(count)),
            ),
            findsOneWidget,
          );
        }
        await tester.tap(target);
        await tester.pumpAndSettle();
        if (key == 'finance-fix-fx') {
          expect(find.byType(FxPage), findsOneWidget);
          expect(find.byType(FinanceDetailPage), findsNothing);
          await tester.tap(find.text(l10n.financeCancel));
        } else {
          final review = key == 'finance-fix-review';
          expect(
            find.text('Synthetic due-1'),
            review ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Synthetic due0'),
            review ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('Synthetic unknown'),
            review ? findsNothing : findsOneWidget,
          );
          expect(find.text('Synthetic eur'), findsNothing);
          await tester.tap(
            find.byKey(const ValueKey('app-nav-back')).hitTestable(),
          );
        }
        await tester.pumpAndSettle();
      }
      expect((await store.exportLedgerBackup()).encode(), before);
    },
  );

  testWidgets(
    'a second renewal in 30 days keeps its date and the actual one-cycle term on all three routes',
    (tester) async {
      now = DateTime(2027, 2, 1, 12);
      await store.saveServer(
        ServerRecord(
          id: 'monthly',
          name: 'Monthly',
          vendor: '',
          billing: BillingKind.prepaid,
          amountMinor: 1234,
          currency: 'CNY',
          cycleMonths: 1,
          startDate: const LedgerDate(2027, 1, 1),
          dueDate: const LedgerDate(2027, 2, 1),
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
      await ledger.refresh();
      final before = (await store.exportLedgerBackup()).encode();
      await mount(tester, language: 'zh', brightness: Brightness.light);
      final l10n = AppLocalizations.of(tester.element(summary));
      expect(metric('¥24.68'), findsOneWidget);
      expect(FinanceScope.of(ledger, null).renewals.total, 2);
      expect(find.text(l10n.r22CostNoMonthly), findsOneWidget);
      await press(tester, find.text(l10n.v2LedgerTabCalendar));
      expect(find.text(l10n.financeForecastMonth(2027, 2, 1)), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(l10n.serverDueToday).first).style!.color,
        AppPalette.light.amber,
      );
      await press(tester, keyed('calendar-month-1'));
      expect(find.text(l10n.financeForecastMonth(2027, 3, 1)), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(l10n.r22CostProjected)).style!.color,
        AppPalette.light.text2,
      );
      Future<void> tap(String key) async {
        final target = find.byKey(ValueKey(key));
        await reveal(tester, target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> checkProjection(String key) async {
        expect(find.text(l10n.r22CostProjected), findsOneWidget);
        await tap(key);
        expect(find.text(l10n.r22CostSelected('2027-03-01')), findsOneWidget);
        expect(
          find.text(l10n.r22CostActual('2027-02-01', '2027-03-01')),
          findsOneWidget,
        );
        expect(find.byType(ServerDetail), findsNothing);
        await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
        await tester.pumpAndSettle();
      }

      await checkProjection('finance-renewal-monthly-2027-03-01');
      await press(tester, find.text(l10n.v2LedgerTabOverview));
      await press(tester, metric(l10n.uiServersDueSoon));
      expect(find.byType(RenewalsPage), findsOneWidget);
      expect(
        find.text(l10n.financeTotalAmount('no', '¥24.68', 'CNY')),
        findsOneWidget,
      );
      await checkProjection('renewal-monthly-2027-03-01');
      await tester.tap(
        find.byKey(const ValueKey('app-nav-back')).hitTestable(),
      );
      await tester.pumpAndSettle();
      await press(tester, find.text(l10n.v2LedgerTabCalendar));
      await tap('renewal-day-2027-03-01');
      expect(
        find.descendant(
          of: find.byType(FinanceTotalView),
          matching: find.text(l10n.financeTotalAmount('no', '¥12.34', 'CNY')),
        ),
        findsOneWidget,
      );
      await reveal(tester, keyed('calendar-event-monthly-2027-03-01'));
      await checkProjection('calendar-event-monthly-2027-03-01');
      expect((await store.exportLedgerBackup()).encode(), before);
    },
  );

  for (final language in ['zh', 'en']) {
    testWidgets('$language renewal total and event count open all events', (
      tester,
    ) async {
      await store.saveFx(FxSettings(usdToCny: '7', rateDate: ledger.today));
      for (final days in [6, 7, 12]) {
        await addPrepaid(
          id: 'due-$days',
          currency: days == 6 ? 'USD' : 'CNY',
          amount: 1200,
          due: ledger.today.addDays(days),
        );
      }
      await ledger.refresh();
      await mount(tester, language: language, brightness: Brightness.light);
      final l10n = AppLocalizations.of(tester.element(summary));
      expect(find.text(l10n.financeAllGroups), findsWidgets);
      expect(ledger.fx.rateDate, ledger.today);
      expect(
        metric(
          l10n.v2FxOverviewSource(
            l10n.v2FxSourceManual,
            ledger.today.toString(),
          ),
        ),
        findsOneWidget,
      );

      final title = metric(l10n.uiServersDueSoon);
      expect(metric('${l10n.r25CostApprox} ¥108.00'), findsOneWidget);
      expect(
        tester.widget<Text>(keyed('metric-monthly')).data,
        '${l10n.r25CostApprox} ¥9.00',
      );
      await press(tester, title);
      expect(find.byType(RenewalsPage), findsOneWidget);
      expect(
        find.text(l10n.financeTotalAmount('yes', '¥108.00', 'CNY')),
        findsOneWidget,
      );
      await back(tester);
      await press(tester, find.text(l10n.v2LedgerTabCalendar));
      expect(find.text(l10n.financeForecastMonth(2026, 10, 3)), findsOneWidget);
      for (final days in [6, 7]) {
        final row = find.byKey(ValueKey('finance-renewal-due-$days'));
        await reveal(tester, row);
        final due = find.descendant(
          of: row,
          matching: find.text(l10n.serverDueInDays(days)),
        );
        expect(
          tester.widget<Text>(due).style!.fontWeight,
          days == 6 ? FontWeight.w600 : FontWeight.w400,
        );
        if (days == 6) {
          expect(
            find.descendant(of: row, matching: find.text(r'$12.00')),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: row,
              matching: find.text(l10n.financeApproxAmount('¥84.00', 'CNY')),
            ),
            findsOneWidget,
          );
        }
      }
      expect(keyed('calendar-events'), findsOneWidget);
      expect(
        find.text(l10n.financeTotalAmount('yes', '¥108.00', 'CNY')),
        findsOneWidget,
      );
    });

    testWidgets(
      '$language recorded payments keep the 30-day window and allow repairing payment-only rates',
      (tester) async {
        for (final (days, currency) in [(0, 'CNY'), (29, 'USD'), (30, 'CNY')]) {
          await store.recordAccountPayment(
            id: 'bill-$days',
            accountLabel: 'Bill $days',
            amount: Money(currency, 500),
            paidDate: ledger.today.addDays(-days),
          );
        }
        await ledger.refresh();
        await mount(
          tester,
          language: language,
          brightness: Brightness.dark,
          width: 320,
          scale: 2,
        );
        final l10n = AppLocalizations.of(tester.element(summary));
        await press(tester, find.text(l10n.v2LedgerTabPayments));
        final entry = find.byKey(const ValueKey('metric-paid'));
        await reveal(tester, entry);
        expect(
          find.descendant(
            of: keyed('finance-payments-summary'),
            matching: find.textContaining(
              l10n.v2PayPeriodSummary(l10n.r3FinancePeriodMonth, 2),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: entry,
            matching: find.text(l10n.financeTotalAmount('no', '¥5.00', 'CNY')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: entry,
            matching: find.text(l10n.financeCoverage(1, 2, 1)),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: entry, matching: find.textContaining('USD 5.00')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: keyed('finance-payments-summary'),
            matching: find.textContaining(l10n.r21FinanceKnownPart),
          ),
          findsOneWidget,
        );
        await press(tester, find.text(l10n.v2LedgerTabOverview));
        await press(tester, keyed('finance-health-toggle'));
        final fx = find.byKey(const ValueKey('finance-fix-fx'));
        await reveal(tester, fx);
        await tester.tap(fx);
        await tester.pumpAndSettle();
        expect(find.byType(FxPage), findsOneWidget);
        await revealRate(tester, 'fx-usd');
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('fx-usd')),
            matching: find.byType(EditableText),
          ),
          '7',
        );
        await tester.tap(find.text(l10n.save));
        await tester.pumpAndSettle();
        expect(fx, findsNothing);
        expect(ledger.fx.usdToCny, '7');
        await press(tester, find.text(l10n.v2LedgerTabPayments));
        await reveal(tester, entry);
        expect(
          find.descendant(
            of: entry,
            matching: find.text(
              l10n.financeTotalAmount('yes', '¥40.00', 'CNY'),
            ),
          ),
          findsOneWidget,
        );
        await reveal(tester, find.text('Bill 0'));
        expect(find.text('Bill 0'), findsOneWidget);
        expect(find.text('Bill 29'), findsOneWidget);
        expect(find.text('Bill 30'), findsNothing);
        await press(tester, find.text(l10n.r22ListViewAll));
        expect(
          tester.widget<PaymentListPage>(find.byType(PaymentListPage)).period,
          PaymentPeriod.month,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a partial renewal total is exact until a rate is used', (
    tester,
  ) async {
    for (final (index, currency) in ['CNY', 'USD', 'EUR'].indexed) {
      await addPrepaid(
        id: currency,
        currency: currency,
        amount: index * 1200,
        due: ledger.today.addDays(index + 1),
      );
    }
    await ledger.refresh();
    await mount(
      tester,
      language: 'en',
      brightness: Brightness.light,
      width: 320,
      scale: 2,
    );
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewalRow = shortcut(l10n.uiServersDueSoon);
    Finder disclosure(int covered, int missing) =>
        note(l10n.uiServersDueSoon, l10n.financeCoverage(covered, 3, missing));
    expect(
      find.descendant(of: renewalRow, matching: find.text('¥0.00*')),
      findsOneWidget,
    );
    await reveal(tester, disclosure(1, 2));
    expect(tester.widget<Text>(disclosure(1, 2)).data, contains('EUR 24.00'));
    await press(tester, renewalRow);
    expect(
      find.descendant(
        of: find.byType(FinanceTotalView),
        matching: find.text(l10n.financeTotalAmount('no', '¥0.00', 'CNY')),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.financeCoverage(1, 3, 2)), findsOneWidget);
    await back(tester);
    await press(tester, keyed('finance-health-toggle'));
    final missing = find.byKey(const ValueKey('finance-fix-fx'));
    await reveal(tester, missing);
    await tester.tap(missing);
    await tester.pumpAndSettle();
    await revealRate(tester, 'fx-usd');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('fx-usd')),
        matching: find.byType(EditableText),
      ),
      '7',
    );
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();
    expect(missing, findsOneWidget);
    expect(ledger.fx.usdToCny, '7');
    expect(
      find.descendant(of: renewalRow, matching: find.text('Approx. ¥84.00*')),
      findsOneWidget,
    );
    await reveal(tester, disclosure(2, 1));
    expect(tester.widget<Text>(disclosure(2, 1)).data, contains('EUR 24.00'));
    await press(tester, renewalRow);
    expect(
      find.descendant(
        of: find.byType(FinanceTotalView),
        matching: find.text(l10n.financeTotalAmount('yes', '¥84.00', 'CNY')),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.financeCoverage(2, 3, 1)), findsOneWidget);
    expect(find.textContaining('EUR 24.00'), findsOneWidget);
  });

  testWidgets('calendar shows all four renewals and their full total', (
    tester,
  ) async {
    for (final day in [15, 14, 13, 12]) {
      await addPrepaid(
        id: 'day-$day',
        currency: 'CNY',
        amount: 1200,
        due: LedgerDate(2026, 10, day),
      );
    }
    await ledger.refresh();
    await mount(tester, language: 'zh', brightness: Brightness.light);
    expect(metric('¥48.00'), findsOneWidget);
    expect(find.text('Synthetic day-12'), findsNothing);
    await press(tester, find.text('日历'));
    expect(find.text('Synthetic day-12'), findsOneWidget);
    await reveal(tester, find.text('Synthetic day-14'));
    expect(find.text('Synthetic day-14'), findsOneWidget);
    expect(find.text('Synthetic day-13'), findsOneWidget);
    expect(find.text('¥48.00 CNY'), findsOneWidget);
    await reveal(tester, find.text('Synthetic day-15'));
    expect(find.text('Synthetic day-15').hitTestable(), findsOneWidget);
  });

  testWidgets('missing-FX-only warning opens rates; no convertible amount is '
      'shown as zero', (tester) async {
    await addPrepaid(
      id: 'eur',
      currency: 'EUR',
      amount: 2400,
      due: const LedgerDate(2027, 1, 1),
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final monthly = find.byKey(const ValueKey('metric-monthly'));
    final total = FinanceScope.of(ledger, null).monthly;
    expect((total.formatted, total.covered, total.missingFx), ('—', 0, 1));
    expect(tester.widget<Text>(monthly).data, l10n.r22CostNoFx('CNY'));
    await press(tester, monthly);
    expect(
      find.text(l10n.financeOriginalSubtotals('EUR 2.00')),
      findsOneWidget,
    );
    await back(tester);
    await press(tester, keyed('finance-health-toggle'));
    expect(keyed('finance-fix-data'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('finance-fix-fx'))).height,
      greaterThanOrEqualTo(44),
    );
    await reveal(tester, find.byKey(const ValueKey('finance-split')));
    expect(find.byType(FinanceStackBar), findsNothing);
    expect(find.text('0%'), findsNothing);
    final warning = find.byKey(const ValueKey('finance-fix-fx'));
    await reveal(tester, warning);
    await tester.tap(warning);
    await tester.pumpAndSettle();
    expect(find.byType(FxPage), findsOneWidget);
    expect(ledger.fx.eurToCny, isNull);
    await revealRate(tester, 'fx-eur');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('fx-eur')),
        matching: find.byType(EditableText),
      ),
      '7.5',
    );
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('finance-fix-fx')), findsNothing);
    expect(tester.widget<Text>(monthly).data, '${l10n.r25CostApprox} ¥15.00');
    expect(ledger.fx.eurToCny, '7.5');
    final originals = find.text(l10n.financeOriginalSubtotals('EUR 2.00'));
    expect(originals, findsNothing);
    await reveal(tester, monthly);
    await tester.tap(monthly);
    await tester.pumpAndSettle();
    expect(find.byType(FinanceDetailPage), findsOneWidget);
    expect(originals, findsOneWidget);
    expect(ledger.byId('eur')!.amountMinor, 2400);
    expect(tester.takeException(), isNull);
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final size in [(390.0, 1.0), (320.0, 2.0)]) {
        testWidgets(
          '$language ${brightness.name} forecast exposes unknown eligibility, '
          'missing rates and unknown amounts at ${size.$1}px/${size.$2}x',
          (tester) async {
            await addPrepaid(
              id: 'undated',
              currency: 'CNY',
              amount: 9000,
              due: null,
            );
            await addPrepaid(
              id: 'eur',
              currency: 'EUR',
              amount: 2400,
              due: const LedgerDate(2026, 10, 12),
            );
            await addPrepaid(
              id: 'october',
              currency: 'CNY',
              amount: 12000,
              due: const LedgerDate(2026, 10, 13),
            );
            await addPrepaid(
              id: 'november',
              currency: 'CNY',
              amount: 15000,
              due: const LedgerDate(2026, 11, 12),
            );
            await addPrepaid(
              id: 'unknown-amount',
              currency: 'CNY',
              amount: 12300,
              due: const LedgerDate(2026, 10, 14),
            );
            final before = (await store.exportLedgerBackup()).encode();
            // A synthetic null amount is permitted by the schema, though the
            // current form and backup validator cannot create this record.
            final raw = await databaseFactoryFfiNoIsolate.openDatabase(
              '${directory.path}/ledger.db',
            );
            expect(
              await raw.update(
                'servers',
                {'amount_minor': null},
                where: 'id = ?',
                whereArgs: ['unknown-amount'],
              ),
              1,
            );
            final beforeRows = await raw.query('servers', orderBy: 'id');
            await ledger.refresh();
            await mount(
              tester,
              language: language,
              brightness: brightness,
              width: size.$1,
              scale: size.$2,
            );
            final l10n = AppLocalizations.of(tester.element(summary));
            await press(tester, find.text(l10n.v2LedgerTabCalendar));
            final chart = keyed('calendar-summary');
            Finder reason(String text) =>
                find.descendant(of: chart, matching: find.text(text));
            final unknown = reason(l10n.r21FinanceRenewalsUnknown);
            final missing = reason(l10n.financeCoverage(1, 3, 1));
            final unknownAmount = reason(l10n.financeUnknownExcluded(1, 0));
            final originals = find.descendant(
              of: chart,
              matching: find.textContaining('EUR 24.00'),
            );
            expect(originals, findsOneWidget);
            expect(unknown, findsOneWidget);
            expect(missing, findsOneWidget);
            expect(unknownAmount, findsOneWidget);
            expect(
              reason(l10n.financeTotalAmount('no', '¥120.00', 'CNY')),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: chart,
                matching: find.textContaining(l10n.r21FinanceKnownPart),
              ),
              findsOneWidget,
            );

            final semantics = tester.ensureSemantics();
            try {
              for (final target in [
                unknown,
                missing,
                unknownAmount,
                originals,
              ]) {
                await reveal(tester, target);
                final text = tester.widget<Text>(target);
                final paragraph = tester.renderObject<RenderParagraph>(target);
                expect(text.maxLines, isNull);
                expect(text.overflow, isNot(TextOverflow.ellipsis));
                expect(paragraph.didExceedMaxLines, isFalse);
                expect(tester.getSemantics(target).label, contains(text.data!));
                final boxes = paragraph.getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: text.data!.length),
                );
                expect(boxes, isNotEmpty);
                // Font selection boxes can extend a fraction of a pixel past
                // paragraph bounds; they must still fit within the chart.
                final origin = paragraph.localToGlobal(Offset.zero);
                final chartBounds = tester.getRect(chart);
                for (final box in boxes) {
                  expect(
                    origin.dx + box.left,
                    greaterThanOrEqualTo(chartBounds.left),
                  );
                  expect(
                    origin.dx + box.right,
                    lessThanOrEqualTo(chartBounds.right),
                  );
                  expect(
                    box.bottom,
                    lessThanOrEqualTo(paragraph.size.height + .5),
                  );
                }
              }
            } finally {
              semantics.dispose();
            }
            await capture(
              tester,
              '$language-${brightness.name}-${size.$1.toInt()}x${size.$2.toInt()}-forecast-gaps',
            );

            final november = keyed('calendar-month-1');
            await reveal(tester, november);
            await tester.tap(november);
            await tester.pumpAndSettle();
            expect(reason(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
            expect(missing, findsNothing);
            expect(unknownAmount, findsNothing);
            expect(originals, findsNothing);
            expect(
              reason(l10n.financeTotalAmount('no', '¥150.00', 'CNY')),
              findsOneWidget,
            );
            await reveal(tester, find.text('Synthetic november'));
            expect(keyed('calendar-event-november-2026-11-12'), findsOneWidget);
            expect(find.text('Synthetic november'), findsOneWidget);
            await press(tester, find.text('Synthetic november'));
            expect(
              tester.widget<ServerDetail>(find.byType(ServerDetail)).id,
              'november',
            );
            await back(tester);
            expect(
              reason(l10n.financeTotalAmount('no', '¥150.00', 'CNY')),
              findsOneWidget,
            );
            expect(await raw.query('servers', orderBy: 'id'), beforeRows);
            expect(
              await raw.update(
                'servers',
                {'amount_minor': 12300},
                where: 'id = ?',
                whereArgs: ['unknown-amount'],
              ),
              1,
            );
            expect((await store.exportLedgerBackup()).encode(), before);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final language in ['zh', 'en']) {
    for (final size in [(390.0, 1.0), (320.0, 2.0)]) {
      testWidgets('$language complete forecast and rules remain readable at '
          '${size.$1}px/${size.$2}x', (tester) async {
        await addPrepaid(
          id: 'known',
          currency: 'CNY',
          amount: 12000,
          due: const LedgerDate(2026, 10, 12),
        );
        await ledger.refresh();
        await mount(
          tester,
          language: language,
          brightness: Brightness.light,
          width: size.$1,
          scale: size.$2,
        );
        final l10n = AppLocalizations.of(tester.element(summary));
        await press(tester, find.text(l10n.v2LedgerTabCalendar));
        Future<void> readable(String text, {Finder? within}) async {
          final target = within == null
              ? find.text(text)
              : find.descendant(of: within, matching: find.text(text));
          await reveal(tester, target);
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: target, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse, reason: text);
          expect(
            tester.widget<Text>(target).overflow,
            isNot(TextOverflow.ellipsis),
          );
          expect(tester.getRect(target).left, greaterThanOrEqualTo(0));
          expect(tester.getRect(target).right, lessThanOrEqualTo(size.$1));
          expect(
            tester.getRect(target).overlaps(Offset.zero & Size(size.$1, 844)),
            isTrue,
          );
        }

        final totals = keyed('calendar-summary');
        await readable(l10n.financeForecastMonth(2026, 10, 1), within: totals);
        await readable(
          l10n.financeTotalAmount('no', '¥120.00', 'CNY'),
          within: totals,
        );
        final event = keyed('calendar-event-known-2026-10-12');
        await readable('Synthetic known', within: event);
        await readable(l10n.serverDueInDays(5), within: event);
        await readable('¥120.00', within: event);
        expect(find.text(l10n.uiFinanceForecastBasis), findsNothing);
        await capture(
          tester,
          '$language-light-${size.$1.toInt()}x${size.$2.toInt()}-forecast-basis',
        );
        await press(tester, keyed('finance-rules'));
        await readable(l10n.financeRulesTitle);
        await readable(l10n.financeRulesBody);
        await readable(l10n.financeUnknownZeroNote);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('an undated prepaid server makes empty renewals unknown in the '
      'overview, forecast, and both details', (tester) async {
    await addPrepaid(id: 'undated', currency: 'CNY', amount: 12000, due: null);
    await ledger.refresh();
    final before = (await store.exportLedgerBackup()).encode();
    await mount(
      tester,
      language: 'en',
      brightness: Brightness.light,
      width: 320,
      scale: 2,
    );
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewals = shortcut(l10n.uiServersDueSoon);
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renewals, matching: find.text('¥0.00')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.textContaining(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await capture(tester, 'en-light-320x2-renewals-unknown');

    await press(tester, renewals);
    expect(find.byType(RenewalsPage), findsOneWidget);
    expect(
      find.text(l10n.financeTotalAmount('no', '—', 'CNY')),
      findsOneWidget,
    );
    expect(find.text(l10n.financeCoverage(0, 0, 0)), findsNothing);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
    expect(find.text(l10n.financeNoKnownRenewals), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-nav-back')).hitTestable());
    await tester.pumpAndSettle();

    await press(tester, find.text(l10n.v2LedgerTabCalendar));
    final chart = keyed('calendar-summary');
    await reveal(tester, chart);
    expect(
      find.descendant(
        of: chart,
        matching: find.text(l10n.financeTotalAmount('no', '—', 'CNY')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: chart,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await capture(tester, 'en-light-320x2-forecast-unknown');
    final bar = keyed('calendar-month-0');
    expect(tester.getSize(bar).height, greaterThanOrEqualTo(48));
    final barSemantics = tester.widget<Semantics>(
      find.ancestor(of: bar, matching: find.byType(Semantics)).first,
    );
    expect(barSemantics.properties.label, contains('—'));
    await press(tester, keyed('renewal-day-2026-10-07'));
    expect(keyed('calendar-clear-day'), findsOneWidget);
    expect(
      find.text(l10n.financeTotalAmount('no', '—', 'CNY')),
      findsOneWidget,
    );
    expect(find.text(l10n.financeCoverage(0, 0, 0)), findsNothing);
    expect(
      find.descendant(
        of: chart,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    expect((await store.exportLedgerBackup()).encode(), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('undated and dated servers mark their known renewal total as '
      'partial without losing the event', (tester) async {
    await addPrepaid(id: 'undated', currency: 'CNY', amount: 9000, due: null);
    await addPrepaid(
      id: 'known',
      currency: 'CNY',
      amount: 12000,
      due: const LedgerDate(2026, 10, 12),
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewals = shortcut(l10n.uiServersDueSoon);
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('¥120.00*')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renewals,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.textContaining(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await press(tester, renewals);
    expect(find.text(l10n.r21FinanceKnownPart), findsOneWidget);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
    expect(find.text('Synthetic known'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-nav-back')).hitTestable());
    await tester.pumpAndSettle();
    await press(tester, find.text(l10n.v2LedgerTabCalendar));
    final chart = keyed('calendar-summary');
    await reveal(tester, chart);
    expect(
      find.descendant(
        of: chart,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chart, matching: find.text('¥120.00 CNY')),
      findsOneWidget,
    );
    final bar = keyed('calendar-month-0');
    final barSemantics = tester.widget<Semantics>(
      find.ancestor(of: bar, matching: find.byType(Semantics)).first,
    );
    expect(barSemantics.properties.label, contains(l10n.r21FinanceKnownPart));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown billing remains uncertain even when a due date exists', (
    tester,
  ) async {
    await store.saveServer(
      ServerRecord(
        id: 'unknown-billing',
        name: 'Unknown billing',
        vendor: 'Synthetic provider',
        billing: BillingKind.unknown,
        dueDate: const LedgerDate(2026, 10, 12),
        createdAt: now,
        updatedAt: now,
      ),
      isNew: true,
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewals = shortcut(l10n.uiServersDueSoon);
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summary,
        matching: find.textContaining(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a known zero-price renewal remains a labelled known portion', (
    tester,
  ) async {
    await addPrepaid(id: 'undated', currency: 'CNY', amount: 9000, due: null);
    await addPrepaid(
      id: 'free',
      currency: 'CNY',
      amount: 0,
      due: const LedgerDate(2026, 10, 12),
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewals = shortcut(l10n.uiServersDueSoon);
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('¥0.00*')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renewals,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'fully known records without near renewals still show a real zero',
    (tester) async {
      await addPrepaid(
        id: 'later',
        currency: 'CNY',
        amount: 12000,
        due: const LedgerDate(2027, 1, 1),
      );
      await ledger.refresh();
      await mount(tester, language: 'en', brightness: Brightness.light);
      final l10n = AppLocalizations.of(tester.element(summary));
      final renewals = shortcut(l10n.uiServersDueSoon);
      await reveal(tester, renewals);
      expect(
        find.descendant(of: renewals, matching: find.text('¥0.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.textContaining(l10n.r21FinanceRenewalsUnknown),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: renewals,
          matching: find.textContaining(l10n.r21FinanceKnownPart),
        ),
        findsNothing,
      );
      await tester.tap(renewals);
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.financeTotalAmount('no', '¥0.00', 'CNY')),
        findsOneWidget,
      );
      expect(find.text(l10n.r21FinanceRenewalsUnknown), findsNothing);
      expect(find.text(l10n.financeNoKnownRenewals), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('inline currency and long group pickers apply independently', (
    tester,
  ) async {
    for (var i = 0; i < 40; i++) {
      await store.saveGroup('Group $i');
    }
    const rateDate = LedgerDate(2026, 10, 1);
    await store.saveFx(const FxSettings(usdToCny: '7.1', rateDate: rateDate));
    await ledger.refresh();
    final last = ledger.groups.last;
    await mount(
      tester,
      language: 'en',
      brightness: Brightness.dark,
      width: 320,
      scale: 1.3,
    );

    final group = keyed('finance-group-pill');
    final currency = keyed('finance-currency-pill');
    await press(tester, group);
    final row = keyed('finance-group-${last.id}');
    await tester.scrollUntilVisible(
      row,
      240,
      scrollable: find.byType(Scrollable).last,
      maxScrolls: 50,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text(last.name), findsOneWidget);
    expect(ledger.fx.displayCurrency, 'CNY');
    await press(tester, currency);
    await press(tester, keyed('ledger-currency-USD'));
    final fx = await store.fxSettings();
    expect(fx.displayCurrency, 'USD');
    expect(fx.usdToCny, '7.1');
    expect(fx.eurToCny, isNull);
    expect(fx.rateDate, rateDate);
    await press(tester, currency);
    await tester.tap(keyed('app-sheet-close'));
    await tester.pumpAndSettle();
    expect(find.text(last.name), findsOneWidget);
    expect((await store.fxSettings()).displayCurrency, 'USD');
    await press(tester, group);
    await press(tester, keyed('finance-group-all'));
    expect(find.text(last.name), findsNothing);
    expect(ledger.fx.displayCurrency, 'USD');
  });

  testWidgets('uncertain renewal eligibility follows the selected group', (
    tester,
  ) async {
    await store.saveGroup('Undated group');
    await store.saveGroup('Dated group');
    final groups = await store.groups();
    final undatedGroup = groups.firstWhere((g) => g.name == 'Undated group').id;
    final datedGroup = groups.firstWhere((g) => g.name == 'Dated group').id;
    await addPrepaid(
      id: 'undated',
      currency: 'CNY',
      amount: 9000,
      due: null,
      groupId: undatedGroup,
    );
    await addPrepaid(
      id: 'known',
      currency: 'CNY',
      amount: 12000,
      due: const LedgerDate(2026, 10, 12),
      groupId: datedGroup,
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final renewals = shortcut(l10n.uiServersDueSoon);

    Future<void> selectGroup(String id) async {
      await press(tester, keyed('finance-group-pill'));
      await press(tester, keyed('finance-group-$id'));
      await reveal(tester, renewals);
    }

    await press(tester, renewals);
    expect(find.textContaining(l10n.r21FinanceKnownPart), findsOneWidget);
    await back(tester);
    await selectGroup(datedGroup);
    expect(metric('¥120.00'), findsOneWidget);
    await press(tester, renewals);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsNothing);
    await back(tester);
    await selectGroup(undatedGroup);
    await press(tester, renewals);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
    expect(find.text('Synthetic known'), findsNothing);
    expect(find.text(l10n.financeNoKnownRenewals), findsOneWidget);
    await back(tester);
    await press(tester, find.text(l10n.v2LedgerTabCalendar));
    expect(keyed('calendar-event-known-2026-10-12'), findsNothing);
    for (final key in ['calendar-summary', 'calendar-events']) {
      expect(
        find.descendant(
          of: keyed(key),
          matching: find.text(l10n.r21FinanceRenewalsUnknown),
        ),
        findsOneWidget,
      );
    }
    expect(
      find.text(l10n.financeTotalAmount('no', '—', 'CNY')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final language in ['zh', 'en']) {
    for (final brightness in Brightness.values) {
      for (final size in [(390.0, 1.0), (320.0, 2.0)]) {
        testWidgets(
          '$language ${brightness.name} distribution labels stay readable and '
          'interactive at ${size.$1}px/${size.$2}x',
          (tester) async {
            await store.saveGroup('East group');
            await store.saveGroup('West group');
            final groups = await store.groups();
            final east = groups.firstWhere((g) => g.name == 'East group');
            final west = groups.firstWhere((g) => g.name == 'West group');
            for (final item in [
              ('east', 'East provider', east.id, 12000),
              ('west', 'West provider', west.id, 6000),
            ]) {
              await store.saveServer(
                ServerRecord(
                  id: item.$1,
                  name: 'Server ${item.$1}',
                  vendor: item.$2,
                  groupId: item.$3,
                  billing: BillingKind.metered,
                  currency: 'CNY',
                  amountMinor: item.$4,
                  createdAt: now,
                  updatedAt: now,
                ),
                isNew: true,
              );
            }
            await ledger.refresh();
            final before = (await store.exportLedgerBackup()).encode();
            final semantics = tester.ensureSemantics();
            try {
              await mount(
                tester,
                language: language,
                brightness: brightness,
                width: size.$1,
                scale: size.$2,
                inheritRealFont: true,
              );
              final split = find.byKey(const ValueKey('finance-split'));
              await reveal(tester, split);
              final l10n = AppLocalizations.of(tester.element(split));
              final labels = [l10n.financeByVendor, l10n.financeByGroup];
              Finder label(String text) =>
                  find.descendant(of: split, matching: find.text(text));
              await capture(
                tester,
                '$language-${brightness.name}-${size.$1.toInt()}x${size.$2.toInt()}-distribution-provider',
              );

              void checkLabels({required bool vendorSelected}) {
                // Large text gives longer labels a proportional share of the
                // control. Measure each button rather than assuming halves.
                for (var i = 0; i < labels.length; i++) {
                  final target = label(labels[i]);
                  expect(target, findsOneWidget);
                  final bounds = tester.getRect(
                    find.ancestor(
                      of: target,
                      matching: find.byWidgetPredicate(
                        (w) =>
                            w is Semantics &&
                            w.properties.inMutuallyExclusiveGroup == true,
                      ),
                    ),
                  );
                  final paragraph = tester.renderObject<RenderParagraph>(
                    target,
                  );
                  expect(
                    paragraph.text.style?.fontFamily,
                    'Finance summary review',
                  );
                  expect(paragraph.textScaler.scale(13.5), 13.5 * size.$2);
                  expect(
                    paragraph.didExceedMaxLines,
                    isFalse,
                    reason: '${labels[i]} at ${paragraph.size.width}px',
                  );
                  expect(
                    tester.widget<Text>(target).maxLines,
                    size.$2 == 1 ? 1 : 2,
                  );
                  expect(
                    tester.getSemantics(target),
                    isSemantics(
                      label: labels[i],
                      isButton: true,
                      hasTapAction: true,
                      isInMutuallyExclusiveGroup: true,
                      isSelected: (i == 0) == vendorSelected,
                    ),
                  );
                  // Each whole word must have glyph boxes on one line and stay
                  // inside its own segment, including after selection changes.
                  final origin = paragraph.localToGlobal(Offset.zero);
                  var start = 0;
                  for (final word in labels[i].split(' ')) {
                    final boxes = paragraph.getBoxesForSelection(
                      TextSelection(
                        baseOffset: start,
                        extentOffset: start + word.length,
                      ),
                    );
                    expect(boxes, hasLength(1), reason: word);
                    final box = boxes.single;
                    expect(
                      origin.dx + box.left,
                      greaterThanOrEqualTo(bounds.left - .5),
                    );
                    expect(
                      origin.dx + box.right,
                      lessThanOrEqualTo(bounds.right + .5),
                    );
                    expect(
                      origin.dy + box.top,
                      greaterThanOrEqualTo(bounds.top - .5),
                    );
                    expect(
                      origin.dy + box.bottom,
                      lessThanOrEqualTo(bounds.bottom + .5),
                    );
                    start += word.length + 1;
                  }
                }
              }

              checkLabels(vendorSelected: true);
              final vendorSlice = slice('East provider');
              await reveal(tester, vendorSlice);
              expect(
                find.descendant(
                  of: vendorSlice,
                  matching: find.textContaining(
                    l10n.r22CostHistory('East provider'),
                  ),
                ),
                findsOneWidget,
              );
              await tester.tap(vendorSlice);
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<FinanceDetailPage>(find.byType(FinanceDetailPage))
                    .vendor,
                'legacy:East provider',
              );
              expect(find.text('Server east'), findsOneWidget);
              expect(
                find.textContaining(l10n.r22CostHistory('East provider')),
                findsNWidgets(2),
              );
              expect(ledger.byId('east')!.providerId, isNull);
              expect(find.text('Server west'), findsNothing);
              await tester.tap(
                find.byKey(const ValueKey('app-nav-back')).hitTestable(),
              );
              await tester.pumpAndSettle();

              await reveal(tester, split);
              await tester.tap(label(l10n.financeByGroup));
              await tester.pumpAndSettle();
              checkLabels(vendorSelected: false);
              await capture(
                tester,
                '$language-${brightness.name}-${size.$1.toInt()}x${size.$2.toInt()}-distribution-group',
              );
              final groupSlice = slice(west.name);
              await reveal(tester, groupSlice);
              await tester.tap(groupSlice);
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<FinanceDetailPage>(find.byType(FinanceDetailPage))
                    .groupId,
                west.id,
              );
              expect(find.text('Server west'), findsOneWidget);
              expect(find.text('Server east'), findsNothing);
              await tester.tap(
                find.byKey(const ValueKey('app-nav-back')).hitTestable(),
              );
              await tester.pumpAndSettle();

              await reveal(tester, split);
              checkLabels(vendorSelected: false);
              await tester.tap(label(l10n.financeByVendor));
              await tester.pumpAndSettle();
              checkLabels(vendorSelected: true);
              expect(slice('East provider'), findsOneWidget);
              expect((await store.exportLedgerBackup()).encode(), before);
              expect(tester.takeException(), isNull);
            } finally {
              semantics.dispose();
            }
          },
        );
      }
    }
  }

  testWidgets(
    '320px normal text retains all unconverted currencies for a provider and group',
    (tester) async {
      await store.saveGroup('Shared group');
      final group = (await store.groups()).single.id;
      for (final code in ['USD', 'EUR', 'GBP']) {
        await store.saveServer(
          ServerRecord(
            id: code,
            name: code,
            vendor: 'Shared provider',
            groupId: group,
            billing: BillingKind.metered,
            currency: code,
            amountMinor: Money.maxMinor,
            createdAt: now,
            updatedAt: now,
          ),
          isNew: true,
        );
      }
      await ledger.refresh();
      await mount(
        tester,
        language: 'en',
        brightness: Brightness.light,
        width: 320,
      );
      final l10n = AppLocalizations.of(tester.element(summary));
      for (final name in ['Shared provider', 'Shared group']) {
        if (name == 'Shared group') {
          await press(tester, find.text(l10n.financeByGroup));
        }
        final row = slice(name);
        await reveal(tester, row);
        final amounts = find.descendant(
          of: row,
          matching: find.textContaining('USD 9999999999.99'),
        );
        final text = tester.widget<Text>(amounts).data!;
        expect(text, contains('GBP 9999999999.99'));
        expect(text, contains('EUR 9999999999.99'));
        expect(
          find.descendant(
            of: row,
            matching: find.text(l10n.financeCoverage(0, 3, 3)),
          ),
          findsOneWidget,
        );
        expect(
          tester.renderObject<RenderParagraph>(amounts).didExceedMaxLines,
          isFalse,
        );
        expect(
          tester.getRect(amounts).right,
          lessThanOrEqualTo(tester.getRect(row).right),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    '320px normal text keeps the full maximum CNY amount tappable by provider and group',
    (tester) async {
      await store.saveFx(const FxSettings(displayCurrency: 'CNY'));
      await store.saveGroup('Maximum group');
      final group = (await store.groups()).single;
      await store.saveServer(
        ServerRecord(
          id: 'maximum',
          name: 'Maximum server',
          vendor: 'Maximum provider',
          groupId: group.id,
          billing: BillingKind.metered,
          currency: 'CNY',
          amountMinor: Money.maxMinor,
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
      await ledger.refresh();
      await mount(
        tester,
        language: 'en',
        brightness: Brightness.light,
        width: 320,
      );
      final l10n = AppLocalizations.of(tester.element(summary));
      for (final byGroup in [false, true]) {
        if (byGroup) {
          await press(tester, find.text(l10n.financeByGroup));
        }
        final row = slice(byGroup ? group.name : 'Maximum provider');
        final amount = find.descendant(
          of: row,
          matching: find.text('¥9999999999.99'),
        );
        await reveal(tester, row);
        expect(amount.hitTestable(), findsOneWidget);
        expect(
          tester.renderObject<RenderParagraph>(amount).didExceedMaxLines,
          isFalse,
        );
        final bounds = tester.getRect(amount);
        expect(bounds.intersect(tester.getRect(row)), bounds);
        expect(bounds.intersect(const Rect.fromLTWH(0, 0, 320, 844)), bounds);
        await tester.tap(amount);
        await tester.pumpAndSettle();
        final detail = tester.widget<FinanceDetailPage>(
          find.byType(FinanceDetailPage),
        );
        expect(detail.metric, FinanceMetric.monthly);
        expect(detail.vendor, byGroup ? null : 'legacy:Maximum provider');
        expect(detail.groupId, byGroup ? group.id : null);
        expect(find.text('Maximum server'), findsOneWidget);
        await back(tester);
      }
    },
  );

  testWidgets('320px double-text distribution renders ordinary and maximum '
      'amounts without losing their drilldowns', (tester) async {
    for (final item in [
      ('Maximum provider', Money.maxMinor),
      ('Ordinary provider', 12345),
    ]) {
      await store.saveServer(
        ServerRecord(
          id: item.$1,
          name: item.$1,
          vendor: item.$1,
          billing: BillingKind.metered,
          currency: 'CNY',
          amountMinor: item.$2,
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
    }
    await ledger.refresh();
    await mount(
      tester,
      language: 'en',
      brightness: Brightness.light,
      width: 320,
      scale: 2,
    );
    final maximum = slice('Maximum provider');
    await reveal(tester, maximum);
    final maximumAmount = find.descendant(
      of: maximum,
      matching: find.text('¥9999999999.99'),
    );
    expect(maximumAmount, findsOneWidget);
    expect(
      find.ancestor(of: maximumAmount, matching: find.byType(FittedBox)),
      findsNothing,
    );
    await capture(tester, 'en-light-320x2-distribution-maximum');
    final ordinary = slice('Ordinary provider');
    await reveal(tester, ordinary);
    expect(
      find.descendant(of: ordinary, matching: find.text('¥123.45')),
      findsOneWidget,
    );
    await capture(tester, 'en-light-320x2-distribution-ordinary');
    await tester.tap(ordinary);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FinanceDetailPage>(find.byType(FinanceDetailPage)).vendor,
      'legacy:Ordinary provider',
    );
    expect(find.text('Ordinary provider'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('complete same-currency renewal stays exact and opens its '
      'server and the 30-day detail', (tester) async {
    await addPrepaid(
      id: 'cny',
      currency: 'CNY',
      amount: 12000,
      due: const LedgerDate(2026, 10, 12),
    );
    await ledger.refresh();
    await mount(tester, language: 'en', brightness: Brightness.light);
    final l10n = AppLocalizations.of(tester.element(summary));
    final monthly = find.byKey(const ValueKey('metric-monthly'));
    expect(find.byKey(const ValueKey('finance-fix-data')), findsNothing);
    expect(
      find.descendant(
        of: monthly,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsNothing,
    );
    await press(tester, find.text(l10n.v2LedgerTabCalendar));
    final row = find.byKey(const ValueKey('finance-renewal-cny'));
    await reveal(tester, row);
    final price = find.descendant(of: row, matching: find.text('¥120.00'));
    expect(price, findsOneWidget);
    expect(tester.widget<Text>(price).semanticsLabel, '¥120.00 CNY');
    expect(
      find.descendant(of: row, matching: find.textContaining('Approx.')),
      findsNothing,
    );
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(tester.widget<ServerDetail>(find.byType(ServerDetail)).id, 'cny');
    await tester.tap(find.byKey(const ValueKey('app-nav-back')).hitTestable());
    await tester.pumpAndSettle();
    await press(tester, find.text(l10n.v2LedgerTabOverview));
    await press(tester, metric(l10n.uiServersDueSoon));
    expect(find.byType(RenewalsPage), findsOneWidget);
    expect(find.text('Synthetic cny'), findsOneWidget);
    expect(find.textContaining('Approx.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} pressed hero preserves contrast', (
      tester,
    ) async {
      await seed();
      await mount(tester, language: 'en', brightness: brightness);
      checkColors(tester, brightness);
      final gesture = await tester.startGesture(
        tester.getCenter(keyed('metric-monthly')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      final p = AppPalette.of(brightness);
      final ink = tester.widget<InkWell>(
        find.descendant(of: summary, matching: find.byType(InkWell)).first,
      );
      for (final bg in [p.heroBg, p.heroBgEnd]) {
        expect(
          _contrast(p.heroFg, Color.alphaBlend(ink.highlightColor!, bg)),
          greaterThanOrEqualTo(4.5),
        );
      }
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.byType(FinanceDetailPage), findsNothing);
    });
    testWidgets('${brightness.name} empty summary uses the same theme roles', (
      tester,
    ) async {
      await mount(tester, language: 'zh', brightness: brightness);
      checkColors(tester, brightness);
      expect(
        tester.widget<Text>(keyed('metric-monthly')).data,
        AppLocalizations.of(tester.element(summary)).financeNoServersInRange,
      );
      expect(keyed('finance-health-toggle'), findsNothing);
    });
  }
}
