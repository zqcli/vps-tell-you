// Scripted tour of the REAL app for the README / wiki screenshots and GIFs.
//
// Not a regression test: it needs the host-side orchestrator
// (`tool/make_screenshots.py`), which takes the pixel-real simulator
// screenshots / videos when this test asks for them over loopback HTTP.
// See docs/SCREENSHOTS.md.
//
// Order matters: the first-connection host-key dialog is part of terminal.gif,
// so that tour runs before anything else trusts the demo SSH server; the
// tours that change the ledger (add-server, renew) run last.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as mobile;
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:vps_tell_you/app.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_snapshot.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/providers/provider_directory.dart';
import 'package:vps_tell_you/providers/directory_source.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/settings/reminder_planner.dart';
import 'package:vps_tell_you/settings/reminder_scheduler.dart';

import 'demo_ledger.dart';

const _lang = String.fromEnvironment('SHOT_LOCALE', defaultValue: 'zh');
const _theme = String.fromEnvironment('SHOT_THEME', defaultValue: 'light');
const _hostPort = int.fromEnvironment('SHOT_PORT', defaultValue: 0);
const _sshPort = int.fromEnvironment('SHOT_SSH_PORT', defaultValue: 22022);
const _only = String.fromEnvironment('SHOT_ONLY');
const _incomplete = bool.fromEnvironment('SHOT_INCOMPLETE');
const _partial = bool.fromEnvironment('SHOT_PARTIAL');
bool get zh => _lang == 'zh';

/// Picks the zh or en label of the language being captured.
String t(String zhText, String enText) => zh ? zhText : enText;

/// Notification permission is granted and scheduling only remembers ids:
/// the reminder screens render from the ledger, and no system dialog may
/// appear over a screenshot.
class _QuietReminders implements ReminderPlatform {
  @override
  bool get supported => true;
  @override
  int get capacity => 64;
  @override
  Future<ReminderPermission> permission() async => ReminderPermission.allowed;
  @override
  Future<void> requestPermission() async {}
  @override
  Future<String> timezone() async {
    tz_data.initializeTimeZones();
    return 'Asia/Shanghai';
  }

  final _pending = <int>{};
  @override
  Future<List<int>> pendingIds() async => _pending.toList();
  @override
  Future<void> cancel(int id) async => _pending.remove(id);
  @override
  Future<void> schedule(PlannedReminder reminder) async =>
      _pending.add(reminder.notificationId);
}

/// Asks the host orchestrator to act (screenshot, start/stop recording).
Future<void> host(String path) async {
  if (_hostPort == 0) return;
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://127.0.0.1:$_hostPort$path'),
    );
    final response = await request.close();
    await response.drain<void>();
    if (response.statusCode != 200) {
      throw StateError('host refused $path: ${response.statusCode}');
    }
  } finally {
    client.close(force: true);
  }
}

late String _ledgerPath;
// Use the checked-in public catalog served by the host on loopback. Keep its
// cache inside the disposable screenshot fixture, never the app's normal cache.
final directory = ProviderDirectory(
  source: HttpDirectorySource(),
  cacheDirectory: () async => Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'screenshots',
      'catalog',
    ),
  ),
);
bool _sshReady = false;

Future<void> main() async {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  setUpAll(() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'screenshots'));
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    _ledgerPath = p.join(dir.path, 'ledger.sqlite3');
    final seeded = await openDemoLedger(
      _ledgerPath,
      zh: zh,
      theme: _theme,
      incomplete: _incomplete,
      partial: _partial,
    );
    await seeded.close();
  });

  final requested = _only.isEmpty
      ? <String>{}
      : _only.split(',').map((name) => name.trim()).toSet();
  final pending = {...requested};
  void tour(String name, Future<void> Function(WidgetTester) body) {
    if (requested.isNotEmpty && !requested.contains(name)) return;
    pending.remove(name);
    testWidgets(name, (tester) async {
      await tester.pumpWidget(
        LedgerApp(
          openStore: () => LedgerStore.open(
            factory: mobile.databaseFactory,
            path: _ledgerPath,
          ),
          reminderPlatform: _QuietReminders(),
          directory: directory,
        ),
      );
      await settle(tester, 1500);
      await waitForLogos(tester);
      expect(
        Theme.of(tester.element(find.byType(HomeShell))).brightness,
        _theme == 'dark' ? Brightness.dark : Brightness.light,
        reason: '$name must start with the requested theme',
      );
      await body(tester);
    });
  }

  // ---- GIF: SSH (first connection, trust the host key) --------------------
  tour('gif-terminal', (tester) async {
    await ensureSsh(tester);
    await record(tester, 'terminal', () async {
      await tap(tester, find.textContaining('hk-01'));
      await tap(
        tester,
        find.byKey(const ValueKey('server-quick-ssh')),
        wait: 2200,
      );
      expect(tester.takeException(), isNull);
      await acceptHostKey(tester, slow: true);
      await settle(tester, 1800);
      await runCommand(tester, 'uptime');
      await runCommand(tester, 'df');
      // Restore the persisted scheme before the subsequent tours.
      for (final scheme in ['Dracula', 'GitHub Light', 'Tokyo Night']) {
        await tap(tester, find.byTooltip(t('终端菜单', 'Terminal Menu')));
        await tap(tester, find.text(t('配色与高亮', 'Colors & Highlighting')));
        await tap(tester, find.text(scheme), wait: 2200);
      }
    });
  });

  // ---- Screenshots --------------------------------------------------------
  tour('servers', (tester) async {
    expect(
      tester.widget<AppKpiStrip>(find.byType(AppKpiStrip)).items,
      hasLength(3),
    );
    await shot(tester, 'servers');
  });

  tour('agenda', (tester) async {
    final ledger = _ledger(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(HomeShell)));
    expect(ledger.listState.filter, ServerFilter.all);
    await tap(tester, find.byKey(const ValueKey('filter-cat-due')));
    await scrollToTop(tester);
    expect(ledger.listState.filter, ServerFilter.pending);
    expect(ledger.listState.dueFilter, DueFilter.all);
    expect(ledger.visible, isNotEmpty);
    expect(find.text(l10n.r25ListWeek), findsOneWidget);
    expect(find.text(l10n.r25ListLater), findsOneWidget);
    await shot(tester, 'agenda');
  });

  if (_partial) {
    tour('servers-partial', (tester) async {
      final ledger = _ledger(tester);
      final monthly = FinanceScope.of(ledger, null).monthly;
      expect(monthly.covered, greaterThan(0));
      expect(monthly.unknown, greaterThan(0));
      expect(monthly.missingFx, 0);
      expect(monthly.complete, isFalse);
      final l10n = AppLocalizations.of(tester.element(find.byType(HomeShell)));
      expect(find.text('${monthly.formatted}*'), findsOneWidget);
      expect(find.text('* ${l10n.r21ServersMonthlyKnownPart}'), findsOneWidget);
      await shot(tester, 'servers-partial');
    });
  }

  tour('servers-filter', (tester) async {
    final group = find.byKey(const ValueKey('server-filter-group'));
    await tap(tester, group);
    await shot(tester, 'servers-filter');
    await tap(
      tester,
      find.byKey(const ValueKey('server-filter-group-ungrouped')),
    );
    expect(_ledger(tester).listState.groupFilter, '');
    await tap(tester, group);
    await shot(tester, 'servers-filter-selected');
    await leave(tester);
    await scrollToTop(tester);
    expect(find.byKey(const ValueKey('server-filter-state')), findsOneWidget);
    await shot(tester, 'servers-filter-applied');
    await tap(tester, find.byKey(const ValueKey('server-clear-filters')));
    final l10n = AppLocalizations.of(tester.element(find.byType(HomeShell)));
    await scrollToTop(tester);
    await tap(
      tester,
      find.descendant(
        of: find.byType(AppKpiStrip),
        matching: find.text(l10n.uiServersDueSoon),
      ),
      ensure: false,
    );
    expect(_ledger(tester).listState.dueFilter, DueFilter.next30);
    expect(_ledger(tester).visible, isNotEmpty);
    expect(find.byKey(const ValueKey('server-filter-state')), findsOneWidget);
    await shot(tester, 'servers-metric-next30');
    await tap(tester, find.byKey(const ValueKey('server-clear-filters')));
    await scrollToTop(tester);
    await tap(
      tester,
      find.descendant(
        of: find.byType(AppKpiStrip),
        matching: find.text(l10n.r21ServersOverdueShort),
      ),
      ensure: false,
    );
    final ledger = _ledger(tester);
    expect(ledger.listState.filter, ServerFilter.all);
    expect(ledger.listState.dueFilter, DueFilter.overdue);
    expect(find.byKey(const ValueKey('server-filter-state')), findsOneWidget);
    expect(
      ledger.visible,
      unorderedEquals(ledger.active.where((s) => (ledger.dueIn(s) ?? 0) < 0)),
    );
    if (ledger.visible.isEmpty) {
      expect(
        find.byKey(const ValueKey('server-empty-clear-filters')),
        findsOneWidget,
      );
    }
    await shot(tester, 'servers-metric-overdue');
  });

  tour('servers-dark', (tester) async {
    await tab(tester, 'settings');
    await tap(tester, find.byKey(const ValueKey('settings-appearance')));
    await tap(
      tester,
      find.byKey(const ValueKey('appearance-dark')),
      wait: 1200,
    );
    await tab(tester, 'servers');
    await shot(tester, 'servers-dark');
    await tab(tester, 'settings');
    await tap(tester, find.byKey(const ValueKey('settings-appearance')));
    await tap(tester, find.byKey(ValueKey('appearance-$_theme')), wait: 1200);
  });

  tour('detail', (tester) async {
    await tap(tester, find.textContaining('hk-01'));
    expect(
      find.byKey(const ValueKey('server-primary-address')),
      findsOneWidget,
    );
    await shot(tester, 'detail');
  });

  tour('form', (tester) async {
    await tap(tester, find.byKey(const ValueKey('add-server')));
    await tap(tester, find.byKey(const ValueKey('form-provider')));
    await shot(tester, 'provider-picker');
    await typeText(tester, find.byType(EditableText).last, 'vul');
    await tap(tester, find.byKey(const ValueKey('picker-catalog-vultr')));
    await typeText(tester, find.byKey(const ValueKey('field-name')), 'ams-lab');
    unfocus();
    await tap(tester, find.byKey(const ValueKey('form-details-toggle')));
    await typeText(
      tester,
      find.byKey(const ValueKey('field-region')),
      t('阿姆斯特丹', 'Amsterdam'),
    );
    await typeText(
      tester,
      find.byKey(const ValueKey('field-purpose')),
      t('实验环境', 'Lab'),
    );
    await typeText(tester, find.byKey(const ValueKey('field-os')), 'Debian 12');
    unfocus();
    await scrollToTop(tester);
    await shot(tester, 'form');
  });

  tour('costs', (tester) async {
    await tab(tester, 'costs');
    await shot(tester, 'costs');
    await tap(tester, find.text(t('日历', 'Calendar')).first);
    await shot(tester, 'costs-calendar');
    await tap(tester, find.text(t('付款', 'Payments')).first);
    await shot(tester, 'costs-payments');
    await tap(tester, find.text(t('估值', 'Valuation')).first);
    await shot(tester, 'costs-valuation');
  });

  if (_incomplete) {
    tour('costs-incomplete', (tester) async {
      final monthly = FinanceScope.of(_ledger(tester), null).monthly;
      expect(monthly.unknown, greaterThan(0));
      expect(monthly.missingFx, greaterThan(0));
      await tab(tester, 'costs');
      await tap(
        tester,
        find.byKey(const ValueKey('finance-health-toggle')),
        ensure: false,
      );
      expect(find.byKey(const ValueKey('finance-fix-data')), findsOneWidget);
      await shot(tester, 'costs-incomplete');
      await tap(tester, find.byKey(const ValueKey('finance-fix-data')));
      await shot(tester, 'costs-incomplete-detail');
    });
  }

  tour('tools', (tester) async {
    await ensureSsh(tester);
    await tab(tester, 'tools');
    expect(find.byKey(const ValueKey('tools-sftp')), findsOneWidget);
    await shot(tester, 'tools');
  });

  tour('settings', (tester) async {
    await tab(tester, 'settings');
    await shot(tester, 'settings');
  });

  tour('calculator', (tester) async {
    await tap(tester, find.textContaining('la-ci'));
    await tap(tester, find.byKey(const ValueKey('server-valuation')));
    expect(find.byKey(const ValueKey('calc-live-hero')), findsOneWidget);
    expect(find.byKey(const ValueKey('calc-live-amount')), findsOneWidget);
    await shot(tester, 'calculator');
  });

  tour('reminders', (tester) async {
    await tab(tester, 'settings');
    await tap(
      tester,
      find.byKey(const ValueKey('settings-notifications')),
      wait: 2000,
    );
    await shot(tester, 'reminders');
  });

  tour('tcp', (tester) async {
    await tab(tester, 'tools');
    await tap(tester, find.byKey(const ValueKey('tools-tcp')));
    await typeText(tester, find.byKey(const ValueKey('tcp-host')), '127.0.0.1');
    await typeText(tester, find.byKey(const ValueKey('tcp-port')), '$_sshPort');
    unfocus();
    await tap(tester, find.text(t('开始测试', 'Start Test')), wait: 2500);
    await shot(tester, 'tcp');
  });

  tour('pages', (tester) async {
    await tab(tester, 'settings');
    await shot(tester, 'settings');
    await tap(tester, find.byKey(const ValueKey('settings-providers')));
    await shot(tester, 'providers');
    await back(tester);
    await tap(tester, find.byKey(const ValueKey('settings-about')));
    await shot(tester, 'about');
  });

  tour('terminal', (tester) async {
    await ensureSsh(tester);
    await tap(tester, find.textContaining('hk-01'));
    await tap(
      tester,
      find.byKey(const ValueKey('server-quick-ssh')),
      wait: 2200,
    );
    expect(tester.takeException(), isNull);
    await acceptHostKey(tester);
    await settle(tester, 2000);
    for (final id in ['uptime', 'df', 'free', 'ls']) {
      await runCommand(tester, id);
    }
    await shot(tester, 'terminal');
  });

  tour('sftp', (tester) async {
    await ensureSsh(tester);
    await tap(tester, find.textContaining('hk-01'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('server-ssh-endpoint')),
        matching: find.textContaining('127.0.0.1:$_sshPort'),
      ),
      findsOneWidget,
    );
    await shot(tester, 'detail-configured');
    await tap(tester, find.byKey(const ValueKey('server-sftp')), wait: 2500);
    expect(tester.takeException(), isNull);
    await acceptHostKey(tester);
    await settle(tester, 2500);
    await shot(tester, 'sftp');
    await tap(tester, find.text('nginx.conf'));
    await tap(
      tester,
      find.byKey(const ValueKey('sftp-action-edit')),
      wait: 2000,
    );
    await shot(tester, 'sftp-editor');
  });

  // ---- Design audit: pages the README / wiki images do not use -----------
  // Raw output only (`audit-*.png`); not used by `finish_images.py`.
  tour('audit', (tester) async {
    Future<void> visit(
      String name,
      Finder row, {
      Future<void> Function()? extra,
    }) async {
      await tap(tester, row, wait: 1100);
      await shot(tester, 'audit-$name');
      if (extra != null) await extra();
      await leave(tester);
    }

    await tab(tester, 'settings');
    await visit('groups', find.byKey(const ValueKey('settings-groups')));
    await visit('archived', find.byKey(const ValueKey('settings-archived')));
    await visit(
      'security',
      find.byKey(const ValueKey('settings-security')),
      extra: () async {
        await tap(tester, find.text(t('已信任的主机', 'Trusted Hosts')), wait: 1100);
        await shot(tester, 'audit-trusted-hosts');
        await leave(tester);
      },
    );
    await visit('proxies', find.byKey(const ValueKey('settings-proxies')));
    await visit('currency', find.byKey(const ValueKey('settings-rates')));
    await visit(
      'appearance',
      find.byKey(const ValueKey('settings-appearance')),
    );
    await visit('language', find.byKey(const ValueKey('language-setting')));
    await visit(
      'terminal-display',
      find.byKey(const ValueKey('settings-terminal')),
    );
    await visit('backup', find.byKey(const ValueKey('settings-backup')));
    await visit('privacy', find.byKey(const ValueKey('settings-privacy')));
    await visit(
      'providers',
      find.byKey(const ValueKey('settings-providers')),
      extra: () async {
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -700),
        );
        await settle(tester, 600);
        await tap(
          tester,
          find.byKey(const ValueKey('providers-all')),
          wait: 1100,
        );
        await shot(tester, 'audit-providers-all');
        await leave(tester);
      },
    );
    await tap(tester, find.byKey(const ValueKey('settings-about')));
    await visit('changelog', find.byKey(const ValueKey('about-changelog')));
    await visit('licenses', find.byKey(const ValueKey('about-open-source')));
    await back(tester);

    await tab(tester, 'tools');
    await shot(tester, 'audit-tools');
    await visit('snippets', find.byKey(const ValueKey('tools-snippets')));

    await tab(tester, 'costs');
    final l10n = AppLocalizations.of(tester.element(find.byType(HomeShell)));
    final ledgerTabs = find
        .byWidgetPredicate((widget) => widget is AppSubTabs)
        .first;
    for (final (name, label) in [
      ('calendar', l10n.v2LedgerTabCalendar),
      ('payments', l10n.v2LedgerTabPayments),
      ('valuation', l10n.v2LedgerTabValuation),
    ]) {
      await tap(
        tester,
        find.descendant(of: ledgerTabs, matching: find.text(label)),
      );
      if (name == 'valuation') {
        await typeText(
          tester,
          find.byKey(const ValueKey('calc-price')),
          '49.99',
        );
        unfocus();
        await scrollToTop(tester);
        expect(find.byKey(const ValueKey('calc-live-amount')), findsOneWidget);
      }
      await shot(tester, 'audit-ledger-$name');
    }

    await tab(tester, 'servers');
    await tap(tester, find.textContaining('hk-01'));
    await visit('payments', find.byKey(const ValueKey('server-payments')));
    await tap(
      tester,
      find.byKey(const ValueKey('server-quick-payment')),
      wait: 1500,
    );
    await shot(tester, 'audit-renew-sheet');
    await leave(tester);
    await back(tester);
    // Servers: a search that matches nothing.
    await typeText(
      tester,
      find.byType(EditableText).first,
      'zzzz-no-such-server',
    );
    unfocus();
    await shot(tester, 'audit-servers-no-results');
  });

  // ---- GIFs that change the ledger (last) ---------------------------------
  tour('gif-add-server', (tester) async {
    await record(tester, 'add-server', () async {
      await tap(tester, find.byKey(const ValueKey('add-server')));
      await typeText(
        tester,
        find.byKey(const ValueKey('field-name')),
        'ams-lab',
      );
      unfocus();
      await settle(tester, 700);
      await tap(
        tester,
        find.byKey(const ValueKey('form-provider')),
        wait: 1200,
      );
      await typeText(tester, find.byType(EditableText).last, 'vul');
      await tap(
        tester,
        find.byKey(const ValueKey('picker-catalog-vultr')),
        wait: 1200,
      );
      await tap(tester, find.byKey(const ValueKey('form-details-toggle')));
      await typeText(
        tester,
        find.byKey(const ValueKey('field-region')),
        t('阿姆斯特丹', 'Amsterdam'),
      );
      unfocus();
      await settle(tester, 800);
      await tap(tester, find.text(t('保存', 'Save')), wait: 2200);
      await back(tester, wait: 2200);
    });
  });

  tour('gif-renew', (tester) async {
    final ledger = _ledger(tester);
    final server = ledger.active.singleWhere((s) => s.name == 'hk-01');
    final paymentCount = ledger.payments.length;
    await record(tester, 'renew', () async {
      await tap(tester, find.textContaining('hk-01'), wait: 1500);
      await tap(
        tester,
        find.byKey(const ValueKey('server-quick-payment')),
        wait: 1800,
      );
      expect(find.byKey(const ValueKey('pay-until')), findsOneWidget);
      final save = find.byKey(const ValueKey('save-payment'));
      expect(save, findsOneWidget);
      await tap(tester, save, wait: 2500);
      expect(ledger.payments, hasLength(paymentCount + 1));
      expect(
        ledger.byId(server.id)!.dueDate!.compareTo(server.dueDate!),
        greaterThan(0),
      );
      // Back to the top of the page, where the renewed due date is.
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, 900),
        2500,
      );
      await settle(tester, 2800);
    });
  });

  if (pending.isNotEmpty) {
    throw StateError('Unknown or unavailable screenshot tours: $pending');
  }
}

// ---- helpers ----------------------------------------------------------------

/// Real-time wait that keeps frames flowing (animations play at human speed).
Future<void> settle(WidgetTester tester, int millis) async {
  final end = DateTime.now().add(Duration(milliseconds: millis));
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits for the checked-in provider directory and logos from loopback.
Future<void> waitForLogos(WidgetTester tester) async {
  const ids = [
    'bandwagonhost',
    'aliyun',
    'racknerd',
    'hetzner',
    'dmit',
    'vultr',
  ];
  for (var i = 0; i < 60; i++) {
    if (!directory.checking &&
        ids.every((id) => directory.logoFor(id) != null)) {
      break;
    }
    await settle(tester, 500);
  }
  expect(
    ids.where((id) => directory.logoFor(id) == null),
    isEmpty,
    reason: 'checked-in catalog logos did not load from loopback',
  );
  await settle(tester, 1200);
}

/// Pixel-real screenshot taken by the host with `simctl io screenshot`.
Future<void> shot(WidgetTester tester, String name, {int wait = 800}) async {
  await settle(tester, wait);
  await host('/shot?name=$name');
}

/// Records everything [body] does as `name.mp4` (host: `simctl io recordVideo`).
Future<void> record(
  WidgetTester tester,
  String name,
  Future<void> Function() body,
) async {
  await host('/rec/start?name=$name');
  try {
    await settle(tester, 900);
    await body();
    await settle(tester, 900);
  } finally {
    await host('/rec/stop');
  }
}

/// Leaves the current page, sheet or modal, whichever is on top.
Future<void> leave(WidgetTester tester) async {
  final backButton = find.byKey(const ValueKey('app-nav-back'));
  final cancel = find.text(t('取消', 'Cancel'));
  final close = find.byKey(const ValueKey('app-sheet-close'));
  // A sheet / modal sits above the page that owns the back button.
  if (close.evaluate().isNotEmpty) {
    await tap(tester, close, ensure: false);
  } else if (cancel.evaluate().isNotEmpty) {
    await tap(tester, cancel.last, ensure: false);
  } else if (backButton.evaluate().isNotEmpty) {
    await back(tester);
  }
}

Future<void> back(WidgetTester tester, {int wait = 900}) => tap(
  tester,
  find.byKey(const ValueKey('app-nav-back')),
  wait: wait,
  ensure: false,
);

Future<void> scrollToTop(WidgetTester tester) async {
  final scroll = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .firstWhere((s) => s.axisDirection == AxisDirection.down);
  scroll.position.jumpTo(scroll.position.minScrollExtent);
  await settle(tester, 400);
}

Future<void> tap(
  WidgetTester tester,
  Finder finder, {
  int wait = 900,
  bool ensure = true,
}) async {
  if (finder.evaluate().isEmpty) {
    // An earlier visit may have scrolled beyond a lazy row.
    await scrollToTop(tester);
    await tester.scrollUntilVisible(
      finder,
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
  }
  expect(finder, findsAtLeastNWidgets(1), reason: 'missing $finder');
  if (ensure && finder.first.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(tester.element(finder.first), alignment: .5);
    await settle(tester, 300);
  }
  await tester.tap(finder.first);
  await settle(tester, wait);
}

void unfocus() => FocusManager.instance.primaryFocus?.unfocus();

Future<void> tab(WidgetTester tester, String which) async {
  final labels = {
    'servers': t('服务器', 'Servers'),
    'costs': t('账本', 'Ledger'),
    'tools': t('运维', 'Ops'),
    'settings': t('设置', 'Settings'),
  };
  final item = find.byKey(
    ValueKey('tab-${labels.keys.toList().indexOf(which)}'),
  );
  expect(
    find.descendant(of: item, matching: find.text(labels[which]!)),
    findsOneWidget,
  );
  await tap(tester, item, ensure: false);
}

/// Types like a person: the field grows one character at a time.
Future<void> typeText(WidgetTester tester, Finder field, String text) async {
  expect(field, findsAtLeastNWidgets(1), reason: 'missing $field');
  for (var i = 1; i <= text.length; i++) {
    await tester.enterText(field.first, text.substring(0, i));
    await settle(tester, 90);
  }
  await settle(tester, 400);
}

LedgerController _ledger(WidgetTester tester) =>
    tester.widget<HomeShell>(find.byType(HomeShell)).controller;

/// Saves a demo password credential and points hk-01's SSH settings at the
/// loopback demo server (tool/demo_ssh_server.py). Secrets live in the
/// simulator keychain only; nothing here is a real credential.
Future<void> ensureSsh(WidgetTester tester) async {
  final ledger = _ledger(tester);
  final security = ledger.security;
  // A cold-started detail page only knows the SSH settings once the security
  // store has been read (opening any connection page does that).
  await security.reload();
  if (_sshReady) return;
  final saved = await security.saveCredential(
    name: t('演示密码', 'Demo password'),
    kind: CredentialKind.password,
    defaultUsername: 'demo',
    secret: 'demo-password',
  );
  expect(saved, isTrue, reason: security.error);
  final server = ledger.active.firstWhere((s) => s.name == 'hk-01');
  final ok = await security.saveSshConfiguration(
    SshConfiguration(
      serverId: server.id,
      host: '127.0.0.1',
      port: _sshPort,
      username: 'demo',
      credentialId: security.credentials.single.id,
    ),
  );
  expect(ok, isTrue, reason: security.error);
  _sshReady = true;
}

/// Ticks "I verified the host identity" and confirms, when asked.
Future<void> acceptHostKey(WidgetTester tester, {bool slow = false}) async {
  final check = find.byKey(const ValueKey('host-verified-check'));
  if (check.evaluate().isEmpty) return;
  await settle(tester, slow ? 2200 : 800);
  await tap(tester, check, wait: slow ? 1500 : 900);
  await tap(tester, find.byKey(const ValueKey('host-verified-confirm')));
}

/// Opens the Commands drawer, picks a built-in command and sends it with Enter.
Future<void> runCommand(WidgetTester tester, String id) async {
  await tap(
    tester,
    find.byKey(const ValueKey('terminal-commands')).first,
    wait: 1200,
  );
  await tap(tester, find.byKey(ValueKey('builtin-$id')), wait: 800);
  await tap(
    tester,
    find.byKey(const ValueKey('terminal-send-execute')),
    wait: 1200,
  );
  // Sending refocuses the terminal and raises the software keyboard.
  final hide = find.byTooltip(t('收起键盘', 'Hide Keyboard'));
  if (hide.evaluate().isNotEmpty) await tap(tester, hide, wait: 900);
}
