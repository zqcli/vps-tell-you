import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/app.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/error_details.dart';
import 'package:vps_tell_you/connections/error_details_ui.dart';
import 'package:vps_tell_you/connections/sftp_pages.dart';
import 'package:vps_tell_you/connections/snippet_pages.dart';
import 'package:vps_tell_you/connections/tcp_test_page.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/finance_detail_pages.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/finance_snapshot.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/providers/provider_lists.dart';
import 'package:vps_tell_you/providers/provider_pages.dart';
import 'package:vps_tell_you/security/credential_form.dart';
import 'package:vps_tell_you/security/host_trust_pages.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/proxy_pages.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/security_pages.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/servers/hardware_information_card.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_resources.dart';
import 'package:vps_tell_you/settings/about_page.dart';
import 'package:vps_tell_you/settings/changelog_page.dart';
import 'package:vps_tell_you/settings/reminder_page.dart';
import 'package:vps_tell_you/settings/settings_page.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore;
import 'support/fake_sftp_session.dart';
import 'support/provider_fixture.dart';
import 'support/reminder_platform.dart';

/// Layout audit of the pages and sheets, in English and Chinese, at the
/// widths of a small (390) and a large (440) iPhone and at 320 pt.
///
/// * Always: the Servers summary uses three equal columns at standard scale
///   and full-width stacked cards at large text. Search hints fit at 320 pt.
/// * With `VPS_AUDIT_DIR=/some/dir` (otherwise skipped): dumps page / sheet
///   PNGs plus the five main surfaces at 320/390/430/440 pt, light/dark and 1×/2×
///   text in both languages. Records ellipsized text in `truncated.txt`.
///   Use a real font:
///   `VPS_I18N_FONT='/Library/Fonts/Arial Unicode.ttf'`.
void main() {
  final out = Platform.environment['VPS_AUDIT_DIR'];
  final fontPath =
      Platform.environment['VPS_I18N_FONT'] ??
      (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
          ? '/Library/Fonts/Arial Unicode.ttf'
          : 'assets/fonts/DejaVuSansMono.ttf');
  var fontsLoaded = false;
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  final now = DateTime(2026, 10, 7, 12);
  final truncated = <String>{};

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('layout-audit-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.db',
      clock: () => now,
    );
    await store.loadDemo();
    await addTestProvider(store);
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
    await ledger.refresh();
    final proxyId = await ledger.security.saveProxy(
      name: 'Office exit',
      kind: ProxyKind.http,
      host: 'proxy.office.example.com',
      port: 8080,
      username: 'proxy-user',
      password: 'proxy-password',
    );
    final server = ledger.records.first;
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

  tearDownAll(() {
    if (out == null) return;
    Directory(out).createSync(recursive: true);
    File('$out/truncated.txt')
        .writeAsStringSync((truncated.toList()..sort()).join('\n'));
  });

  Future<void> mount(
    WidgetTester tester,
    Widget page, {
    required String locale,
    required Size size,
    double scale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    if (!fontsLoaded) {
      await tester.runAsync(() async {
        final bytes = File(fontPath).readAsBytes();
        // Cupertino sheets / alerts / search fields and the toast resolve to
        // these families; without a real font they would render as blocks.
        for (final family in [
          'Audit Font',
          'CupertinoSystemText',
          'CupertinoSystemDisplay',
          'Roboto',
        ]) {
          final loader = FontLoader(family);
          loader.addFont(bytes.then(ByteData.sublistView));
          await loader.load();
        }
        if (out != null) {
          // Use actual glyphs for icons and monospace hardware addresses; test
          // environments otherwise render their unregistered fonts as blocks.
          final icons = FontLoader('MaterialIcons')
            ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
          final mono = FontLoader('Menlo')
            ..addFont(rootBundle.load('assets/fonts/DejaVuSansMono.ttf'));
          await icons.load();
          await mono.load();
        }
        fontsLoaded = true;
      });
    }
    final base = appTheme(brightness: brightness);
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(locale),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: 'Audit Font'),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('audit-boundary'),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontFamily: 'Audit Font'),
              child: child!,
            ),
          ),
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Records ellipsized texts and (with VPS_AUDIT_DIR) a PNG.
  Future<void> record(WidgetTester tester, String name, String tag) async {
    for (final element in find.byType(RichText).evaluate()) {
      final render = element.renderObject;
      if (render is RenderParagraph && render.didExceedMaxLines) {
        final text = render.text.toPlainText().replaceAll('\n', ' ');
        // Long user data and the tab labels' own scaling are expected.
        truncated.add('$tag | $name | $text');
      }
    }
    if (out == null) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('audit-boundary')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$out/$tag-$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// Scrolls the page by whole screens, recording each screen.
  Future<void> sweep(WidgetTester tester, String name, String tag) async {
    await record(tester, '$name-0', tag);
    for (var i = 1; i < 12; i++) {
      final scrollables = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .where(
            (s) =>
                s.axisDirection == AxisDirection.down &&
                s.position.hasContentDimensions,
          );
      if (scrollables.isEmpty) break;
      final state = scrollables.first;
      if (state.position.extentAfter <= 1) break;
      final view = state.position.viewportDimension;
      state.position.jumpTo(
        (state.position.pixels + view * .85).clamp(
          0.0,
          state.position.maxScrollExtent,
        ),
      );
      await tester.pumpAndSettle();
      await record(tester, '$name-$i', tag);
    }
  }

  final sizes = {'390': const Size(390, 844), '440': const Size(440, 956)};

  FakeSftpSession auditSftpSession() => FakeSftpSession()
    ..homePath = '/home/user'
    ..dir('/home')
    ..dir('/home/user')
    ..dir('/home/user/config')
    ..file('/home/user/notes.txt', 'hello\nworld')
    ..big('/home/user/huge.iso', 200 * 1024 * 1024)
    ..link('/home/user/shortcut');

  Map<String, Widget Function()> pages() => {
    'servers': () => Scaffold(body: ServerList(controller: ledger)),
    'server-form': () => ServerForm(controller: ledger),
    'server-detail': () =>
        ServerDetail(controller: ledger, id: ledger.records.first.id),
    'costs': () => Scaffold(body: FinancePage(controller: ledger)),
    'calculator': () =>
        CalculatorPage(controller: ledger, server: ledger.records.first),
    'payment': () =>
        PaymentForm(controller: ledger, server: ledger.records.first),
    'fx': () => FxPage(controller: ledger),
    'tools': () => Scaffold(body: ToolsPage(controller: ledger)),
    'settings': () => Scaffold(body: SettingsPage(controller: ledger)),
    'reminder': () =>
        ReminderPage(controller: ledger, serverId: ledger.records.first.id),
    'notification': () => NotificationPage(controller: ledger),
    'providers': () => ProvidersPage(ledger: ledger),
    'provider-details': () => ProviderDetailsPage(
      ledger: ledger,
      providerId: ledger.providers.first.id,
    ),
    'security': () => SecurityPage(ledger: ledger),
    'credential-key': () =>
        CredentialForm(ledger: ledger, kind: CredentialKind.privateKey),
    'credential-password': () =>
        CredentialForm(ledger: ledger, kind: CredentialKind.password),
    'ssh-config': () =>
        SshConfigurationPage(ledger: ledger, serverId: ledger.records.first.id),
    'ssh-connect': () => SshConnectPage(ledger: ledger),
    'host-trust': () => HostTrustPage(ledger: ledger),
    'snippets': () => SnippetListPage(store: store),
    'tcp': () => TcpTestPage(ledger: ledger),
    'proxies': () => ProxyListPage(ledger: ledger),
    'proxy-new': () => ProxyForm(ledger: ledger),
    'about': () => const AboutPage(),
    'changelog': () => ChangelogPage(
      load: (path) => Future.value(File(path).readAsStringSync()),
    ),
  };

  // The page sweeps are an on-demand tool (slow: ~15 s); the assertions below
  // always run.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final size in sizes.entries) {
      for (final entry in pages().entries) {
        testWidgets('audit $locale ${size.key} ${entry.key}', (tester) async {
          await mount(tester, entry.value(), locale: locale, size: size.value);
          expect(tester.takeException(), isNull);
          await sweep(tester, entry.key, '$locale-${size.key}');
        });
      }

      testWidgets('audit $locale ${size.key} sheets and menus', (tester) async {
        final tag = '$locale-${size.key}';
        await mount(
          tester,
          Scaffold(body: ServerList(controller: ledger)),
          locale: locale,
          size: size.value,
        );
        // Group and sort sheets from the horizontal filter bar.
        final filter = find.byKey(const ValueKey('server-filter-group'));
        await tester.ensureVisible(filter);
        await tester.pumpAndSettle();
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await record(tester, 'sheet-filter', tag);
        final apply = find.byKey(
          const ValueKey('server-filter-group-ungrouped'),
        );
        await tester.ensureVisible(apply);
        await tester.pumpAndSettle();
        await record(tester, 'sheet-filter-actions', tag);
        await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
        await tester.pumpAndSettle();
        final sort = find.byKey(const ValueKey('server-sort'));
        await tester.ensureVisible(sort);
        await tester.tap(sort);
        await tester.pumpAndSettle();
        await record(tester, 'sheet-sort', tag);
        await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
        await tester.pumpAndSettle();
        // Row action menu and the archive confirmation + toast.
        final row = find.byKey(ValueKey('server-${ledger.visible.first.id}'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.longPress(row);
        await tester.pumpAndSettle();
        await record(tester, 'menu-row', tag);
        await tester.tap(find.text(locale == 'en' ? 'Archive' : '归档'));
        await tester.pumpAndSettle();
        await record(tester, 'confirm-archive', tag);
        await tester.tap(
          find.text(locale == 'en' ? 'Archive Local Record' : '归档本地记录'),
        );
        await tester.pumpAndSettle();
        await record(tester, 'toast-archived', tag);
        // Error details.
        final context = tester.element(find.byType(ServerList));
        unawaited(
          showErrorDetails(
            context,
            ErrorDetails(
              stage: ErrorStage.connect,
              technical: 'SocketException: Connection refused (OS Error)',
              target: '192.0.2.10:22',
              proxy: 'http://proxy.office.example.com:8080',
            ),
          ),
        );
        await tester.pumpAndSettle();
        await record(tester, 'sheet-error-details', tag);
      });

      testWidgets('audit $locale ${size.key} SFTP', (tester) async {
        final tag = '$locale-${size.key}';
        await mount(
          tester,
          SftpBrowserPage(session: auditSftpSession()),
          locale: locale,
          size: size.value,
        );
        expect(find.text('config'), findsOneWidget);
        await sweep(tester, 'sftp', tag);
        await tester.tap(find.byKey(const ValueKey('sftp-more')));
        await tester.pumpAndSettle();
        await record(tester, 'sftp-more-menu', tag);
        await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('sftp-add')));
        await tester.pumpAndSettle();
        await record(tester, 'sftp-add-menu', tag);
      });
    }
  }

  // Additional real-widget captures for the five redesigned surfaces. The
  // long IPv6 fixture also exposes ordinary hardware at large text sizes.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final size in [
      const Size(320, 640),
      const Size(390, 844),
      const Size(430, 932),
      const Size(440, 956),
    ]) {
      for (final brightness in Brightness.values) {
        for (final scale in [1.0, 2.0]) {
          for (final name in [
            'servers',
            'server-detail',
            'costs',
            'tools',
            'settings',
            'server-detail-ipv6',
          ]) {
            final tag =
                '$locale-${size.width.toInt()}-'
                '${brightness.name}-${scale.toInt()}x';
            testWidgets('audit $tag $name', (tester) async {
              if (name == 'server-detail-ipv6') {
                await store.saveServer(
                  ServerRecord(
                    id: 'audit-ipv6',
                    name: 'ipv6-example',
                    vendor: 'Example',
                    createdAt: now,
                    updatedAt: now,
                    resources: ServerResources(
                      ipv6: '2001:db8:1234:5678:90ab:cdef:1234:5678',
                      vcpu: 2,
                      ramBytes: 2 * 1024 * 1024 * 1024,
                      diskBytes: 40 * 1024 * 1024 * 1024,
                      trafficBytes: 1000 * 1024 * 1024 * 1024,
                      trafficPeriodMonths: 1,
                    ),
                  ),
                  isNew: true,
                );
                await ledger.refresh();
              }
              final page = name == 'server-detail-ipv6'
                  ? ServerDetail(controller: ledger, id: 'audit-ipv6')
                  : pages()[name]!();
              await mount(
                tester,
                page,
                locale: locale,
                size: size,
                scale: scale,
                brightness: brightness,
              );
              await sweep(tester, name, tag);
              if (name == 'servers') {
                final scroll = tester.state<ScrollableState>(
                  find.byType(Scrollable).first,
                );
                scroll.position.jumpTo(0);
                await tester.pumpAndSettle();
                final l10n = await AppLocalizations.delegate.load(
                  Locale(locale),
                );
                final due = find.text(l10n.v2FilterDueSchedule);
                await tester.ensureVisible(due);
                await tester.pumpAndSettle();
                await tester.tap(due);
                await tester.pumpAndSettle();
                expect(ledger.listState.filter, ServerFilter.pending);
                scroll.position.jumpTo(0);
                await tester.pumpAndSettle();
                await sweep(tester, 'agenda', tag);
              }
              if (name == 'server-detail-ipv6') {
                final expand = find.byKey(
                  const ValueKey('server-hardware-expand'),
                );
                final scrollable = find.byType(Scrollable).first;
                tester.state<ScrollableState>(scrollable).position.jumpTo(0);
                await tester.pumpAndSettle();
                await tester.scrollUntilVisible(
                  expand,
                  200,
                  scrollable: scrollable,
                );
                await tester.pumpAndSettle();
                final l10n = await AppLocalizations.delegate.load(
                  Locale(locale),
                );
                final card = find.byType(HardwareInformationCard);
                expect(card, findsOneWidget);
                for (final text in [
                  l10n.resourceVcpuCount,
                  l10n.resourceMemoryCapacity,
                  l10n.resourceDiskCapacity,
                  l10n.resourceTrafficQuotaLabel,
                ]) {
                  final label = find.descendant(
                    of: card,
                    matching: find.text(text),
                  );
                  expect(label, findsOneWidget);
                  expect(
                    tester
                        .renderObject<RenderParagraph>(label)
                        .didExceedMaxLines,
                    isFalse,
                    reason: 'hardware label: $text',
                  );
                }
                await record(tester, 'hardware-summary', tag);
                await tester.tap(expand);
                await tester.pumpAndSettle();
                for (final text in [
                  '2 vCPU',
                  '2 GiB',
                  '40 GiB',
                  locale == 'en' ? '1000 GiB/mo' : '1000 GiB/月',
                ]) {
                  final value = find.descendant(
                    of: card,
                    matching: find.text(text),
                  );
                  expect(value, findsOneWidget);
                  await tester.ensureVisible(value);
                  await tester.pumpAndSettle();
                  expect(tester.widget<Text>(value).maxLines, 1);
                  expect(
                    tester
                        .renderObject<RenderParagraph>(value)
                        .didExceedMaxLines,
                    isFalse,
                    reason: 'hardware value: $text',
                  );
                }
                final tile = find.widgetWithText(AppKeyValueRow, l10n.r6IpIpv6);
                expect(tester.widget<AppKeyValueRow>(tile).mono, isTrue);
                final ipv6 = find.descendant(
                  of: tile,
                  matching: find.text('2001:db8:1234:5678:90ab:cdef:1234:5678'),
                );
                expect(ipv6, findsOneWidget);
                await Scrollable.ensureVisible(
                  tester.element(tile),
                  alignment: 0.15,
                );
                await tester.pumpAndSettle();
                final paragraph = tester.renderObject<RenderParagraph>(ipv6);
                expect(
                  paragraph.didExceedMaxLines,
                  isFalse,
                  reason: 'IPv6 must wrap without clipping',
                );
                expect(
                  paragraph.size.height + 0.1,
                  greaterThanOrEqualTo(paragraph.textSize.height),
                );
                await record(tester, 'hardware-ipv6-expanded', tag);
              }
              expect(tester.takeException(), isNull);
            });
          }
        }
      }
    }
  }

  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      final tag = '$locale-320-${brightness.name}-2x';
      testWidgets('audit $tag sftp', (tester) async {
        await mount(
          tester,
          SftpBrowserPage(session: auditSftpSession()),
          locale: locale,
          size: const Size(320, 640),
          scale: 2,
          brightness: brightness,
        );
        expect(find.text('config'), findsOneWidget);
        await sweep(tester, 'sftp', tag);
        expect(tester.takeException(), isNull);
      });
    }
  }

  // Capture the real filter sheet, applied/clear state and metric shortcut.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      for (final (size, scale) in [
        (const Size(390, 844), 1.0),
        (const Size(320, 640), 2.0),
      ]) {
        final tag =
            '$locale-${size.width.toInt()}-'
            '${brightness.name}-${scale.toInt()}x';
        testWidgets('audit $tag filter and metric actions', (tester) async {
          await mount(
            tester,
            HomeShell(controller: ledger),
            locale: locale,
            size: size,
            scale: scale,
            brightness: brightness,
          );
          final group = find.byKey(const ValueKey('server-filter-group'));
          await tester.ensureVisible(group);
          await tester.pumpAndSettle();
          await tester.tap(group);
          await tester.pumpAndSettle();
          await record(tester, 'filter-sheet', tag);
          final demo = ledger.groups.single;
          final option = find.byKey(ValueKey('server-filter-group:${demo.id}'));
          await tester.ensureVisible(option);
          await tester.pumpAndSettle();
          await tester.tap(option);
          await tester.pumpAndSettle();
          expect(ledger.listState.groupFilter, demo.id);
          await record(tester, 'filter-selected', tag);
          await tester.tap(group);
          await tester.pumpAndSettle();
          await record(tester, 'filter-apply', tag);
          await tester.tap(find.byKey(const ValueKey('app-sheet-close')));
          await tester.pumpAndSettle();
          final state = find.byKey(const ValueKey('server-filter-state'));
          final clear = find.byKey(const ValueKey('server-clear-filters'));
          expect(state, findsOneWidget);
          await tester.ensureVisible(state);
          await tester.pumpAndSettle();
          await record(tester, 'filter-applied', tag);
          await tester.tap(clear);
          await tester.pumpAndSettle();
          expect(ledger.listState.groupFilter, isNull);
          expect(ledger.listState.dueFilter, DueFilter.all);
          final l10n = await AppLocalizations.delegate.load(Locale(locale));
          final overdue = find.text(l10n.r21ServersOverdueShort);
          tester
              .state<ScrollableState>(find.byType(Scrollable).first)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          await tester.tap(overdue);
          await tester.pumpAndSettle();
          expect(ledger.listState.dueFilter, DueFilter.overdue);
          expect(ledger.visible, isNotEmpty);
          expect(ledger.visible.every((s) => ledger.dueIn(s)! < 0), isTrue);
          await tester.ensureVisible(state);
          await tester.pumpAndSettle();
          await record(tester, 'metric-overdue', tag);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  // Exercise the real shell too: the four tabs must coexist with page content
  // at the narrowest audited width and largest text size.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      final tag = '$locale-320-${brightness.name}-2x';
      testWidgets('audit $tag home shell tabs', (tester) async {
        await mount(
          tester,
          HomeShell(controller: ledger),
          locale: locale,
          size: const Size(320, 640),
          scale: 2,
          brightness: brightness,
        );
        final types = [ServerList, FinancePage, ToolsPage, SettingsPage];
        final names = ['servers', 'costs', 'tools', 'settings'];
        for (var index = 0; index < types.length; index++) {
          await tester.tap(find.byKey(ValueKey('tab-$index')));
          await tester.pumpAndSettle();
          expect(find.byType(types[index]), findsOneWidget);
          expect(find.byType(AppTabBar), findsOneWidget);
          final bar = tester.getRect(find.byType(AppTabBar));
          expect(bar.left, greaterThanOrEqualTo(0));
          expect(bar.right, lessThanOrEqualTo(320));
          await record(tester, 'shell-${names[index]}', tag);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }

  // Capture the responsive category control with realistic larger counts.
  for (final (scale, extra)
      in out == null ? <(double, int)>[] : [(1.3, 10), (1.0, 98)]) {
    final total = 4 + extra;
    final favorites = 2 + extra;
    final tag = 'en-390-light-${scale}x-$favorites-favorites';
    testWidgets('audit $tag category counts', (tester) async {
      for (var index = 0; index < extra; index++) {
        await store.saveServer(
          ServerRecord(
            id: 'category-audit-$index',
            name: 'Category audit $index',
            vendor: '',
            favorite: true,
            createdAt: now,
            updatedAt: now,
          ),
          isNew: true,
        );
      }
      await ledger.refresh();
      await mount(
        tester,
        HomeShell(controller: ledger),
        locale: 'en',
        size: const Size(390, 844),
        scale: scale,
      );
      expect(find.text('All $total'), findsOneWidget);
      final label = find.text('Favorites $favorites');
      expect(label, findsOneWidget);
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(
        paragraph.size.height + 0.1,
        greaterThanOrEqualTo(paragraph.textSize.height),
      );
      await record(tester, 'category-counts', tag);
      expect(tester.takeException(), isNull);
    });
  }

  // With rates present, the same demo has both known and unknown/expired
  // costs. Capture the real home subtotal and its adjacent qualifier.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      for (final (size, scale) in [
        (const Size(390, 844), 1.0),
        (const Size(320, 640), 2.0),
      ]) {
        final tag =
            '$locale-${size.width.toInt()}-'
            '${brightness.name}-${scale.toInt()}x';
        testWidgets('audit $tag partial monthly cost', (tester) async {
          await store.saveFx(
            FxSettings(
              usdToCny: '7.10',
              eurToCny: '7.75',
              rateDate: LedgerDate.today(now),
            ),
          );
          await ledger.refresh();
          final monthly = FinanceScope.of(ledger, null).monthly;
          expect(monthly.covered, greaterThan(0));
          expect(monthly.unknown + monthly.notApplicable, greaterThan(0));
          expect(monthly.missingFx, 0);
          expect(monthly.complete, isFalse);
          await mount(
            tester,
            HomeShell(controller: ledger),
            locale: locale,
            size: size,
            scale: scale,
            brightness: brightness,
          );
          final l10n = await AppLocalizations.delegate.load(Locale(locale));
          final strip = find.byType(AppKpiStrip).first;
          final amount = find.descendant(
            of: strip,
            matching: find.text('${monthly.formatted}*'),
          );
          final legend = find.text('* ${l10n.r21ServersMonthlyKnownPart}');
          expect(amount, findsOneWidget);
          expect(legend, findsOneWidget);
          expect(
            tester.renderObject<RenderParagraph>(legend).didExceedMaxLines,
            isFalse,
          );
          expect(tester.getRect(amount).top, greaterThanOrEqualTo(0));
          expect(tester.getRect(legend).bottom, lessThanOrEqualTo(size.height));
          await record(tester, 'servers-partial-monthly', tag);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  // The standard demo has both unknown costs and unavailable FX. Record the
  // warning beside the amount, then follow its real incomplete-data route.
  for (final locale in out == null ? <String>[] : ['en', 'zh']) {
    for (final brightness in Brightness.values) {
      final tag = '$locale-390-${brightness.name}-1x';
      testWidgets('audit $tag incomplete costs', (tester) async {
        final monthly = FinanceScope.of(ledger, null).monthly;
        expect(monthly.unknown, greaterThan(0));
        expect(monthly.missingFx, greaterThan(0));
        await mount(
          tester,
          Scaffold(body: FinancePage(controller: ledger)),
          locale: locale,
          size: const Size(390, 844),
          brightness: brightness,
        );
        final warning = find.byKey(const ValueKey('finance-health-toggle'));
        expect(warning, findsOneWidget);
        await record(tester, 'costs-incomplete', tag);
        await tester.ensureVisible(warning);
        await tester.tap(warning);
        await tester.pumpAndSettle();
        final data = find.byKey(const ValueKey('finance-fix-data'));
        await tester.ensureVisible(data);
        await tester.pumpAndSettle();
        await tester.tap(data);
        await tester.pumpAndSettle();
        expect(find.byType(FinanceDetailPage), findsOneWidget);
        await sweep(tester, 'costs-incomplete-detail', tag);
        expect(tester.takeException(), isNull);
      });
    }
  }

  // ---- permanent assertions ------------------------------------------------
  for (final locale in ['en', 'zh']) {
    testWidgets('$locale search placeholders fit at 320 pt', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      final pages = <String, (Widget, String)>{
        'servers': (
          Scaffold(body: ServerList(controller: ledger)),
          l10n.r22ListSearch,
        ),
        'providers': (ProvidersPage(ledger: ledger), l10n.r8SearchProviders),
        'credentials': (
          SecurityPage(ledger: ledger),
          l10n.securitySearchCredentials,
        ),
        'reminders': (
          NotificationPage(controller: ledger),
          l10n.r2TabsSearchHint,
        ),
      };
      for (final entry in pages.entries) {
        await mount(
          tester,
          entry.value.$1,
          locale: locale,
          size: const Size(320, 640),
        );
        final hint = find.text(entry.value.$2);
        if (hint.evaluate().isEmpty) {
          // Search is only offered when there is something to search.
          expect(entry.key, isNot('servers'), reason: 'servers has a search');
          continue;
        }
        final render = tester.renderObject<RenderParagraph>(hint.first);
        expect(
          render.didExceedMaxLines,
          isFalse,
          reason: '${entry.key}: "${entry.value.$2}" is ellipsized',
        );
      }
    });
  }

  for (final locale in ['en', 'zh']) {
    for (final (width, scale) in [
      (320.0, 1.0),
      (390.0, 1.0),
      (440.0, 1.0),
      (440.0, 1.5),
      (320.0, 2.0),
    ]) {
      final stacked = scale >= 1.5;
      final layout = stacked
          ? '3 stacked full-width cards'
          : 'one row of 3 equal columns';
      testWidgets('$locale servers summary is $layout at '
          '${width.toInt()} pt, text x$scale', (tester) async {
        await mount(
          tester,
          Scaffold(body: ServerList(controller: ledger)),
          locale: locale,
          size: Size(width, 844),
          scale: scale,
        );
        final strip = find.byType(AppKpiStrip);
        expect(strip, findsOneWidget);
        final items = tester.widget<AppKpiStrip>(strip).items;
        expect(items, hasLength(3));
        final tiles = find.descendant(
          of: strip,
          matching: find.byType(AppPressable),
        );
        expect(tiles, findsNWidgets(3));
        final first = tester.getRect(tiles.first);
        expect(
          first.width,
          closeTo(stacked ? width - 32 : (width - 48) / 3, .01),
        );
        expect(first.left, closeTo(16, .01));
        for (var i = 0; i < 3; i++) {
          final tile = tiles.at(i);
          final rect = tester.getRect(tile);
          expect(rect.width, closeTo(first.width, .01));
          if (stacked) {
            expect(rect.left, closeTo(first.left, .01));
          } else {
            expect(rect.top, closeTo(first.top, .01));
            expect(rect.bottom, closeTo(first.bottom, .01));
          }
          expect(rect.right, lessThanOrEqualTo(width));
          if (i > 0) {
            final previous = tester.getRect(tiles.at(i - 1));
            expect(
              stacked ? rect.top - previous.bottom : rect.left - previous.right,
              closeTo(8, .01),
            );
          }
          for (final text in [items[i].label, items[i].value]) {
            final content = find.descendant(
              of: tile,
              matching: find.text(text),
            );
            expect(content, findsOneWidget);
            final paragraph = tester.renderObject<RenderParagraph>(content);
            final bounds = MatrixUtils.transformRect(
              paragraph.getTransformTo(null),
              paragraph.paintBounds,
            );
            expect(
              bounds.intersect(rect),
              bounds,
              reason: 'KPI $text outside its card',
            );
            expect(
              paragraph.didExceedMaxLines,
              isFalse,
              reason: 'KPI $text truncated',
            );
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}

void unawaited(Future<void> future) {}
