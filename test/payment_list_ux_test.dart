import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_widgets.dart';
import 'package:vps_tell_you/finance/payment_detail_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';

import 'support/reminder_platform.dart';

void main() {
  final now = DateTime(2026, 10, 7, 12);
  late LedgerStore store;
  late LedgerController ledger;

  setUp(() async {
    sqfliteFfiInit();
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => now,
    );
    ledger = LedgerController(
      store,
      clock: () => now,
      reminderPlatform: FakeReminderPlatform()..supported = false,
    );
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
  });

  PaymentRecord bill(
    String name,
    int age, {
    bool deleted = false,
    String currency = 'CNY',
  }) => PaymentRecord(
    id: name,
    accountLabel: name,
    targetName: name,
    amount: Money(currency, 12345),
    paidDate: LedgerDate.today(now).addDays(-age),
    createdAt: now,
    voidedAt: deleted ? now : null,
  );

  Future<AppLocalizations> mount(
    WidgetTester tester, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(320, 844);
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
        home: PaymentListPage(controller: ledger, period: PaymentPeriod.month),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byType(PaymentListPage)));
  }

  testWidgets('empty week and deleted-only week have distinct states', (
    tester,
  ) async {
    ledger.payments = [bill('Earlier', 7), bill('Hosting', 6, deleted: true)];
    final l10n = await mount(tester);
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.text(l10n.financeCoverage(1, 1, 0)), findsNothing);
    expect(
      find.textContaining(l10n.financeValidPaymentsNote(1)),
      findsOneWidget,
    );
    final control = find.byKey(const ValueKey('payment-period'));
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.r3FinancePeriodWeek));
    await tester.pumpAndSettle();
    expect(find.text('Earlier'), findsNothing);
    expect(find.byType(AppEmptyState), findsOneWidget);
    expect(find.text(l10n.financeNoPaymentsInRange), findsOneWidget);
    expect(find.textContaining('2026-10-01'), findsOneWidget);
    final voided = find.byKey(const ValueKey('payment-voided'));
    expect(
      tester.getSemantics(voided),
      isSemantics(hasToggledState: true, isToggled: false),
    );
    await tester.tap(voided);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(voided),
      isSemantics(hasToggledState: true, isToggled: true),
    );
    expect(find.text('Hosting'), findsOneWidget);
    expect(find.text(l10n.uiFinanceVoidedPill), findsOneWidget);
    expect(
      find.textContaining(l10n.financeValidPaymentsNote(0)),
      findsOneWidget,
    );
    expect(find.byType(FinanceTotalView), findsNothing);
    expect(find.byType(AppEmptyState), findsNothing);
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.r3FinancePeriodMonth));
    await tester.pumpAndSettle();
    expect(find.text('Hosting'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
    expect(
      tester
          .widget<FinanceTotalView>(find.byType(FinanceTotalView))
          .total
          .total,
      1,
    );
  });

  testWidgets('a missing payment rate keeps coverage and both native amounts', (
    tester,
  ) async {
    ledger.payments = [bill('Local', 1), bill('Foreign', 2, currency: 'EUR')];
    final l10n = await mount(tester);
    expect(find.text(l10n.financeCoverage(1, 2, 1)), findsOneWidget);
    expect(
      find.text(l10n.financeOriginalSubtotals('CNY 123.45 · EUR 123.45')),
      findsOneWidget,
    );
    expect(find.text(l10n.financeMissingFxExcluded), findsOneWidget);
  });

  testWidgets('long names wrap above the amount and still open details', (
    tester,
  ) async {
    final payment = bill('Regional billing account for production servers', 1);
    ledger.payments = [payment];
    await mount(tester, scale: 2);
    final row = find.byKey(ValueKey('payment-${payment.id}'));
    await tester.scrollUntilVisible(
      row,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final amount = find.descendant(
      of: row,
      matching: find.text('${payment.amount.formatted} CNY'),
    );
    expect(
      tester.getTopLeft(amount).dy,
      greaterThanOrEqualTo(
        tester.getBottomLeft(find.text(payment.targetName)).dy,
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(amount);
    await tester.tap(amount);
    await tester.pumpAndSettle();
    expect(find.byType(PaymentDetailPage), findsOneWidget);
  });
}
