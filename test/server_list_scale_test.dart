import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/providers/provider_record.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_row.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/large_catalog.dart';

/// 1000 servers over 100 providers: the list builds only the rows on screen
/// and a search keystroke stays cheap.
void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  var now = DateTime.utc(2026, 10, 6);

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('vps-list-scale-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    for (var i = 0; i < 1000; i++) {
      await store.saveServer(
        ServerRecord(
          id: 's$i',
          name: 'srv-$i',
          vendor: '',
          host: '10.0.${i ~/ 250}.${i % 250}',
          billing: BillingKind.prepaid,
          amountMinor: 100,
          dueDate: LedgerDate.today(now).addDays(i.isEven ? -1 : 0),
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
        catalogProvider: CatalogProviderRef(
          catalogId: largeProviderId(i % 100),
          name: largeProviderName(i % 100),
        ),
      );
    }
    ledger = LedgerController(
      store,
      clock: () => now,
      directory: largeDirectory(),
    );
    await ledger.refresh();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets('1000 servers: lazy rows and fast filtering', (tester) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ServerList(controller: ledger),
      ),
    );
    await tester.pump();
    expect(find.byType(ServerRow).evaluate().length, lessThan(60));

    final schedule = find.byKey(const ValueKey('filter-cat-due'));
    await tester.ensureVisible(schedule);
    await tester.pumpAndSettle();
    await tester.tap(schedule);
    await tester.pumpAndSettle();
    expect(ledger.projection.overdue, 500);
    expect(ledger.projection.upcoming, 500);
    expect(ledger.visible, hasLength(1000));
    expect(find.byType(ServerRow).evaluate().length, lessThan(60));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(40);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('server-search')),
      'srv-12',
    );
    await tester.pump();
    expect(ledger.visible.length, 11); // srv-12 and srv-120 .. srv-129
    expect(find.byType(ServerRow).evaluate().length, lessThan(60));
    // One filtered list per state, shared by every read of a frame.
    expect(identical(ledger.visible, ledger.visible), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-cancel')));
    await tester.pumpAndSettle();
    expect(ledger.listState.filter, ServerFilter.pending);
    expect(position.pixels, closeTo(40, 0.1));
    final before = ledger.visible;
    now = now.add(const Duration(days: 1));
    expect(ledger.visible, isNot(same(before)));
    expect(ledger.projection.overdue, 1000);
    expect(ledger.projection.upcoming, 0);
  });
}
