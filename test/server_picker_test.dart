import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations_en.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_picker.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_resources.dart';

class _Store extends Fake implements LedgerStore {}

class _Security extends SecurityController {
  _Security() : super(store: _Store());

  @override
  Future<void> readMetadata() async {}
}

void main() {
  final en = AppLocalizationsEn();
  late LedgerController ledger;
  setUp(() {
    ledger = LedgerController(_Store(), security: _Security());
    ledger.records = [
      for (var i = 1; i <= 100; i++)
        ServerRecord(
          id: '$i',
          name: i <= 2 ? 'Twins' : 'Node $i',
          vendor: '',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          isDemo: i == 3,
          archivedAt: i == 4 ? DateTime(2026) : null,
          billing: i == 5 ? BillingKind.metered : BillingKind.prepaid,
          amountMinor: 100 * i,
          resources: ServerResources(ip: '192.0.2.$i', hostname: 'edge$i.test'),
        ),
    ];
  });
  tearDown(() => ledger.dispose());

  Finder row(String key) => find.byKey(ValueKey(key));
  Finder checked(String key) =>
      find.descendant(of: row(key), matching: find.byIcon(Icons.check_rounded));

  Future<void> mount(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(AppPinnedSearch), text);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'short scoped picker keeps archived options and distinct same-name addresses',
    (tester) async {
      String? result;
      await mount(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showServerPicker(
                context,
                title: 'Target',
                servers: [
                  ledger.records[0],
                  ledger.records[1],
                  ledger.records[3],
                ],
                first: const AppPickerOption(value: '', title: 'All'),
                selected: '2',
                serverKey: (s) => ValueKey('target-${s.id}'),
                serverTitle: (s) => s.archived ? '${s.name} archived' : s.name,
                serverSubtitle: (_) => 'Group',
              );
            },
            child: const Text('Open'),
          ),
        ),
      );
      await tap(tester, find.text('Open'));
      expect(find.byType(AppPinnedSearch), findsNothing);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Node 4 archived'), findsOneWidget);
      expect(find.text('192.0.2.1 · Group'), findsOneWidget);
      expect(find.text('192.0.2.2 · Group'), findsOneWidget);
      expect(checked('target-2'), findsOneWidget);
      expect(
        tester.getSemantics(row('target-2')),
        isSemantics(isSelected: true),
      );
      await tap(tester, row('target-4'));
      expect(result, '4');
    },
  );

  testWidgets(
    'SSH keeps the first configured host and searches ledger aliases',
    (tester) async {
      ledger.security.sshConfigurations = const [
        SshConfiguration(serverId: '100', host: 'jump.test', username: 'alice'),
        SshConfiguration(serverId: '100', host: 'other.test', username: 'bob'),
      ];
      await mount(tester, SshConnectPage(ledger: ledger));
      await tap(tester, row('connect-target'));
      for (final alias in ['192.0.2.100', 'edge100.test']) {
        await search(tester, alias);
        expect(
          find.text('$alias · ${en.uiConnTarget}: jump.test'),
          findsOneWidget,
        );
      }
      await search(tester, 'JUMP.TEST');
      expect(find.text('jump.test'), findsOneWidget);
      await tap(tester, row('connect-target-100'));
      expect(find.text('jump.test'), findsOneWidget);
    },
  );

  testWidgets('shared addresses show differing aliases or regions only', (
    tester,
  ) async {
    ledger.records = [
      for (final (i, name, host, region) in [
        (1, 'Twins', 'east.test', 'East'),
        (2, 'Twins', 'west.test', 'East'),
        (3, 'Pair', 'same.test', 'East'),
        (4, 'Pair', 'same.test', 'West'),
        (5, 'Solo', 'solo.test', 'South'),
      ])
        ServerRecord(
          id: '$i',
          name: name,
          vendor: 'Vendor',
          region: region,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          resources: ServerResources(
            ip: '192.0.2.1',
            ipv6: '2001:db8::1',
            hostname: host,
          ),
        ),
    ];
    await mount(tester, SshConnectPage(ledger: ledger));
    await tap(tester, row('connect-target'));
    for (final detail in ['east.test', 'west.test', 'East', 'West']) {
      expect(find.text('192.0.2.1 · $detail'), findsOneWidget);
    }
    expect(find.text('192.0.2.1'), findsOneWidget);
  });

  testWidgets('SSH searches lazily, clears, cancels and only fills the form', (
    tester,
  ) async {
    await mount(
      tester,
      SshConnectPage(
        ledger: ledger,
        serviceFactory: (_) => fail('Unexpected connection'),
      ),
    );
    await tap(tester, row('connect-target'));
    expect(checked('connect-target-temporary'), findsOneWidget);
    expect(row('connect-target-100'), findsNothing);
    expect(find.text('Node 3${en.connectionDemoSuffix}'), findsOneWidget);
    await search(tester, 'edge4.test');
    expect(find.text(en.r8NoMatches), findsOneWidget);
    await tap(tester, find.byIcon(Icons.cancel_rounded));
    expect(row('connect-target-temporary'), findsOneWidget);
    await search(tester, ' EDGE100.TEST ');
    expect(
      find.text('edge100.test · ${en.uiConnTarget}: 192.0.2.100'),
      findsOneWidget,
    );
    await tap(tester, row('connect-target-100'));
    expect(find.text('192.0.2.100'), findsOneWidget);
    await tap(tester, row('connect-target'));
    await search(tester, 'node 100');
    expect(checked('connect-target-100'), findsOneWidget);
    expect(find.text(en.save), findsNothing);
    expect(find.text(en.cancel), findsOneWidget);
    await tap(tester, row('search-cancel'));
    expect(row('connect-target-temporary'), findsOneWidget);
    await tap(tester, find.byTooltip('Close'));
    expect(find.text('192.0.2.100'), findsOneWidget);
    await tap(tester, row('connect-target'));
    await tap(tester, row('connect-target-temporary'));
    expect(find.text('192.0.2.100'), findsNothing);
  });

  testWidgets(
    'calculator only references active prepaid IDs, including after search',
    (tester) async {
      await mount(tester, CalculatorPage(controller: ledger));
      await tap(tester, row('calc-reference'));
      for (final id in [4, 5]) {
        await search(tester, 'edge$id.test');
        expect(find.text(en.r8NoMatches), findsOneWidget);
      }
      await search(tester, 'twins');
      expect(find.textContaining('192.0.2.1'), findsOneWidget);
      expect(find.textContaining('192.0.2.2'), findsOneWidget);
      await tap(tester, row('calc-reference-2'));
      await tap(tester, row('calc-reference'));
      expect(checked('calc-reference-1'), findsNothing);
      expect(checked('calc-reference-2'), findsOneWidget);
    },
  );
}
