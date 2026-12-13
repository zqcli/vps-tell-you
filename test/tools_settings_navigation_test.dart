import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/snippet_pages.dart';
import 'package:vps_tell_you/connections/tcp_test_page.dart';
import 'package:vps_tell_you/core/app_info.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/locale_preference.dart';
import 'package:vps_tell_you/providers/provider_lists.dart';
import 'package:vps_tell_you/security/proxy_pages.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_pages.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_management_pages.dart';
import 'package:vps_tell_you/settings/about_page.dart';
import 'package:vps_tell_you/settings/backup_page.dart';
import 'package:vps_tell_you/settings/reminder_page.dart';
import 'package:vps_tell_you/settings/settings_page.dart';
import 'package:vps_tell_you/tools_page.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore;
import 'support/reminder_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('tools-settings-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite',
    );
    ledger = LedgerController(
      store,
      reminderPlatform: FakeReminderPlatform()..supported = false,
      security: SecurityController(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      ),
    );
    await ledger.refresh();
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester,
    Widget page, {
    String locale = 'en',
    Brightness brightness = Brightness.light,
    double scale = 1,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: appTheme(brightness: brightness),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 30,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget, reason: key);
  }

  Future<void> backFrom(WidgetTester tester, Type page) async {
    Navigator.pop(tester.element(find.byType(page)));
    await tester.pumpAndSettle();
    expect(find.byType(page), findsNothing);
  }

  for (final brightness in Brightness.values) {
    testWidgets('tools and settings share row icons in ${brightness.name}', (
      tester,
    ) async {
      final p = AppPalette.of(brightness);
      for (final page in [
        ToolsPage(controller: ledger),
        SettingsPage(controller: ledger),
      ]) {
        await mount(
          tester,
          page,
          brightness: brightness,
          size: const Size(390, 1500),
        );
        final rows = find.byType(AppRow);
        expect(rows, findsNWidgets(page is ToolsPage ? 5 : 12));
        for (final row in tester.widgetList<AppRow>(rows)) {
          final glyph = find.descendant(
            of: find.byWidget(row),
            matching: find.byType(AppRowIcon),
          );
          final icon = tester.widget<Icon>(
            find.descendant(of: glyph, matching: find.byType(Icon)),
          );
          final power = row.key == const ValueKey('tools-power');
          expect(icon.color, power ? p.red : p.text2, reason: '${row.key}');
          expect(icon.size, 21, reason: '${row.key}');
          expect(row.separatorInset, 52, reason: '${row.key}');
        }
      }
    });
  }

  testWidgets('tools are three groups with five real routes and safety notes', (
    tester,
  ) async {
    await mount(tester, ToolsPage(controller: ledger));
    final scaffold = tester.widget<AppScaffold>(find.byType(AppScaffold));
    final groups = scaffold.children.whereType<AppSection>().toList();
    expect(groups.map((group) => group.children.length), [2, 2, 1]);
    expect(groups.map((group) => group.header), [
      'Connections & Diagnostics',
      'Productivity & Estimates',
      'Dangerous Actions',
    ]);
    expect(groups.last.footer, contains('doesn’t stop provider billing'));
    expect(groups.last.footer, contains('provider’s panel, not SSH'));
    expect(
      find.text('Draft only. Nothing runs automatically.'),
      findsOneWidget,
    );
    expect(
      find.text('Confirm the target before SSH restart or shutdown'),
      findsOneWidget,
    );
    expect(find.byType(AppIconSquare), findsNothing);

    for (final (key, page) in <(String, Type)>[
      ('tools-ssh', SshConnectPage),
      ('tools-tcp', TcpTestPage),
      ('tools-snippets', SnippetListPage),
      ('tools-calculator', CalculatorPage),
      ('tools-power', SshConnectPage),
    ]) {
      await reveal(tester, key);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget, reason: key);
      if (page == SshConnectPage) {
        final connection = tester.widget<SshConnectPage>(find.byType(page));
        expect(connection.ledger, same(ledger));
        expect(connection.powerMode, key == 'tools-power');
        expect(find.byKey(const ValueKey('connect-target')), findsOneWidget);
        expect(find.byKey(const ValueKey('connect-start')), findsOneWidget);
        expect(find.text('Proxy'), findsOneWidget);
        expect(
          find.textContaining('only after host verification'),
          findsOneWidget,
        );
        if (connection.powerMode) {
          expect(find.textContaining('both confirmations'), findsOneWidget);
        }
      } else if (page == TcpTestPage) {
        expect(
          tester.widget<TcpTestPage>(find.byType(page)).ledger,
          same(ledger),
        );
        expect(find.byKey(const ValueKey('tcp-host')), findsOneWidget);
        expect(find.text('Direct'), findsOneWidget);
        expect(find.text('Connect without a proxy'), findsNothing);
        expect(find.textContaining('Timeout: 10 seconds.'), findsOneWidget);
        expect(
          find.textContaining('doesn’t verify SSH login or service health'),
          findsOneWidget,
        );
      } else if (page == SnippetListPage) {
        expect(
          tester.widget<SnippetListPage>(find.byType(page)).store,
          same(store),
        );
      } else if (page == CalculatorPage) {
        expect(
          tester.widget<CalculatorPage>(find.byType(page)).controller,
          same(ledger),
        );
      }
      await backFrom(tester, page);
    }
    expect(
      find.text('Open SFTP from server details or a connected terminal.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('each tool is a named, tappable accessibility button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester, ToolsPage(controller: ledger));

      const hints = {
        'tools-ssh': 'Use a saved server or temporary target',
        'tools-tcp': 'Check one host and port',
        'tools-calculator': 'Estimate freely or use a server term',
      };
      for (final (key, label) in <(String, String)>[
        ('tools-ssh', 'SSH Quick Connect'),
        ('tools-tcp', 'TCP Connection Test'),
        ('tools-snippets', 'Command Snippets'),
        ('tools-calculator', 'Remaining Value Calculator'),
        ('tools-power', 'Power Control'),
      ]) {
        await reveal(tester, key);
        final data = tester
            .getSemantics(
              find.descendant(
                of: find.byKey(ValueKey(key)),
                matching: find.byType(InkWell),
              ),
            )
            .getSemanticsData();
        expect(data.label, contains(label), reason: key);
        if (hints[key] case final hint?) {
          expect(find.text(hint), findsNothing);
          expect(data.hint, contains(hint), reason: key);
        }
        expect(data.flagsCollection.isButton, isTrue, reason: key);
        expect(data.hasAction(ui.SemanticsAction.tap), isTrue, reason: key);
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('settings keeps all grouped destinations and actual status', (
    tester,
  ) async {
    await mount(tester, SettingsPage(controller: ledger));
    await ledger.saveGroup('Synthetic group');
    await tester.pumpAndSettle();
    final scaffold = tester.widget<AppScaffold>(find.byType(AppScaffold));
    final groups = scaffold.children.whereType<AppSection>().toList();
    expect(groups.map((group) => group.children.length), [3, 2, 4, 3]);
    expect(groups.map((group) => group.header), [
      'Ledger',
      'Security',
      'Preferences',
      'Data & About',
    ]);
    expect(find.byType(AppLogo), findsNothing);
    expect(find.text(kAppName), findsNothing);
    final ledgerRows = groups.first.children.cast<AppRow>();
    expect(ledgerRows.map((row) => row.value), [
      ledger.groups.length.toString(),
      ledger.archived.length.toString(),
      ledger.providers.length.toString(),
    ]);
    expect(ledgerRows.first.value, '1');
    expect(groups.last.footer, contains('doesn’t cancel the service'));
    expect(groups.last.footer, contains('or stop billing'));
    expect(
      groups.last.children.whereType<AppRow>().first.subtitle,
      'Excludes credentials and host trust · Unencrypted JSON',
    );
    final about = groups.last.children.whereType<AppRow>().last;
    expect(about.key, const ValueKey('settings-about'));
    expect(about.value, kAppVersion);

    for (final (key, page) in <(String, Type)>[
      ('settings-groups', GroupsPage),
      ('settings-archived', ArchivePage),
      ('settings-providers', ProvidersPage),
      ('settings-security', SecurityPage),
      ('settings-proxies', ProxyListPage),
      ('settings-notifications', NotificationPage),
      ('settings-rates', FxPage),
      ('settings-backup', BackupPage),
      ('settings-about', AboutPage),
    ]) {
      await reveal(tester, key);
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(find.byType(page), findsOneWidget, reason: key);
      if (page == NotificationPage) {
        expect(find.byKey(const ValueKey('reminder-status')), findsOneWidget);
        expect(find.text('Reminder coverage'), findsOneWidget);
      }
      if (page == BackupPage) {
        expect(find.textContaining('The file is unencrypted'), findsOneWidget);
        final restoreWarning = find.textContaining(
          'restore only into a ledger',
        );
        await tester.scrollUntilVisible(
          restoreWarning,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        final viewport = find
            .ancestor(of: restoreWarning, matching: find.byType(Viewport))
            .first;
        expect(
          tester.getRect(viewport).overlaps(tester.getRect(restoreWarning)),
          isTrue,
        );
      }
      await backFrom(tester, page);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('appearance and language retain the persisted system options', (
    tester,
  ) async {
    await mount(tester, SettingsPage(controller: ledger));
    await reveal(tester, 'settings-appearance');
    await tester.tap(find.byKey(const ValueKey('settings-appearance')));
    await tester.pumpAndSettle();
    for (final mode in ['system', 'light', 'dark']) {
      expect(find.byKey(ValueKey('appearance-$mode')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('appearance-dark')));
    await tester.pumpAndSettle();
    expect(await store.themeMode(), 'dark');
    await tester.tap(find.byKey(const ValueKey('settings-appearance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('appearance-system')));
    await tester.pumpAndSettle();
    expect(ledger.themeMode, 'system');
    expect(await store.themeMode(), 'system');

    await reveal(tester, 'language-setting');
    await tester.tap(find.byKey(const ValueKey('language-setting')));
    await tester.pumpAndSettle();
    for (final preference in ['system', 'zh', 'en']) {
      expect(find.byKey(ValueKey('language-$preference')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('language-system')));
    await tester.pumpAndSettle();
    expect(ledger.languagePreference, LocalePreference.system);
    expect(await store.languagePreference(), LocalePreference.system);
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['zh', 'en']) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      testWidgets(
        '$locale ${brightness.name}: 320px at 2x remains scrollable',
        (tester) async {
          for (final page in [
            ToolsPage(controller: ledger),
            SettingsPage(controller: ledger),
          ]) {
            await mount(
              tester,
              page,
              locale: locale,
              brightness: brightness,
              scale: 2,
              size: const Size(320, 700),
            );
            final scroll = tester.state<ScrollableState>(
              find.byType(Scrollable).first,
            );
            for (var i = 0; i < 20 && scroll.position.extentAfter > 1; i++) {
              scroll.position.jumpTo(
                (scroll.position.pixels + 400).clamp(
                  0,
                  scroll.position.maxScrollExtent,
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
            }
            expect(scroll.position.extentAfter, lessThanOrEqualTo(1));
          }
        },
      );
    }
  }
}
