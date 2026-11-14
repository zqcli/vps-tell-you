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
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/calculator_page.dart';
import 'package:vps_tell_you/finance/finance_page.dart';
import 'package:vps_tell_you/finance/fx_page.dart';
import 'package:vps_tell_you/finance/payment_pages.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/providers/provider_pages.dart';
import 'package:vps_tell_you/security/credential_form.dart';
import 'package:vps_tell_you/security/host_trust_pages.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/proxy_pages.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/security_pages.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_list.dart';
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
/// * Always: the Servers summary stays ONE row of 3 equal columns (320–440 pt,
///   also at 2× text) and the search placeholders fit at 320 pt.
/// * With `VPS_AUDIT_DIR=/some/dir` (otherwise skipped): dumps a PNG of every page / sheet state
///   (render at 2×) and writes `truncated.txt`, the list of every text that
///   was ellipsized (didExceedMaxLines). Use a real font:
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
        // Filter sheet, then the sort sheet.
        await tester.ensureVisible(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.tune_rounded));
        await tester.pumpAndSettle();
        await sweep(tester, 'sheet-filter', tag);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.swap_vert_rounded).first);
        await tester.pumpAndSettle();
        await record(tester, 'sheet-sort', tag);
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        // Row action menu and the archive confirmation + toast.
        final row = find.byKey(ValueKey('server-${ledger.visible.first.id}'));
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
        final session = FakeSftpSession()
          ..homePath = '/home/user'
          ..dir('/home')
          ..dir('/home/user')
          ..file('/home/user/notes.txt', 'hello\nworld')
          ..big('/home/user/huge.iso', 200 * 1024 * 1024)
          ..link('/home/user/shortcut');
        await mount(
          tester,
          SftpBrowserPage(session: session),
          locale: locale,
          size: size.value,
        );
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

  // ---- permanent assertions ------------------------------------------------
  for (final locale in ['en', 'zh']) {
    testWidgets('$locale search placeholders fit at 320 pt', (tester) async {
      final l10n = await AppLocalizations.delegate.load(Locale(locale));
      final pages = <String, (Widget, String)>{
        'servers': (
          Scaffold(body: ServerList(controller: ledger)),
          l10n.serverSearchHint,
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
      (320.0, 2.0),
    ]) {
      testWidgets('$locale servers summary is one row of 3 equal columns at '
          '${width.toInt()} pt, text x$scale', (tester) async {
        await mount(
          tester,
          Scaffold(body: ServerList(controller: ledger)),
          locale: locale,
          size: Size(width, 844),
          scale: scale,
        );
        final strip = find.byType(AppMetricStrip);
        expect(strip, findsOneWidget);
        final cells = find.descendant(
          of: strip,
          matching: find.byType(Semantics),
        );
        expect(cells, findsWidgets);
        // The three values share one baseline row.
        final values = [
          for (final w
              in find
                  .descendant(of: strip, matching: find.byType(Text))
                  .evaluate()
                  .map((e) => e.widget as Text))
            if (w.style?.fontWeight == FontWeight.w600) w,
        ];
        expect(values, hasLength(3));
        final tops = {
          for (final v in values)
            tester.getTopLeft(find.byWidget(v)).dy.round(),
        };
        expect(tops, hasLength(1), reason: 'values are on different rows');
        final lefts = [
          for (final v in values) tester.getCenter(find.byWidget(v)).dx,
        ]..sort();
        final gap1 = lefts[1] - lefts[0], gap2 = lefts[2] - lefts[1];
        expect((gap1 - gap2).abs(), lessThan(2), reason: 'unequal columns');
        expect(tester.takeException(), isNull);
      });
    }
  }
}

void unawaited(Future<void> future) {}
