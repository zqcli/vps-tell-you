import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/app.dart';
import 'package:vps_tell_you/core/ui/app_logo.dart';
import 'package:vps_tell_you/providers/provider_lists.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/snippet_pages.dart';
import 'package:vps_tell_you/connections/tcp_test_page.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculation_share.dart';
import 'package:vps_tell_you/finance/calculation_widgets.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/finance_math.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/security/host_trust_pages.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/proxy_pages.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_pages.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/settings/about_page.dart';
import 'package:vps_tell_you/settings/backup_page.dart';
import 'package:vps_tell_you/settings/changelog.dart';
import 'package:vps_tell_you/settings/changelog_page.dart';
import 'package:vps_tell_you/settings/open_source_page.dart';
import 'package:vps_tell_you/settings/privacy_page.dart';
import 'package:vps_tell_you/settings/reminder_page.dart';
import 'package:vps_tell_you/settings/settings_page.dart';

import 'support/reminder_platform.dart';

import 'package:vps_tell_you/l10n/generated/app_localizations.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore;

void main() {
  final evidence = Platform.environment['VPS_I18N_EVIDENCE_DIR'];
  // CI also uses a real bundled font for Latin metrics; the configured QA
  // run supplies the verified CJK subset for both languages.
  final fontPath =
      Platform.environment['VPS_I18N_FONT'] ??
      'assets/fonts/DejaVuSansMono.ttf';
  var fontsLoaded = false;
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late ServerRecord server;
  final now = DateTime(2026, 10, 7, 12);

  // Synthetic license registry (the test binding has no NOTICES asset); one
  // long name and one long paragraph exercise wrapping.
  setUp(() {
    LicenseRegistry.reset();
    LicenseRegistry.addLicense(
      () => Stream.fromIterable([
        LicenseEntryWithLineBreaks(['intl'], 'Synthetic license text. ' * 40),
        LicenseEntryWithLineBreaks([
          'flutter_secure_storage_platform_interface',
        ], 'Synthetic license text. ' * 40),
        LicenseEntryWithLineBreaks(['xterm'], 'Synthetic license text.'),
      ]),
    );
  });
  tearDown(LicenseRegistry.reset);

  /// Reads the repo file synchronously: the asset channel answers in real
  /// time, which the fake-async test clock never waits for.
  Future<String> repoFile(String path) =>
      Future.value(File(path).readAsStringSync());

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('i18n-layout-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.db',
      clock: () => now,
    );
    ledger = LedgerController(
      store,
      clock: () => now,
      reminderPlatform: FakeReminderPlatform()..supported = false,
      security: SecurityController(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      ),
    );
    server = ServerRecord(
      id: 'copy-review-fixture',
      name: '文案审查演示服务器',
      vendor: '合成厂商',
      host: '192.0.2.10',
      purpose: '合成演示',
      billing: BillingKind.prepaid,
      currency: 'EUR',
      amountMinor: 2400,
      cycleMonths: 12,
      startDate: const LedgerDate(2026, 1, 1),
      dueDate: const LedgerDate(2027, 1, 1),
      createdAt: now,
      updatedAt: now,
      isDemo: true,
    );
    await store.saveServer(server, isNew: true);
    await ledger.refresh();
    // A saved proxy with a password, used by the SSH settings of the fixture.
    final proxyId = await ledger.security.saveProxy(
      name: '办公室出口 Office exit',
      kind: ProxyKind.http,
      host: 'proxy.office.example.com',
      port: 8080,
      username: 'proxy-user',
      password: 'proxy-password',
    );
    await ledger.security.saveProxy(
      name: 'SOCKS5 · [2001:db8::1]',
      kind: ProxyKind.socks5,
      host: '2001:db8::1',
      port: 1080,
    );
    await ledger.security.saveSshConfiguration(
      SshConfiguration(
        serverId: server.id,
        host: '192.0.2.10',
        username: 'root',
        proxyId: proxyId,
      ),
    );
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester,
    Widget page, {
    double scale = 2,
    String locale = 'zh',
    Size size = const Size(320, 844),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    if (!fontsLoaded) {
      await tester.runAsync(() async {
        final loader = FontLoader('Copy Review CJK');
        loader.addFont(File(fontPath).readAsBytes().then(ByteData.sublistView));
        await loader.load();
        if (Platform.environment['FLUTTER_BOOTSTRAP_ROOT'] case final sdk?) {
          final icons = FontLoader('MaterialIcons');
          icons.addFont(
            File(
              '$sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytes().then(ByteData.sublistView),
          );
          await icons.load();
        }
        fontsLoaded = true;
      });
    }
    final base = appTheme();
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'Copy Review CJK'),
          appBarTheme: base.appBarTheme.copyWith(
            titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
              fontFamily: 'Copy Review CJK',
            ),
          ),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('copy-evidence'),
            child: child,
          ),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> capture(WidgetTester tester, String name) async {
    if (evidence == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('copy-evidence')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final output = File('$evidence/$name.png');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> inspectPage(
    WidgetTester tester,
    String name,
    Widget page, {
    String locale = 'zh',
    Size size = const Size(320, 844),
  }) async {
    await mount(tester, page, locale: locale, size: size);
    await capture(tester, '$name-top-320x2');
    // Visit every vertical section, including lazily built rows, without
    // activating a network, system clipboard, picker, notification or keyring.
    for (var i = 0; i < 45; i++) {
      final scrollables = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .where(
            (state) =>
                state.axisDirection == AxisDirection.down &&
                state.position.hasContentDimensions,
          );
      if (scrollables.isEmpty) break;
      final state = scrollables.first;
      if (state.position.extentAfter <= 1) break;
      final target = (state.position.pixels + 430).clamp(
        0.0,
        state.position.maxScrollExtent,
      );
      state.position.jumpTo(target);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$name section $i');
      if (i == 3) await capture(tester, '$name-middle-320x2');
    }
    await capture(tester, '$name-bottom-320x2');
  }

  testWidgets(
    'future period card and exported text use the same precise description',
    (tester) async {
      const asOf = LedgerDate(2025, 12, 1);
      final value = serverValuation(
        server,
        ledger.periodsFor(server.id),
        asOf,
      )!;
      await inspectPage(
        tester,
        'future-value',
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              CalculationHero(value: value, fx: ledger.fx, asOf: asOf),
              const SizedBox(height: 16),
              CalculationDetails(
                value: value,
                renewal: server.money!,
                cycleMonths: 12,
                due: server.dueDate!,
                asOf: asOf,
              ),
            ],
          ),
        ),
      );
      final data = CalculationShareData(
        amount: value.amount.formatted,
        currency: server.currency,
        converted: '汇率未设置',
        asOf: asOf,
        start: value.activePeriod.start,
        end: value.activePeriod.end,
        due: server.dueDate!,
        ratio: value.ratio.toDouble(),
        activeRemaining: value.activeRemaining,
        days: value.days,
        remaining: value.remainingDays,
        renewal: '24.00 EUR / 12 个月',
        daily: '0.0658 EUR',
        futurePeriods: value.futurePeriods,
        fx: '汇率未设置',
        fxSource: '手动汇率',
        periodBasis: '引用已知服务期',
      );
      expect(data.plainText, contains('尚未开始的周期'));
      expect(data.plainText, contains('不含结束日'));
      expect(data.plainText, isNot(contains('本周期')));
      expect(value.amount.minor!.round(), BigInt.from(2400));
    },
  );

  final pages = <String, Widget Function()>{
    'server-list': () => Scaffold(body: ServerList(controller: ledger)),
    'server-form': () => ServerForm(controller: ledger, record: server),
    'server-detail': () => ServerDetail(controller: ledger, id: server.id),
    'finance': () => Scaffold(body: FinancePage(controller: ledger)),
    'calculator': () => CalculatorPage(controller: ledger, server: server),
    'payment': () => PaymentForm(controller: ledger, server: server),
    'exchange-rates': () => FxPage(controller: ledger),
    'tools': () => Scaffold(body: ToolsPage(controller: ledger)),
    'settings': () => Scaffold(body: SettingsPage(controller: ledger)),
    'backup': () => BackupPage(controller: ledger),
    'reminder': () => ReminderPage(controller: ledger, serverId: server.id),
    'notification': () => NotificationPage(controller: ledger),
    'providers': () => ProvidersPage(ledger: ledger),
    'security': () => SecurityPage(ledger: ledger),
    'ssh-config': () =>
        SshConfigurationPage(ledger: ledger, serverId: server.id),
    'ssh-connect': () => SshConnectPage(ledger: ledger),
    'host-trust': () => HostTrustPage(ledger: ledger),
    'snippets': () => SnippetListPage(store: store),
    'tcp': () => TcpTestPage(ledger: ledger),
    'proxies': () => ProxyListPage(ledger: ledger),
    'proxy-form': () => ProxyForm(
      ledger: ledger,
      existing: ledger.security.proxies.firstWhere((p) => p.hasCredentials),
    ),
    'proxy-new': () => ProxyForm(ledger: ledger),
    'proxy-temporary': () => ProxyForm(ledger: ledger, temporary: true),
    'about': () => const AboutPage(),
    'changelog': () => ChangelogPage(load: repoFile),
    'changelog-release': () => ChangelogReleasePage(
      release: parseChangelog(File('CHANGELOG.md').readAsStringSync()).last,
    ),
    'privacy': () => PrivacyPolicyPage(load: repoFile),
    'license': () => LicenseTextPage(load: () => repoFile('LICENSE')),
    'open-source': () => OpenSourcePage(index: LicenseIndex()),
    'all-licenses': () => AllLicensesPage(index: LicenseIndex()),
    'license-detail': () => ComponentLicensePage(
      component: kOpenSourceComponents.firstWhere((c) => c.name == 'intl'),
      index: LicenseIndex(),
    ),
  };
  for (final locale in ['zh', 'en']) {
    for (final entry in pages.entries) {
      testWidgets('$locale ${entry.key} at 320px and 2x text', (tester) async {
        await inspectPage(
          tester,
          '$locale-${entry.key}',
          entry.value(),
          locale: locale,
        );
      });
    }
    for (final name in [
      'server-form',
      'settings',
      'calculator',
      'ssh-config',
    ]) {
      testWidgets('$locale $name landscape at 2x text', (tester) async {
        await inspectPage(
          tester,
          '$locale-$name-landscape',
          pages[name]!(),
          locale: locale,
          size: const Size(844, 320),
        );
      });
    }
    testWidgets('$locale tab bar labels are whole at 320px and 2x text', (
      tester,
    ) async {
      await mount(tester, HomeShell(controller: ledger), locale: locale);
      final l10n = lookupAppLocalizations(Locale(locale));
      final labels = [
        l10n.servers,
        l10n.v2TabLedger,
        l10n.v2TabOps,
        l10n.settings,
      ];
      for (var i = 0; i < labels.length; i++) {
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byKey(ValueKey('tab-$i')),
            matching: find.text(labels[i]),
          ),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: labels[i]);
        expect(paragraph.size.width, lessThanOrEqualTo(80), reason: labels[i]);
      }
    });
    testWidgets('$locale settings has no banner and keeps About reachable', (
      tester,
    ) async {
      await mount(
        tester,
        Scaffold(body: SettingsPage(controller: ledger)),
        locale: locale,
      );
      expect(find.byType(AppLogo), findsNothing);
      expect(
        find.text(
          locale == 'zh' ? '每台 VPS，心里有数' : 'Know every VPS at a glance',
        ),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-about')),
        300,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings-about')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
    testWidgets('$locale language choice dialog at 320px and 2x text', (
      tester,
    ) async {
      await mount(
        tester,
        Scaffold(body: SettingsPage(controller: ledger)),
        locale: locale,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('language-setting')),
        300,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 40,
      );
      // The settings card is eagerly built inside a lazy outer list. Settle
      // updated extents before positioning its actual tap target.
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('language-setting')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('language-setting')).hitTestable(),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('language-setting')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('language-zh')), findsOneWidget);
      expect(find.byKey(const ValueKey('language-en')), findsOneWidget);
      expect(find.byKey(const ValueKey('language-system')), findsOneWidget);
      await capture(tester, '$locale-language-dialog-320x2');
    });
  }
}
