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
import 'package:vps_tell_you/core/ui/ui.dart' show AppDateBlock, AppSection;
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

  Future<Color> backgroundPixel(WidgetTester tester, Finder target) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('finance-summary-evidence')),
    );
    final position = boundary.globalToLocal(
      tester.getTopRight(target) + const Offset(-2, 3),
    );
    return (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final offset =
          (position.dy.floor() * image.width + position.dx.floor()) * 4;
      final color = Color.fromARGB(
        bytes.getUint8(offset + 3),
        bytes.getUint8(offset),
        bytes.getUint8(offset + 1),
        bytes.getUint8(offset + 2),
      );
      image.dispose();
      return color;
    }))!;
  }

  /// The monthly amount sits on the page; review actions use a surface.
  void checkColors(WidgetTester tester, Brightness brightness) {
    final p = AppPalette.of(brightness);
    expect(tester.widget(summary), isA<Padding>());
    final totals = tester.widgetList<FinanceTotalView>(
      find.descendant(of: summary, matching: find.byType(FinanceTotalView)),
    );
    expect(totals.map((total) => total.layout), [FinanceTotalLayout.hero]);
    for (final element
        in find
            .descendant(of: summary, matching: find.byType(Text))
            .evaluate()) {
      final widget = element.widget as Text;
      final style = DefaultTextStyle.of(element).style.merge(widget.style);
      final background =
          element.findAncestorWidgetOfExactType<AppSection>() != null
          ? p.surface
          : p.bg;
      expect(
        _contrast(style.color!, background),
        greaterThanOrEqualTo(4.5),
        reason: widget.data,
      );
      expect(widget.maxLines, isNull);
      expect(widget.overflow, isNull);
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
            final total = tester
                .widget<FinanceTotalView>(
                  find.descendant(
                    of: monthly,
                    matching: find.byType(FinanceTotalView),
                  ),
                )
                .total;
            expect(total.formatted, '¥128.00');
            expect(total.covered, 2);
            expect(total.total, 4);
            expect(total.missingFx, 1);
            expect(total.unknown, 1);
            // The server-composition entry was removed on purpose: it
            // duplicated the monthly breakdown.
            expect(
              find.byKey(const ValueKey('finance-inventory')),
              findsNothing,
            );
            await reveal(tester, monthly);
            await capture(tester, '$prefix-monthly');
            final value = find.byKey(const ValueKey('metric-value'));
            await reveal(tester, value);
            final remaining = tester
                .widget<FinanceTotalView>(
                  find.descendant(
                    of: value,
                    matching: find.byType(FinanceTotalView),
                  ),
                )
                .total;
            expect(remaining.covered, 1);
            expect(remaining.unknown, 1);
            expect(remaining.notApplicable, 1);
            expect(remaining.missingFx, 1);
            expect(
              tester
                  .widget<FinanceTotalView>(
                    find.descendant(
                      of: value,
                      matching: find.byType(FinanceTotalView),
                    ),
                  )
                  .layout,
              FinanceTotalLayout.tile,
            );
            await capture(tester, '$prefix-value');

            for (final destination in [
              (monthly, FinanceMetric.monthly),
              (value, FinanceMetric.value),
            ]) {
              await reveal(tester, destination.$1);
              await tester.tap(destination.$1);
              await tester.pumpAndSettle();
              expect(
                tester
                    .widget<FinanceDetailPage>(find.byType(FinanceDetailPage))
                    .metric,
                destination.$2,
              );
              final back = find
                  .byKey(const ValueKey('app-nav-back'))
                  .hitTestable();
              expect(back, findsOneWidget);
              await tester.tap(back);
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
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
        final total = tester.widget<FinanceTotalView>(
          find.descendant(of: monthly, matching: find.byType(FinanceTotalView)),
        );
        expect(total.total.formatted, '¥60.00');
        expect(total.total.covered, 3);
        expect(find.byKey(const ValueKey('finance-incomplete')), findsNothing);
        for (final id in ['first', 'second', 'third']) {
          final row = find.byKey(ValueKey('finance-renewal-$id'));
          expect(row, findsOneWidget);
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
      final banner = find.byKey(const ValueKey('finance-incomplete'));
      expect(
        find.descendant(
          of: monthly,
          matching: find.textContaining(l10n.r21FinanceKnownPart),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.text(
            '${l10n.r22CostIncluded(2, 4)} · ${l10n.r22CostMetered}',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.text(l10n.financeOriginalSubtotals('CNY 128.00 · EUR 2.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: banner, matching: find.text(l10n.r22CostData)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('finance-missing-fx')),
          matching: find.text(l10n.r22CostFx),
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(banner).dy,
        lessThan(
          tester.getTopLeft(find.byKey(const ValueKey('metric-renewals'))).dy,
        ),
      );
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
      for (final (key, count) in [
        ('finance-incomplete', 1),
        ('finance-due-review', 2),
        ('finance-missing-fx', 1),
      ]) {
        final target = find.byKey(ValueKey(key));
        await reveal(tester, target);
        expect(tester.getSize(target).height, greaterThanOrEqualTo(44));
        expect(
          find.descendant(
            of: target,
            matching: find.text(l10n.r22CostServers(count)),
          ),
          findsOneWidget,
        );
        await tester.tap(target);
        await tester.pumpAndSettle();
        if (key == 'finance-missing-fx') {
          expect(find.byType(FxPage), findsOneWidget);
          expect(find.byType(FinanceDetailPage), findsNothing);
          await tester.tap(find.text(l10n.financeCancel));
        } else {
          final review = key == 'finance-due-review';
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
      final header = find.byKey(const ValueKey('metric-renewals'));
      expect(
        find.descendant(of: header, matching: find.text('¥24.68')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: header,
          matching: find.textContaining(l10n.r22CostEvents(2)),
        ),
        findsOneWidget,
      );
      expect(find.text(l10n.r22CostNoMonthly), findsOneWidget);
      expect(
        tester.widget<Text>(find.text(l10n.serverDueToday).first).style!.color,
        AppPalette.light.amber,
      );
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
      await tap('metric-renewals');
      await checkProjection('renewal-monthly-2027-03-01');
      await tester.tap(
        find.byKey(const ValueKey('app-nav-back')).hitTestable(),
      );
      await tester.pumpAndSettle();
      await tap('forecast-2027-03-01');
      await tap('forecast-open');
      expect(
        find.descendant(
          of: find.byType(FinanceTotalView),
          matching: find.text(l10n.financeTotalAmount('no', '¥12.34', 'CNY')),
        ),
        findsOneWidget,
      );
      await checkProjection('renewal-monthly-2027-03-01');
      expect((await store.exportLedgerBackup()).encode(), before);
    },
  );

  for (final language in ['zh', 'en']) {
    testWidgets(
      '$language renewal total sits below its count and opens all events',
      (tester) async {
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
        expect(
          find.descendant(
            of: summary,
            matching: find.text(l10n.financeAllGroups),
          ),
          findsOneWidget,
        );
        expect(
          find.text(l10n.financeFxOverview(ledger.today.toString())),
          findsOneWidget,
        );
        final header = find.byKey(const ValueKey('metric-renewals'));
        final title = find.descendant(
          of: header,
          matching: find.text(l10n.r22CostEvents(3)),
        );
        final figure = find.descendant(
          of: header,
          matching: find.text('${l10n.r25CostApprox} ¥108.00'),
        );
        expect(
          tester.getTopLeft(figure).dy,
          greaterThan(tester.getBottomLeft(title).dy),
        );
        expect(tester.getTopLeft(figure).dx, tester.getTopLeft(title).dx);
        final size = tester.widget<Text>(figure).style!.fontSize!;
        expect(size, greaterThan(tester.widget<Text>(title).style!.fontSize!));
        final hero = find.descendant(of: summary, matching: find.text('¥9.00'));
        expect(size, lessThan(tester.widget<Text>(hero).style!.fontSize!));
        for (final days in [6, 7]) {
          final row = find.byKey(ValueKey('finance-renewal-due-$days'));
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
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(find.byType(RenewalsPage), findsOneWidget);
        expect(
          find.text(l10n.financeTotalAmount('yes', '¥108.00', 'CNY')),
          findsOneWidget,
        );
      },
    );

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
        final entry = find.byKey(const ValueKey('finance-recent-payments'));
        Finder within(Finder matcher) =>
            find.descendant(of: entry, matching: matcher);
        await reveal(tester, entry);
        expect(
          within(find.textContaining(l10n.r25CostPaid(2))),
          findsOneWidget,
        );
        expect(
          within(find.text(l10n.financeCoverage(1, 2, 1))),
          findsOneWidget,
        );
        expect(within(find.text('¥5.00')), findsOneWidget);
        expect(within(find.textContaining('USD 5.00')), findsOneWidget);
        final fx = find.byKey(const ValueKey('finance-missing-fx'));
        await reveal(tester, fx);
        await tester.tap(fx);
        await tester.pumpAndSettle();
        expect(find.byType(FxPage), findsOneWidget);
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
        expect(find.byKey(const ValueKey('finance-fx-status')), findsOneWidget);
        await reveal(tester, entry);
        expect(within(find.text(l10n.r25CostPaid(2))), findsOneWidget);
        expect(
          within(find.text('${l10n.r25CostApprox} ¥40.00')),
          findsOneWidget,
        );
        await tester.tap(entry);
        await tester.pumpAndSettle();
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
    final header = find.byKey(const ValueKey('metric-renewals'));
    Finder inHeader(Finder matcher) =>
        find.descendant(of: header, matching: matcher);
    await reveal(tester, header);
    expect(inHeader(find.text('¥0.00')), findsOneWidget);
    expect(inHeader(find.text(l10n.financeCoverage(1, 3, 2))), findsOneWidget);
    expect(inHeader(find.textContaining(l10n.r25CostApprox)), findsNothing);
    final missing = find.byKey(const ValueKey('finance-missing-fx'));
    await reveal(tester, missing);
    await tester.tap(missing);
    await tester.pumpAndSettle();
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
    expect(find.byKey(const ValueKey('finance-fx-status')), findsOneWidget);
    await reveal(tester, header);
    expect(inHeader(find.text('Approx. ¥84.00')), findsOneWidget);
    expect(
      inHeader(find.textContaining(l10n.r21FinanceKnownPart)),
      findsOneWidget,
    );
    expect(inHeader(find.text(l10n.financeCoverage(2, 3, 1))), findsOneWidget);
    expect(inHeader(find.textContaining('EUR 24.00')), findsOneWidget);
  });

  testWidgets('renewal preview limits rows, not the total or the full list', (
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
    final header = find.byKey(const ValueKey('metric-renewals'));
    expect(
      find.descendant(of: header, matching: find.text('¥48.00')),
      findsOneWidget,
    );
    expect(find.text('Synthetic day-12'), findsOneWidget);
    expect(find.text('Synthetic day-14'), findsOneWidget);
    expect(find.text('Synthetic day-15'), findsNothing);
    final more = find.byKey(const ValueKey('finance-renewals-all'));
    await reveal(tester, more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byType(RenewalsPage), findsOneWidget);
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
    final total = tester.widget<FinanceTotalView>(
      find.descendant(of: monthly, matching: find.byType(FinanceTotalView)),
    );
    expect(total.total.formatted, '—');
    expect(total.total.covered, 0);
    expect(total.total.missingFx, 1);
    expect(
      find.text(l10n.financeOriginalSubtotals('EUR 2.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: monthly,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('finance-incomplete')), findsNothing);
    expect(find.text(l10n.r22CostNoFx('CNY')), findsOneWidget);
    expect(
      find.descendant(of: monthly, matching: find.text('—')),
      findsNothing,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('finance-missing-fx'))).height,
      greaterThanOrEqualTo(44),
    );
    await reveal(tester, find.byKey(const ValueKey('finance-split')));
    expect(find.byType(FinanceStackBar), findsNothing);
    expect(find.text('0%'), findsNothing);
    final warning = find.byKey(const ValueKey('finance-missing-fx'));
    await reveal(tester, warning);
    await tester.tap(warning);
    await tester.pumpAndSettle();
    expect(find.byType(FxPage), findsOneWidget);
    expect(ledger.fx.eurToCny, isNull);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const ValueKey('fx-eur')),
        matching: find.byType(EditableText),
      ),
      '7.5',
    );
    await tester.tap(find.text(l10n.save));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('finance-missing-fx')), findsNothing);
    expect(
      find.descendant(of: monthly, matching: find.text('¥15.00')),
      findsOneWidget,
    );
    final rates = find.byKey(const ValueKey('finance-fx-status'));
    expect(tester.getSize(rates).height, greaterThanOrEqualTo(44));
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
            await reveal(tester, find.byKey(const ValueKey('forecast-open')));
            final chart = find.byType(FinanceForecastChart);
            Finder reason(String text) =>
                find.descendant(of: chart, matching: find.text(text));
            final unknown = reason(l10n.r21FinanceRenewalsUnknown);
            final missing = reason(l10n.uiFinanceGapMissingFx(1));
            final unknownAmount = reason(l10n.uiFinanceGapUnknown(1));
            expect(unknown, findsOneWidget);
            expect(missing, findsOneWidget);
            expect(unknownAmount, findsOneWidget);
            expect(reason('¥120.00'), findsOneWidget);
            expect(
              find.descendant(
                of: chart,
                matching: find.textContaining(l10n.r21FinanceKnownPart),
              ),
              findsOneWidget,
            );

            final semantics = tester.ensureSemantics();
            try {
              for (final target in [unknown, missing, unknownAmount]) {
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

            final november = find.byKey(const ValueKey('forecast-2026-11-01'));
            await reveal(tester, november);
            await tester.tap(november);
            await tester.pumpAndSettle();
            expect(reason(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
            expect(reason(l10n.uiFinanceGapMissingFx(1)), findsNothing);
            expect(reason(l10n.uiFinanceGapUnknown(1)), findsNothing);
            expect(reason('¥150.00'), findsOneWidget);
            final open = find.byKey(const ValueKey('forecast-open'));
            await reveal(tester, open);
            await tester.tap(open);
            await tester.pumpAndSettle();
            expect(
              tester.widget<RenewalsPage>(find.byType(RenewalsPage)).month,
              const LedgerDate(2026, 11, 1),
            );
            await reveal(tester, find.text('Synthetic november'));
            expect(find.text('Synthetic november'), findsOneWidget);
            await tester.tap(
              find.byKey(const ValueKey('app-nav-back')).hitTestable(),
            );
            await tester.pumpAndSettle();
            await reveal(tester, find.byKey(const ValueKey('forecast-open')));
            expect(reason('¥150.00'), findsOneWidget);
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
      testWidgets('$language complete forecast basis remains readable at '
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
        await reveal(tester, find.byKey(const ValueKey('forecast-open')));
        final chart = find.byType(FinanceForecastChart);
        final basis = find.descendant(
          of: chart,
          matching: find.text(l10n.uiFinanceForecastBasis),
        );
        await reveal(tester, basis);
        final paragraph = tester.renderObject<RenderParagraph>(basis);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          tester.getRect(basis).right,
          lessThanOrEqualTo(tester.getRect(chart).right),
        );
        await capture(
          tester,
          '$language-light-${size.$1.toInt()}x${size.$2.toInt()}-forecast-basis',
        );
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));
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
        of: renewals,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await capture(tester, 'en-light-320x2-renewals-unknown');

    await tester.tap(renewals);
    await tester.pumpAndSettle();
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

    await reveal(tester, find.byKey(const ValueKey('forecast-open')));
    final chart = find.byType(FinanceForecastChart);
    expect(
      find.descendant(of: chart, matching: find.text('—')),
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
    final bar = find.byKey(const ValueKey('forecast-2026-10-01'));
    expect(tester.getSize(bar).height, 48);
    final barSemantics = tester.widget<Semantics>(
      find.ancestor(of: bar, matching: find.byType(Semantics)).first,
    );
    expect(barSemantics.properties.label, contains('—'));
    await tester.tap(find.byKey(const ValueKey('forecast-open')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<RenewalsPage>(find.byType(RenewalsPage)).month,
      const LedgerDate(2026, 10, 1),
    );
    expect(
      find.text(l10n.financeTotalAmount('no', '—', 'CNY')),
      findsOneWidget,
    );
    expect(find.text(l10n.financeCoverage(0, 0, 0)), findsNothing);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('¥120.00')),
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
        of: renewals,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await tester.tap(renewals);
    await tester.pumpAndSettle();
    expect(find.text(l10n.r21FinanceKnownPart), findsOneWidget);
    expect(find.text(l10n.r21FinanceRenewalsUnknown), findsOneWidget);
    expect(find.text('Synthetic known'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-nav-back')).hitTestable());
    await tester.pumpAndSettle();
    await reveal(tester, find.byKey(const ValueKey('forecast-open')));
    final chart = find.byType(FinanceForecastChart);
    expect(
      find.descendant(
        of: chart,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chart, matching: find.text('¥120.00')),
      findsOneWidget,
    );
    final bar = find.byKey(const ValueKey('forecast-2026-10-01'));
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renewals,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));
    await reveal(tester, renewals);
    expect(
      find.descendant(of: renewals, matching: find.text('¥0.00')),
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
      final renewals = find.byKey(const ValueKey('metric-renewals'));
      await reveal(tester, renewals);
      expect(
        find.descendant(of: renewals, matching: find.text('¥0.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: renewals,
          matching: find.text(l10n.r21FinanceRenewalsUnknown),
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

  testWidgets('one sheet stages currency and a long list of groups', (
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

    Finder keyed(String key) => find.byKey(ValueKey(key));
    Future<void> tap(Finder target) async {
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final filter = keyed('finance-filter');
    final apply = keyed('finance-filter-apply');
    final usd = find.descendant(
      of: keyed('finance-currency'),
      matching: find.text('USD'),
    );
    final lastRow = keyed('finance-group-${last.id}');
    final scoped = find.descendant(
      of: summary,
      matching: find.textContaining(last.name),
    );
    await tap(filter);
    await tap(usd);
    expect(lastRow, findsNothing);
    await tester.scrollUntilVisible(
      lastRow,
      250,
      scrollable: find.descendant(
        of: keyed('finance-filter-list'),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    await tap(lastRow);
    expect(ledger.fx.displayCurrency, 'CNY');
    await tap(apply);
    expect(scoped, findsOneWidget);
    final fx = await store.fxSettings();
    expect(fx.displayCurrency, 'USD');
    expect(fx.usdToCny, '7.1');
    expect(fx.eurToCny, isNull);
    expect(fx.rateDate, rateDate);

    await tap(filter);
    expect(
      find.descendant(of: lastRow, matching: find.byIcon(Icons.check_rounded)),
      findsOneWidget,
    );
    await tap(keyed('finance-group-all'));
    await tap(
      find.descendant(
        of: keyed('finance-currency'),
        matching: find.text('EUR'),
      ),
    );
    await tap(keyed('app-sheet-close'));
    expect(scoped, findsOneWidget);
    expect(ledger.fx.displayCurrency, 'USD');
    expect((await store.fxSettings()).displayCurrency, 'USD');
    await tap(filter);
    await tap(keyed('finance-group-all'));
    await tap(apply);
    expect(scoped, findsNothing);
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));

    Future<void> selectGroup(String id) async {
      await tester.tap(find.byKey(const ValueKey('finance-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('finance-group-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('finance-filter-apply')));
      await tester.pumpAndSettle();
      await reveal(tester, renewals);
    }

    await reveal(tester, renewals);
    expect(
      find.descendant(
        of: renewals,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsOneWidget,
    );
    await selectGroup(datedGroup);
    expect(
      find.descendant(of: renewals, matching: find.text('¥120.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renewals,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsNothing,
    );
    await selectGroup(undatedGroup);
    expect(
      find.descendant(of: renewals, matching: find.text('—')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renewals,
        matching: find.text(l10n.r21FinanceRenewalsUnknown),
      ),
      findsOneWidget,
    );
    await tester.tap(renewals);
    await tester.pumpAndSettle();
    expect(
      tester.widget<RenewalsPage>(find.byType(RenewalsPage)).groupId,
      undatedGroup,
    );
    expect(find.text(l10n.financeNoKnownRenewals), findsOneWidget);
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
                final bounds = tester.getRect(split);
                for (var i = 0; i < labels.length; i++) {
                  final target = label(labels[i]);
                  expect(target, findsOneWidget);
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
                    reason: labels[i],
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
                      greaterThanOrEqualTo(
                        (i == 0 ? bounds.left : bounds.center.dx) - .5,
                      ),
                    );
                    expect(
                      origin.dx + box.right,
                      lessThanOrEqualTo(
                        (i == 0 ? bounds.center.dx : bounds.right) + .5,
                      ),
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
              final vendorSlice = find.byKey(
                const ValueKey('finance-slice-vendor-legacy:East provider'),
              );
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
              final groupSlice = find.byKey(
                ValueKey('finance-slice-group-${west.id}'),
              );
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
              expect(
                find.byKey(
                  const ValueKey('finance-slice-vendor-legacy:East provider'),
                ),
                findsOneWidget,
              );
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
    final maximum = find.byKey(
      const ValueKey('finance-slice-vendor-legacy:Maximum provider'),
    );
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
    final ordinary = find.byKey(
      const ValueKey('finance-slice-vendor-legacy:Ordinary provider'),
    );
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
    expect(find.byKey(const ValueKey('finance-incomplete')), findsNothing);
    expect(
      find.descendant(
        of: monthly,
        matching: find.textContaining(l10n.r21FinanceKnownPart),
      ),
      findsNothing,
    );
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
    final renewals = find.byKey(const ValueKey('metric-renewals'));
    await reveal(tester, renewals);
    await tester.tap(renewals);
    await tester.pumpAndSettle();
    expect(find.byType(RenewalsPage), findsOneWidget);
    expect(find.text('Synthetic cny'), findsOneWidget);
    expect(find.textContaining('Approx.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets('${brightness.name} summary interaction layers keep contrast', (
      tester,
    ) async {
      await seed();
      await mount(tester, language: 'en', brightness: brightness);
      final previous = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = previous);

      for (final key in ['metric-monthly', 'metric-value']) {
        final target = find.byKey(ValueKey(key));
        await reveal(tester, target);
        final mouse = await tester.createGesture(
          kind: ui.PointerDeviceKind.mouse,
        );
        await mouse.addPointer(location: Offset.zero);
        Focus.of(
          tester.element(
            find.descendant(
              of: target,
              matching: find.byType(FinanceTotalView),
            ),
          ),
        ).requestFocus();
        await mouse.moveTo(tester.getCenter(target));
        await tester.pumpAndSettle();
        final focused = await backgroundPixel(tester, target);
        // Text on the tile (plus hover / focus layers) stays legible.
        final text = AppPalette.of(brightness).text;
        expect(_contrast(text, focused), greaterThanOrEqualTo(4.5));
        await capture(tester, '${brightness.name}-$key-focused-hovered');

        await mouse.down(tester.getCenter(target));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final pressed = await backgroundPixel(tester, target);
        expect(_contrast(text, pressed), greaterThanOrEqualTo(4.5));
        await capture(tester, '${brightness.name}-$key-pressed');
        await mouse.cancel();
        await mouse.removePointer();
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(find.byType(FinanceDetailPage), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('${brightness.name} empty summary uses the same theme roles', (
      tester,
    ) async {
      await mount(tester, language: 'en', brightness: brightness);
      await reveal(tester, find.byKey(const ValueKey('metric-monthly')));
      checkColors(tester, brightness);
      final l10n = AppLocalizations.of(tester.element(summary));
      expect(
        find.descendant(
          of: summary,
          matching: find.text(l10n.financeNoServersInRange),
        ),
        findsOneWidget,
      );
      expect(find.text('¥0.00'), findsNothing);
      final totals = tester.widgetList<FinanceTotalView>(
        find.descendant(of: summary, matching: find.byType(FinanceTotalView)),
      );
      for (final total in totals) {
        expect(total.total.total, 0);
        expect(total.total.unknown, 0);
        expect(total.total.missingFx, 0);
      }
      await capture(tester, 'en-${brightness.name}-empty');
    });
  }
}
