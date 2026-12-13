import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_row.dart';

class _TrackedGroup extends ServerGroup {
  _TrackedGroup() : super(id: 'z', name: 'Zulu', position: 0);

  int reads = 0;

  @override
  String get name {
    reads++;
    return super.name;
  }
}

void main() {
  final now = DateTime(2026, 12, 12, 12);
  late LedgerController ledger;
  late DateTime clock;
  Finder key(String id) => find.byKey(ValueKey(id));
  Finder row(String id) => key('server-row:$id');
  ServerRecord server(
    String id,
    int days, {
    String? group,
    bool favorite = false,
  }) => ServerRecord(
    id: id,
    name: id,
    vendor: '',
    purpose: 'Backup',
    groupId: group,
    favorite: favorite,
    billing: BillingKind.prepaid,
    amountMinor: 100,
    dueDate: ledger.today.addDays(days),
    createdAt: now,
    updatedAt: now,
  );

  setUp(() async {
    sqfliteFfiInit();
    final store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => now,
    );
    clock = now;
    ledger = LedgerController(store, clock: () => clock);
    ledger.groups = const [
      ServerGroup(id: 'z', name: 'Zulu', position: 0),
      ServerGroup(id: 'a', name: 'Alpha', position: 1),
      ServerGroup(id: 'empty', name: 'Empty', position: 2),
    ];
    ledger.records = [
      server('A', 29, group: 'a', favorite: true),
      server('B', 7, group: 'z'),
      server('C', 6, group: 'z', favorite: true),
      server('D', 0),
      server('E', -1),
      server('F', 30),
    ];
  });
  tearDown(() async {
    ledger.dispose();
    await ledger.store.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    double height = 1200,
    String language = 'en',
    LedgerController? controller,
  }) async {
    await tester.binding.setSurfaceSize(Size(390, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ServerList(controller: controller ?? ledger),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'directory uses management order, keeps sort within groups and remembers collapse',
    (tester) async {
      await mount(tester);
      final z = key('server-group:z');
      expect(z, findsNothing);
      await tap(tester, key('server-list-more'));
      await tap(tester, key('server-toggle-grouping'));
      double y(Finder target) => tester.getTopLeft(target).dy;
      expect(y(z), lessThan(y(key('server-group:a'))));
      expect(y(key('server-group:a')), lessThan(y(find.text('Ungrouped'))));
      expect(key('server-group:empty'), findsNothing);
      expect(
        tester
            .getSemantics(z)
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isTrue,
      );
      expect(
        find.descendant(of: z, matching: find.text('2 servers')),
        findsOneWidget,
      );
      expect(y(row('C')), lessThan(y(row('B'))));
      await tap(tester, key('server-sort'));
      await tap(tester, key('server-sort:name'));
      expect(y(row('B')), lessThan(y(row('C'))));
      await tap(tester, z);
      expect(row('B'), findsNothing);
      await tap(tester, find.text('Favorites 2'));
      expect(find.text('Ungrouped'), findsNothing);
      expect(row('A'), findsOneWidget);
      expect(row('C'), findsNothing);
      ledger.listState.setGroup('z');
      await tester.pumpAndSettle();
      await tap(tester, key('server-search'));
      expect(find.textContaining('IPv6'), findsOneWidget);
      await tester.enterText(key('server-search'), 'backup');
      await tester.pumpAndSettle();
      expect(find.textContaining('IPv6'), findsNothing);
      expect(find.text('Favorites · Zulu'), findsOneWidget);
      expect(find.text('1 match'), findsOneWidget);
      expect(
        tester
            .getSemantics(z)
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isFalse,
      );
      expect(row('C'), findsOneWidget);
      expect(row('B'), findsNothing);
      await tap(tester, key('search-cancel'));
      expect(row('C'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await mount(tester);
      await tap(tester, z);
      expect(row('C'), findsOneWidget);
      await tap(tester, key('server-list-more'));
      await tap(tester, key('server-toggle-grouping'));
      expect(z, findsNothing);
      expect(row('C'), findsOneWidget);
    },
  );

  testWidgets(
    'date order splits only two populated upcoming windows, preserving day boundaries',
    (tester) async {
      await mount(tester);
      await tap(tester, find.text('Due'));
      final week = find.text('Next 7 days');
      final later = find.text('Later');
      final month = find.text('Next 30 days');
      final sequence = [
        row('E'),
        week,
        row('D'),
        row('C'),
        later,
        row('B'),
        row('A'),
      ];
      for (var i = 1; i < sequence.length; i++) {
        expect(
          tester.getTopLeft(sequence[i]).dy,
          greaterThan(tester.getTopLeft(sequence[i - 1]).dy),
        );
      }
      expect(row('F'), findsNothing);
      expect(find.text('Today through 2026-12-18'), findsOneWidget);
      expect(find.text('2026-12-19 through 2027-01-10'), findsOneWidget);
      expect(find.text('2 servers'), findsNWidgets(2));
      await tap(tester, key('server-sort'));
      await tap(tester, key('server-sort:name'));
      expect(week, findsNothing);
      expect(later, findsNothing);
      expect(month, findsOneWidget);
      expect(
        tester.getTopLeft(row('A')).dy,
        lessThan(tester.getTopLeft(row('D')).dy),
      );
      ledger.listState.updateFilters(order: ServerSort.due);
      ledger.listState.setGroup('a');
      await tester.pumpAndSettle();
      expect(month, findsOneWidget);
      expect(later, findsNothing);
      expect(week, findsNothing);
    },
  );

  testWidgets(
    'external agenda request clears search, scope and scroll even on repeated opens',
    (tester) async {
      ledger.records = [
        for (var i = 0; i < 50; i++) server('host-$i', 1, group: 'z'),
      ];
      await mount(tester, height: 700);
      await tester.enterText(key('server-search'), 'host');
      ledger.listState.applyPanel('z', DueFilter.next30);
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      for (var i = 0; i < 2; i++) {
        position.jumpTo(400);
        await tester.pumpAndSettle();
        expect(position.pixels, greaterThan(0));
        ledger.listState.openAgenda();
        await tester.pumpAndSettle();
        expect(position.pixels, 0);
        expect(ledger.listState.filter, ServerFilter.pending);
        expect(ledger.listState.dueFilter, DueFilter.all);
        expect(ledger.listState.groupFilter, isNull);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          isEmpty,
        );
        expect(key('search-cancel'), findsNothing);
      }
    },
  );

  testWidgets(
    'group index survives unrelated notifications and locale changes',
    (tester) async {
      final tracked = _TrackedGroup();
      ledger.groups = [tracked, ledger.groups[1]];
      ledger.listState.toggleGrouping();
      await mount(tester);
      expect(tracked.reads, greaterThan(0));
      tracked.reads = 0;
      await ledger.setThemeMode('dark');
      await tester.pumpAndSettle();
      expect(tracked.reads, 0);
      await mount(tester, language: 'zh');
      expect(find.text('未分组'), findsOneWidget);
      expect(tracked.reads, 0);

      final projection = ledger.projection;
      ledger.groups = [
        ledger.groups[1],
        const ServerGroup(id: 'z', name: 'Renamed', position: 1),
      ];
      await ledger.setDirectoryAuto(false);
      await tester.pumpAndSettle();
      expect(ledger.projection, same(projection));
      expect(
        tester.getTopLeft(find.text('Alpha')).dy,
        lessThan(tester.getTopLeft(find.text('Renamed')).dy),
      );
    },
  );

  testWidgets(
    'grouped due filter follows midnight and replacement controller',
    (tester) async {
      ledger.listState.toggleGrouping();
      ledger.listState.updateFilters(due: DueFilter.next30);
      await mount(tester);
      expect(row('D'), findsOneWidget);
      expect(row('F'), findsNothing);
      clock = now.add(const Duration(days: 1));
      await ledger.setDirectoryAuto(false);
      await tester.pumpAndSettle();
      expect(row('D'), findsNothing);
      expect(row('F'), findsOneWidget);

      final other = LedgerController(ledger.store, clock: () => clock)
        ..groups = ledger.groups
        ..records = [server('New', 1, group: 'a')];
      addTearDown(other.dispose);
      other.listState.toggleGrouping();
      await mount(tester, controller: other);
      expect(row('F'), findsNothing);
      expect(row('New'), findsOneWidget);
      await tap(tester, key('server-group:a'));
      expect(row('New'), findsNothing);
    },
  );

  testWidgets('hundreds of groups build only viewport rows', (tester) async {
    ledger.groups = [
      for (var i = 0; i < 500; i++)
        ServerGroup(id: '$i', name: 'Group $i', position: i),
    ];
    ledger.records = [
      for (var i = 0; i < 500; i++) server('host-$i', 1, group: '$i'),
    ];
    ledger.listState.toggleGrouping();
    await mount(tester);
    expect(row('host-0'), findsOneWidget);
    expect(find.byType(ServerRow).evaluate().length, lessThan(30));
    expect(key('server-group:499'), findsNothing);
  });
}
