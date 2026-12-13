import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_detail_pages.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/payment_detail_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/reminder_platform.dart';

void main() {
  final now = DateTime(2027, 2, 1, 12);
  const due = LedgerDate(2027, 2, 1);
  const next = LedgerDate(2027, 3, 1);
  late LedgerStore store;
  late LedgerController ledger;
  late ServerRecord server;
  late String group;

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
    await store.saveGroup('Production');
    group = (await store.groups()).single.id;
    await store.saveServer(
      ServerRecord(
        id: 'monthly',
        name: 'Monthly',
        vendor: '',
        groupId: group,
        billing: BillingKind.prepaid,
        cycleMonths: 1,
        amountMinor: 1200,
        dueDate: due,
        startDate: const LedgerDate(2027, 1, 1),
        createdAt: now,
        updatedAt: now,
      ),
      isNew: true,
    );
    await ledger.refresh();
    server = ledger.records.single;
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
  });

  Future<void> mount(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(ValueKey(value));
  Finder event(LedgerDate date) => key('renewal-monthly-$date');
  Finder action(LedgerDate date) => key('renewal-payment-monthly-$date');
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.drag(target, const Offset(125, 0));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'scoped preview saves the real term and View record survives sheet disposal',
    (tester) async {
      await mount(tester, FinancePage(controller: ledger));
      await tap(tester, key('finance-filter'));
      await tap(tester, key('finance-group-$group'));
      await tap(tester, key('finance-filter-apply'));
      await swipe(tester, key('finance-renewal-monthly-$next'));
      expect(action(next), findsNothing);
      await swipe(tester, key('finance-renewal-monthly'));
      await tap(tester, action(due));
      final form = tester.widget<PaymentForm>(find.byType(PaymentForm));
      expect(form.groupId, group);
      expect(form.server, same(server));
      await tap(tester, key('pay-confirm'));
      await tap(tester, key('save-payment'));
      expect(find.byType(PaymentForm, skipOffstage: false), findsNothing);
      final saved = ledger.payments.single;
      expect((saved.serverId, saved.from, saved.until), (server.id, due, next));
      await tap(tester, find.text('View record'));
      final detail = tester.widget<PaymentDetailPage>(
        find.byType(PaymentDetailPage),
      );
      expect((detail.id, detail.groupId), (saved.id, group));
      expect(key('payment-edit'), findsOneWidget);
      await ledger.deleteGroup(group);
      await tester.pumpAndSettle();
      expect(key('payment-edit'), findsNothing);
      expect(find.textContaining(server.name), findsNothing);
    },
  );

  testWidgets(
    'calendar and list never transfer an open action between projected and actual dates',
    (tester) async {
      await mount(tester, RenewalsPage(controller: ledger, groupId: group));
      await swipe(tester, event(due));
      expect(action(due), findsOneWidget);
      await tap(tester, find.text('Calendar'));
      await tap(tester, key('renewal-day-$due'));
      await swipe(tester, event(due));
      await tap(tester, action(due));
      expect(
        tester.widget<PaymentForm>(find.byType(PaymentForm)).groupId,
        group,
      );
      Navigator.pop(tester.element(find.byType(PaymentForm)));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Clear date'));
      await swipe(tester, event(due));
      final payment = await store.recordPayment(
        id: 'first',
        server: server,
        expectedGroupId: group,
        amount: server.money!,
        paidDate: due,
        cycleCount: 1,
        until: next,
        confirmed: true,
      );
      await ledger.refresh();
      await tester.pumpAndSettle();
      expect(event(due), findsNothing);
      expect(action(next), findsNothing);
      await swipe(tester, event(next));
      expect(action(next), findsOneWidget);
      await store.deletePayment(
        original: payment,
        rollbackRenewal: true,
        expectedServerRevision: ledger.records.single.revision,
        expectedGroupId: group,
      );
      await ledger.refresh();
      await tester.pumpAndSettle();
      await swipe(tester, event(next));
      expect(action(next), findsNothing);
      await tap(tester, event(next));
      expect(find.text('Projected renewal: $next'), findsOneWidget);
      await ledger.deleteGroup(group);
      await tester.pumpAndSettle();
      expect(find.text('Server Details'), findsNothing);
      expect(find.textContaining(server.name), findsNothing);
      await tap(tester, key('app-sheet-close'));
      expect(find.byType(ServerDetail), findsNothing);
      expect(find.byType(PaymentForm), findsNothing);
    },
  );

  testWidgets(
    'custom action opens the same form; read-only and stale events cannot submit',
    (tester) async {
      await mount(tester, RenewalsPage(controller: ledger, groupId: group));
      final id = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Record Payment'),
      );
      final node = tester.getSemantics(event(due));
      expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
      expect(
        tester
            .getSemantics(event(next))
            .getSemanticsData()
            .customSemanticsActionIds,
        isNot(contains(id)),
      );
      node.owner!.performAction(node.id, ui.SemanticsAction.customAction, id);
      await tester.pumpAndSettle();
      expect(
        tester.widget<PaymentForm>(find.byType(PaymentForm)).server,
        same(server),
      );
      await tap(tester, key('pay-confirm'));
      await store.setFavorite(server, true);
      await ledger.refresh();
      await tester.pumpAndSettle();
      expect(key('save-payment'), findsNothing);
      Navigator.pop(tester.element(find.byType(PaymentForm)));
      await tester.pumpAndSettle();
      ledger.refreshFailed = true;
      await mount(tester, RenewalsPage(controller: ledger, groupId: group));
      await swipe(tester, event(due));
      expect(action(due), findsNothing);
      expect(
        tester
            .getSemantics(event(due))
            .getSemanticsData()
            .customSemanticsActionIds,
        isNot(contains(id)),
      );
      expect(await store.payments(), isEmpty);
    },
  );

  testWidgets(
    'ordinary tap keeps server detail and its existing payment shortcut in scope',
    (tester) async {
      await mount(tester, RenewalsPage(controller: ledger, groupId: group));
      await tap(tester, event(due));
      expect(find.byType(ServerDetail), findsOneWidget);
      await tap(tester, key('server-quick-payment'));
      expect(
        tester.widget<PaymentForm>(find.byType(PaymentForm)).groupId,
        group,
      );
      await ledger.deleteGroup(group);
      await tester.pumpAndSettle();
      expect(key('save-payment'), findsNothing);
      Navigator.pop(tester.element(find.byType(PaymentForm)));
      await tester.pumpAndSettle();
      expect(find.byType(ServerDetail), findsNothing);
      expect(find.textContaining(server.name), findsNothing);
    },
  );

  test(
    'group is checked inside both the write and idempotent replay transactions',
    () async {
      Future<void> record(
        String id,
        String expected,
        ServerRecord snapshot,
      ) async {
        await store.recordPayment(
          id: id,
          server: snapshot,
          expectedGroupId: expected,
          amount: server.money!,
          paidDate: due,
          cycleCount: 1,
          until: next,
          confirmed: true,
        );
      }

      final conflict = throwsA(isA<LedgerConflict>());
      await expectLater(record('pay', '', server), conflict);
      final stale = ServerRecord.fromMap({
        ...server.toMap(),
        'due_date': next.toString(),
      });
      await expectLater(record('pay', group, stale), conflict);
      expect(await store.payments(), isEmpty);
      await record('pay', group, server);
      await record('pay', group, server);
      await expectLater(record('other', group, server), conflict);
      await store.deleteGroup(group);
      await expectLater(record('pay', group, server), conflict);
      await expectLater(record('pay', '', server), conflict);
      expect((await store.payments()).length, 1);
      expect((await store.servers()).single.dueDate, next);
    },
  );

  testWidgets(
    'ungrouped forecast uses the live server and rejects archived retries',
    (tester) async {
      await ledger.deleteGroup(group);
      final ungrouped = ledger.records.single;
      await mount(
        tester,
        RenewalsPage(controller: ledger, groupId: '', month: due),
      );
      await swipe(tester, event(due));
      await tap(tester, action(due));
      final form = tester.widget<PaymentForm>(find.byType(PaymentForm));
      expect(form.groupId, '');
      expect(form.server, same(ungrouped));
      await tap(tester, key('pay-confirm'));
      await tap(tester, key('save-payment'));
      final saved = ledger.payments.single;
      await store.archive(ledger.records.single);
      await expectLater(
        store.recordPayment(
          id: saved.id,
          server: ungrouped,
          expectedGroupId: '',
          amount: saved.amount,
          paidDate: due,
          cycleCount: 1,
          until: next,
          confirmed: true,
        ),
        throwsA(isA<LedgerConflict>()),
      );
    },
  );
}
