import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/settings/reminder_page.dart';
import 'package:vps_tell_you/settings/reminder_scheduler.dart';
import 'package:vps_tell_you/settings/settings_page.dart';

import 'support/reminder_platform.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12);
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late FakeReminderPlatform platform;

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('detail-term-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite',
      clock: () => now,
    );
    platform = FakeReminderPlatform()..capacity = 1;
    ledger = LedgerController(
      store,
      clock: () => now,
      reminderPlatform: platform,
    );
    for (final (id, day) in [('one', 5), ('two', 25)]) {
      await store.saveServer(
        ServerRecord(
          id: id,
          name: id,
          vendor: '',
          createdAt: now,
          updatedAt: now,
          billing: BillingKind.prepaid,
          amountMinor: 36000,
          currency: 'CNY',
          dueDate: LedgerDate(2027, 1, day),
        ),
        isNew: true,
      );
    }
    await ledger.refresh();
    await ledger.reminders.reconcile();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Finder row(String key) => find.byKey(ValueKey(key));
  Future<void> mount(
    WidgetTester tester, {
    String id = 'one',
    String locale = 'zh',
    bool settings = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: settings
            ? SettingsPage(controller: ledger)
            : ServerDetail(controller: ledger, id: id),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> show(WidgetTester tester, String key) async {
    await tester.scrollUntilVisible(
      row(key),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await show(tester, key);
    await tester.tap(row(key));
    await tester.pumpAndSettle();
  }

  testWidgets('date, price, payment and inline valuation precede reminders', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('到期 2027-01-05'), findsOneWidget);
    expect(find.text('还有 24 天'), findsOneWidget);
    expect(find.text('¥360.00'), findsOneWidget);
    await show(tester, 'server-quick-payment');
    expect(find.text('记录已付款').hitTestable(), findsOneWidget);
    expect(row('server-valuation'), findsOneWidget);
    await show(tester, 'server-reminder');
    expect(find.text('继续使用 · 提前 7 天、提前 3 天、提前 1 天 · 09:00'), findsOneWidget);
    expect(find.text('剩余价值'), findsOneWidget);
    await tap(tester, 'server-valuation');
    expect(find.byType(CalculatorPage), findsOneWidget);
  });
  testWidgets('advance reminders stay distinct from the due date', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.saveReminderRule(
        ledger.reminderFor('one')!.copyWith(leadDays: [7, 1, 0]),
      );
      await ledger.refresh();
    });
    await mount(tester, locale: 'en');
    expect(find.text('Due 2027-01-05'), findsOneWidget);
    expect(find.text('24 days left'), findsOneWidget);
    await show(tester, 'server-reminder');
    expect(
      find.text(
        'Keep using · 7 days before, 1 day before, On the due date · 09:00',
      ),
      findsOneWidget,
    );
  });
  for (final (key, page) in [
    ('server-quick-payment', PaymentForm),
    ('server-payments', PaymentListPage),
    ('server-reminder', ReminderPage),
  ]) {
    testWidgets('$key opens without a disclosure', (tester) async {
      await mount(tester);
      await tap(tester, key);
      expect(find.byType(page), findsOneWidget);
    });
  }
  testWidgets(
    'coverage uses verified pending requests per server and links to notifications',
    (tester) async {
      await mount(tester);
      await show(tester, 'server-reminder');
      expect(find.text('已安排 1 · 未覆盖 2'), findsOneWidget);
      await mount(tester, id: 'two');
      expect(find.text('已安排 0 · 未覆盖 3'), findsOneWidget);
      await tap(tester, 'server-reminder-issue');
      expect(find.byType(NotificationPage), findsOneWidget);
    },
  );
  testWidgets(
    'healthy and disabled rules are quiet; failed sync does not reuse stale counts',
    (tester) async {
      platform.capacity = 3;
      await tester.runAsync(ledger.reminders.reconcile);
      await mount(tester);
      await show(tester, 'server-reminder');
      expect(ledger.reminders.notCovered, hasLength(3));
      expect(row('server-reminder-issue'), findsNothing);
      platform.failSchedule = true;
      await tester.runAsync(ledger.reminders.reconcile);
      await tester.pumpAndSettle();
      expect(find.textContaining('安排未核实'), findsOneWidget);
      expect(find.textContaining('未覆盖'), findsNothing);
      platform.permissionValue = ReminderPermission.denied;
      await tester.runAsync(ledger.reminders.reconcile);
      await tester.pumpAndSettle();
      expect(find.text('通知权限未开启'), findsOneWidget);
      await tester.runAsync(() async {
        await store.saveReminderRule(
          ledger.reminderFor('one')!.copyWith(enabled: false),
        );
        await ledger.refresh();
        await ledger.reminders.reconcile();
      });
      await tester.pumpAndSettle();
      expect(row('server-reminder-issue'), findsNothing);
      expect(find.textContaining('提醒已关闭'), findsOneWidget);
    },
  );
  testWidgets(
    'settings reports global coverage and retains the notification route',
    (tester) async {
      await mount(tester, settings: true);
      expect(find.text('通知与提醒'), findsOneWidget);
      expect(find.text('已安排 1 · 未覆盖 5'), findsOneWidget);
      await tap(tester, 'settings-notifications');
      expect(find.byType(NotificationPage), findsOneWidget);
    },
  );
}
