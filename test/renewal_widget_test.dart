import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/finance_snapshot.dart';
import 'package:vps_tell_you/finance/renewal_widget.dart';
import 'package:vps_tell_you/home_shell.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';

void main() {
  late LedgerController c;
  late DateTime now;
  setUp(() async {
    now = DateTime(2027, 2, 1, 12);
    sqfliteFfiInit();
    final store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => now,
    );
    c = LedgerController(store, clock: () => now);
  });
  tearDown(() async {
    c.dispose();
    await c.store.close();
  });

  ServerRecord record(
    int days, {
    String currency = 'CNY',
    int? cost = 100,
    bool archived = false,
  }) => ServerRecord(
    id: 'private-id-$days',
    name: 'private-name',
    vendor: 'private-vendor',
    host: '192.0.2.1',
    notes: 'private-note',
    billing: BillingKind.prepaid,
    currency: currency,
    amountMinor: cost,
    cycleMonths: 1,
    dueDate: c.today.addDays(days),
    archivedAt: archived ? now : null,
    createdAt: now,
    updatedAt: now,
  );

  test('widget snapshot matches rolling ledger dates without identifiers', () {
    c.records = [
      for (final d in [-1, 0, 6, 7, 29, 30]) record(d),
      record(1, archived: true),
    ];
    final json = renewalWidgetSnapshot(c, 'zh');
    expect(json, isNot(contains('private')));
    expect(json, isNot(contains('192.0.2.1')));
    final days = jsonDecode(json)['days'] as List;
    expect(days, hasLength(7));
    expect(days.first['due'], 2);
    expect(days.first['review'], 1);
    expect(days[1]['due'], 2);
    expect(days[1]['review'], 2);
    for (final day in days) {
      final scope = FinanceScope.of(c, null);
      expect(day['date'], '${c.today}');
      expect(day['amount'], scope.renewals.formatted);
      expect(day['items'], hasLength(3));
      expect(
        (day['items'] as List).map((item) => item['date']),
        scope.events.take(3).map((event) => '${event.date}'),
      );
      now = now.add(const Duration(days: 1));
    }
  });

  test(
    'widget distinguishes unknown, missing FX, free and hypothetical events',
    () {
      Map day() =>
          jsonDecode(renewalWidgetSnapshot(c, 'en'))['days'].first as Map;
      c.records = [record(0, cost: 0)];
      expect(day()['amount'], '¥0.00');
      expect(day()['items'][1]['projected'], true);
      c.records = [record(5), record(6, cost: null)];
      expect(day()['amount'], isNull);
      c.records = [record(5), record(6, currency: 'USD')];
      expect(day()['amount'], isNull);
      c.fx = FxSettings(usdToCny: '7', rateDate: c.today);
      expect(day()['amount'], 'Approx. ¥8.00');
      c.refreshFailed = true;
      expect(jsonDecode(renewalWidgetSnapshot(c, 'en'))['days'], isEmpty);
    },
  );

  testWidgets(
    'cold and warm requests respect an editor and reset only the requested scope',
    (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = RenewalWidgetBridge.channel;
      final writes = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'takePending') return 'due';
        expect(call.method, 'update');
        writes.add(call.arguments as String);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> open(String target) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('open', target)),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      final nav = GlobalKey<NavigatorState>();
      c.records = [record(1)];
      c.listState.updateFilters(query: 'hidden');
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(),
            navigatorKey: nav,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: HomeShell(controller: c),
          ),
        );
        await tester.pumpAndSettle();
        expect(c.listState.filter, ServerFilter.pending);
        expect(c.listState.search, isEmpty);
        expect(writes, hasLength(1));
        await open('unknown');
        expect(find.byType(FinancePage), findsNothing);
        nav.currentState!.push<void>(
          MaterialPageRoute(
            builder: (_) => const Scaffold(body: Text('draft')),
          ),
        );
        await tester.pumpAndSettle();
        await open('costs');
        expect(find.text('draft'), findsOneWidget);
        nav.currentState!.pop();
        await tester.pumpAndSettle();
        expect(find.byType(FinancePage), findsOneWidget);
        await open('due');
        expect(find.byType(FinancePage), findsNothing);
        expect(writes, hasLength(1));
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  testWidgets('a disposable ledger never touches the shared widget channel', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = RenewalWidgetBridge.channel;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: HomeShell(controller: c, enableRenewalWidget: false),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
