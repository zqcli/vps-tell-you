import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/power_action.dart';
import 'package:vps_tell_you/connections/sftp_connect_page.dart';
import 'package:vps_tell_you/connections/sftp_identity.dart';
import 'package:vps_tell_you/connections/sftp_pages.dart';
import 'package:vps_tell_you/connections/sftp_session.dart';
import 'package:vps_tell_you/connections/ssh_service.dart';
import 'package:vps_tell_you/connections/terminal_font.dart';
import 'package:vps_tell_you/connections/terminal_page.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/security/credential_pages.dart';
import 'package:vps_tell_you/security/host_trust.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/tools_page.dart';
import 'package:xterm/xterm.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore, hostKey;
import 'support/fake_sftp_session.dart';
import 'terminal_widget_test.dart' show SpySshService;

class _HeldDirectory extends FakeSftpSession {
  final gate = Completer<void>();
  @override
  Future<List<SftpEntry>> list(String path) async {
    if (path == '/other') await gate.future;
    return super.list(path);
  }
}

void main() {
  late LedgerController ledger;
  late FakeSecretStore secrets;
  late SshTarget target;

  setUp(() async {
    sqfliteFfiInit();
    final directory = await Directory.systemTemp.createTemp('ops-ui-');
    final store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.db',
    );
    secrets = FakeSecretStore();
    final security = SecurityController(
      store: store,
      secrets: secrets,
      authenticator: FakeDeviceAuth(),
    );
    ledger = LedgerController(store, security: security);
    addTearDown(() async {
      ledger.dispose();
      await store.close();
      await directory.delete(recursive: true);
    });
    await security.initialize();
    expect(
      await security.saveCredential(
        name: 'Ops login',
        kind: CredentialKind.password,
        defaultUsername: 'ops',
        secret: 'synthetic-fixture-only',
        passphrase: null,
        savePassphrase: false,
      ),
      isTrue,
    );
    final now = DateTime.utc(2026, 10, 1);
    for (final id in ['edge', 'unconfigured']) {
      await store.saveServer(
        ServerRecord(
          id: id,
          name: id,
          vendor: 'fixture',
          host: '192.0.2.5',
          createdAt: now,
          updatedAt: now,
        ),
        isNew: true,
      );
    }
    await ledger.refresh();
    target = SshTarget(
      name: 'edge',
      serverId: 'edge',
      host: '192.0.2.8',
      port: 2222,
      username: 'ops',
      credentialId: security.credentials.single.id,
    );
    expect(
      await security.saveSshConfiguration(
        SshConfiguration(
          serverId: 'edge',
          host: target.host,
          port: target.port,
          username: target.username,
          credentialId: target.credentialId,
        ),
      ),
      isTrue,
    );
  });

  Finder key(String name) => find.byKey(ValueKey(name));

  Future<void> mount(WidgetTester tester, [Widget? child]) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: child ?? ToolsPage(controller: ledger),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final config in [false, true]) {
    testWidgets(
      '${config ? 'SSH settings' : 'Quick Connect'} creates and selects a credential inline',
      (tester) async {
        late final ssh = SpySshService();
        await mount(
          tester,
          config
              ? SshConfigurationPage(ledger: ledger, serverId: 'unconfigured')
              : SshConnectPage(
                  ledger: ledger,
                  initialServerId: 'unconfigured',
                  serviceFactory: (_) => ssh,
                ),
        );
        await tap(
          tester,
          config
              ? find.text('Credential not configured')
              : key('connect-credential-unconfigured-null'),
        );
        await tap(
          tester,
          key(config ? 'ssh-create-credential' : 'connect-create-credential'),
        );
        await tap(tester, find.text('Save username and password'));
        await tester.enterText(key('credential-name'), 'New login');
        await tester.enterText(key('credential-username'), 'deploy');
        await tester.enterText(
          key('credential-secret'),
          'synthetic-inline-only',
        );
        await tap(tester, find.text('Save Credential'));
        final created = ledger.security.credentials.singleWhere(
          (c) => c.name == 'New login',
        );
        expect(find.textContaining('New login'), findsOneWidget);
        expect(find.text('deploy'), findsOneWidget);
        expect(ledger.security.configFor('unconfigured'), isNull);
        if (config) {
          expect(key('connect-save-to-server'), findsNothing);
        } else {
          final save = key('connect-save-to-server');
          expect(tester.widget<AppSwitchRow>(save).value, isTrue);
          await tap(tester, save);
          expect(tester.widget<AppSwitchRow>(save).value, isFalse);
          await tap(tester, key('connect-start'));
          expect(ssh.target!.credentialId, created.id);
          expect(ssh.target!.username, 'deploy');
          expect(ledger.security.configFor('unconfigured'), isNull);
        }
      },
    );
  }

  testWidgets(
    'a conflicting save does not overwrite the newer target or launch SSH',
    (tester) async {
      var attempts = 0;
      await mount(
        tester,
        SshConnectPage(
          ledger: ledger,
          initialServerId: 'edge',
          serviceFactory: (_) {
            attempts++;
            return SpySshService();
          },
        ),
      );
      final save = key('connect-save-to-server');
      expect(tester.widget<AppSwitchRow>(save).value, isFalse);
      final l10n = AppLocalizations.of(tester.element(save));
      expect(find.text(l10n.connectionTemporaryChangesHelp), findsOneWidget);
      await tap(tester, save);
      expect(find.text(l10n.connectionTemporaryChangesHelp), findsNothing);
      expect(find.text(l10n.v2SshSaveToServer), findsNWidgets(2));
      final original = ledger.security.configFor('edge')!;
      await ledger.store.saveSshConfiguration(
        SshConfiguration(
          serverId: 'edge',
          host: '192.0.2.99',
          username: original.username,
          credentialId: original.credentialId,
          revision: original.revision,
        ),
      );
      expect(await ledger.security.reload(), isTrue);
      expect(ledger.security.configFor('edge')!.host, '192.0.2.99');
      await tap(tester, key('connect-start'));
      expect(attempts, 0);
      expect(find.byType(TerminalPage), findsNothing);
      expect(ledger.security.localizedError, isNotNull);
      await ledger.security.reload();
      expect(ledger.security.configFor('edge')!.host, '192.0.2.99');
    },
  );

  for (final change in [
    'none',
    'archived',
    'credential deleted',
    'proxy deleted',
    'read failure',
  ]) {
    testWidgets('one-off SSH reconnect keeps the custom endpoint: $change', (
      tester,
    ) async {
      final ssh = SpySshService();
      await mount(
        tester,
        SshConnectPage(
          ledger: ledger,
          initialServerId: 'edge',
          serviceFactory: (_) => ssh,
        ),
      );
      await tester.enterText(key('connect-host'), '192.0.2.55');
      await tester.enterText(key('connect-port'), '2201');
      if (change == 'proxy deleted') {
        final id = await ledger.security.saveProxy(
          name: 'Office',
          kind: ProxyKind.socks5,
          host: 'proxy.example',
          port: 1080,
        );
        expect(id, isNotNull);
        await tap(tester, key('connect-proxy'));
        await tap(tester, key('proxy-option-$id'));
      }
      expect(
        tester.widget<AppSwitchRow>(key('connect-save-to-server')).value,
        isFalse,
      );
      await tap(tester, key('connect-start'));
      final original = ssh.target!;
      expect(original.serverId, 'edge');
      expect(original.label, 'ops@192.0.2.55:2201');
      expect(ssh.connections, 1);
      final saved = (await ledger.store.sshConfigurations()).single;
      expect(saved.host, target.host);
      expect(saved.port, target.port);
      ssh.disconnect();
      await tester.pumpAndSettle();
      switch (change) {
        case 'archived':
          await ledger.store.archive(ledger.byId('edge')!);
        case 'credential deleted':
          await ledger.store.deleteCredential(
            ledger.security.credentials.single,
          );
        case 'proxy deleted':
          final proxy = ledger.security.proxies.single;
          expect(original.proxyId, proxy.id);
          await ledger.store.deleteProxy(proxy);
        case 'read failure':
          await ledger.store.close();
      }
      await tap(tester, key('terminal-reconnect'));
      if (change == 'none') {
        expect(ssh.connections, 2);
        expect(ssh.target, same(original));
        expect(ssh.connected, isTrue);
        expect(key('terminal-disconnected-banner'), findsNothing);
      } else {
        expect(ssh.connections, 1);
        expect(ssh.connected, isFalse);
        expect(key('terminal-disconnected-banner'), findsOneWidget);
        expect(
          find.text(
            change == 'read failure'
                ? 'Couldn’t read the connection details. Try again.'
                : 'Disconnected because the target changed',
          ),
          findsOneWidget,
        );
      }
      expect(ssh.writes, isEmpty);
    });
  }

  for (final change in ['archived', 'edited', 'credential replaced']) {
    testWidgets(
      'reconnect refuses an $change saved target without losing scrollback',
      (tester) async {
        final ssh = SpySshService();
        await mount(
          tester,
          SshConnectPage(
            ledger: ledger,
            initialServerId: 'edge',
            serviceFactory: (_) => ssh,
          ),
        );
        await tap(tester, key('connect-save-to-server'));
        await tap(tester, key('connect-start'));
        expect(
          tester
              .widget<TerminalPage>(find.byType(TerminalPage))
              .fromSavedConfig,
          isTrue,
        );
        ssh.events.add('retained');
        ssh.disconnect();
        await tester.pumpAndSettle();
        switch (change) {
          case 'archived':
            await ledger.store.archive(ledger.byId('edge')!);
          case 'edited':
            await ledger.store.saveSshConfiguration(
              SshConfiguration(
                serverId: 'edge',
                host: '192.0.2.99',
                username: 'ops',
                credentialId: target.credentialId,
                revision: ledger.security.configFor('edge')!.revision,
              ),
            );
          case 'credential replaced':
            final login = ledger.security.credentials.single;
            expect(
              await ledger.security.saveCredential(
                existing: login,
                kind: login.kind,
                name: login.name,
                defaultUsername: login.defaultUsername,
                secret: 'synthetic-replacement',
              ),
              isTrue,
            );
        }
        await tap(tester, key('terminal-reconnect'));
        expect(
          find.text('Disconnected because the target changed'),
          findsOneWidget,
        );
        expect(key('terminal-disconnected-banner'), findsOneWidget);
        expect(
          tester
              .widget<TerminalView>(find.byType(TerminalView))
              .terminal
              .buffer
              .getText(),
          contains('retained'),
        );
        expect(ssh.connections, 1);
        expect(ssh.writes, isEmpty);
      },
    );
  }

  for (final sftp in [false, true]) {
    testWidgets(
      sftp
          ? 'standalone SFTP picks only configured servers'
          : 'Ops launches configured SSH without a form',
      (tester) async {
        // Hold the credential read, then fail it before socket creation.
        secrets.values.clear();
        final gate = secrets.blockRead = Completer<void>();
        final before = secrets.reads;
        await mount(tester);
        expect(key('ops-launch-unconfigured'), findsNothing);
        if (sftp) {
          await tap(tester, key('tools-sftp'));
          expect(key('server-picker-unconfigured'), findsNothing);
          await tester.tap(key('server-picker-edge'));
        } else {
          await tester.tap(key('ops-launch-edge'));
        }
        for (var i = 0; i < 20 && secrets.reads == before; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(secrets.reads, before + 1);
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byType(SshConnectPage), findsNothing);
        if (sftp) {
          final snapshot = tester
              .widget<SftpConnectPage>(find.byType(SftpConnectPage))
              .snapshot;
          expect(snapshot.config.serverId, target.serverId);
          expect(snapshot.config.host, target.host);
          expect(snapshot.credential.id, target.credentialId);
          expect(find.byType(TerminalPage), findsNothing);
        } else {
          final terminal = tester.widget<TerminalPage>(
            find.byType(TerminalPage),
          );
          expect(terminal.fromSavedConfig, isTrue);
          final launched = terminal.target;
          expect(launched.label, target.label);
          expect(launched.credentialId, target.credentialId);
          expect(launched.serverId, target.serverId);
        }
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.byType(TerminalPage), findsNothing);
        expect(find.byType(SftpBrowserPage), findsNothing);
        expect(secrets.reads, before + 1);
      },
    );
  }

  testWidgets(
    'font size applies live and persists without reconnecting or sending input',
    (tester) async {
      final ssh = SpySshService();
      await mount(
        tester,
        TerminalPage(
          ledger: ledger,
          target: target,
          serviceFactory: (_) => ssh,
        ),
      );
      final original = terminalFontSize.value;
      addTearDown(() => terminalFontSize.value = original);
      terminalFontSize.value = 18;
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TerminalView>(find.byType(TerminalView))
            .textStyle
            .fontSize,
        18,
      );
      final saved = await ledger.store.preferences();
      expect(double.parse(saved['terminal_font_size']!), 18);
      expect(ssh.connections, 1);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'disconnect preserves output; explicit reconnect rechecks trust and drops stale input',
    (tester) async {
      final ssh = SpySshService();
      await mount(
        tester,
        TerminalPage(
          ledger: ledger,
          target: target,
          serviceFactory: (_) => ssh,
        ),
      );
      ssh.events.add('before-disconnect\r\n');
      await tap(tester, key('terminal-commands'));
      await tester.enterText(key('terminal-draft'), 'must-not-replay');
      await tester.pump();
      final draft = tester.widget<TextField>(key('terminal-draft')).controller!;
      final send = tester
          .widget<ButtonStyleButton>(key('terminal-send'))
          .onPressed!;
      ssh.disconnect();
      await tester.pumpAndSettle();
      expect(key('terminal-disconnected-banner'), findsOneWidget);
      expect(key('terminal-draft'), findsNothing);
      expect(draft.text, isEmpty);
      final view = tester.widget<TerminalView>(find.byType(TerminalView));
      expect(view.readOnly, isTrue);
      expect(view.terminal.buffer.getText(), contains('before-disconnect'));
      expect(ssh.connections, 1);
      ssh.request = HostVerificationRequest(
        identity: hostKey(host: target.host, port: target.port),
        status: HostTrustStatus.firstUse,
      );
      await tap(tester, key('terminal-reconnect'));
      expect(ssh.connections, 2);
      expect(ssh.authentications, 1);
      await tap(tester, key('host-verified-check'));
      await tap(tester, key('host-verified-confirm'));
      expect(ssh.authentications, 2);
      expect(key('terminal-disconnected-banner'), findsNothing);
      await tap(tester, key('terminal-commands'));
      expect(
        tester.widget<TextField>(key('terminal-draft')).controller!.text,
        isEmpty,
      );
      send();
      await tester.pumpAndSettle();
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'bookmarks persist per server; batch deletion requires explicit confirmation',
    (tester) async {
      final remote = FakeSftpSession()
        ..dir('/srv')
        ..file('/srv/a')
        ..file('/srv/b')
        ..file('/srv/keep')
        ..homePath = '/srv';
      await mount(
        tester,
        SftpBrowserPage(
          session: remote,
          ledger: ledger,
          serverId: 'edge',
          identity: SftpIdentity.capture(target, ledger),
        ),
      );
      final toggle = tester
          .widget<IconButton>(key('sftp-bookmark-toggle'))
          .onPressed!;
      toggle();
      toggle();
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
      await ledger.refresh();
      expect(ledger.sftpBookmarks('edge'), ['/srv']);
      expect(ledger.sftpBookmarks('unconfigured'), isEmpty);
      await tap(tester, key('sftp-bookmark-toggle'));
      expect(ledger.sftpBookmarks('edge'), isEmpty);
      await tap(tester, key('sftp-multi-select'));
      for (final file in ['a', 'b']) {
        await tap(tester, key('sftp-select-$file'));
      }
      await tap(tester, key('sftp-batch-delete'));
      expect(
        find.text(
          'edge\n${target.label}\n/srv\n\nPermanently delete 2 selected remote items?\n• a\n• b',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('Cancel'));
      expect(remote.exists('/srv/a'), isTrue);
      expect(remote.exists('/srv/b'), isTrue);
      await tap(tester, key('sftp-batch-delete'));
      await tap(tester, find.text('Delete'));
      expect(remote.exists('/srv/a'), isFalse);
      expect(remote.exists('/srv/b'), isFalse);
      expect(remote.exists('/srv/keep'), isTrue);
      expect(key('sftp-batch-delete'), findsNothing);
    },
  );

  testWidgets('bookmark failures are visible and unlock the button', (
    tester,
  ) async {
    await mount(
      tester,
      SftpBrowserPage(
        session: FakeSftpSession(),
        ledger: ledger,
        serverId: 'removed',
      ),
    );
    await tap(tester, key('sftp-bookmark-toggle'));
    expect(
      find.text('This record has changed. Go back and try again.'),
      findsOneWidget,
    );
    expect(ledger.sftpBookmarks('removed'), isEmpty);
    expect(
      tester.widget<IconButton>(key('sftp-bookmark-toggle')).onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'switching directories immediately invalidates a pending batch selection',
    (tester) async {
      final remote = _HeldDirectory()
        ..dir('/other')
        ..file('/keep');
      await ledger.addSftpBookmark('edge', '/other');
      await mount(
        tester,
        SftpBrowserPage(session: remote, ledger: ledger, serverId: 'edge'),
      );
      await tap(tester, key('sftp-multi-select'));
      await tap(tester, key('sftp-select-keep'));
      final stale = tester
          .widget<AppButton>(key('sftp-batch-delete'))
          .onPressed!;
      await tester.tap(find.text('/other'));
      await tester.pump();
      expect(key('sftp-batch-delete'), findsNothing);
      stale();
      await tester.pump();
      expect(find.text('Delete'), findsNothing);
      remote.gate.complete();
      await tester.pumpAndSettle();
      expect(remote.exists('/keep'), isTrue);
      expect(key('sftp-batch-delete'), findsNothing);
    },
  );

  testWidgets(
    'batch delete cannot recursively remove a folder without a second confirmation',
    (tester) async {
      final remote = FakeSftpSession()
        ..dir('/logs')
        ..file('/logs/keep');
      await mount(
        tester,
        SftpBrowserPage(session: remote, ledger: ledger, serverId: 'edge'),
      );
      await tap(tester, key('sftp-multi-select'));
      await tap(tester, key('sftp-select-logs'));
      await tap(tester, key('sftp-batch-delete'));
      await tap(tester, find.text('Delete'));
      expect(remote.exists('/logs/keep'), isTrue);
      expect(find.text('Delete Everything'), findsOneWidget);
      await tap(tester, find.text('Cancel'));
      expect(remote.calls, isNot(contains('deleteRecursive:/logs')));
      expect(remote.exists('/logs/keep'), isTrue);
    },
  );

  Future<SpySshService> openPowerReview(
    WidgetTester tester,
    SshTarget endpoint,
  ) async {
    final ssh = SpySshService();
    addTearDown(ssh.dispose);
    await ssh.connect(endpoint, verifyHost: (_) async => false);
    await mount(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => confirmSshPower(
              context,
              service: ssh,
              action: SshPowerAction.reboot,
            ),
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tap(tester, find.text('Start'));
    expect(key('power-confirm-target'), findsNothing);
    await tap(tester, find.text('Review Target'));
    return ssh;
  }

  testWidgets('power requires the exact one-off endpoint after impact review', (
    tester,
  ) async {
    final custom = SshTarget(
      name: target.name,
      serverId: target.serverId,
      host: target.host,
      port: 2200,
      username: target.username,
      credentialId: target.credentialId,
    );
    final ssh = await openPowerReview(tester, custom);
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('power-confirm-target'));
    await tester.pumpAndSettle();
    expect(key('power-confirm-target').hitTestable(), findsOneWidget);
    for (final wrong in [
      target.name,
      target.host,
      target.label,
      '${custom.label} ',
    ]) {
      await tester.enterText(key('power-confirm-target'), wrong);
      await tester.pump();
      expect(
        tester.widget<FilledButton>(key('power-confirm-submit')).onPressed,
        isNull,
        reason: wrong,
      );
    }
    await tester.enterText(key('power-confirm-target'), custom.label);
    await tester.pump();
    expect(ssh.powers, isEmpty);
    await tap(tester, key('power-confirm-submit'));
    expect(ssh.powers, [SshPowerAction.reboot]);
    expect(ssh.writes, isEmpty);
  });

  testWidgets('power accepts only the displayed escaped domain username', (
    tester,
  ) async {
    final endpoint = SshTarget(
      name: target.name,
      host: '10.0.0.8',
      username: r'DOMAIN\admin',
      credentialId: target.credentialId,
    );
    final ssh = await openPowerReview(tester, endpoint);
    final generation = ssh.generation;
    const displayed = r'DOMAIN\\admin@10.0.0.8:22';
    final preview = tester.widget<SelectableText>(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == displayed),
    );
    final input = key('power-confirm-target');
    final submit = key('power-confirm-submit');
    for (final wrong in [
      endpoint.label,
      endpoint.name,
      r'DOMAIN\\admin@10.0.0.8:2222',
      ' $displayed',
      '$displayed ',
    ]) {
      await tester.enterText(input, wrong);
      await tester.pump();
      expect(
        tester.widget<FilledButton>(submit).onPressed,
        isNull,
        reason: wrong,
      );
    }
    expect(ssh.powers, isEmpty);
    await tester.enterText(input, preview.data!);
    await tester.pump();
    expect(tester.widget<FilledButton>(submit).onPressed, isNotNull);
    await tap(tester, submit);
    expect(ssh.target, same(endpoint));
    expect(ssh.generation, generation);
    expect(ssh.powers, [SshPowerAction.reboot]);
    expect(ssh.writes, isEmpty);
  });

  testWidgets(
    'credential opens directly with linked server, edit and delete without secret reads',
    (tester) async {
      final before = secrets.reads;
      await mount(tester);
      await tap(tester, key('ops-credentials'));
      await tap(tester, find.text('Ops login'));
      expect(find.byType(CredentialDetailPage), findsOneWidget);
      expect(find.text('Linked Servers'), findsOneWidget);
      expect(find.text('edge'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(key('credential-delete-entry'), findsOneWidget);
      expect(
        tester.widget<Text>(key('revealed-secret')).data,
        matches(RegExp(r'^•+$')),
      );
      expect(find.textContaining('synthetic-fixture-only'), findsNothing);
      expect(secrets.reads, before);
    },
  );
}
