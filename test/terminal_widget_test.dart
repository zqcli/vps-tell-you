import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:xterm/xterm.dart';
import 'package:vps_tell_you/connections/connection_pages.dart';
import 'package:vps_tell_you/connections/snippet.dart';
import 'package:vps_tell_you/connections/ssh_service.dart';
import 'package:vps_tell_you/connections/terminal_page.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/background_grace.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/security/host_trust.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'support/fake_background_native.dart';
import 'support/terminal_test_helpers.dart';
import 'security_store_test.dart' show FakeSecretStore, FakeDeviceAuth, hostKey;

/// Never opens a socket or executes a real command, including power commands.
class SpySshService extends SshService {
  @override
  SshStatus status = SshStatus.idle;
  @override
  String? error;
  @override
  SshTarget? target;
  @override
  int generation = 0;
  @override
  int? exitStatus;
  final writes = <String>[];
  final sizes = <(int, int)>[];
  final powers = <SshPowerAction>[];
  final events = StreamController<String>.broadcast(sync: true);
  HostVerificationRequest? request;
  int connections = 0, authentications = 0, disconnections = 0;
  bool disposed = false;
  bool holdConnecting = false, needsPassphrase = false;
  String? failWith;
  final passphrases = <String>[];
  @override
  Stream<String> get output => events.stream;
  @override
  Future<void> connect(
    SshTarget target, {
    required HostVerifier verifyHost,
    KeyPassphraseRequester? requestKeyPassphrase,
  }) async {
    this.target = target;
    final epoch = ++generation;
    connections++;
    status = SshStatus.connecting;
    notifyListeners();
    if (needsPassphrase) {
      final passphrase = await requestKeyPassphrase?.call(
        'Synthetic encrypted key',
      );
      if (disposed || generation != epoch) return;
      if (passphrase == null) {
        status = SshStatus.disconnected;
        notifyListeners();
        return;
      }
      passphrases.add(passphrase);
    }
    if (holdConnecting) return;
    if (failWith != null) {
      status = SshStatus.failed;
      error = failWith;
      notifyListeners();
      return;
    }
    if (request != null) {
      status = SshStatus.verifying;
      notifyListeners();
      final accepted = await verifyHost(request!);
      if (disposed || generation != epoch) return;
      if (!accepted) {
        status = SshStatus.failed;
        notifyListeners();
        return;
      }
    }
    authentications++;
    status = SshStatus.connected;
    notifyListeners();
  }

  @override
  void write(String value) {
    if (connected) writes.add(value);
  }

  @override
  void resize(int columns, int rows) => sizes.add((columns, rows));
  @override
  void disconnect() {
    if (disposed) return;
    disconnections++;
    generation++;
    status = SshStatus.disconnected;
    notifyListeners();
  }

  @override
  Future<PowerResult> power(
    SshPowerAction action, {
    required int expectedGeneration,
  }) async {
    if (!connected || generation != expectedGeneration) {
      return PowerResult.failed;
    }
    powers.add(action);
    return PowerResult.unknown;
  }

  @override
  void dispose() {
    disposed = true;
    events.close();
    super.dispose();
  }
}

class _FakeBackgroundSession implements BackgroundSession {
  final ends = <bool>[];
  @override
  bool get isLive => ends.isEmpty;
  @override
  void endInBackground({required bool graceExpired}) => ends.add(graceExpired);
}

void main() {
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;
  late SpySshService ssh;
  const target = SshTarget(
    name: 'Synthetic target',
    host: '127.0.0.1',
    username: 'fixture',
    port: 22022,
    credentialId: 'fixture-only',
  );

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('vps-terminal-widget-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
    );
    ledger = LedgerController(
      store,
      security: SecurityController(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      ),
    );
    await ledger.refresh();
    ssh = SpySshService();
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester, {
    Widget? child,
    SshTarget sessionTarget = target,
    String draft = '',
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      child ??
                      TerminalPage(
                        ledger: ledger,
                        target: sessionTarget,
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

  // A new page needs a fresh service: the previous one was disposed with it.
  Future<void> reopen(
    WidgetTester tester, {
    bool needsPassphrase = false,
  }) async {
    // Let the previous page's toast expire: it would cover the key bar.
    await tester.pump(const Duration(seconds: 6));
    ssh = SpySshService()..needsPassphrase = needsPassphrase;
    await tester.tap(find.text('Open terminal fixture'));
    await tester.pumpAndSettle();
  }

  void goBackground(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void comeBack(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void expectClosed(WidgetTester tester) {
    expect(find.byType(TerminalPage), findsNothing);
    expect(find.text('Open terminal fixture'), findsOneWidget);
  }

  void expectDisconnected(WidgetTester tester) {
    expect(find.byType(TerminalPage), findsOneWidget);
    expect(
      tester.widget<TerminalView>(find.byType(TerminalView)).readOnly,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('terminal-disconnected-banner')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('terminal-reconnect')), findsOneWidget);
    expect(ssh.connections, 1);
    expect(ssh.connected, isFalse);
    expect(ssh.disposed, isFalse);
  }

  Future<void> closeDisconnected(WidgetTester tester) async {
    expectDisconnected(tester);
    await tester.tap(find.byKey(const ValueKey('terminal-disconnect-close')));
    await tester.pumpAndSettle();
    expectClosed(tester);
    expect(ssh.disposed, isTrue);
  }

  Future<void> openCommands(WidgetTester tester) async {
    if (find.byKey(const ValueKey('terminal-draft')).evaluate().isNotEmpty) {
      return;
    }
    await tester.tap(find.byKey(const ValueKey('terminal-commands')));
    await tester.pumpAndSettle();
  }

  Future<void> closeCommands(WidgetTester tester) async {
    if (find
        .byKey(const ValueKey('terminal-commands-close'))
        .evaluate()
        .isEmpty) {
      return;
    }
    await tester.tap(find.byKey(const ValueKey('terminal-commands-close')));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    final description = finder.describeMatch(Plurality.many);
    if (finder.evaluate().isEmpty && description.contains('terminal-send')) {
      await openCommands(tester);
    }
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> textTap(WidgetTester tester, String label) async {
    await tap(tester, find.text(label).last);
  }

  Future<void> draft(WidgetTester tester, String value) async {
    await openCommands(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('terminal-draft')));
    await tester.enterText(find.byKey(const ValueKey('terminal-draft')), value);
    await tester.pump();
  }

  Future<String> currentDraft(WidgetTester tester) async {
    await openCommands(tester);
    return tester
        .widget<TextField>(find.byKey(const ValueKey('terminal-draft')))
        .controller!
        .text;
  }

  testWidgets(
    'opening the terminal connects once; confirmed exit cleans immediately',
    (tester) async {
      await mount(tester);
      expect(find.byType(TerminalView), findsOneWidget);
      expect(ssh.connections, 1);
      expect(ssh.authentications, 1);
      expect(ssh.writes, isEmpty);
      expect(ssh.sizes, isNotEmpty);
      await tester.tap(find.byTooltip('退出终端'));
      await tester.pumpAndSettle();
      expect(ssh.connected, isTrue);
      await tester.tap(find.widgetWithText(FilledButton, '断开并退出'));
      await tester.pump();
      expect(ssh.connected, isFalse);
      await tester.pumpAndSettle();
      expect(ssh.disposed, isTrue);
      expect(find.text('Open terminal fixture'), findsOneWidget);
    },
  );

  testWidgets('disconnect while loading snippets never opens the old drawer', (
    tester,
  ) async {
    await mount(tester);
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      '${directory.path}/ledger.sqlite3',
    );
    final entered = Completer<void>();
    final release = Completer<void>();
    final held = db.transaction((_) async {
      entered.complete();
      await release.future;
    });
    await entered.future;
    try {
      await openCommands(tester);
      expect(
        tester.widget<TerminalView>(find.byType(TerminalView)).readOnly,
        isTrue,
      );
      expect(find.byKey(const ValueKey('terminal-draft')), findsNothing);
      ssh.disconnect();
      await tester.pumpAndSettle();
      expectDisconnected(tester);
    } finally {
      release.complete();
      await held;
    }
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(ssh.writes, isEmpty);
  });

  testWidgets(
    'a failed snippet read is visible and leaves management accessible',
    (tester) async {
      await mount(tester);
      await store.close();
      await openCommands(tester);
      expect(
        find.byKey(const ValueKey('terminal-snippets-error')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const ValueKey('terminal-insert-snippet')),
            )
            .onPressed,
        isNotNull,
      );
      expect(await currentDraft(tester), isEmpty);
      expect(ssh.writes, isEmpty);
    },
  );

  group('reconnect with a stored credential', () {
    late SshTarget reconnectTarget;
    setUp(() async {
      expect(
        await ledger.security.saveCredential(
          name: 'Reconnect fixture',
          kind: CredentialKind.password,
          defaultUsername: target.username,
          secret: 'synthetic-reconnect-only',
        ),
        isTrue,
      );
      reconnectTarget = SshTarget(
        name: target.name,
        host: target.host,
        username: target.username,
        port: target.port,
        credentialId: ledger.security.credentials.single.id,
      );
    });

    testWidgets(
      'a new shell cannot inherit alternate screen, hidden cursor or application keys',
      (tester) async {
        await mount(tester, sessionTarget: reconnectTarget);
        final old = tester
            .widget<TerminalView>(find.byType(TerminalView))
            .terminal;
        ssh.events.add('\x1b[?1049h\x1b[?25l\x1b[?1hprevious-shell');
        ssh.disconnect();
        await tester.pumpAndSettle();
        expectDisconnected(tester);
        expect(old.cursorKeysMode, isTrue);
        expect(old.isUsingAltBuffer, isTrue);
        expect(old.cursorVisibleMode, isFalse);
        expect(old.buffer.getText(), contains('previous-shell'));
        await tap(tester, find.byKey(const ValueKey('terminal-reconnect')));
        final fresh = tester
            .widget<TerminalView>(find.byType(TerminalView))
            .terminal;
        expect(fresh, isNot(same(old)));
        expect(fresh.isUsingAltBuffer, isFalse);
        expect(fresh.cursorKeysMode, isFalse);
        expect(fresh.cursorVisibleMode, isTrue);
        expect(fresh.buffer.getText(), isNot(contains('previous-shell')));
        old.textInput('obsolete');
        await tap(tester, find.byTooltip('向上方向键'));
        expect(ssh.writes, ['\x1b[A']);
      },
    );

    testWidgets(
      'drawer snippet previews escaped draft without sending or replaying it',
      (tester) async {
        const content = 'echo one\r\necho two\x1b[2J';
        await store.saveSnippet(
          const CommandSnippet(
            id: 'fixture-snippet',
            name: 'Synthetic multiline',
            content: content,
          ),
          isNew: true,
        );
        await mount(tester, sessionTarget: reconnectTarget);
        await openCommands(tester);
        await tap(
          tester,
          find.byKey(const ValueKey('drawer-snippet-fixture-snippet')),
        );
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.text(escapedCommandPreview(content)),
          ),
          findsOneWidget,
        );
        expect(ssh.writes, isEmpty);
        expect(await currentDraft(tester), content);
        expect(ssh.writes, isEmpty);
        await closeCommands(tester);
        ssh.disconnect();
        await tester.pumpAndSettle();
        expectDisconnected(tester);
        expect(find.text('已断开'), findsOneWidget);
        expect(ssh.connections, 1);
        expect(ssh.writes, isEmpty);
        await tap(tester, find.byKey(const ValueKey('terminal-reconnect')));
        expect(ssh.connections, 2);
        expect(await currentDraft(tester), isEmpty);
        expect(ssh.writes, isEmpty);
      },
    );
  });

  testWidgets(
    'ending the session closes the panel and invalidates captured send callbacks',
    (tester) async {
      await mount(tester, draft: 'echo must-not-send\r');
      await openCommands(tester);
      final send = tester
          .widget<ButtonStyleButton>(
            find.byKey(const ValueKey('terminal-send')),
          )
          .onPressed!;
      ssh.disconnect();
      await tester.pump();
      for (final key in ['terminal-send', 'terminal-send-execute']) {
        expect(
          tester.widget<ButtonStyleButton>(find.byKey(ValueKey(key))).onPressed,
          isNull,
        );
      }
      await tester.pumpAndSettle();
      expectDisconnected(tester);
      expect(find.byKey(const ValueKey('terminal-send')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      send();
      await tester.pumpAndSettle();
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets('special keys and xterm input work only while connected', (
    tester,
  ) async {
    await mount(tester);
    expect(find.byIcon(Icons.keyboard_arrow_up), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_down), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_left), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_arrow_right), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.keyboard_arrow_up)).semanticLabel,
      '向上方向键',
    );
    await textTap(tester, 'Ctrl+C');
    await tap(tester, find.byTooltip('向上方向键'));
    final terminal = tester
        .widget<TerminalView>(find.byType(TerminalView))
        .terminal;
    terminal.textInput('pwd');
    expect(ssh.writes, ['\x03', '\x1b[A', 'pwd']);
    ssh.disconnect();
    await tester.pump();
    expect(
      tester.widget<TerminalView>(find.byType(TerminalView)).readOnly,
      isTrue,
    );
    terminal.textInput('never');
    expect(ssh.writes, ['\x03', '\x1b[A', 'pwd']);
    await tester.pumpAndSettle();
    expectDisconnected(tester);
  });

  testWidgets(
    'first-use identity shows exact key and refusing prevents authentication',
    (tester) async {
      final identity = hostKey(host: target.host, port: target.port);
      ssh.request = HostVerificationRequest(
        identity: identity,
        status: HostTrustStatus.firstUse,
      );
      await mount(tester);
      expect(find.text(identity.fingerprint), findsOneWidget);
      expect(
        find.text('${identity.algorithm} ${identity.publicKey}'),
        findsOneWidget,
      );
      expect(find.textContaining('端口：${target.port}'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('host-verified-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(ssh.authentications, 0);
      await textTap(tester, '拒绝连接');
      expect(ssh.authentications, 0);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'explicit independent first-use verification permits authentication only afterwards',
    (tester) async {
      ssh.request = HostVerificationRequest(
        identity: hostKey(host: target.host, port: target.port),
        status: HostTrustStatus.firstUse,
      );
      await mount(tester);
      await tap(tester, find.byKey(const ValueKey('host-verified-check')));
      expect(ssh.authentications, 0);
      await tap(tester, find.byKey(const ValueKey('host-verified-confirm')));
      expect(ssh.authentications, 1);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'changed key requires a distinct reverify step, not an ignore button',
    (tester) async {
      final old = hostKey(seed: 1, host: target.host, port: target.port);
      final changed = hostKey(seed: 2, host: target.host, port: target.port);
      ssh.request = HostVerificationRequest(
        identity: changed,
        status: HostTrustStatus.changed,
        previous: HostTrustRecord(
          host: old.host,
          port: old.port,
          algorithm: old.algorithm,
          publicKey: old.publicKey,
          fingerprint: old.fingerprint,
          verifiedAt: DateTime.utc(2026),
        ),
      );
      await mount(tester);
      expect(find.text('主机密钥变化 · 已阻断认证'), findsOneWidget);
      expect(find.text(old.fingerprint), findsOneWidget);
      expect(find.byKey(const ValueKey('host-verified-confirm')), findsNothing);
      await textTap(tester, '开始独立重新核实');
      expect(
        find.text('${changed.algorithm} ${changed.publicKey}'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('host-verified-confirm')),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, find.byKey(const ValueKey('host-verified-check')));
      expect(ssh.authentications, 0);
      await textTap(tester, '更新信任并继续认证');
      expect(ssh.authentications, 1);
    },
  );

  testWidgets(
    'cancel closes pending connection; grace expiry leaves a read-only session',
    (tester) async {
      ssh.holdConnecting = true;
      await mount(tester);
      await openCommands(tester);
      expect(find.byKey(const ValueKey('terminal-draft')), findsNothing);
      expect(find.text('取消连接'), findsOneWidget);
      await textTap(tester, '取消连接');
      expectClosed(tester);
      expect(ssh.authentications, 0);
      expect(ssh.writes, isEmpty);
      // Cancelling is the user's own choice: no failure banner or toast.
      expect(find.text('已断开'), findsNothing);
      await reopen(tester);
      expect(ssh.connected, isTrue);
      await draft(tester, 'still unsent\n');
      goBackground(tester);
      // Contract since 0.6.0: the session survives the grace period, and
      // nothing from the draft is sent meanwhile.
      expect(ssh.connected, isTrue);
      expect(ssh.writes, isEmpty);
      await tester.pump(fixedBackgroundGrace + const Duration(seconds: 1));
      expect(ssh.connected, isFalse);
      expect(ssh.disconnections, greaterThanOrEqualTo(1));
      expect(ssh.writes, isEmpty);
      comeBack(tester);
      await tester.pumpAndSettle();
      expectDisconnected(tester);
      expect(
        find.textContaining('应用在后台停留过久，与 ${target.label} 的 SSH 会话已结束'),
        findsOneWidget,
      );
      // Nothing reconnects by itself and nothing was replayed.
      expect(ssh.connections, 1);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets('pause and resume inside the grace period keep the session', (
    tester,
  ) async {
    await mount(tester);
    expect(ssh.connected, isTrue);
    goBackground(tester);
    await tester.pump(const Duration(seconds: 10));
    comeBack(tester);
    await tester.pumpAndSettle();
    // Seamless: same page, same service, no disconnect, no new connection,
    // nothing written.
    expect(find.byType(TerminalPage), findsOneWidget);
    expect(ssh.connected, isTrue);
    expect(ssh.disconnections, 0);
    expect(ssh.connections, 1);
    expect(ssh.writes, isEmpty);
    // The grace timer died with the return: a later pause starts a new window.
    await tester.pump(const Duration(minutes: 2));
    expect(ssh.connected, isTrue);
  });

  testWidgets('a draft cannot be sent while the app is in the background', (
    tester,
  ) async {
    await mount(tester, draft: 'echo hi');
    await openCommands(tester);
    goBackground(tester);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('terminal-send')));
    await tester.pump();
    expect(ssh.writes, isEmpty);
    comeBack(tester);
    await tester.pumpAndSettle();
    expect(ssh.connected, isTrue);
    expect(ssh.writes, isEmpty);
    expect(await currentDraft(tester), 'echo hi');
  });

  group('iOS background task', () {
    late FakeBackgroundNative native;
    setUp(() {
      native = FakeBackgroundNative()..install();
      BackgroundGrace.instance = BackgroundGrace(native: true);
      addTearDown(() => BackgroundGrace.instance = BackgroundGrace());
    });

    testWidgets('pause then resume ends the task and keeps the session', (
      tester,
    ) async {
      await mount(tester);
      goBackground(tester);
      await tester.pump();
      expect(native.begins, 1);
      expect(native.live, hasLength(1));
      comeBack(tester);
      await tester.pumpAndSettle();
      expect(native.live, isEmpty);
      expect(native.ends, 1);
      expect(find.byType(TerminalPage), findsOneWidget);
      expect(ssh.connected, isTrue);
      expect(ssh.disconnections, 0);
    });

    testWidgets(
      'expiring closes without replay and the message shows on return',
      (tester) async {
        await mount(tester, draft: 'unsent\r');
        goBackground(tester);
        await tester.pump();
        expect(await native.expire(native.live.single), isTrue);
        expect(ssh.connected, isFalse);
        expect(ssh.disconnections, 1);
        comeBack(tester);
        await tester.pumpAndSettle();
        expectDisconnected(tester);
        expect(
          find.textContaining('应用在后台停留过久，与 ${target.label} 的 SSH 会话已结束'),
          findsOneWidget,
        );
        expect(ssh.writes, isEmpty);
        expect(ssh.connections, 1);
        expect(native.live, isEmpty);
      },
    );

    testWidgets('a terminal and an SFTP-style session share one task', (
      tester,
    ) async {
      await mount(tester);
      final other = _FakeBackgroundSession();
      BackgroundGrace.instance.register(other);
      addTearDown(() => BackgroundGrace.instance.unregister(other));
      goBackground(tester);
      await tester.pump();
      expect(native.begins, 1);
      await native.expire(native.live.single);
      expect(ssh.connected, isFalse);
      expect(other.ends, [true]);
      comeBack(tester);
      await tester.pumpAndSettle();
    });
  });

  testWidgets(
    'power is spy-only, two-stage typed-target confirmation sends once',
    (tester) async {
      await mount(tester);
      await tap(tester, find.byTooltip('终端菜单'));
      await textTap(tester, 'SSH 重启');
      expect(find.text('重启影响确认（1/2）'), findsOneWidget);
      expect(ssh.powers, isEmpty);
      await textTap(tester, '了解影响，继续核对');
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('power-confirm-submit')),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.byKey(const ValueKey('power-confirm-target')),
        target.label,
      );
      await tester.pump();
      expect(ssh.powers, isEmpty);
      await tap(tester, find.byKey(const ValueKey('power-confirm-submit')));
      expect(ssh.powers, [SshPowerAction.reboot]);
      expect(ssh.writes, isEmpty);
      expect(find.textContaining('结果未知'), findsOneWidget);
    },
  );

  testWidgets(
    'power cancellation and loss of connection invalidate confirmation',
    (tester) async {
      await mount(tester);
      await tap(tester, find.byTooltip('终端菜单'));
      await textTap(tester, 'SSH 关机');
      await textTap(tester, '取消');
      expect(ssh.powers, isEmpty);
      await tap(tester, find.byTooltip('终端菜单'));
      await textTap(tester, 'SSH 关机');
      await textTap(tester, '了解影响，继续核对');
      await tester.enterText(
        find.byKey(const ValueKey('power-confirm-target')),
        target.label,
      );
      ssh.disconnect();
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('power-confirm-submit')),
            )
            .onPressed,
        isNull,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('power-confirm-submit')), findsNothing);
      expectDisconnected(tester);
      expect(ssh.powers, isEmpty);
    },
  );

  testWidgets(
    'quick connection reads metadata only and blocks saved demo target',
    (tester) async {
      final now = DateTime.utc(2026, 10, 6);
      final server = ServerRecord(
        id: 'demo',
        name: 'Demo fixture',
        vendor: 'fixture',
        host: '192.0.2.1',
        isDemo: true,
        createdAt: now,
        updatedAt: now,
      );
      await store.saveServer(server, isNew: true);
      await ledger.refresh();
      var creations = 0;
      await mount(
        tester,
        child: SshConnectPage(
          ledger: ledger,
          initialServerId: server.id,
          serviceFactory: (_) {
            creations++;
            return ssh;
          },
        ),
      );
      expect(creations, 0);
      expect(ssh.connections, 0);
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('connect-start')))
            .onPressed,
        isNull,
      );
      expect(find.textContaining('演示服务器使用保留地址'), findsOneWidget);
    },
  );

  testWidgets(
    '390px and 2x text keep terminal, draft and first-use dialogs scrollable',
    (tester) async {
      await mount(tester, scale: 2, draft: 'echo large');
      expect(tester.takeException(), isNull);
      await openCommands(tester);
      expect(tester.takeException(), isNull);
      await closeCommands(tester);
      ssh.disconnect();
      await tester.pumpAndSettle();
      await closeDisconnected(tester);
      ssh = SpySshService()
        ..request = HostVerificationRequest(
          identity: hostKey(host: target.host, port: target.port),
          status: HostTrustStatus.firstUse,
        );
      await tester.tap(find.text('Open terminal fixture'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const ValueKey('host-verified-check')));
      await textTap(tester, '拒绝连接');
      expect(tester.takeException(), isNull);
    },
  );

  for (final execute in [false, true]) {
    testWidgets(
      'changing target invalidates pending ${execute ? 'execute' : 'send'}, closes the page and never replays a draft',
      (tester) async {
        final targets = ValueNotifier(target);
        addTearDown(targets.dispose);
        await mount(
          tester,
          draft: 'echo old-target\r',
          child: ValueListenableBuilder<SshTarget>(
            valueListenable: targets,
            builder: (_, value, _) => TerminalPage(
              ledger: ledger,
              target: value,
              serviceFactory: (_) => ssh,
            ),
          ),
        );
        await openCommands(tester);
        final staleSend = tester
            .widget<ButtonStyleButton>(
              find.byKey(
                ValueKey(execute ? 'terminal-send-execute' : 'terminal-send'),
              ),
            )
            .onPressed!;
        const next = SshTarget(
          name: 'Next synthetic target',
          host: '::1',
          username: 'other',
          port: 22023,
          credentialId: 'other-fixture',
        );
        targets.value = next;
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<ButtonStyleButton>(
                find.byKey(
                  ValueKey(execute ? 'terminal-send-execute' : 'terminal-send'),
                ),
              )
              .onPressed,
          isNull,
        );
        staleSend();
        await tester.pumpAndSettle();
        // The old session is disconnected and the page closes; no reconnect.
        expect(ssh.writes, isEmpty);
        expect(ssh.connected, isFalse);
        expectClosed(tester);
        expect(find.text('目标已变化，连接已断开'), findsOneWidget);
        expect(ssh.connections, 1);
      },
    );
  }

  testWidgets(
    'stale verification after timeout cannot release authentication',
    (tester) async {
      ssh.request = HostVerificationRequest(
        identity: hostKey(host: target.host, port: target.port),
        status: HostTrustStatus.firstUse,
      );
      await mount(tester);
      await tap(tester, find.byKey(const ValueKey('host-verified-check')));
      ssh.generation++;
      ssh.status = SshStatus.failed;
      ssh.error = 'Synthetic timeout';
      ssh.notifyListeners();
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('host-verified-confirm')),
            )
            .onPressed,
        isNull,
      );
      // The failed attempt closes the page together with its dialog.
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('host-verified-confirm')), findsNothing);
      expectClosed(tester);
      expect(ssh.authentications, 0);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets('arrow shortcuts honor xterm application cursor mode', (
    tester,
  ) async {
    await mount(tester);
    final terminal = tester
        .widget<TerminalView>(find.byType(TerminalView))
        .terminal;
    terminal.write('\x1b[?1h');
    await tap(tester, find.byTooltip('向上方向键'));
    await tap(tester, find.byTooltip('向左方向键'));
    expect(ssh.writes, ['\x1bOA', '\x1bOD']);
    terminal.write('\x1b[?1l');
    await tap(tester, find.byTooltip('向上方向键'));
    expect(ssh.writes.last, '\x1b[A');
  });

  testWidgets(
    'quick saved target keeps explicit user and temporary edits do not overwrite saved config',
    (tester) async {
      final now = DateTime.utc(2026, 10, 6);
      final server = ServerRecord(
        id: 'saved-target',
        name: 'Saved synthetic target',
        vendor: 'fixture',
        host: '127.0.0.1',
        createdAt: now,
        updatedAt: now,
      );
      await store.saveServer(server, isNew: true);
      await ledger.refresh();
      expect(
        await ledger.security.saveCredential(
          name: 'Fixture password',
          kind: CredentialKind.password,
          defaultUsername: 'root',
          secret: 'SYNTHETIC-NOT-A-REAL-PASSWORD',
        ),
        isTrue,
      );
      final credential = ledger.security.credentials.single;
      expect(
        await ledger.security.saveSshConfiguration(
          SshConfiguration(
            serverId: server.id,
            host: '127.0.0.1',
            username: 'deploy',
            port: 22022,
            credentialId: credential.id,
          ),
        ),
        isTrue,
      );
      await mount(
        tester,
        child: SshConnectPage(
          ledger: ledger,
          initialServerId: server.id,
          serviceFactory: (_) => ssh,
        ),
      );
      expect(ssh.connections, 0);
      expect(
        tester
            .widget<AppTextField>(find.byKey(const ValueKey('connect-user')))
            .controller!
            .text,
        'deploy',
      );
      await textTap(tester, '使用默认用户名：root');
      expect(
        tester
            .widget<AppTextField>(find.byKey(const ValueKey('connect-user')))
            .controller!
            .text,
        'root',
      );
      await tester.ensureVisible(find.byKey(const ValueKey('connect-host')));
      await tester.enterText(
        find.byKey(const ValueKey('connect-host')),
        'localhost',
      );
      await tap(tester, find.byKey(const ValueKey('connect-start')));
      expect(ssh.connections, 1);
      expect(ssh.target?.host, 'localhost');
      expect(ssh.target?.username, 'root');
      expect(ssh.target?.credentialId, credential.id);
      expect(ledger.security.configFor(server.id)?.host, '127.0.0.1');
      expect(ledger.security.configFor(server.id)?.username, 'deploy');
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'private-key passphrase is obscured, transient, and requested on each connect',
    (tester) async {
      ssh.needsPassphrase = true;
      await mount(tester);
      final fieldFinder = find.byKey(const ValueKey('ssh-key-passphrase'));
      final field = tester.widget<TextField>(fieldFinder);
      final transientController = field.controller!;
      expect(field.obscureText, isTrue);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(ssh.authentications, 0);
      await tester.enterText(fieldFinder, 'SYNTHETIC-KEY-UNLOCK');
      await tester.pump();
      await tap(
        tester,
        find.byKey(const ValueKey('ssh-key-passphrase-submit')),
      );
      expect(transientController.text, isEmpty);
      expect(ssh.passphrases, ['SYNTHETIC-KEY-UNLOCK']);
      expect(ssh.authentications, 1);
      expect(ssh.writes, isEmpty);
      expect(ledger.security.credentials, isEmpty);
      ssh.disconnect();
      await tester.pumpAndSettle();
      await closeDisconnected(tester);
      // The next connection asks again; nothing was kept.
      await reopen(tester, needsPassphrase: true);
      expect(fieldFinder, findsOneWidget);
      await tester.enterText(fieldFinder, 'CANCELLED-SYNTHETIC');
      final cancelledController = tester
          .widget<TextField>(fieldFinder)
          .controller!;
      await textTap(tester, '取消连接');
      expect(cancelledController.text, isEmpty);
      expect(ssh.authentications, 0);
      expect(ssh.passphrases, isEmpty);
      expectClosed(tester);
    },
  );

  testWidgets(
    'private-key passphrase clears on background and cannot authenticate afterwards',
    (tester) async {
      ssh.needsPassphrase = true;
      await mount(tester);
      final finder = find.byKey(const ValueKey('ssh-key-passphrase'));
      await tester.enterText(finder, 'NEVER-PERSIST-SYNTHETIC');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(tester.widget<TextField>(finder).controller!.text, isEmpty);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('ssh-key-passphrase-submit')),
            )
            .onPressed,
        isNull,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(finder, findsNothing);
      expectClosed(tester);
      expect(ssh.authentications, 0);
      expect(ssh.passphrases, isEmpty);
    },
  );

  testWidgets(
    'private-key passphrase is cleared when target changes or system Back cancels',
    (tester) async {
      ssh.needsPassphrase = true;
      final targets = ValueNotifier(target);
      addTearDown(targets.dispose);
      await mount(
        tester,
        child: ValueListenableBuilder<SshTarget>(
          valueListenable: targets,
          builder: (_, value, _) => TerminalPage(
            ledger: ledger,
            target: value,
            serviceFactory: (_) => ssh,
          ),
        ),
      );
      final finder = find.byKey(const ValueKey('ssh-key-passphrase'));
      await tester.enterText(finder, 'SYNTHETIC-OLD-TARGET');
      final controller = tester.widget<TextField>(finder).controller!;
      targets.value = const SshTarget(
        name: 'Changed',
        host: '::1',
        username: 'other',
        credentialId: 'other',
      );
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
      expect(finder, findsNothing);
      expectClosed(tester);
      expect(ssh.authentications, 0);
      expect(ssh.passphrases, isEmpty);
      await reopen(tester, needsPassphrase: true);
      await tester.enterText(finder, 'SYNTHETIC-CANCELLED-BACK');
      final backController = tester.widget<TextField>(finder).controller!;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(backController.text, isEmpty);
      expect(ssh.authentications, 0);
      expect(ssh.passphrases, isEmpty);
      expectClosed(tester);
    },
  );

  testWidgets(
    'manual draft remains bounded for complete review without writing SSH',
    (tester) async {
      await mount(tester);
      await draft(tester, 'small draft');
      await draft(tester, 'x' * (CommandSnippet.maxContentLength + 1));
      expect(
        (await currentDraft(tester)).length,
        lessThanOrEqualTo(CommandSnippet.maxContentLength),
      );
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'quick-connect double activation before a frame opens exactly one session and latch resets on return',
    (tester) async {
      final now = DateTime.utc(2026, 10, 6);
      final server = ServerRecord(
        id: 'double-connect',
        name: 'Synthetic double activation',
        vendor: 'fixture',
        host: '127.0.0.1',
        createdAt: now,
        updatedAt: now,
      );
      await store.saveServer(server, isNew: true);
      await ledger.refresh();
      expect(
        await ledger.security.saveCredential(
          name: 'Double-activation fixture',
          kind: CredentialKind.password,
          defaultUsername: 'fixture',
          secret: 'SYNTHETIC-DOUBLE-ACTIVATION',
        ),
        isTrue,
      );
      final credential = ledger.security.credentials.single;
      expect(
        await ledger.security.saveSshConfiguration(
          SshConfiguration(
            serverId: server.id,
            host: '127.0.0.1',
            username: 'fixture',
            credentialId: credential.id,
          ),
        ),
        isTrue,
      );
      final sessions = <SpySshService>[];
      await mount(
        tester,
        child: SshConnectPage(
          ledger: ledger,
          initialServerId: server.id,
          serviceFactory: (_) {
            final session = SpySshService();
            sessions.add(session);
            return session;
          },
        ),
      );
      final activate = tester
          .widget<AppButton>(find.byKey(const ValueKey('connect-start')))
          .onPressed!;
      // Same pre-frame callback, before the disabled state can be rebuilt.
      activate();
      activate();
      await tester.pumpAndSettle();
      expect(sessions, hasLength(1));
      expect(sessions.single.connections, 1);
      expect(find.byType(TerminalPage, skipOffstage: false), findsOneWidget);
      await tester.tap(find.byTooltip('退出终端'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '断开并退出'));
      await tester.pumpAndSettle();
      expect(sessions.single.disposed, isTrue);
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('connect-start')))
            .onPressed,
        isNotNull,
      );
      await tap(tester, find.byKey(const ValueKey('connect-start')));
      expect(sessions, hasLength(2));
      expect(sessions.last.connections, 1);
    },
  );

  testWidgets('touch terminal opens IME; selection copies without SSH input', (
    tester,
  ) async {
    await mount(tester);
    final terminalFinder = find.byType(TerminalView);
    ssh.events.add('selectedtext\r\n');
    await tester.pump();
    await tester.tap(terminalFinder);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final view = tester.state<TerminalViewState>(terminalFinder);
    final origin = tester.getTopLeft(terminalFinder);
    await tester.longPressAt(
      origin +
          Offset(
            8 + view.renderTerminal.cellSize.width * 2,
            8 + view.renderTerminal.cellSize.height / 2,
          ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('terminal-copy-selection')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('terminal-copy-selection')));
    await tester.pumpAndSettle();
    expect(clipboard, 'selectedtext');
    expect(ssh.writes, isEmpty);
    expect(
      tester.widget<TerminalView>(terminalFinder).controller!.selection,
      isNull,
    );
  });

  testWidgets(
    'failed terminal copy preserves selection and gives a safe retry message',
    (tester) async {
      var failCopy = true;
      String? clipboard;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (failCopy) {
            throw PlatformException(
              code: 'denied',
              message: 'PRIVATE PLATFORM DETAIL',
            );
          }
          clipboard = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await mount(tester);
      final terminalFinder = find.byType(TerminalView);
      ssh.events.add('copyretry\r\n');
      await tester.pumpAndSettle();
      final view = tester.state<TerminalViewState>(terminalFinder);
      await tester.longPressAt(
        tester.getTopLeft(terminalFinder) +
            Offset(
              8 + view.renderTerminal.cellSize.width * 2,
              8 + view.renderTerminal.cellSize.height / 2,
            ),
      );
      await tester.pumpAndSettle();
      final controller = tester
          .widget<TerminalView>(terminalFinder)
          .controller!;
      final selection = controller.selection;
      expect(selection, isNotNull);
      await tester.tap(find.byKey(const ValueKey('terminal-copy-selection')));
      await tester.pumpAndSettle();
      expect(find.text('未能复制终端内容，请重试。'), findsOneWidget);
      expect(find.textContaining('PRIVATE'), findsNothing);
      expect(controller.selection, equals(selection));
      expect(clipboard, isNull);
      expect(ssh.writes, isEmpty);
      expect(tester.takeException(), isNull);
      failCopy = false;
      await tester.tap(find.byKey(const ValueKey('terminal-copy-selection')));
      await tester.pumpAndSettle();
      expect(clipboard, 'copyretry');
      expect(controller.selection, isNull);
      expect(ssh.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('history scroll and return-to-latest never emit terminal input', (
    tester,
  ) async {
    await mount(tester);
    ssh.events.add(List.generate(180, (i) => 'history line $i\r\n').join());
    await tester.pumpAndSettle();
    final view = tester.widget<TerminalView>(find.byType(TerminalView));
    expect(view.scrollController!.position.maxScrollExtent, greaterThan(0));
    await tester.drag(find.byType(TerminalView), const Offset(0, 250));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('terminal-scroll-bottom')),
      findsOneWidget,
    );
    expect(ssh.writes, isEmpty);
    await tester.tap(find.byKey(const ValueKey('terminal-scroll-bottom')));
    await tester.pumpAndSettle();
    expect(view.scrollController!.position.extentAfter, closeTo(0, .1));
    expect(ssh.writes, isEmpty);
  });

  testWidgets('common command replacement requires choice and never sends', (
    tester,
  ) async {
    await mount(tester, draft: 'existing draft');
    await openCommands(tester);
    await tester.tap(find.byKey(const ValueKey('builtin-pwd')));
    await tester.pumpAndSettle();
    expect(find.text('替换当前草稿？'), findsOneWidget);
    await textTap(tester, '取消');
    expect(await currentDraft(tester), 'existing draft');
    await tester.tap(find.byKey(const ValueKey('builtin-pwd')));
    await tester.pumpAndSettle();
    await textTap(tester, '替换草稿');
    expect(await currentDraft(tester), 'pwd');
    expect(ssh.writes, isEmpty);
  });

  testWidgets(
    'system back hides terminal keyboard before asking to disconnect',
    (tester) async {
      await mount(tester);
      await tester.tap(find.byKey(const ValueKey('terminal-keyboard')));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ssh.connected, isTrue);
      expect(find.text('断开 SSH 会话？'), findsNothing);
      expect(
        tester
            .widget<TerminalView>(find.byType(TerminalView))
            .focusNode!
            .hasFocus,
        isFalse,
      );
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('断开 SSH 会话？'), findsOneWidget);
      await textTap(tester, '取消');
      expect(ssh.connected, isTrue);
      expect(ssh.writes, isEmpty);
    },
  );

  testWidgets(
    'remote close keeps the canvas until explicit close and never sends the draft',
    (tester) async {
      await mount(tester, draft: 'echo unsent');
      expect(find.byType(TerminalPage), findsOneWidget);
      ssh.disconnect();
      await tester.pumpAndSettle();
      expect(find.text('已断开'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await closeDisconnected(tester);
      expect(ssh.writes, isEmpty);
    },
  );

  for (final (status, text) in [(0, '已退出 SSH 会话'), (1, '已退出 SSH 会话（退出码 1）')]) {
    testWidgets(
      'typing exit (status $status) shows exit status without error details',
      (tester) async {
        await mount(tester);
        ssh
          ..exitStatus = status
          ..status = SshStatus.disconnected
          ..notifyListeners();
        await tester.pumpAndSettle();
        expectDisconnected(tester);
        expect(find.text('会话已断开：$text'), findsOneWidget);
        expect(find.text('错误详情'), findsNothing);
        expect(find.text('已断开'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'closing a live session asks once and discards the draft; connecting closes without asking',
    (tester) async {
      await mount(tester, draft: 'echo unsent');
      await tester.tap(find.byTooltip('退出终端'));
      await tester.pumpAndSettle();
      expect(find.text('断开 SSH 会话？'), findsOneWidget);
      expect(find.textContaining('未发送的草稿将丢弃'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '断开并退出'));
      await tester.pumpAndSettle();
      expectClosed(tester);
      expect(find.text('断开 SSH 会话？'), findsNothing);
      expect(ssh.writes, isEmpty);
      // Not yet connected: nothing to lose, so the close button leaves at once.
      await tester.pump(const Duration(seconds: 6));
      ssh = SpySshService()..holdConnecting = true;
      await tester.tap(find.text('Open terminal fixture'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('退出终端'));
      await tester.pumpAndSettle();
      expect(find.text('断开 SSH 会话？'), findsNothing);
      expectClosed(tester);
    },
  );

  testWidgets(
    'a connection that never became a session reports its error on the connect page',
    (tester) async {
      final now = DateTime.utc(2026, 10, 6);
      final server = ServerRecord(
        id: 'fail-target',
        name: 'Synthetic failing target',
        vendor: 'fixture',
        host: '127.0.0.1',
        createdAt: now,
        updatedAt: now,
      );
      await store.saveServer(server, isNew: true);
      await ledger.refresh();
      expect(
        await ledger.security.saveCredential(
          name: 'Fixture password',
          kind: CredentialKind.password,
          defaultUsername: 'root',
          secret: 'SYNTHETIC-NOT-A-REAL-PASSWORD',
        ),
        isTrue,
      );
      final credential = ledger.security.credentials.single;
      expect(
        await ledger.security.saveSshConfiguration(
          SshConfiguration(
            serverId: server.id,
            host: '127.0.0.1',
            username: 'deploy',
            credentialId: credential.id,
          ),
        ),
        isTrue,
      );
      ssh.failWith = 'Synthetic authentication failure';
      await mount(
        tester,
        child: SshConnectPage(
          ledger: ledger,
          initialServerId: server.id,
          serviceFactory: (_) => ssh,
        ),
      );
      await tap(tester, find.byKey(const ValueKey('connect-start')));
      expect(ssh.connections, 1);
      expect(find.byType(TerminalPage), findsNothing);
      expect(find.byType(SshConnectPage), findsOneWidget);
      expect(find.text('Synthetic authentication failure'), findsOneWidget);
      expect(find.text('已断开'), findsNothing);
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('connect-start')))
            .onPressed,
        isNotNull,
      );
      expect(ssh.writes, isEmpty);
    },
  );
}
