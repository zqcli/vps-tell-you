import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_resources.dart';

import 'support/provider_fixture.dart';
import 'support/widget_test_assets.dart';

void main() {
  late LedgerStore store;
  late LedgerController ledger;
  final now = DateTime(2026, 12, 13);
  const ipv6 = '2001:db8:1234:abcd:5678:1234:5678:abcd';
  const hostname = 'production-database.with-a-long-name.example.com';

  setUp(() async {
    sqfliteFfiInit();
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => now,
    );
    await addTestProvider(store);
    ledger = LedgerController(store, clock: () => now);
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
  });

  Future<void> add(
    String id, {
    String? name,
    String? group,
    String purpose = 'DB',
    String? vendor,
    String host = '',
    String ip = '192.0.2.18',
    String ipv6Address = ipv6,
    int days = 1,
    int months = 1,
  }) => store.saveServer(
    ServerRecord(
      id: id,
      name: name ?? id,
      vendor: vendor ?? testProvider.name,
      host: host,
      providerId: testProvider.id,
      groupId: group,
      purpose: purpose,
      region: 'Frankfurt',
      resources: ServerResources(ip: ip, ipv6: ipv6Address, hostname: hostname),
      billing: BillingKind.prepaid,
      amountMinor: 451,
      cycleMonths: months,
      dueDate: LedgerDate.today(now).addDays(days),
      createdAt: now,
      updatedAt: now,
    ),
    isNew: true,
  );

  Future<void> mount(
    WidgetTester tester, {
    String locale = 'zh',
    double scale = 1,
  }) async {
    await ledger.refresh();
    var theme = appTheme();
    if (scale > 1) {
      await loadTestFont(tester, 'Row test font', [
        Platform.environment['VPS_I18N_FONT'] ??
            'assets/fonts/DejaVuSansMono.ttf',
      ]);
      theme = theme.copyWith(
        textTheme: theme.textTheme.apply(fontFamily: 'Row test font'),
      );
    }
    tester.view.physicalSize = Size(scale > 1 ? 320 : 420, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: ServerList(controller: ledger),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey('server-$id'));
  Finder inside(String id, String value) => find.descendant(
    of: row(id),
    matching: find.textContaining(value, findRichText: true),
  );

  testWidgets(
    'purpose yields to long names and same-name group or purpose differences after refresh',
    (tester) async {
      await store.saveGroup('Prod');
      final group = (await store.groups()).single.id;
      await add('a', name: 'web', group: group);
      await add(
        'long',
        name: 'A very long server name with no room for a purpose',
      );
      await mount(tester);
      expect(inside('a', 'web  DB'), findsOneWidget);
      expect(inside('long', 'DB'), findsNothing);
      expect(inside('a', r'$4.51/月'), findsOneWidget);
      expect(inside('a', '1 天后到期'), findsOneWidget);
      expect(inside('a', '192.0.2'), findsNothing);
      await add('b', name: 'web', purpose: 'QA');
      await ledger.refresh();
      await tester.pumpAndSettle();
      expect(inside('a', 'web  DB'), findsNothing);
      expect(inside('a', 'Prod · DB'), findsOneWidget);
      expect(inside('b', 'QA · Local vendor'), findsOneWidget);
      await ledger.saveGroup('Live', id: group);
      await tester.pumpAndSettle();
      expect(inside('a', 'Live · DB'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('server-search')),
        '192.0.2',
      );
      await tester.pumpAndSettle();
      expect(inside('a', '192.0.2.18 · Live · DB'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('server-search')),
        'web',
      );
      await tester.pumpAndSettle();
      expect(inside('a', '192.0.2'), findsNothing);
      expect(inside('a', 'Live · DB'), findsOneWidget);
    },
  );

  testWidgets(
    'deleted provider stays searchable as history but not as current ownership',
    (tester) async {
      await add('gone');
      await mount(tester);
      expect(inside('gone', 'Local vendor'), findsOneWidget);
      await store.deleteProvider(testProvider);
      await ledger.refresh();
      await tester.pumpAndSettle();
      expect(inside('gone', '未指定提供商'), findsOneWidget);
      expect(inside('gone', 'Local vendor'), findsNothing);
      expect(ledger.providerNameFor(ledger.byId('gone')!), 'Local vendor');
      await tester.enterText(
        find.byKey(const ValueKey('server-search')),
        'LOCAL vendor',
      );
      await tester.pumpAndSettle();
      expect(inside('gone', '历史提供商：Local vendor · 未指定提供商'), findsOneWidget);
      await tester.longPress(row('gone'));
      await tester.pumpAndSettle();
      expect(find.textContaining('未指定提供商 · Frankfurt · DB'), findsOneWidget);
      expect(
        find.textContaining('Local vendor · Frankfurt · DB'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'reassigned provider and legacy host hits keep their own labels',
    (tester) async {
      await add('old', vendor: 'Previous Cloud', host: 'Old.Example.org');
      await add('v4', host: '198.51.100.7');
      await add('v6', host: '2001:0DB8:0000:0000:0000:0000:0000:0007');
      await mount(tester, locale: 'en');
      expect(inside('old', 'Local vendor'), findsOneWidget);
      expect(inside('old', 'Previous Cloud'), findsNothing);
      for (final (term, id, expected) in [
        ('previous', 'old', 'Former provider: Previous Cloud · Local vendor'),
        ('old.example', 'old', 'Old.Example.org'),
        ('198.51.100', 'v4', '198.51.100.7'),
        ('[2001:db8::7]', 'v6', '2001:0DB8:0000:0000:0000:0000:0000:0007'),
      ]) {
        await tester.enterText(
          find.byKey(const ValueKey('server-search')),
          term,
        );
        await tester.pumpAndSettle();
        expect(ledger.visible.single.id, id);
        expect(inside(id, expected), findsOneWidget);
      }
    },
  );

  testWidgets(
    'only indistinguishable siblings show an address or stable identifier',
    (tester) async {
      await add('one', name: 'api', vendor: 'Past A');
      await add('two', name: 'api', vendor: 'Past B', ip: '192.0.2.19');
      await add('other', name: 'api', purpose: 'QA');
      await store.deleteProvider(testProvider);
      await mount(tester);
      expect(inside('one', '192.0.2.18'), findsOneWidget);
      expect(inside('two', '192.0.2.19'), findsOneWidget);
      expect(inside('other', '192.0.2'), findsNothing);
      expect(inside('one', 'Past A'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('server-search')),
        'Frankfurt',
      );
      await tester.pumpAndSettle();
      expect(inside('two', 'Frankfurt · 192.0.2.19'), findsOneWidget);
      await addTestProvider(store);
      await add('same1', name: 'shared');
      await add('same2', name: 'shared');
      await ledger.refresh();
      await tester.enterText(
        find.byKey(const ValueKey('server-search')),
        'shared',
      );
      await tester.pumpAndSettle();
      expect(inside('same1', '#same1'), findsOneWidget);
      expect(inside('same2', '#same2'), findsOneWidget);
      expect(inside('same1', '192.0.2'), findsNothing);
      await tester.longPress(row('same1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('#same1\n'), findsOneWidget);
    },
  );

  testWidgets(
    'same-name IPv6 addresses remain readable through the last digit',
    (tester) async {
      await add('first', name: 'edge', ip: '');
      final second = '${ipv6.substring(0, ipv6.length - 1)}e';
      await add('second', name: 'edge', ip: '', ipv6Address: second);
      await mount(tester, locale: 'en', scale: 2);
      for (final (id, address) in [('first', ipv6), ('second', second)]) {
        final paragraph = tester.renderObject<RenderParagraph>(
          inside(id, address),
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(paragraph.size.height, greaterThan(45));
      }
    },
  );

  testWidgets(
    'field hits stay blue and readable at large text; clearing hides addresses',
    (tester) async {
      await add('fra', purpose: 'Edge Cache');
      await mount(tester, locale: 'en', scale: 2);
      final search = find.byKey(const ValueKey('server-search'));
      Future<void> query(String value) async {
        await tester.enterText(search, value);
        await tester.pumpAndSettle();
      }

      for (final (term, value) in [
        ('LOCAL vendor', 'Local vendor'),
        ('kfurt', 'Frankfurt'),
        ('edge cache', 'Edge Cache'),
        ('192.0.2', '192.0.2.18'),
        ('[2001:0DB8:1234:ABCD:5678:1234:5678:ABCD]', ipv6),
        ('long-name', hostname),
      ]) {
        await query(term);
        final hit = inside('fra', value);
        expect(hit, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(hit);
        final span = paragraph.text.getSpanForPosition(
          const TextPosition(offset: 0),
        )!;
        expect(span.style!.color, tester.element(hit).palette.primary);
        expect(paragraph.didExceedMaxLines, isFalse);
        if (value == hostname || value == ipv6) {
          expect(paragraph.size.height, greaterThan(45));
        }
      }
      await query('Cache Frankfurt');
      expect(ledger.visible, isEmpty);
      await query('');
      expect(inside('fra', hostname), findsNothing);
      expect(inside('fra', '4.51 USD/mo'), findsOneWidget);
      await tester.longPress(row('fra'));
      await tester.pumpAndSettle();
      expect(find.text('fra · 192.0.2.18'), findsOneWidget);
      expect(find.textContaining('2026-12-14'), findsOneWidget);
    },
  );

  testWidgets(
    'Due leads with relative dates; only days 0–6 are heavier, all 0–29 amber',
    (tester) async {
      for (final day in [0, 1, 6, 7, 29]) {
        await add('d$day', days: day, months: 3);
      }
      await mount(tester);
      final schedule = find.byKey(const ValueKey('filter-cat-due'));
      await tester.ensureVisible(schedule);
      await tester.pumpAndSettle();
      await tester.tap(schedule);
      await tester.pumpAndSettle();
      expect(find.text('2027'), findsOneWidget);
      for (final (day, text) in [
        (0, '今天'),
        (1, '明天'),
        (6, '6 天后'),
        (7, '7 天后'),
        (29, '29 天后'),
      ]) {
        final due = find.descendant(
          of: row('d$day'),
          matching: find.text(text),
        );
        final price = inside('d$day', r'$4.51/3个月');
        expect(tester.getCenter(due).dy, lessThan(tester.getCenter(price).dy));
        final style = tester.widget<Text>(due).style!;
        expect(style.color, tester.element(due).palette.tone(AppTone.amber).$1);
        expect(style.fontWeight, day < 7 ? FontWeight.w700 : FontWeight.w600);
        expect(
          style.fontSize,
          greaterThan(
            tester.renderObject<RenderParagraph>(price).text.style!.fontSize!,
          ),
        );
      }
    },
  );
}
