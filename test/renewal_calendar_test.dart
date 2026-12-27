import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_cards.dart';
import 'package:vps_tell_you/finance/finance_detail_pages.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/finance_widgets.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/refresh_failure_notice.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

class _Store extends Fake implements LedgerStore {}

class _Ledger extends LedgerController {
  _Ledger() : super(_Store(), clock: () => DateTime(2027, 1, 31));
  void changed() => notifyListeners();
}

void main() {
  const jan = LedgerDate(2027, 1, 31);
  const feb = LedgerDate(2027, 2, 28);
  const march = LedgerDate(2027, 3, 1);
  late _Ledger ledger;

  ServerRecord server(
    String id,
    LedgerDate? date, {
    String group = 'g',
    int cycle = 12,
    String currency = 'USD',
  }) => ServerRecord(
    id: id,
    name: id,
    vendor: '',
    groupId: group,
    billing: BillingKind.prepaid,
    currency: currency,
    amountMinor: 1200,
    cycleMonths: cycle,
    dueDate: date,
    createdAt: DateTime(2027),
    updatedAt: DateTime(2027),
  );

  setUp(() {
    ledger = _Ledger()
      ..groups = [const ServerGroup(id: 'g', name: 'Group', position: 0)]
      ..fx = const FxSettings(displayCurrency: 'USD')
      ..records = [
        server('monthly', jan, cycle: 1),
        server('annual', feb),
        server('last', march),
        server('outside', march.addDays(1)),
        server('expired', jan.addDays(-1)),
        server('other', feb, group: 'other'),
      ];
  });
  tearDown(() => ledger.dispose());

  Finder day(LedgerDate date) => find.byKey(ValueKey('renewal-day-$date'));
  Finder event(String id, LedgerDate date) =>
      find.byKey(ValueKey('renewal-$id-$date'));
  Future<void> mount(
    WidgetTester tester, {
    bool fromLedger = false,
    LedgerDate? month,
    String language = 'en',
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(scale > 1 ? 320 : 390, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: fromLedger
            ? FinancePage(controller: ledger)
            : RenewalsPage(controller: ledger, groupId: 'g', month: month),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'ledger calendar opens the selected group directly in month view',
    (tester) async {
      await mount(tester, fromLedger: true);
      await tap(tester, find.byKey(const ValueKey('finance-group-pill')));
      await tap(tester, find.byKey(const ValueKey('finance-group-g')));
      await tap(tester, find.text('Calendar').first);
      expect(
        find.byKey(const ValueKey('ledger-renewal-calendar')),
        findsOneWidget,
      );
      expect(find.byType(RenewalsPage), findsNothing);
      await tap(tester, day(jan));
      expect(find.text(r'$12.00 USD'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('calendar-month-1')));
      await tap(tester, day(feb));
      expect(find.text(r'$24.00 USD'), findsOneWidget);
      for (final id in ['monthly', 'annual', 'other']) {
        expect(
          find.byKey(ValueKey('calendar-event-$id-$feb')),
          id == 'other' ? findsNothing : findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    '30 days span three months; day filter keeps scope total, expired review and projection sheet',
    (tester) async {
      await mount(tester);
      expect(day(jan), findsNothing);
      expect(event('monthly', jan), findsOneWidget);
      expect(find.text(r'$48.00 USD'), findsOneWidget);
      await tap(tester, find.text('Calendar'));
      expect(find.text('January 2027'), findsOneWidget);
      expect(
        tester.getCenter(day(jan)).dx,
        closeTo(tester.getCenter(find.text('S').first).dx, .1),
      );
      await tap(tester, day(jan.addDays(-1)));
      expect(find.text('Clear date'), findsNothing);
      final next = find.byTooltip('Next month');
      await tap(tester, next);
      expect(find.text('×2'), findsOneWidget);
      expect(tester.getSemantics(day(feb)).label, contains('2 renewals'));
      await tap(tester, day(feb));
      expect(find.text('2027-02-28 · 2 renewals'), findsOneWidget);
      expect(find.text(r'$24.00 USD'), findsOneWidget);
      expect(find.text(r'$48.00 USD'), findsOneWidget);
      expect(event('monthly', jan), findsNothing);
      expect(event('annual', feb), findsOneWidget);
      expect(event('other', feb), findsNothing);
      expect(find.text('Assumes prior renewal'), findsOneWidget);
      expect(find.text('expired'), findsOneWidget);
      await tap(tester, event('monthly', feb));
      expect(find.text('Projected renewal: 2027-02-28'), findsOneWidget);
      await tap(tester, find.byKey(const ValueKey('app-sheet-close')));
      await tap(tester, find.text('Clear date'));
      expect(event('monthly', jan), findsOneWidget);
      await tap(tester, next);
      expect(find.text('March 2027'), findsOneWidget);
      await tap(tester, day(march.addDays(1)));
      expect(find.text('Clear date'), findsNothing);
      await tap(tester, day(march));
      expect(event('last', march), findsOneWidget);
      expect(event('annual', feb), findsNothing);
      await tap(tester, event('last', march));
      expect(tester.widget<ServerDetail>(find.byType(ServerDetail)).id, 'last');
      await tap(tester, find.byKey(const ValueKey('app-nav-back')));
      await tap(tester, find.text('List'));
      expect(event('annual', feb), findsOneWidget);
      expect(day(march), findsNothing);
    },
  );

  testWidgets(
    'one forecast month uses local week start, retains FX gaps and updates selected day on refresh',
    (tester) async {
      ledger.records = [
        ...ledger.records,
        server('eur', feb, currency: 'EUR'),
        server('missing', null),
      ];
      await mount(
        tester,
        month: const LedgerDate(2027, 2, 1),
        language: 'zh',
        scale: 2,
      );
      await tap(tester, find.text('日历'));
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      expect(day(march), findsNothing);
      expect(day(jan), findsNothing);
      final monday = day(const LedgerDate(2027, 2, 1));
      expect(
        tester.getCenter(monday).dx,
        closeTo(tester.getCenter(find.text('一')).dx, .1),
      );
      expect(find.text('×3'), findsOneWidget);
      await tap(tester, monday);
      expect(find.textContaining('暂无已知续费'), findsOneWidget);
      expect(find.textContaining('—'), findsWidgets);
      await tap(tester, day(feb));
      FinanceTotal subtotal() => tester
          .widgetList<FinanceTotalView>(find.byType(FinanceTotalView))
          .last
          .total;
      expect(subtotal().missingFx, 1);
      expect(subtotal().total, 3);
      expect(find.text('已知部分'), findsNWidgets(2));
      ledger
        ..fx = const FxSettings(
          displayCurrency: 'CNY',
          usdToCny: '7',
          eurToCny: '8',
        )
        ..records = [server('eur', feb, currency: 'EUR')]
        ..refreshFailed = true
        ..changed();
      await tester.pumpAndSettle();
      expect(find.byType(RefreshFailureNotice), findsOneWidget);
      expect(subtotal().formatted, '¥96.00');
      expect(find.text('×1'), findsOneWidget);
      await tap(tester, find.text('清除选日'));
      expect(find.byType(FinanceTotalView), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '30-day shortcut ignores the saved sixth-month date but keeps the group',
    (tester) async {
      await mount(tester, fromLedger: true);
      await tap(tester, find.byKey(const ValueKey('finance-group-pill')));
      await tap(tester, find.byKey(const ValueKey('finance-group-g')));
      await tap(tester, find.text('Calendar'));
      await tap(tester, find.byKey(const ValueKey('calendar-month-5')));
      const june = LedgerDate(2027, 6, 30);
      await tap(tester, day(june));
      expect(find.text('2027-06-30 · 1 renewal'), findsOneWidget);
      await tap(tester, find.text('Overview'));
      await tap(tester, find.text('Due <30d'));
      expect(find.byType(RenewalsPage), findsOneWidget);
      expect(find.text(r'$48.00 USD'), findsOneWidget);
      for (final (id, date) in [
        ('monthly', jan),
        ('monthly', feb),
        ('annual', feb),
        ('last', march),
      ]) {
        expect(event(id, date), findsOneWidget);
      }
      expect(event('other', feb), findsNothing);
      expect(event('outside', march.addDays(1)), findsNothing);
      await tap(tester, find.byKey(const ValueKey('app-nav-back')));
      await tap(tester, find.text('Calendar'));
      expect(find.text('June 2027'), findsOneWidget);
      expect(find.text('2027-06-30 · 1 renewal'), findsOneWidget);
      expect(tester.widget<Semantics>(day(june)).properties.selected, isTrue);
    },
  );

  testWidgets(
    'embedded ledger calendar builds only visible rows for 120 renewals',
    (tester) async {
      ledger.records = [
        for (var i = 0; i < 120; i++)
          server('node${i.toString().padLeft(3, '0')}', jan),
      ];
      await mount(tester, fromLedger: true);
      await tap(tester, find.text('Calendar'));
      expect(find.text('×120'), findsOneWidget);
      final rows = find.byType(FinanceRenewalRow);
      expect(rows.evaluate().length, inExclusiveRange(0, 40));
      final last = find.byKey(ValueKey('calendar-event-node119-$jan'));
      expect(last, findsNothing);
      await tester.scrollUntilVisible(
        last,
        700,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 100,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: last, matching: find.text('node119')).hitTestable(),
        findsOneWidget,
      );
      expect(rows.evaluate().length, inExclusiveRange(0, 40));
      expect(find.text('node000'), findsNothing);
    },
  );

  testWidgets('selected day keeps large lists lazy', (tester) async {
    ledger.records = [for (var i = 0; i < 120; i++) server('node$i', jan)];
    await mount(tester);
    await tap(tester, find.text('Calendar'));
    expect(find.text('×120'), findsOneWidget);
    await tap(tester, day(jan));
    final last = event('node99', jan);
    expect(last, findsNothing);
    await tester.scrollUntilVisible(
      last,
      700,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 100,
    );
    expect(last, findsOneWidget);
    expect(find.byType(AppGroupedRow).evaluate().length, lessThan(40));
  });
}
