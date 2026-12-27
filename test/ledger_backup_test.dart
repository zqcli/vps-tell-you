import 'support/provider_fixture.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/connections/snippet.dart';
import 'package:vps_tell_you/core/value_types.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/finance/finance_math.dart';
import 'package:vps_tell_you/finance/finance_models.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations_zh.dart';
import 'package:vps_tell_you/providers/provider_record.dart';
import 'package:vps_tell_you/servers/server_record.dart';
import 'package:vps_tell_you/servers/server_resources.dart';

final backupNow = DateTime.utc(2026, 10, 6, 12);
ServerRecord backupServer({
  String id = 'server',
  String? group,
  ServerResources? resources,
  String host = '192.0.2.12',
}) => ServerRecord(
  id: id,
  name: 'Fixture server',
  vendor: 'Fixture vendor',
  groupId: group,
  host: host,
  region: 'Fixture region',
  os: 'Debian 12',
  spec: '2 vCPU',
  resources: resources,
  purpose: 'Testing',
  notes: 'excluded-server-note',
  billing: BillingKind.prepaid,
  cycleMonths: 1,
  amountMinor: 0,
  startDate: const LedgerDate(2026, 1, 31),
  dueDate: const LedgerDate(2026, 2, 28),
  createdAt: backupNow,
  updatedAt: backupNow,
);

Future<void> populateBackupFixture(LedgerStore store) async {
  await store.saveGroup('Fixture group');
  await store.saveServer(
    backupServer(group: (await store.groups()).single.id),
    isNew: true,
  );
  Future<PaymentRecord> pay(String id, int cycles) async {
    final server = (await store.servers()).single;
    return store.recordPayment(
      id: id,
      server: server,
      amount: const Money('EUR', 12345),
      paidDate: const LedgerDate(2026, 2, 1),
      cycleCount: cycles,
      until: renewalDate(server, cycles),
      confirmed: true,
      note: 'excluded-payment-note',
    );
  }

  final voided = await pay('void-payment', 1);
  await store.deletePayment(original: voided, rollbackRenewal: true);
  await pay('active-payment', 2);
  await store.recordAccountPayment(
    id: 'account-payment',
    accountLabel: 'Fixture account',
    amount: const Money('CNY', 900),
    paidDate: const LedgerDate(2026, 2, 1),
    note: 'excluded-account-note',
  );
  await store.saveFx(
    const FxSettings(
      displayCurrency: 'EUR',
      usdToCny: '7.1',
      eurToCny: '8.2',
      rateDate: LedgerDate(2026, 2, 1),
    ),
  );
  await store.saveServer(
    ServerRecord(
      id: 'archived',
      name: 'Archived',
      vendor: 'Fixture',
      createdAt: backupNow,
      updatedAt: backupNow,
      archivedAt: backupNow,
      amountMinor: null,
      isDemo: true,
    ),
    isNew: true,
  );
}

void main() {
  late Directory directory;
  late LedgerStore source, target;
  late String sourcePath, targetPath;
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('safe-ledger-backup-');
    sourcePath = '${directory.path}/source.sqlite';
    targetPath = '${directory.path}/target.sqlite';
    source = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: sourcePath,
      clock: () => backupNow,
    );
    target = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: targetPath,
      clock: () => backupNow,
    );
  });
  tearDown(() async {
    await source.close();
    await target.close();
    await directory.delete(recursive: true);
  });

  test(
    'only opted-in clean panel addresses can cross the backup boundary',
    () async {
      const clean = 'https://panel.example.com:8443/dashboard';
      ServerRecord withPanel(String url) =>
          ServerRecord.fromMap({...backupServer().toMap(), 'panel_url': url});
      expect(ServerRecord.validPanelUrl(null), isTrue);
      await source.saveServer(withPanel(clean), isNew: true);
      final plain = await source.exportLedgerBackup();
      expect(plain.servers.single, isNot(contains('panel_url')));
      expect(plain.encode(), isNot(contains(clean)));
      final optedIn = await source.exportLedgerBackup(includeSshConfigs: true);
      expect(optedIn.servers.single['panel_url'], clean);
      await target.restoreLedgerBackup(
        LedgerBackupSnapshot.decode(optedIn.encode()),
      );
      expect((await target.servers()).single.panelUrl, clean);
      for (final url in [
        'https://user@panel.example.com/',
        '$clean?session=x',
        '$clean#access',
        '$clean?',
        '$clean#',
        'ftp://panel.example.com',
      ]) {
        expect(ServerRecord.validPanelUrl(url), isFalse);
        await expectLater(
          source.saveServer(withPanel(url), isNew: false),
          throwsArgumentError,
        );
        final invalid = jsonDecode(optedIn.encode()) as Map<String, dynamic>;
        invalid['servers'].single['panel_url'] = url;
        expect(
          () => LedgerBackupSnapshot.decode(jsonEncode(invalid)),
          throwsFormatException,
        );
      }
      final db = await databaseFactoryFfiNoIsolate.openDatabase(sourcePath);
      await db.update('servers', {'panel_url': '$clean?legacy=1'});
      expect(
        (await source.exportLedgerBackup()).encode(),
        isNot(contains('legacy=1')),
      );
      await expectLater(
        source.exportLedgerBackup(includeSshConfigs: true),
        throwsFormatException,
      );
    },
  );

  test(
    'portable list and terminal preferences reject unknown values',
    () async {
      const valid = {
        'server_list_grouped': 'false',
        'server_list_sort': 'favorites',
        'server_agenda_sort': 'due',
        'terminal_scheme': 'tokyo-night',
        'terminal_smart_highlight': 'true',
        'terminal_font_size': '14.0',
      };
      await source.setPreferences(valid);
      final snapshot = await source.exportLedgerBackup(
        includePreferences: true,
      );
      expect(
        LedgerBackupSnapshot.decode(snapshot.encode())
            .extras['app_preferences'],
        hasLength(valid.length),
      );
      for (final invalid in {
        'server_list_grouped': '1',
        'server_list_sort': 'newest',
        'server_agenda_sort': 'DUE',
        'terminal_scheme': 'unknown',
        'terminal_smart_highlight': 'False',
        'terminal_font_size': 'NaN',
      }.entries) {
        final data = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
        final rows = data['app_preferences'] as List;
        rows.singleWhere((row) => row['key'] == invalid.key)['value'] =
            invalid.value;
        expect(
          () => LedgerBackupSnapshot.decode(jsonEncode(data)),
          throwsFormatException,
          reason: invalid.key,
        );
      }
    },
  );

  test('overwrite preview distinguishes empty and omitted snippets', () async {
    await target.saveSnippet(
      const CommandSnippet(id: 'existing', name: 'name', content: 'ls'),
      isNew: true,
    );
    await target.saveServer(backupServer(), isNew: true);
    final missing = await source.exportLedgerBackup();
    expect(missing.extras.containsKey('snippets'), isFalse);
    final empty = LedgerBackupSnapshot.decode(
      (await source.exportLedgerBackup(includeSnippets: true)).encode(),
    );
    final preview = await target.previewLedgerRestore(
      empty,
      mode: BackupRestoreMode.overwrite,
    );
    expect(preview.localCounts, {
      'providers': 0,
      'server_groups': 0,
      'servers': 1,
      'payments': 0,
      'service_periods': 1,
      'snippets': 1,
      'ssh_configurations': 0,
      'reminder_rules': 1,
      'app_preferences': 0,
      'sftp_bookmarks': 0,
    });
    expect(preview.snapshot.extras.containsKey('snippets'), isTrue);
    expect(preview.snapshot.extras['snippets'], isEmpty);
    await target.restoreLedgerBackup(
      missing,
      mode: BackupRestoreMode.overwrite,
    );
    expect((await target.snippets()).single.id, 'existing');
    await target.restoreLedgerBackup(empty, mode: BackupRestoreMode.overwrite);
    expect(await target.snippets(), isEmpty);
  });

  test('merge maps same-name groups and providers to local IDs without losing billing history', () async {
    for (final store in [source, target]) {
      await store.saveGroup('生产');
      await store.saveProvider(
        ProviderRecord(
          id: store == source ? 'remote' : 'local',
          name: store == source ? 'EXAMPLE' : 'Example',
          createdAt: backupNow,
        ),
        isNew: true,
      );
    }
    final remote = (await source.groups()).single.id;
    final local = (await target.groups()).single.id;
    expect(remote, isNot(local));
    await source.saveServer(
      ServerRecord.fromMap({
        ...backupServer(group: remote).toMap(),
        'provider_id': 'remote',
      }),
      isNew: true,
    );
    final server = (await source.servers()).single;
    await source.recordPayment(
      id: 'payment',
      server: server,
      amount: const Money('USD', 100),
      paidDate: const LedgerDate(2026, 2, 1),
      cycleCount: 1,
      until: renewalDate(server, 1),
      confirmed: true,
    );
    final snapshot = await source.exportLedgerBackup();
    final result = await target.restoreLedgerBackup(
      snapshot,
      mode: BackupRestoreMode.merge,
    );
    expect(result.skipped, 2);
    expect(result.inserted, 4);
    final imported = (await target.servers()).single;
    expect(imported.groupId, local);
    expect(imported.providerId, 'local');
    expect((await target.groups()).single.id, local);
    expect((await target.providers()).single.name, 'Example');
    expect((await target.payments()).single.serverId, imported.id);
    expect(await target.servicePeriods(), hasLength(2));
    final again = await target.restoreLedgerBackup(
      snapshot,
      mode: BackupRestoreMode.merge,
    );
    expect(again.inserted, 0);
    expect(again.skipped, 6);
  });

  test('future payments and FX are rejected at preview and before destructive restore', () async {
    await populateBackupFixture(source);
    await target.saveGroup('keep');
    final text = (await source.exportLedgerBackup()).encode();
    for (final key in ['paid_date', 'rate_date']) {
      final data = jsonDecode(text) as Map<String, dynamic>;
      final row = key == 'paid_date' ? data['payments'].first : data['fx'];
      row[key] = LedgerDate.today(backupNow).addDays(1).toString();
      final snapshot = LedgerBackupSnapshot.decode(jsonEncode(data));
      await expectLater(
        target.previewLedgerRestore(snapshot),
        throwsFormatException,
      );
      await expectLater(
        target.restoreLedgerBackup(snapshot, mode: BackupRestoreMode.overwrite),
        throwsFormatException,
      );
      expect((await target.groups()).single.name, 'keep');
    }
  });

  test(
    'whitelist excludes every connection table, notes and note fingerprints',
    () async {
      await populateBackupFixture(source);
      final db = await databaseFactoryFfiNoIsolate.openDatabase(sourcePath);
      final now = backupNow.toIso8601String();
      await db.insert('credentials', {
        'id': 'excluded-credential',
        'name': 'excluded-name',
        'kind': 'password',
        'default_username': 'excluded-user',
        'secret_ref': 'excluded-secret-ref',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('proxies', {
        'id': 'excluded-proxy',
        'name': 'excluded-proxy-name',
        'kind': 'socks5',
        'host': 'excluded-proxy.invalid',
        'port': 1080,
        'username': 'excluded-proxy-user',
        'secret_ref': 'excluded-proxy-secret-ref',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('ssh_configurations', {
        'proxy_id': 'excluded-proxy',
        'server_id': 'server',
        'host': 'excluded-ssh.invalid',
        'port': 22,
        'username': 'excluded-user',
        'credential_id': 'excluded-credential',
      });
      await db.insert('host_trust', {
        'generation': 'excluded-generation',
        'host': 'excluded-ssh.invalid',
        'port': 22,
        'algorithm': 'excluded-algorithm',
        'public_key': 'excluded-public-key',
        'fingerprint': 'excluded-fingerprint',
        'verified_at': now,
      });
      await db.insert('secret_cleanup', {
        'secret_ref': 'excluded-cleanup',
        'created_at': now,
      });
      await db.insert('snippets', {
        'id': 'excluded-snippet',
        'name': 'excluded-snippet-name',
        'content': 'excluded-command',
      });
      await addTestProvider(source);
      await db.update('servers', {'provider_id': testProvider.id});
      await source.saveThemeMode('dark');
      final snapshot = await source.exportLedgerBackup();
      expect(snapshot.encode(), isNot(contains('excluded-')));
      expect(snapshot.encode(), isNot(contains('secret_ref')));
      expect(snapshot.encode(), isNot(contains('request_fingerprint')));
      expect(snapshot.encode(), isNot(contains('reminder_rules')));
      expect(snapshot.encode(), isNot(contains('app_settings')));
      expect(
        snapshot.servers.firstWhere((r) => r['id'] == 'server')['os'],
        'Debian 12',
      );
      expect(snapshot.counts, {
        'providers': 1,
        'groups': 1,
        'servers': 2,
        'payments': 3,
        'service_periods': 3,
      });
      expect(
        (await source.servers()).firstWhere((s) => s.id == 'server').notes,
        'excluded-server-note',
      );
    },
  );

  test('round trip retains stable IDs, exact finance, archive, voids and safe retry', () async {
    await populateBackupFixture(source);
    await target.saveThemeMode('dark');
    final snapshot = LedgerBackupSnapshot.decode(
      (await source.exportLedgerBackup()).encode(),
    );
    final preview = await target.previewLedgerRestore(snapshot);
    expect(preview.canRestore, isTrue);
    await target.restoreLedgerBackup(snapshot);
    await target.close();
    target = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: targetPath,
      clock: () => backupNow,
    );
    final again = await target.exportLedgerBackup();
    expect(again.encode(), snapshot.encode());
    expect(
      (await target.servers()).firstWhere((s) => s.id == 'archived').archived,
      isTrue,
    );
    expect((await target.servers()).every((s) => s.notes.isEmpty), isTrue);
    expect((await target.payments()).every((p) => p.note.isEmpty), isTrue);
    expect((await target.reminderRules()).every((r) => !r.enabled), isTrue);
    expect(await target.themeMode(), 'dark');
    expect(await target.credentials(), isEmpty);
    expect(await target.sshConfigurations(), isEmpty);
    final server = (await target.servers()).firstWhere((s) => s.id == 'server');
    final same = await target.recordPayment(
      id: 'active-payment',
      server: server,
      amount: const Money('EUR', 12345),
      paidDate: const LedgerDate(2026, 2, 1),
      cycleCount: 2,
      until: server.dueDate!,
      confirmed: true,
    );
    expect(same.id, 'active-payment');
    await expectLater(
      target.recordPayment(
        id: 'void-payment',
        server: server,
        amount: const Money('EUR', 12345),
        paidDate: const LedgerDate(2026, 2, 1),
        cycleCount: 1,
        until: const LedgerDate(2026, 3, 28),
        confirmed: true,
      ),
      throwsArgumentError,
    );
    expect((await target.payments()).length, 3);
    await target.deletePayment(original: same, rollbackRenewal: true);
    expect(
      (await target.servers()).firstWhere((s) => s.id == 'server').dueDate,
      const LedgerDate(2026, 2, 28),
    );
    expect((await target.servicePeriods()).length, 1);
    final repeatedAccount = await target.recordAccountPayment(
      id: 'account-payment',
      accountLabel: 'Fixture account',
      amount: const Money('CNY', 900),
      paidDate: const LedgerDate(2026, 2, 1),
    );
    expect(repeatedAccount.id, 'account-payment');
  });

  test('v1 backup round-trips local resource values and provenance', () async {
    final resources = ServerResources(
      ip: '192.0.2.4',
      ipv6: '2001:db8::4',
      hostname: 'BACKUP-Fixture',
      vcpu: 4,
      ramBytes: 4294967296,
      diskBytes: 64424509440,
      trafficUnlimited: true,
    );
    await source.saveServer(backupServer(resources: resources), isNew: true);
    final encoded = (await source.exportLedgerBackup()).encode();
    final snapshot = LedgerBackupSnapshot.decode(encoded);
    expect(snapshot.servers.single['resources_json'], resources.encode());
    await target.restoreLedgerBackup(snapshot);
    final restored = (await target.servers()).single;
    expect(restored.resources!.toJson(), resources.toJson());
    expect(restored.amountMinor, 0);
    expect(restored.dueDate, const LedgerDate(2026, 2, 28));
  });

  test('partial hardware and independent traffic period survive backup and reopening', () async {
    final resources = ServerResources(
      ip: '192.0.2.41',
      trafficBytes: 1099511627776,
      trafficPeriodMonths: 3,
    );
    await source.saveServer(backupServer(resources: resources), isNew: true);
    await source.close();
    source = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: sourcePath,
    );
    expect(
      (await source.servers()).single.resources!.toJson(),
      resources.toJson(),
    );
    final snapshot = LedgerBackupSnapshot.decode(
      (await source.exportLedgerBackup()).encode(),
    );
    await target.restoreLedgerBackup(snapshot);
    final restored = (await target.servers()).single.resources!;
    expect(restored.toJson(), resources.toJson());
    expect(restored.hostname, isEmpty);
    expect(restored.ramBytes, isNull);
    expect(restored.diskBytes, isNull);
    expect(restored.vcpu, isNull);
    expect(restored.trafficPeriodMonths, 3);
  });

  test('v7 upgrade preserves legacy resources byte-for-byte without inventing a period', () async {
    final resources = ServerResources(
      ip: '192.0.2.42',
      hostname: 'legacy',
      vcpu: 2,
      ramBytes: 2147483648,
      diskBytes: 21474836480,
      trafficBytes: 1099511627776,
    );
    await source.saveServer(backupServer(resources: resources), isNew: true);
    await source.close();
    final legacyJson = jsonEncode(
      {...resources.toJson()}..remove('trafficPeriodMonths'),
    );
    final raw = await databaseFactoryFfiNoIsolate.openDatabase(sourcePath);
    await removeProviderSchema(raw);
    await raw.update('servers', {'resources_json': legacyJson});
    // Reconstruct the actual pre-language v7 preference schema.
    await raw.execute('ALTER TABLE app_settings DROP COLUMN language');
    await raw.setVersion(7);
    final before = await raw.query('servers');
    await raw.close();
    source = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: sourcePath,
    );
    final after = await databaseFactoryFfiNoIsolate.openDatabase(sourcePath);
    expect(await after.getVersion(), LedgerStore.schemaVersion);
    expect(
      (await after.query('servers')).map(legacyProviderProjection).toList(),
      before,
    );
    expect(
      (await source.servers()).single.resources!.trafficPeriodMonths,
      isNull,
    );
    final snapshot = LedgerBackupSnapshot.decode(
      (await source.exportLedgerBackup()).encode(),
    );
    await target.restoreLedgerBackup(snapshot);
    expect(
      (await target.servers()).single.resources!.trafficPeriodMonths,
      isNull,
    );
    expect((await target.servers()).single.resources!.ip, '192.0.2.42');
  });

  test(
    'old v1 backup without optional resources field still restores',
    () async {
      await populateBackupFixture(source);
      final legacy = jsonDecode(
        (await source.exportLedgerBackup()).encode(),
      ) as Map<String, dynamic>;
      for (final row in legacy['servers'] as List) {
        (row as Map).remove('resources_json');
      }
      final snapshot = LedgerBackupSnapshot.decode(jsonEncode(legacy));
      await target.restoreLedgerBackup(snapshot);
      expect(
        (await target.servers()).every((row) => row.resources == null),
        isTrue,
      );
      expect((await target.payments()), hasLength(3));
      expect((await target.servicePeriods()), hasLength(3));
    },
  );

  test('IPv6 hosts and the optional ipv6 key survive backup', () async {
    final resources = ServerResources(
      ip: '192.0.2.4',
      ipv6: '2001:db8::4',
      hostname: 'v6-fixture',
    );
    await source.saveServer(
      backupServer(resources: resources, host: '2001:db8::4'),
      isNew: true,
    );
    final snapshot = LedgerBackupSnapshot.decode(
      (await source.exportLedgerBackup()).encode(),
    );
    expect(snapshot.servers.single['host'], '2001:db8::4');
    final blob = jsonDecode(
      snapshot.servers.single['resources_json'] as String,
    );
    expect(blob['ip'], '192.0.2.4');
    expect(blob['ipv6'], '2001:db8::4');
    await target.restoreLedgerBackup(snapshot);
    final restored = (await target.servers()).single;
    expect(restored.host, '2001:db8::4');
    expect(restored.resources!.ipv6, '2001:db8::4');
    expect(restored.resources!.toJson(), resources.toJson());
    // A resources blob without ipv6 is the unchanged old format.
    final plain = ServerResources(ip: '192.0.2.5', hostname: 'plain');
    expect(plain.encode(), isNot(contains('ipv6')));
  });

  test('old backups with IPv6 in ip and unknown keys', () async {
    final resources = ServerResources(ip: '192.0.2.3', hostname: 'fixture');
    await source.saveServer(backupServer(resources: resources), isNew: true);
    final original = (await source.exportLedgerBackup()).encode();
    Map<String, dynamic> withBlob(Map<String, Object?> blob) {
      final modified = jsonDecode(original) as Map<String, dynamic>;
      (modified['servers'] as List).single['resources_json'] = jsonEncode(blob);
      return modified;
    }

    // Written by an older app: the single `ip` slot held an IPv6.
    final migrated = LedgerBackupSnapshot.decode(
      jsonEncode(withBlob({...resources.toJson(), 'ip': '2001:db8::9'})),
    );
    await target.restoreLedgerBackup(migrated);
    final restored = (await target.servers()).single.resources!;
    expect(restored.ip, '');
    expect(restored.ipv6, '2001:db8::9');
    // New unknown keys and malformed ipv6 values are still rejected.
    for (final blob in [
      {...resources.toJson(), 'ipv6': 'not-an-ip'},
      {...resources.toJson(), 'ipv6': 7},
      {...resources.toJson(), 'ipv6': '[2001:db8::1]'},
      {...resources.toJson(), 'ipv6': '2001:db8::1', 'ipv7': 'x'},
      {...resources.toJson(), 'ip': '2001:db8::9', 'ipv6': '2001:db8::1'},
    ]) {
      expect(
        () => LedgerBackupSnapshot.decode(jsonEncode(withBlob(blob))),
        throwsFormatException,
        reason: '$blob',
      );
    }
  });

  test(
    'backup rejects invalid resource blobs and nested private fields',
    () async {
      final resources = ServerResources(
        ip: '192.0.2.3',
        hostname: 'fixture',
        vcpu: 2,
        ramBytes: 2147483648,
        diskBytes: 32212254720,
        trafficBytes: 1099511627776,
      );
      await source.saveServer(backupServer(resources: resources), isNew: true);
      final original = (await source.exportLedgerBackup()).encode();
      for (final malformed in <Object?>[
        5,
        '{not json',
        jsonEncode({...resources.toJson(), 'password': 'synthetic-secret'}),
        jsonEncode({...resources.toJson(), 'vcpu': 0}),
        jsonEncode({...resources.toJson(), 'apiFields': 'secret_ref'}),
        jsonEncode({...resources.toJson(), 'trafficUnlimited': true}),
      ]) {
        final modified = jsonDecode(original) as Map<String, dynamic>;
        (modified['servers'] as List).single['resources_json'] = malformed;
        expect(
          () => LedgerBackupSnapshot.decode(jsonEncode(modified)),
          throwsFormatException,
        );
        expect(await target.servers(), isEmpty);
      }
    },
  );

  test('inferred periods and null amounts round trip', () async {
    await source.loadDemo();
    final snapshot = await source.exportLedgerBackup();
    await target.restoreLedgerBackup(snapshot);
    expect((await target.exportLedgerBackup()).encode(), snapshot.encode());
  });

  test('snapshot is deeply immutable', () async {
    await populateBackupFixture(source);
    final snapshot = await source.exportLedgerBackup();
    expect(() => snapshot.servers.add({}), throwsUnsupportedError);
    expect(
      () => snapshot.servers.first['name'] = 'change',
      throwsUnsupportedError,
    );
    expect(
      () => snapshot.fx['display_currency'] = 'USD',
      throwsUnsupportedError,
    );
  });

  test('preview is not authorization to overwrite and transaction rechecks emptiness', () async {
    final snapshot = await source.exportLedgerBackup();
    expect((await target.previewLedgerRestore(snapshot)).canRestore, isTrue);
    await target.saveGroup('Concurrent group');
    final before = (await target.exportLedgerBackup()).encode();
    expect((await target.previewLedgerRestore(snapshot)).canRestore, isFalse);
    await expectLater(target.restoreLedgerBackup(snapshot), throwsStateError);
    expect((await target.exportLedgerBackup()).encode(), before);
  });

  test('voided account payments alone block restore', () async {
    final payment = await target.recordAccountPayment(
      id: 'only-void',
      accountLabel: 'Fixture',
      amount: const Money('USD', 0),
      paidDate: const LedgerDate(2026, 1, 1),
    );
    await target.deletePayment(original: payment);
    final snapshot = await source.exportLedgerBackup();
    final preview = await target.previewLedgerRestore(snapshot);
    expect(preview.conflictsFor(AppLocalizationsZh()), ['目标台账已有付款（含撤销）']);
    await expectLater(target.restoreLedgerBackup(snapshot), throwsStateError);
  });

  test('a failed native batch rolls back ledger, FX and trigger rows and keeps unrelated data', () async {
    await populateBackupFixture(source);
    await target.saveFx(const FxSettings(displayCurrency: 'USD'));
    await target.saveThemeMode('light');
    final snapshot = await source.exportLedgerBackup();
    final before = (await target.exportLedgerBackup()).encode();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(targetPath);
    await db.insert('snippets', {
      'id': 'kept',
      'name': 'Kept',
      'content': 'synthetic',
    });
    await db.execute('''CREATE TRIGGER reject_import_payment
      BEFORE INSERT ON payments BEGIN
        SELECT RAISE(ABORT, 'injected batch failure');
      END''');

    await expectLater(
      target.restoreLedgerBackup(snapshot),
      throwsA(isA<DatabaseException>()),
    );
    expect((await target.exportLedgerBackup()).encode(), before);
    expect(await target.reminderRules(), isEmpty);
    expect(await target.themeMode(), 'light');
    expect((await target.snippets()).single.id, 'kept');

    await db.execute('DROP TRIGGER reject_import_payment');
    await target.restoreLedgerBackup(snapshot);
    expect((await target.exportLedgerBackup()).encode(), snapshot.encode());
    expect((await target.reminderRules()).every((r) => !r.enabled), isTrue);
  });

  test('strictly rejects wrong version, unknown fields, malformed types and relations', () async {
    await populateBackupFixture(source);
    final text = (await source.exportLedgerBackup()).encode();
    final mutations = <void Function(Map<String, dynamic>)>[
      (m) => m['version'] = 4,
      (m) => m['version'] = 2.0,
      (m) => m.remove('providers'),
      (m) => m['servers'].first.remove('provider_id'),
      (m) => m['credentials'] = [],
      (m) => m.remove('fx'),
      (m) => m['servers'] = {},
      (m) => m['servers'].first['favorite'] = true,
      (m) => m['servers'].first['revision'] = -1,
      (m) => m['servers'].first['amount_minor'] = 0.5,
      (m) => m['servers'].first['amount_minor'] = Money.maxMinor + 1,
      (m) => m['servers'].first['currency'] = 'XXX',
      (m) => m['servers'].first['notes'] = 'injected secret',
      (m) => m['servers'].first['group_id'] = 'missing',
      (m) => m['servers'].add(m['servers'].first),
      (m) => m['servers'].first['created_at'] = '2026-02-30T00:00:00.000Z',
      (m) => m['exported_at'] = '2026-10-06',
      (m) => m['payments'].first['paid_date'] = '2026-02-30',
      (m) => m['payments'].first['paid_date'] = '0000-01-01',
      (m) => m['payments'].first['request_fingerprint'] = 'injected',
      (m) => m['payments'].first['server_id'] = 'missing',
      (m) => m['payments'].first['cycle_count'] = 4,
      (m) => m['service_periods'].first['payment_id'] = 'missing',
      (m) => m['service_periods'].first['server_id'] = 'missing',
      (m) => m['service_periods'].first['end_date'] =
          m['service_periods'].first['start_date'],
      (m) => m['service_periods'].removeAt(0),
      (m) => m['service_periods'].removeWhere((r) => r['payment_id'] == null),
      (m) => m['fx']['usd_to_cny'] = '0',
      (m) => m['fx']['rate_date'] = null,
      (m) => m['groups'].add({...m['groups'].first, 'id': 'duplicate-name'}),
      (m) => m['groups'].first['name'] = 'x' * 41,
    ];
    for (var i = 0; i < mutations.length; i++) {
      final value = jsonDecode(text) as Map<String, dynamic>;
      mutations[i](value);
      expect(
        () => LedgerBackupSnapshot.decode(jsonEncode(value)),
        throwsFormatException,
        reason: 'mutation $i',
      );
    }
    expect(await target.servers(), isEmpty);
  });

  test('rejects oversized input, collections, and invalid JSON', () async {
    expect(
      () => LedgerBackupSnapshot.decode(
        'x' * (LedgerBackupSnapshot.maxBytes + 1),
      ),
      throwsFormatException,
    );
    expect(() => LedgerBackupSnapshot.decode('{broken'), throwsFormatException);
    final value = jsonDecode(
      (await source.exportLedgerBackup()).encode(),
    ) as Map<String, dynamic>;
    value['groups'] = List.filled(LedgerBackupSnapshot.maxRows + 1, {});
    expect(
      () => LedgerBackupSnapshot.decode(jsonEncode(value)),
      throwsFormatException,
    );
  });
}
