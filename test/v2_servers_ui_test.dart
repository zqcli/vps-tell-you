import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/terminal_scheme.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/hardware_information_card.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_form.dart';
import 'package:vps_tell_you/servers/server_list.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/settings/settings_page.dart';

void main() {
  late LedgerStore store;
  late LedgerController ledger;
  late Directory directory;
  final now = DateTime.utc(2026, 10, 6);
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('servers-ui-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite',
      clock: () => now,
    );
    ledger = LedgerController(store, clock: () => now);
  });
  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });
  Future<void> seed(String id, {List<String> tags = const []}) async {
    await store.saveServer(
      ServerRecord(
        id: id,
        name: id,
        vendor: '',
        host: '192.0.2.1',
        createdAt: now,
        updatedAt: now,
        tags: tags,
      ),
      isNew: true,
    );
  }

  Future<void> mount(WidgetTester tester) async {
    await ledger.refresh();
    await tester.binding.setSurfaceSize(const Size(390, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: ServerList(controller: ledger),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('tag picker filters rows and restores the full directory', (
    tester,
  ) async {
    await seed('alpha', tags: ['prod', 'web']);
    await seed('beta', tags: ['dev', 'web']);
    await mount(tester);
    expect(find.widgetWithText(AppTagChip, '#prod'), findsOneWidget);
    expect(find.byType(ExpiryPill), findsNWidgets(2));
    await tap(tester, key('server-filter-tag'));
    await tap(tester, find.widgetWithText(AppRow, '#prod'));
    expect(ledger.listState.tagFilter, 'prod');
    expect(key('server-alpha'), findsOneWidget);
    expect(key('server-beta'), findsNothing);
    await tap(tester, key('server-filter-tag'));
    await tap(tester, find.text('All tags'));
    expect(ledger.listState.tagFilter, isNull);
    expect(key('server-beta'), findsOneWidget);
    expect(key('server-alpha'), findsOneWidget);
  });
  testWidgets('demo banner requires confirmation and preserves real records', (
    tester,
  ) async {
    await store.loadDemo();
    await seed('real');
    await mount(tester);
    final before = ledger.records.map((s) => s.id).toSet();
    expect(ledger.records.where((s) => s.isDemo), isNotEmpty);
    final banner = key('demo-clear-banner');
    await tap(tester, banner);
    await tap(tester, find.text('Cancel'));
    expect((await store.servers()).map((s) => s.id).toSet(), before);
    await tap(tester, banner);
    await tap(tester, find.text('Clear demo data'));
    expect(banner, findsNothing);
    expect(ledger.records.single.id, 'real');
    expect((await store.servers()).single.id, 'real');
    expect(await store.groups(), isEmpty);
  });
  testWidgets('permanent deletion only removes the confirmed archived server', (
    tester,
  ) async {
    await seed('retired');
    await store.archive((await store.servers()).single);
    await seed('active');
    await mount(tester);
    await tap(tester, key('server-list-more'));
    await tap(tester, key('manage-archived'));
    expect(key('archive-delete-active'), findsNothing);
    final delete = key('archive-delete-retired');
    await tap(tester, delete);
    expect(find.textContaining('Cannot be undone'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(ledger.archived.single.id, 'retired');
    expect(
      (await store.servers()).singleWhere((s) => s.archived).id,
      'retired',
    );
    await tap(tester, delete);
    await tap(tester, find.text('Delete permanently'));
    expect(delete, findsNothing);
    expect(ledger.archived, isEmpty);
    expect((await store.servers()).single.id, 'active');
  });
  testWidgets(
    'configured server exposes identity and connection actions in Hero',
    (tester) async {
      await seed('gateway', tags: ['prod']);
      await ledger.refresh();
      expect(await ledger.security.initialize(), isTrue);
      expect(
        await ledger.security.saveSshConfiguration(
          const SshConfiguration(
            serverId: 'gateway',
            host: '192.0.2.1',
            username: 'ops',
            port: 2222,
          ),
        ),
        isTrue,
      );
      await mount(tester);
      await tap(tester, key('server-gateway'));
      expect(find.byType(ServerDetail), findsOneWidget);
      final hero = find.byType(AppHeroCard);
      for (final text in ['gateway', '#prod', '192.0.2.1']) {
        expect(
          find.descendant(of: hero, matching: find.text(text)),
          findsOneWidget,
        );
      }
      for (final id in [
        'server-quick-ssh',
        'server-sftp',
        'server-quick-tcp',
        'server-quick-power',
        'server-ssh-configure-mini',
      ]) {
        expect(
          find.descendant(of: hero, matching: key(id)).hitTestable(),
          findsOneWidget,
          reason: id,
        );
      }
      expect(
        tester.widget<AppMonoChip>(key('server-ssh-endpoint')).copyValue,
        'ops@192.0.2.1:2222',
      );
      expect(
        tester
            .widget<HardwareInformationCard>(
              find.byType(HardwareInformationCard),
            )
            .showAddresses,
        isFalse,
      );
    },
  );
  testWidgets('hardware presets update CPU and binary capacities on save', (
    tester,
  ) async {
    await seed('small');
    await mount(tester);
    await tap(tester, key('server-small'));
    await tap(tester, find.widgetWithText(AppLinkButton, 'Edit'));
    expect(find.byType(ServerForm), findsOneWidget);
    for (final label in ['4C', '512M', '80G']) {
      await tap(
        tester,
        find.descendant(
          of: find.byType(AppQuickPresets<int>),
          matching: find.text(label),
        ),
      );
    }
    await tap(tester, find.text('Save'));
    expect(find.byType(ServerForm), findsNothing);
    final saved = (await store.servers()).single.resources!;
    expect(saved.vcpu, 4);
    expect(saved.ramBytes, 512 * 1024 * 1024);
    expect(saved.diskBytes, 80 * 1024 * 1024 * 1024);
  });

  testWidgets(
    'server detail distinguishes security loading and failure from unconfigured state',
    (tester) async {
      await seed('sec-state');
      await ledger.refresh();
      final l10n = lookupAppLocalizations(const Locale('en'));
      tester.view.physicalSize = const Size(390, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Before initialize(): security metadata is loading, not unconfigured.
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: appTheme(),
          home: ServerDetail(controller: ledger, id: 'sec-state'),
        ),
      );
      await tester.pump();
      await tester.ensureVisible(key('server-host-key'));
      await tester.pump();
      expect(find.text(l10n.securityMetadataLoading), findsNWidgets(2));
      expect(find.text(l10n.r22DetailSetup), findsNothing);
      expect(find.text(l10n.uiDetailHostKeyFirstUse), findsNothing);

      // After invalidation (needsReload): shows reload action and read-failed
      // host-key status instead of misleading first-use / setup labels.
      ledger.security.invalidate();
      await tester.pump();
      await tester.ensureVisible(key('server-ssh-settings'));
      await tester.pump();
      expect(find.text(l10n.securityReloadSaved), findsOneWidget);
      await tester.ensureVisible(key('server-host-key'));
      await tester.pump();
      expect(find.text(l10n.securityReadFailed), findsOneWidget);
      expect(find.text(l10n.r22DetailSetup), findsNothing);
      expect(find.text(l10n.uiDetailHostKeyFirstUse), findsNothing);

      // After successful load: ready state shows Setup and First Use.
      expect(await ledger.security.initialize(), isTrue);
      await tester.pumpAndSettle();
      await tester.ensureVisible(key('server-ssh-settings'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.r22DetailSetup), findsOneWidget);
      await tester.ensureVisible(key('server-host-key'));
      await tester.pumpAndSettle();
      expect(find.text(l10n.uiDetailHostKeyFirstUse), findsOneWidget);
    },
  );

  testWidgets(
    'view preference save failure shows non-blocking retry notice in ServerList and SettingsPage',
    (tester) async {
      await seed('pref-1');
      await ledger.refresh();
      final l10n = lookupAppLocalizations(const Locale('en'));
      final rawDb = await databaseFactoryFfiNoIsolate.openDatabase(
        '${directory.path}/ledger.sqlite',
      );
      addTearDown(rawDb.close);
      final originalScheme = terminalSchemeChoice.value;
      addTearDown(() => terminalSchemeChoice.value = originalScheme);

      await rawDb.execute('''
        CREATE TRIGGER abort_sort BEFORE INSERT ON app_preferences
        WHEN NEW.key = 'server_list_sort'
        BEGIN SELECT RAISE(ABORT, 'sort write blocked'); END
      ''');

      await mount(tester);

      final firstErr = Completer<FlutterErrorDetails>();
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (!firstErr.isCompleted &&
            details.exceptionAsString().contains('sort write blocked')) {
          firstErr.complete(details);
          return;
        }
        prevOnError?.call(details);
      };
      try {
        ledger.listState.updateFilters(order: ServerSort.name);
        await firstErr.future;
      } finally {
        FlutterError.onError = prevOnError;
      }
      await tester.pumpAndSettle();

      // Notice is visible, yet ledger mutations (Add button) stay enabled.
      expect(key('view-preferences-save-failed'), findsOneWidget);
      expect(find.text(l10n.viewPreferencesSaveFailedTitle), findsOneWidget);
      expect(ledger.canMutate, isTrue);
      final addBtn = tester.widget<AppNavButton>(key('add-server'));
      expect(addBtn.onPressed, isNotNull);

      // Retrying while DB still rejects shows feedback SnackBar and keeps notice.
      final retryErr = Completer<FlutterErrorDetails>();
      FlutterError.onError = (details) {
        if (!retryErr.isCompleted &&
            details.exceptionAsString().contains('sort write blocked')) {
          retryErr.complete(details);
          return;
        }
        prevOnError?.call(details);
      };
      try {
        await tester.tap(key('view-preferences-retry'));
        await retryErr.future;
      } finally {
        FlutterError.onError = prevOnError;
      }
      await tester.pumpAndSettle();
      expect(find.text(l10n.viewPreferencesRetryStillFailed), findsOneWidget);
      expect(key('view-preferences-save-failed'), findsOneWidget);

      // Drop trigger and tap Retry -> notice clears and preference is saved.
      await rawDb.execute('DROP TRIGGER abort_sort');
      await tap(tester, key('view-preferences-retry'));
      expect(key('view-preferences-save-failed'), findsNothing);
      expect((await store.preferences())['server_list_sort'], 'name');

      // Also verify SettingsPage surfaces terminal preference save failures.
      final nextScheme = TerminalScheme.all.firstWhere(
        (s) => s.id != terminalSchemeChoice.value.id,
      );
      await rawDb.execute('''
        CREATE TRIGGER abort_term BEFORE INSERT ON app_preferences
        WHEN NEW.key = 'terminal_scheme'
        BEGIN SELECT RAISE(ABORT, 'term write blocked'); END
      ''');
      await tester.pumpWidget(
        MaterialApp(
          theme: appTheme(),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: SettingsPage(controller: ledger),
        ),
      );
      await tester.pumpAndSettle();
      final termErr = Completer<FlutterErrorDetails>();
      FlutterError.onError = (details) {
        if (!termErr.isCompleted &&
            details.exceptionAsString().contains('term write blocked')) {
          termErr.complete(details);
          return;
        }
        prevOnError?.call(details);
      };
      try {
        terminalSchemeChoice.value = nextScheme;
        await termErr.future;
      } finally {
        FlutterError.onError = prevOnError;
      }
      await tester.pumpAndSettle();
      expect(key('view-preferences-save-failed'), findsOneWidget);
      await rawDb.execute('DROP TRIGGER abort_term');
      await tap(tester, key('view-preferences-retry'));
      expect(key('view-preferences-save-failed'), findsNothing);
      expect(
        (await store.preferences())['terminal_scheme'],
        nextScheme.id,
      );
    },
  );
}
