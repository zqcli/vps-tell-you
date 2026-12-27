import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vps_tell_you/core/background_grace.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/sftp_connect_page.dart';
import 'package:vps_tell_you/connections/sftp_pages.dart';
import 'package:vps_tell_you/connections/sftp_session.dart';
import 'package:vps_tell_you/connections/ssh_service.dart';
import 'package:vps_tell_you/connections/terminal_page.dart';
import 'package:vps_tell_you/connections/terminal_chrome.dart'
    show TerminalMenuAction;
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/l10n/localized_message.dart';
import 'package:vps_tell_you/security/host_trust.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'security_store_test.dart' show FakeSecretStore, FakeDeviceAuth, hostKey;
import 'support/fake_sftp_session.dart';
import 'support/terminal_test_helpers.dart';
import 'terminal_widget_test.dart' show SpySshService;

class _EntrySecurity extends SecurityController {
  _EntrySecurity(LedgerStore store)
    : super(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      );

  int reads = 0;
  bool failRead = false;
  Completer<void>? gate;

  @override
  Future<void> readMetadata() async {
    reads++;
    await gate?.future;
    if (failRead) throw StateError('synthetic metadata failure');
    await super.readMetadata();
  }
}

/// Stands in for [NativeSshService.connectSftp]: drives the same callbacks the
/// real one does (passphrase, host verification) and returns a fake session.
class FakeSftpService extends SshService {
  FakeSftpService(this.session);
  final FakeSftpSession session;
  @override
  SshStatus status = SshStatus.idle;
  @override
  String? error;
  @override
  SshTarget? target;
  @override
  int generation = 0;
  Completer<void>? hold;
  HostVerificationRequest? request;
  bool needsPassphrase = false;
  final passphrases = <String>[];
  int connects = 0, disconnects = 0;
  bool disposed = false;
  @override
  Stream<String> get output => const Stream.empty();

  @override
  Future<void> connect(
    SshTarget target, {
    required HostVerifier verifyHost,
    KeyPassphraseRequester? requestKeyPassphrase,
  }) async => throw UnimplementedError('SFTP entry never opens a shell');

  @override
  Future<SftpSession> connectSftp(
    SshTarget requested, {
    required HostVerifier verifyHost,
    KeyPassphraseRequester? requestKeyPassphrase,
  }) async {
    target = requested;
    connects++;
    final epoch = ++generation;
    status = SshStatus.connecting;
    notifyListeners();
    SecurityFailure failure(String Function(AppLocalizations) text) =>
        SecurityFailure(LocalizedText(text));
    if (needsPassphrase) {
      final value = await requestKeyPassphrase!('Synthetic encrypted key');
      if (generation != epoch) throw failure((l) => l.sshConnectionCancelled);
      if (value == null) throw failure((l) => l.sshPassphraseCancelled);
      passphrases.add(value);
    }
    if (hold != null) {
      await hold!.future;
      if (generation != epoch) throw failure((l) => l.sshConnectionCancelled);
    }
    if (request != null) {
      status = SshStatus.verifying;
      notifyListeners();
      final accepted = await verifyHost(request!);
      if (generation != epoch) throw failure((l) => l.sshConnectionCancelled);
      if (!accepted) {
        status = SshStatus.failed;
        notifyListeners();
        throw failure((l) => l.sshHostNotTrusted);
      }
    }
    status = SshStatus.connected;
    notifyListeners();
    return session;
  }

  @override
  void write(String value) => fail('SFTP never writes to a shell');
  @override
  void resize(int columns, int rows) {}
  @override
  void disconnect() {
    disconnects++;
    generation++;
    status = SshStatus.disconnected;
    notifyListeners();
  }

  @override
  Future<PowerResult> power(
    SshPowerAction action, {
    required int expectedGeneration,
  }) async => PowerResult.failed;

  @override
  void dispose() {
    disposed = true;
    super.dispose();
  }
}

class SftpSpySsh extends SpySshService {
  SftpSpySsh(this.session);
  FakeSftpSession session;
  SftpErrorKind? failOpen;
  int sftpOpens = 0;
  @override
  Future<SftpSession> openSftpOnClient() async {
    sftpOpens++;
    if (failOpen != null) throw SftpException(failOpen!);
    if (!connected) throw const SftpException(SftpErrorKind.connectionLost);
    return session;
  }
}

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late _EntrySecurity security;
  late FakeSftpSession fake;
  late String credentialId;
  final now = DateTime(2026, 10, 7, 12);

  ServerRecord record(String id, {bool demo = false, String? groupId}) =>
      ServerRecord(
        id: id,
        groupId: groupId,
        name: 'Server $id',
        vendor: 'fixture',
        host: '192.0.2.${id.length}',
        createdAt: now,
        updatedAt: now,
        isDemo: demo,
      );

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('sftp-entry-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    security = _EntrySecurity(store);
    ledger = LedgerController(store, clock: () => now, security: security);
    await ledger.security.initialize();
    expect(
      await ledger.security.saveCredential(
        name: 'Fixture login',
        kind: CredentialKind.password,
        defaultUsername: 'fixture',
        secret: 'synthetic-password-only',
        passphrase: null,
        savePassphrase: false,
      ),
      isTrue,
    );
    credentialId = ledger.security.credentials.single.id;
    for (final s in [
      record('ready'),
      record('nossh'),
      record('demo', demo: true),
      record('old'),
    ]) {
      await store.saveServer(s, isNew: true);
    }
    await ledger.refresh();
    await ledger.security.saveSshConfiguration(
      SshConfiguration(
        serverId: 'ready',
        host: '192.0.2.5',
        username: 'deploy',
        port: 2222,
        credentialId: credentialId,
      ),
    );
    await ledger.security.saveSshConfiguration(
      const SshConfiguration(
        serverId: 'old',
        host: '192.0.2.3',
        username: 'deploy',
        credentialId: null,
      ),
    );
    fake = FakeSftpSession()
      ..dir('/srv')
      ..file('/hello.txt', 'hi');
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  // Each connection attempt gets a fresh service, like the real factory.
  late FakeSftpService service;
  HostVerificationRequest? nextRequest;
  bool nextPassphrase = false;
  Completer<void>? nextHold;
  final services = <FakeSftpService>[];

  Future<void> mountDetail(
    WidgetTester tester,
    String id, {
    String locale = 'zh',
    double width = 390,
    double height = 1400,
    double scale = 1,
    String? font,
    SpySshService? firstShell,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    nextRequest = null;
    nextPassphrase = false;
    nextHold = null;
    services.clear();
    service = FakeSftpService(fake);
    await tester.pumpWidget(
      MaterialApp(
        theme: font == null
            ? appTheme()
            : appTheme().copyWith(
                textTheme: appTheme().textTheme.apply(fontFamily: font),
              ),
        locale: Locale(locale),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: RepaintBoundary(
            key: const ValueKey('primary-connection-capture'),
            child: child!,
          ),
        ),
        home: ServerDetail(
          controller: ledger,
          id: id,
          sshServiceFactory: (_) {
            if (firstShell != null && firstShell.connections == 0) {
              return firstShell;
            }
            service = FakeSftpService(fake)
              ..request = nextRequest
              ..needsPassphrase = nextPassphrase
              ..hold = nextHold;
            services.add(service);
            return service;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('server-sftp')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapSftp(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('server-sftp'));
    await reveal(tester);
    await tester.tap(row);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> configureProxy() async {
    final proxy = await security.saveProxy(
      name: 'Office',
      kind: ProxyKind.socks5,
      host: 'proxy.example',
      port: 1080,
    );
    expect(proxy, isNotNull);
    expect(
      await security.saveSshConfiguration(
        SshConfiguration(
          serverId: 'ready',
          host: '192.0.2.5',
          username: 'deploy',
          port: 2222,
          credentialId: credentialId,
          proxyId: proxy,
          revision: security.configFor('ready')!.revision,
        ),
      ),
      isTrue,
    );
  }

  group('server detail entry', () {
    for (final change in [
      'archive',
      'endpoint change',
      'proxy change',
      'refresh failure',
    ]) {
      testWidgets('direct SSH refuses a stale target after $change', (
        tester,
      ) async {
        final shell = SpySshService();
        addTearDown(() {
          if (!shell.disposed) shell.dispose();
        });
        if (change == 'proxy change') await configureProxy();
        await mountDetail(tester, 'ready', locale: 'en', firstShell: shell);
        switch (change) {
          case 'archive':
            await store.archive(ledger.byId('ready')!);
          case 'endpoint change':
            await store.saveSshConfiguration(
              SshConfiguration(
                serverId: 'ready',
                host: '192.0.2.99',
                username: 'ops',
                credentialId: credentialId,
                revision: security.configFor('ready')!.revision,
              ),
            );
          case 'proxy change':
            final previous = security.proxies.single;
            await store.saveProxy(
              ProxyRecord.fromMap({
                ...previous.toMap(),
                'host': 'other.example',
              }),
              expectedRevision: previous.revision,
            );
          case 'refresh failure':
            security.failRead = true;
            security.invalidate();
        }
        await tester.tap(find.byKey(const ValueKey('server-quick-ssh')));
        await tester.pumpAndSettle();
        expect(shell.connections, 0);
        expect(find.byType(TerminalPage), findsNothing);
        expect(
          find.text(
            change == 'refresh failure'
                ? 'Couldn’t read the connection details. Try again.'
                : 'The data has changed. Reload and try again.',
          ),
          findsOneWidget,
        );
      });
    }

    testWidgets('SFTP sits beside SSH with the same availability', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      final ssh = find.byKey(const ValueKey('server-quick-ssh'));
      final sftp = find.byKey(const ValueKey('server-sftp'));
      expect(sftp, findsOneWidget);
      await reveal(tester);
      expect(find.text('SFTP'), findsOneWidget);
      final target = find.textContaining('deploy@192.0.2.5:2222');
      expect(
        tester.getBottomLeft(target).dy,
        lessThan(tester.getTopLeft(sftp).dy),
      );
      expect(find.text('192.0.2.5'), findsOneWidget);
      expect(tester.getCenter(ssh).dy, tester.getCenter(sftp).dy);
      expect(tester.getTopRight(ssh).dx, lessThan(tester.getTopLeft(sftp).dx));
      expect(tester.widget<InkWell>(sftp).onTap, isNotNull);
      expect(tester.widget<AppButton>(ssh).onPressed, isNotNull);
    });

    testWidgets('English title', (tester) async {
      await mountDetail(tester, 'ready', locale: 'en');
      await reveal(tester);
      expect(find.text('SFTP'), findsOneWidget);
    });

    for (final locale in ['en', 'zh']) {
      for (final (width, scale) in [(320.0, 2.0), (390.0, 1.0)]) {
        testWidgets('$locale primary connections at $width / ${scale}x', (
          tester,
        ) async {
          final fontPath =
              Platform.environment['VPS_I18N_FONT'] ??
              (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                  ? '/Library/Fonts/Arial Unicode.ttf'
                  : 'assets/fonts/DejaVuSansMono.ttf');
          await tester.runAsync(() async {
            final bytes = File(fontPath).readAsBytes();
            for (final family in [
              'Primary connection font',
              'CupertinoSystemText',
              'CupertinoSystemDisplay',
            ]) {
              final loader = FontLoader(family)
                ..addFont(bytes.then(ByteData.sublistView));
              await loader.load();
            }
            if (Platform.environment.containsKey('VPS_PRIMARY_CAPTURE')) {
              final icons = FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
              await icons.load();
            }
          });
          final semantics = tester.ensureSemantics();
          try {
            final shell = SpySshService();
            await mountDetail(
              tester,
              'ready',
              firstShell: shell,
              locale: locale,
              width: width,
              height: 640,
              scale: scale,
              font: 'Primary connection font',
            );
            final l10n = AppLocalizations.of(
              tester.element(find.byType(ServerDetail)),
            );
            final ssh = find.byKey(const ValueKey('server-quick-ssh'));
            final sftp = find.byKey(const ValueKey('server-sftp'));
            await reveal(tester);
            await tester.ensureVisible(ssh);
            await tester.pumpAndSettle();
            for (final (button, text) in [
              (ssh, l10n.v2DirectSsh),
              (sftp, l10n.r22DetailSftp),
            ]) {
              final label = find.descendant(
                of: button,
                matching: find.text(text),
              );
              expect(label, findsOneWidget);
              final paragraph = tester.renderObject<RenderParagraph>(label);
              expect(paragraph.didExceedMaxLines, isFalse, reason: text);
              expect(
                paragraph.size.height + 0.1,
                greaterThanOrEqualTo(paragraph.textSize.height),
                reason: text,
              );
              final rect = tester.getRect(label);
              final bounds = tester.getRect(button);
              expect(rect.left, greaterThanOrEqualTo(bounds.left));
              expect(rect.right, lessThanOrEqualTo(bounds.right));
              expect(rect.top, greaterThanOrEqualTo(bounds.top));
              expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
              for (final word in RegExp(r'[A-Za-z]+').allMatches(text)) {
                expect(
                  paragraph.getBoxesForSelection(
                    TextSelection(
                      baseOffset: word.start,
                      extentOffset: word.end,
                    ),
                  ),
                  hasLength(1),
                  reason: 'The word ${word.group(0)} must not split',
                );
              }
              final node = tester.getSemantics(label).getSemanticsData();
              expect(node.label, contains(text));
              expect(node.hasAction(ui.SemanticsAction.tap), isTrue);
            }
            if (width == 320) {
              expect(
                tester.getBottomLeft(ssh).dy,
                lessThan(tester.getTopLeft(sftp).dy),
              );
              expect(tester.getSize(ssh).width, tester.getSize(sftp).width);
            } else {
              expect(tester.getCenter(ssh).dy, tester.getCenter(sftp).dy);
              expect(
                tester.getTopRight(ssh).dx,
                lessThan(tester.getTopLeft(sftp).dx),
              );
            }
            final out = Platform.environment['VPS_PRIMARY_CAPTURE'];
            if (out != null && width == 320) {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('primary-connection-capture')),
              );
              await tester.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                final file = File('$out/$locale-primary-connections.png');
                await file.parent.create(recursive: true);
                await file.writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }

            await tester.tap(ssh);
            await tester.pumpAndSettle();
            expect(find.byType(SshConnectPage), findsNothing);
            expect(find.byType(TerminalPage), findsOneWidget);
            expect(shell.connections, 1);
            expect(shell.target!.serverId, 'ready');
            expect(shell.target!.label, 'deploy@192.0.2.5:2222');
            expect(shell.target!.credentialId, credentialId);
            shell.disconnect();
            await tester.pumpAndSettle();
            final close = find.byKey(
              const ValueKey('terminal-disconnect-close'),
            );
            await tester.ensureVisible(close);
            await tester.pumpAndSettle();
            await tester.tap(close);
            await tester.pumpAndSettle();
            await reveal(tester);
            final node = tester.getSemantics(
              find.descendant(
                of: sftp,
                matching: find.text(l10n.r22DetailSftp),
              ),
            );
            node.owner!.performAction(node.id, ui.SemanticsAction.tap);
            await tester.pumpAndSettle();
            expect(find.byType(SftpBrowserPage), findsOneWidget);
            expect(service.target!.label, 'deploy@192.0.2.5:2222');
            expect(service.target!.credentialId, credentialId);
            expect(service.connects, 1);
            expect(tester.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        });
      }
    }

    for (final id in ['nossh', 'demo', 'old']) {
      testWidgets('narrow SFTP keeps the $id connection guard', (tester) async {
        if (id == 'old') {
          await store.archive(ledger.byId('old')!);
          await ledger.refresh();
        }
        await mountDetail(tester, id, width: 320, height: 640, scale: 2);
        final l10n = AppLocalizations.of(
          tester.element(find.byType(ServerDetail)),
        );
        final sftp = find.byKey(const ValueKey('server-sftp'));
        if (id == 'nossh') {
          expect(sftp, findsNothing);
          expect(find.byKey(const ValueKey('server-quick-ssh')), findsNothing);
          expect(find.text(l10n.r22DetailSetup), findsWidgets);
        } else {
          expect(sftp, findsNothing);
          expect(find.byKey(const ValueKey('server-quick-ssh')), findsNothing);
          expect(
            find.byKey(const ValueKey('server-ssh-settings')),
            findsNothing,
          );
          expect(
            find.text(
              id == 'demo'
                  ? l10n.serverDemoWarning
                  : l10n.uiDetailArchivedUnavailable,
            ),
            findsWidgets,
          );
        }
        expect(service.connects, 0);
        expect(find.byType(SftpBrowserPage), findsNothing);
      });
    }

    testWidgets(
      'no SSH configuration: primary setup opens configuration directly',
      (tester) async {
        await mountDetail(tester, 'nossh');
        final row = find.byKey(const ValueKey('server-ssh-settings'));
        expect(tester.widget<AppButton>(row).onPressed, isNotNull);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byType(SshConfigurationPage), findsOneWidget);
        expect(service.connects, 0);
      },
    );

    testWidgets('demo servers explain instead of connecting', (tester) async {
      await mountDetail(tester, 'demo');
      expect(find.byKey(const ValueKey('server-sftp')), findsNothing);
      expect(find.textContaining('演示'), findsWidgets);
      expect(service.connects, 0);
      expect(find.byType(SftpBrowserPage), findsNothing);
    });

    testWidgets('archived servers explain instead of connecting', (
      tester,
    ) async {
      await store.archive(ledger.byId('old')!);
      await ledger.refresh();
      await mountDetail(tester, 'old');
      expect(find.byKey(const ValueKey('server-sftp')), findsNothing);
      expect(find.text('已归档的服务器不能进行此操作。'), findsOneWidget);
      expect(service.connects, 0);
    });

    testWidgets(
      'a changed saved target must be visible before SFTP can use it',
      (tester) async {
        await mountDetail(tester, 'ready');
        final original = ledger.security.configFor('ready')!;
        await store.saveSshConfiguration(
          SshConfiguration(
            serverId: 'ready',
            host: '2001:db8::5',
            username: 'ops',
            port: 2200,
            credentialId: credentialId,
            revision: original.revision,
          ),
        );
        expect(find.textContaining('deploy@192.0.2.5:2222'), findsOneWidget);
        await tapSftp(tester);
        await tester.pumpAndSettle();
        expect(service.connects, 0);
        expect(find.text('192.0.2.5'), findsOneWidget);
        final target = find.textContaining('ops@[2001:db8::5]:2200');
        expect(
          tester.getBottomLeft(target).dy,
          lessThan(
            tester.getTopLeft(find.byKey(const ValueKey('server-sftp'))).dy,
          ),
        );
        await tapSftp(tester);
        await tester.pumpAndSettle();
        expect(service.target!.label, 'ops@[2001:db8::5]:2200');
        expect(service.connects, 1);
      },
    );

    testWidgets(
      'standalone browser and delete use the reviewed group and login',
      (tester) async {
        ledger.records = [record('ready', groupId: 'g')];
        ledger.groups = [const ServerGroup(id: 'g', name: 'Prod', position: 0)];
        await mountDetail(tester, 'ready');
        await tapSftp(tester);
        await tester.pumpAndSettle();
        expect(find.text('Server ready · Prod'), findsOneWidget);
        expect(find.textContaining('deploy@'), findsNothing);
        ledger.groups = [const ServerGroup(id: 'g', name: 'Test', position: 0)];
        await tester.tap(find.byKey(const ValueKey('sftp-connection')));
        await tester.pumpAndSettle();
        const details = 'Server ready · Prod\ndeploy@192.0.2.5:2222';
        expect(find.text(details), findsOneWidget);
        await tester.tap(find.text('hello.txt'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('sftp-action-delete')));
        await tester.pumpAndSettle();
        expect(find.textContaining('$details\n/hello.txt'), findsOneWidget);
        expect(find.textContaining('synthetic-password-only'), findsNothing);
        expect(find.textContaining(credentialId), findsNothing);
      },
    );

    testWidgets('connects through the same host check, then browses', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      nextRequest = HostVerificationRequest(
        identity: hostKey(host: '192.0.2.5', port: 2222),
        status: HostTrustStatus.firstUse,
      );
      await tapSftp(tester);
      // The terminal's own verification dialog, unchanged.
      expect(find.byKey(const ValueKey('host-verified-check')), findsOneWidget);
      expect(service.target!.label, 'deploy@192.0.2.5:2222');
      expect(service.target!.credentialId, credentialId);
      expect(find.byType(SftpBrowserPage), findsNothing);
      await tester.tap(find.byKey(const ValueKey('host-verified-check')));
      // The connecting spinner never settles.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('host-verified-confirm')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byType(SftpBrowserPage), findsOneWidget);
      expect(find.text('hello.txt'), findsOneWidget);
      expect(service.status, SshStatus.connected);
      // Closing the page closes the connection.
      await tester.tap(find.byKey(const ValueKey('app-nav-back')));
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(fake.closed, isTrue);
      expect(find.byType(ServerDetail), findsOneWidget);
    });

    testWidgets('refusing the host key ends with a retryable error', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      final before = security.reads;
      nextRequest = HostVerificationRequest(
        identity: hostKey(host: '192.0.2.5', port: 2222),
        status: HostTrustStatus.firstUse,
      );
      await tapSftp(tester);
      await tester.tap(find.text('拒绝连接'));
      await tester.pumpAndSettle();
      expect(find.text('无法打开 SFTP'), findsOneWidget);
      expect(find.text('主机未获信任，未进行认证'), findsOneWidget);
      expect(security.reads, before + 1);
      expect(find.byType(SftpBrowserPage), findsNothing);
      nextRequest = null;
      await tester.tap(find.byKey(const ValueKey('sftp-connect-retry')));
      await tester.pumpAndSettle();
      expect(security.reads, before + 2);
      expect(services, hasLength(2));
      expect(find.byType(SftpBrowserPage), findsOneWidget);
    });

    for (final change in ['target', 'proxy', 'credential', 'archive']) {
      testWidgets(
        'after rejection a changed $change requires fresh confirmation',
        (tester) async {
          if (change == 'proxy') await configureProxy();
          await mountDetail(tester, 'ready');
          nextRequest = HostVerificationRequest(
            identity: hostKey(host: '192.0.2.5', port: 2222),
            status: HostTrustStatus.firstUse,
          );
          await tapSftp(tester);
          await tester.tap(find.text('拒绝连接'));
          await tester.pumpAndSettle();
          expect(find.text('主机未获信任，未进行认证'), findsOneWidget);
          nextRequest = null;
          switch (change) {
            case 'target':
              await store.saveSshConfiguration(
                SshConfiguration(
                  serverId: 'ready',
                  host: '192.0.2.85',
                  username: 'ops',
                  port: 2200,
                  credentialId: credentialId,
                  revision: security.configFor('ready')!.revision,
                ),
              );
            case 'proxy':
              final previous = security.proxies.single;
              expect(
                await security.saveProxy(
                  existing: previous,
                  name: previous.name,
                  kind: previous.kind,
                  host: 'other.example',
                  port: previous.port,
                ),
                previous.id,
              );
            case 'credential':
              final previous = security.credentials.single;
              expect(
                await security.saveCredential(
                  existing: previous,
                  name: previous.name,
                  kind: previous.kind,
                  defaultUsername: previous.defaultUsername,
                  secret: 'synthetic-replacement',
                ),
                isTrue,
              );
            case 'archive':
              await store.archive(ledger.byId('ready')!);
          }
          final before = security.reads;
          await tester.tap(find.byKey(const ValueKey('sftp-connect-retry')));
          await tester.pumpAndSettle();
          expect(security.reads, before + 1);
          expect(services, hasLength(1));
          expect(service.connects, 1);
          expect(service.disposed, isTrue);
          expect(find.byType(SftpBrowserPage), findsNothing);
          expect(find.byType(SftpConnectPage), findsNothing);
          expect(find.byType(ServerDetail), findsOneWidget);
          expect(find.text('资料已变化，请重读后重试'), findsOneWidget);
          if (change == 'target') {
            expect(find.textContaining('ops@192.0.2.85:2200'), findsOneWidget);
          }
        },
      );
    }

    testWidgets(
      'cancel during the single deferred read cannot start a service',
      (tester) async {
        await mountDetail(tester, 'ready');
        final before = security.reads;
        final gate = security.gate = Completer<void>();
        await tapSftp(tester);
        expect(find.byType(SftpConnectPage), findsOneWidget);
        expect(security.reads, before + 1);
        expect(services, isEmpty);
        await tester.tap(find.byKey(const ValueKey('sftp-connect-cancel')));
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(ServerDetail), findsOneWidget);
        expect(services, isEmpty);
      },
    );

    testWidgets('a target edit invalidates an outstanding host verification', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      nextRequest = HostVerificationRequest(
        identity: hostKey(host: '192.0.2.5', port: 2222),
        status: HostTrustStatus.firstUse,
      );
      await tapSftp(tester);
      await tester.tap(find.byKey(const ValueKey('host-verified-check')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        await security.saveSshConfiguration(
          SshConfiguration(
            serverId: 'ready',
            host: '192.0.2.85',
            username: 'ops',
            port: 2200,
            credentialId: credentialId,
            revision: security.configFor('ready')!.revision,
          ),
        ),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('host-verified-confirm')), findsNothing);
      expect(find.byType(SftpConnectPage), findsNothing);
      expect(find.byType(SftpBrowserPage), findsNothing);
      expect(find.textContaining('ops@192.0.2.85:2200'), findsOneWidget);
      expect(service.disconnects, greaterThan(0));
      expect(service.disposed, isTrue);
    });

    testWidgets('private-key passphrase uses the terminal prompt', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      nextPassphrase = true;
      await tapSftp(tester);
      final field = tester.widget<TextField>(
        find.byKey(const ValueKey('ssh-key-passphrase')),
      );
      expect(field.obscureText, isTrue);
      await tester.enterText(
        find.byKey(const ValueKey('ssh-key-passphrase')),
        'SYNTHETIC-KEY-UNLOCK',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ssh-key-passphrase-submit')));
      await tester.pumpAndSettle();
      expect(service.passphrases, ['SYNTHETIC-KEY-UNLOCK']);
      expect(field.controller!.text, isEmpty);
      expect(find.byType(SftpBrowserPage), findsOneWidget);
    });

    testWidgets('connecting can be cancelled and leaves nothing open', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      nextHold = Completer<void>();
      await tapSftp(tester);
      expect(find.byKey(const ValueKey('sftp-connect-status')), findsOneWidget);
      expect(find.text('正在连接 SFTP…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sftp-connect-cancel')));
      await tester.pumpAndSettle();
      expect(find.byType(ServerDetail), findsOneWidget);
      expect(service.disconnects, greaterThan(0));
      nextHold!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SftpBrowserPage), findsNothing);
      expect(service.disposed, isTrue);
    });

    testWidgets('a missing credential offers the SSH settings', (tester) async {
      await mountDetail(tester, 'old');
      expect(find.text('为 SFTP 选择凭据'), findsOneWidget);
      await tapSftp(tester);
      await tester.pumpAndSettle();
      expect(find.byType(SshConfigurationPage), findsOneWidget);
      expect(service.connects, 0);
    });

    testWidgets('backgrounding the browser returns to the detail with a note', (
      tester,
    ) async {
      await mountDetail(tester, 'ready');
      await tapSftp(tester);
      await tester.pumpAndSettle();
      expect(find.byType(SftpBrowserPage), findsOneWidget);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      // The session is kept for the grace period first.
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(SftpBrowserPage), findsOneWidget);
      expect(fake.closed, isFalse);
      await tester.pump(fixedBackgroundGrace);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.byType(SftpBrowserPage), findsNothing);
      expect(find.textContaining('应用在后台停留过久，与 '), findsOneWidget);
      expect(find.textContaining('的 SFTP 会话已结束'), findsOneWidget);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      expect(fake.closed, isTrue);
    });
  });

  group('terminal sheet', () {
    late SftpSpySsh ssh;
    const target = SshTarget(
      name: 'Synthetic target',
      host: '127.0.0.1',
      username: 'fixture',
      port: 22022,
      credentialId: 'fixture-only',
    );

    Future<void> mountTerminal(
      WidgetTester tester, {
      String draft = '',
      SshTarget connection = target,
      bool holdConnecting = false,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      ssh = SftpSpySsh(fake)..holdConnecting = holdConnecting;
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TerminalPage(
                      ledger: ledger,
                      target: connection,
                      serviceFactory: (_) => ssh,
                    ),
                  ),
                ),
                child: const Text('Open terminal fixture'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open terminal fixture'));
      await tester.pumpAndSettle();
      await seedTerminalDraft(tester, draft);
    }

    Future<void> openSftpFromMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('终端菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SFTP 文件'));
      await tester.pumpAndSettle();
    }

    testWidgets(
      'terminal SFTP uses the original SSH target after ledger changes',
      (tester) async {
        ledger.records = [record('ready', groupId: 'g')];
        ledger.groups = [const ServerGroup(id: 'g', name: 'Prod', position: 0)];
        await mountTerminal(
          tester,
          connection: SshTarget(
            name: 'Original',
            serverId: 'ready',
            host: 'override.example',
            username: 'admin',
            credentialId: credentialId,
          ),
        );
        ledger.groups = [
          const ServerGroup(id: 'g', name: 'Other', position: 0),
        ];
        await openSftpFromMenu(tester);
        final browser = find.byType(SftpBrowserPage);
        expect(
          find.descendant(of: browser, matching: find.text('Original · Prod')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: browser, matching: find.textContaining('admin@')),
          findsNothing,
        );
        await tester.tap(find.byKey(const ValueKey('sftp-connection')));
        await tester.pumpAndSettle();
        expect(
          find.text('Original · Prod\nadmin@override.example:22'),
          findsOneWidget,
        );
        expect(ssh.connections, 1);
      },
    );

    testWidgets(
      'temporary terminal identifies its IPv6 destination without a ledger row',
      (tester) async {
        await mountTerminal(
          tester,
          connection: SshTarget(
            name: '',
            isTemporary: true,
            host: '2001:db8::1',
            port: 2222,
            username: 'ops',
            credentialId: credentialId,
          ),
        );
        await openSftpFromMenu(tester);
        expect(
          find.descendant(
            of: find.byType(SftpBrowserPage),
            matching: find.text('[2001:db8::1]:2222'),
          ),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('sftp-connection')));
        await tester.pumpAndSettle();
        expect(find.textContaining('\nops@[2001:db8::1]:2222'), findsOneWidget);
      },
    );

    testWidgets(
      'menu opens the browser as a sheet without touching the shell',
      (tester) async {
        await mountTerminal(tester, draft: 'echo unsent');
        expect(ssh.connected, isTrue);
        await openSftpFromMenu(tester);
        expect(ssh.sftpOpens, 1);
        expect(find.byType(SftpBrowserPage), findsOneWidget);
        expect(find.text('hello.txt'), findsOneWidget);
        expect(find.byKey(const ValueKey('sftp-close')), findsOneWidget);
        // Same connection: no reconnect, no extra auth, no shell bytes.
        expect(ssh.connections, 1);
        expect(ssh.authentications, 1);
        expect(ssh.writes, isEmpty);
        expect(ssh.disconnections, 0);

        // Doing file work still sends nothing to the shell.
        await tester.tap(find.byKey(const ValueKey('sftp-add')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('sftp-new-folder')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('sftp-name-field')),
          'made',
        );
        await tester.tap(find.byKey(const ValueKey('sftp-name-submit')));
        await tester.pumpAndSettle();
        expect(fake.exists('/made'), isTrue);
        expect(ssh.writes, isEmpty);

        // Closing the sheet closes the channel only.
        await tester.tap(find.byKey(const ValueKey('sftp-close')));
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        expect(find.byType(SftpBrowserPage), findsNothing);
        expect(find.byType(TerminalPage), findsOneWidget);
        expect(fake.closed, isTrue);
        expect(ssh.connected, isTrue);
        expect(ssh.disconnections, 0);
        expect(ssh.writes, isEmpty);
        // The command draft survived.
        if (find.byKey(const ValueKey('terminal-draft')).evaluate().isEmpty) {
          await tester.tap(find.byKey(const ValueKey('terminal-commands')));
          await tester.pumpAndSettle();
        }
        expect(
          tester
              .widget<TextField>(find.byKey(const ValueKey('terminal-draft')))
              .controller!
              .text,
          'echo unsent',
        );
      },
    );

    testWidgets('the sheet closes when the SSH session ends', (tester) async {
      await mountTerminal(tester);
      await openSftpFromMenu(tester);
      expect(find.byType(SftpBrowserPage), findsOneWidget);
      ssh.disconnect();
      await tester.pumpAndSettle();
      expect(find.byType(SftpBrowserPage), findsNothing);
      expect(find.byType(TerminalPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('terminal-disconnected-banner')),
        findsOneWidget,
      );
      expect(fake.closed, isTrue);
    });

    testWidgets('a refused subsystem is a short toast and the shell stays', (
      tester,
    ) async {
      await mountTerminal(tester);
      fake = FakeSftpSession();
      ssh.failOpen = SftpErrorKind.unavailable;
      await openSftpFromMenu(tester);
      expect(find.text('此连接无法使用 SFTP'), findsOneWidget);
      expect(find.byType(SftpBrowserPage), findsNothing);
      expect(ssh.connected, isTrue);
      expect(ssh.writes, isEmpty);
    });

    testWidgets('the menu entry is disabled while not connected', (
      tester,
    ) async {
      await mountTerminal(tester, holdConnecting: true);
      expect(ssh.connected, isFalse);
      await tester.tap(find.byTooltip('终端菜单'));
      await tester.pumpAndSettle();
      final item = tester.widget<PopupMenuItem<TerminalMenuAction>>(
        find.widgetWithText(PopupMenuItem<TerminalMenuAction>, 'SFTP 文件'),
      );
      expect(item.enabled, isFalse);
      await tester.tap(find.text('SFTP 文件'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(ssh.sftpOpens, 0);
      expect(find.byType(SftpBrowserPage), findsNothing);
    });
  });
}
