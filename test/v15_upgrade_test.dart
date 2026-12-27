import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/snippet.dart';
import 'package:vps_tell_you/connections/terminal_font.dart';
import 'package:vps_tell_you/connections/terminal_scheme.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/backup_crypto.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/providers/provider_record.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_list_state.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/settings/reminder_rule.dart';

import 'ledger_backup_test.dart' show populateBackupFixture;
import 'support/legacy_ledger_fixture.dart';
import 'support/provider_fixture.dart';

class _RestoreSecurity extends SecurityController {
  _RestoreSecurity({required super.store});
  bool refuseReload = false;
  int reloads = 0;
  @override
  Future<bool> reload() async {
    reloads++;
    if (refuseReload) return false;
    return super.reload();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late LedgerStore store;
  String path() => '${dir.path}/db';
  Future<LedgerStore> open() => LedgerStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path(),
    clock: () => fixtureTime,
  );
  ServerRecord server(String id, {String currency = 'HKD'}) => ServerRecord(
    id: id,
    name: id,
    vendor: 'host',
    createdAt: fixtureTime,
    updatedAt: fixtureTime,
    currency: currency,
    panelUrl: 'https://panel.example.com/',
    tags: const [' alpha ', 'alpha', 'beta'],
    notes: 'memo',
  );
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('v15');
    store = await open();
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  test(
    'v14 ledger preserves all relations, trigger, rates and indexes',
    () async {
      await populateBackupFixture(store);
      await store.saveSshConfiguration(
        const SshConfiguration(
          serverId: 'server',
          host: 'example.com',
          username: 'tester',
        ),
      );
      await store.close();
      final db = await openRawLedger(path());
      await db.execute('PRAGMA foreign_keys=OFF');
      await removeV15Schema(db);
      await db.setVersion(14);
      await expectLater(
        db.rawUpdate("UPDATE servers SET currency='JPY'"),
        throwsA(isA<DatabaseException>()),
      );
      final before = {
        for (final table in [
          'payments',
          'service_periods',
          'reminder_rules',
          'ssh_configurations',
        ])
          table: await db.query(table, orderBy: 'rowid'),
      };
      await db.close();
      store = await open();
      expect((await store.fxSettings()).ratesToCny, {
        'USD': '7.1',
        'EUR': '8.2',
      });
      final raw = await openRawLedger(path());
      expect(await raw.getVersion(), 15);
      expect(await raw.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      for (final entry in before.entries) {
        expect(await raw.query(entry.key, orderBy: 'rowid'), entry.value);
      }
      expect((await raw.query('fx_rates')).length, 2);
      expect(
        (await raw.rawQuery('PRAGMA index_list(payments)'))
            .map((r) => r['name']),
        contains('payments_active_until'),
      );
      // openRawLedger and store share a single sqflite connection.
      await store.saveServer(server('new'), isNew: true);
      expect(await store.reminderRules(), hasLength(3));
      await store.recordAccountPayment(
        id: 'new',
        accountLabel: 'label',
        amount: const Money('JPY', 123),
        paidDate: const LedgerDate(2026, 1, 1),
      );
    },
  );
  test('fresh v15 accepts all currencies and converts exactly', () async {
    expect(Money.currencies.map(currencySymbol), [
      r'$',
      '¥',
      '€',
      r'HK$',
      '£',
      'JP¥',
      r'C$',
      r'A$',
      r'S$',
      r'NT$',
    ]);
    for (final code in Money.currencies) {
      await store.saveServer(server(code, currency: code), isNew: true);
      expect(Money(code, 123).formatted, '${currencySymbol(code)}1.23');
    }
    await store.saveFx(
      const FxSettings(
        usdToCny: '7.25',
        ratesToCny: {'JPY': '0.05', 'GBP': '9.1'},
        rateDate: LedgerDate(2026, 1, 1),
      ),
    );
    final fx = await store.fxSettings();
    expect(fx.convert(Rational.of(1), 'JPY', to: 'GBP'), Rational.of(1, 182));
    expect(fx.convert(Rational.of(1), 'USD', to: 'JPY'), Rational.of(145));
    expect(fx.convert(Rational.of(1), 'CAD'), isNull);
    expect((await store.servers()).first.tags, ['alpha', 'beta']);
    expect(
      ServerRecord.validPanelUrl('https://user:pass@host.example'),
      isFalse,
    );
  });
  test(
    'controller persists list, terminal, bookmarks, reminders and tag filter',
    () async {
      final c = LedgerController(store);
      await c.refresh();
      await c.saveDefaultReminderTemplate(
        const DefaultReminderTemplate(
          enabled: false,
          leadDays: [14],
          minuteOfDay: 123,
        ),
      );
      await store.saveServer(server('one'), isNew: true);
      await c.refresh();
      expect(c.reminderRules.single.enabled, isFalse);
      await c.batchUpdateReminders(['one'], enabled: true);
      expect(c.reminderRules.single.minuteOfDay, 123);
      await c.addSftpBookmark('one', '/a');
      await c.addSftpBookmark('one', '/a');
      c.listState.toggleGrouping();
      c.listState.updateFilters(order: ServerSort.name, query: 'panel.example');
      expect(c.visible, hasLength(1));
      c.listState.setTagFilter('other');
      expect(c.visible, isEmpty);
      c.listState.resetFilters();
      c.listState.updateFilters(query: 'beta');
      expect(c.visible, hasLength(1));
      terminalFontSize.value = 19;
      terminalSchemeChoice.value = TerminalScheme.all.last;
      terminalSmartHighlight.value = false;
      await store.preferences();
      c.dispose();
      terminalFontSize.value = 14;
      terminalSchemeChoice.value = TerminalScheme.defaultScheme;
      terminalSmartHighlight.value = true;
      final next = LedgerController(store);
      addTearDown(next.dispose);
      await next.refresh();
      expect(next.sftpBookmarks('one'), ['/a']);
      expect(next.listState.grouped, isTrue);
      expect(next.listState.sort, ServerSort.name);
      expect(terminalFontSize.value, 19);
      expect(terminalSchemeChoice.value, TerminalScheme.all.last);
      expect(terminalSmartHighlight.value, isFalse);
      await next.removeSftpBookmark('one', '/a');
      expect(next.sftpBookmarks('one'), isEmpty);
    },
  );
  test(
    'demo removal and archived deletion preserve unrelated records',
    () async {
      await store.loadDemo();
      await store.clearDemoData();
      expect(await store.groups(), isEmpty);
      expect(await store.reminderRules(), isEmpty);
      await populateBackupFixture(store);
      final active = (await store.servers()).firstWhere((s) => !s.archived);
      await expectLater(
        store.permanentlyDeleteArchivedServer(active),
        throwsA(isA<LedgerConflict>()),
      );
      await store.archive(active);
      final archived = (await store.servers()).firstWhere(
        (s) => s.id == active.id,
      );
      await expectLater(
        store.permanentlyDeleteArchivedServer(
          ServerRecord.fromMap({...archived.toMap(), 'revision': 0}),
        ),
        throwsA(isA<LedgerConflict>()),
      );
      await store.permanentlyDeleteArchivedServer(archived);
      expect(await store.servicePeriods(), isEmpty);
      expect((await store.payments()).single.isAccount, isTrue);
      expect(await store.reminderRules(), hasLength(1));
    },
  );
  for (final name in ['演示', 'Demo']) {
    test('demo cleanup preserves a reused user group: $name', () async {
      await store.saveGroup(name);
      final id = (await store.groups()).single.id;
      await store.loadDemo();
      expect(
        (await store.servers()).every((server) => server.groupId == id),
        isTrue,
      );
      expect(await store.preferences(), isNot(contains('demo_group_id')));
      await store.clearDemoData();
      expect((await store.groups()).single.id, id);
      expect(await store.servers(), isEmpty);
    });
  }
  test('demo cleanup tracks a renamed group across restarts', () async {
    await store.loadDemo();
    final id = (await store.groups()).single.id;
    expect((await store.preferences())['demo_group_id'], id);
    await store.saveGroup('Renamed', id: id);
    await store.saveGroup('演示');
    await store.close();
    store = await open();
    await store.clearDemoData();
    expect((await store.groups()).single.name, '演示');
    expect(await store.preferences(), isNot(contains('demo_group_id')));
  });
  test(
    'demo cleanup does not delete an owned group with a real server',
    () async {
      await store.loadDemo();
      final id = (await store.groups()).single.id;
      await store.saveServer(
        ServerRecord.fromMap({...server('real').toMap(), 'group_id': id}),
        isNew: true,
      );
      await store.clearDemoData();
      expect((await store.servers()).single.groupId, id);
      expect((await store.groups()).single.id, id);
      expect(await store.preferences(), isNot(contains('demo_group_id')));
    },
  );
  test('restore invalidates cached SSH bindings before writing and reloads on completion', () async {
    await store.saveServer(server('same'), isNew: true);
    final clean = await store.exportLedgerBackup();
    await store.saveSshConfiguration(
      const SshConfiguration(
        serverId: 'same',
        host: 'old.example',
        username: 'tester',
      ),
    );
    final security = _RestoreSecurity(store: store);
    final controller = LedgerController(store, security: security);
    addTearDown(controller.dispose);
    await controller.refresh();
    await security.initialize();
    expect(security.configFor('same'), isNotNull);
    final restoring = controller.restoreLedgerBackup(
      clean,
      mode: BackupRestoreMode.overwrite,
    );
    expect(security.needsReload, isTrue);
    await restoring;
    expect(security.reloads, 2);
    expect(security.needsReload, isFalse);
    expect(security.configFor('same'), isNull);
    await expectLater(controller.restoreLedgerBackup(clean), throwsStateError);
    expect(security.reloads, 3);
    expect(security.needsReload, isFalse);
    security.refuseReload = true;
    await controller.restoreLedgerBackup(clean, mode: BackupRestoreMode.merge);
    expect(security.reloads, 4);
    expect(security.needsReload, isTrue);
  });
  test(
    'overwrite preview counts actual bookmark paths, excluding empty lists',
    () async {
      final empty = await store.exportLedgerBackup();
      await store.saveServer(server('a'), isNew: true);
      await store.saveServer(server('b'), isNew: true);
      await store.changeSftpBookmark('a', '/etc', add: true);
      await store.changeSftpBookmark('a', '/var', add: true);
      await store.changeSftpBookmark('b', '/etc', add: true);
      await store.setPreference('sftpXbookmarks:c', '["/unrelated"]');
      Future<int?> count() async => (await store.previewLedgerRestore(
        empty,
        mode: BackupRestoreMode.overwrite,
      )).localCounts['sftp_bookmarks'];
      expect(await count(), 3);
      await store.changeSftpBookmark('b', '/etc', add: false);
      expect(await count(), 2);
      await store.restoreLedgerBackup(empty, mode: BackupRestoreMode.overwrite);
      expect(await count(), 0);
      expect((await store.preferences())['sftpXbookmarks:c'], '["/unrelated"]');
    },
  );

  Future<LedgerBackupSnapshot> catalogBackup() async {
    final source = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${dir.path}/source',
      clock: () => fixtureTime,
    );
    addTearDown(source.close);
    await source.saveServer(
      server('imported'),
      isNew: true,
      catalogProvider: const CatalogProviderRef(
        catalogId: 'provider-b',
        name: 'Example',
      ),
    );
    return source.exportLedgerBackup();
  }

  test(
    'merge blocks a same-name provider with a different catalog ID',
    () async {
      final local = await store.addCatalogProvider(
        const CatalogProviderRef(catalogId: 'provider-a', name: 'EXAMPLE'),
      );
      final result = await store.restoreLedgerBackup(
        await catalogBackup(),
        mode: BackupRestoreMode.merge,
      );
      expect(result.inserted, 0);
      expect(result.skipped, 2);
      expect(await store.servers(), isEmpty);
      expect((await store.providers()).single.id, local.id);
      expect((await store.providers()).single.catalogId, 'provider-a');
    },
  );

  test('merge prefers a renamed catalog provider over a different same-name provider', () async {
    final local = await store.addCatalogProvider(
      const CatalogProviderRef(catalogId: 'provider-b', name: 'Example'),
    );
    await store.saveProvider(
      ProviderRecord(
        id: local.id,
        name: 'Renamed',
        createdAt: local.createdAt,
        revision: local.revision,
      ),
      isNew: false,
    );
    await store.addCatalogProvider(
      const CatalogProviderRef(catalogId: 'provider-a', name: 'Example'),
    );
    final result = await store.restoreLedgerBackup(
      await catalogBackup(),
      mode: BackupRestoreMode.merge,
    );
    expect(result.inserted, 1);
    expect(result.skipped, 1);
    expect((await store.servers()).single.providerId, local.id);
    expect(
      (await store.providers()).singleWhere((p) => p.id == local.id).name,
      'Renamed',
    );
  });

  test(
    'merge blocks a same-ID provider when both sides diverged to different catalog IDs',
    () async {
      final local = await store.addCatalogProvider(
        const CatalogProviderRef(catalogId: 'provider-a', name: 'Shared'),
      );
      final otherDir = await Directory.systemTemp.createTemp('v15-same-id-');
      addTearDown(() => otherDir.delete(recursive: true));
      final other = await LedgerStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${otherDir.path}/other.db',
        clock: () => fixtureTime,
      );
      addTearDown(other.close);
      await other.saveServer(
        server('diverged-srv'),
        isNew: true,
        catalogProvider: const CatalogProviderRef(
          catalogId: 'provider-b',
          name: 'Shared',
        ),
      );
      final raw = jsonDecode((await other.exportLedgerBackup()).encode())
          as Map<String, Object?>;
      // Rewrite exported provider & server to reuse local provider's ID with catalog_id = provider-b.
      final provs = (raw['providers'] as List).cast<Map<String, Object?>>();
      provs.single['id'] = local.id;
      final srvs = (raw['servers'] as List).cast<Map<String, Object?>>();
      srvs.single['provider_id'] = local.id;
      final snapshot = LedgerBackupSnapshot.decode(jsonEncode(raw));
      final result = await store.restoreLedgerBackup(
        snapshot,
        mode: BackupRestoreMode.merge,
      );
      expect(result.inserted, 0);
      expect(result.skipped, 2);
      expect(await store.servers(), isEmpty);
      expect((await store.providers()).single.catalogId, 'provider-a');
    },
  );

  test('v3 opt-in data, overwrite and idempotent merge', () async {
    await store.saveServer(server('one'), isNew: true);
    await store.saveSnippet(
      const CommandSnippet(id: 's', name: 'list', content: 'ls'),
      isNew: true,
    );
    await store.saveSshConfiguration(
      const SshConfiguration(
        serverId: 'one',
        host: 'example.com',
        username: 'tester',
      ),
    );
    await store.setPreference('terminal_font_size', '16');
    await store.setPreference('secret_ref', 'nonportable');
    await store.saveThemeMode('dark');
    final snapshot = await store.exportLedgerBackup(
      includeNotes: true,
      includeSnippets: true,
      includeReminderRules: true,
      includePreferences: true,
      includeSshConfigs: true,
    );
    expect(snapshot.encode(), isNot(contains('credential_id')));
    expect(snapshot.encode(), isNot(contains('secret_ref')));
    await store.saveServer(server('two'), isNew: true);
    await store.saveThemeMode('light');
    await store.setPreference('terminal_font_size', '12');
    final both = await store.exportLedgerBackup();
    await store.restoreLedgerBackup(
      LedgerBackupSnapshot.decode(snapshot.encode()),
      mode: BackupRestoreMode.overwrite,
    );
    expect((await store.servers()).single.notes, 'memo');
    expect(await store.themeMode(), 'dark');
    expect((await store.preferences())['terminal_font_size'], '16');
    expect((await store.sshConfigurations()).single.credentialId, isNull);
    expect((await store.snippets()).single.content, 'ls');
    expect((await store.reminderRules()).single.enabled, isTrue);
    final result = await store.restoreLedgerBackup(
      both,
      mode: BackupRestoreMode.merge,
    );
    expect(result.inserted, 1);
    expect(result.skipped, 1);
    expect(
      (await store.restoreLedgerBackup(
        both,
        mode: BackupRestoreMode.merge,
      )).inserted,
      0,
    );
  });
  test(
    'crypto interoperates with OpenSSL CTR + Python hashlib PBKDF2 and HMAC',
    () async {
      final vector = jsonEncode({
        'version': 1,
        'format': BackupCrypto.format,
        'iterations': 100000,
        'salt': 'AAECAwQFBgcICQoLDA0ODw==',
        'nonce': 'EBESExQVFhcYGRobHB0eHw==',
        'ciphertext': 'SvZIx1lRZAdJTstAuoseGuXoanHOL6uhuw==',
        'mac': 'Og1oq4hvGXdAb/C+OOJ9KjorSywKHUiL+5W/UZoZs1c=',
      });
      expect(
        await BackupCrypto.decrypt(vector, 'test passphrase'),
        '{"version":3,"test":true}',
      );
      final plain = (await store.exportLedgerBackup()).encode();
      final encrypted = await BackupCrypto.encrypt(plain, '测试');
      expect(await BackupCrypto.decrypt(encrypted, '测试'), plain);
      await expectLater(
        BackupCrypto.decrypt(encrypted, 'incorrect'),
        throwsFormatException,
      );
      await expectLater(
        BackupCrypto.decrypt(
          vector.replaceFirst('SvZI', 'AvZI'),
          'test passphrase',
        ),
        throwsFormatException,
      );
    },
  );
}
