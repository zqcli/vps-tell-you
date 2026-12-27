import 'package:sqflite/sqflite.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/providers/provider_record.dart';

final testProvider = ProviderRecord(
  id: 'fixture-provider',
  name: 'Local vendor',
  createdAt: DateTime.utc(2026, 10, 6),
);
Future<void> addTestProvider(LedgerStore store) =>
    store.saveProvider(testProvider, isNew: true);

/// Reconstruct the v14 currency constraints and columns for upgrade fixtures.
Future<void> removeV15Schema(Database db) async {
  final foreignKeys = Sqflite.firstIntValue(
    await db.rawQuery('PRAGMA foreign_keys'),
  );
  await db.execute('PRAGMA foreign_keys=OFF');
  await db.execute('DROP TABLE app_preferences');
  await db.execute('DROP TABLE fx_rates');
  await db.execute('ALTER TABLE servers DROP COLUMN panel_url');
  await db.execute('ALTER TABLE servers DROP COLUMN tags_json');
  for (final table in ['servers', 'payments']) {
    final objects = await db.rawQuery(
      "SELECT type,sql FROM sqlite_master WHERE tbl_name=? AND sql IS NOT NULL",
      [table],
    );
    final ddl =
        objects.singleWhere((r) => r['type'] == 'table')['sql'] as String;
    final old = ddl.replaceFirst(
      RegExp(r'currency IN\s*\([^)]*\)'),
      "currency IN ('USD','CNY','EUR')",
    );
    await db.execute(
      'CREATE TABLE old_$table ${old.substring(old.indexOf('('))}',
    );
    await db.execute('INSERT INTO old_$table SELECT * FROM $table');
    await db.execute('DROP TABLE $table');
    await db.execute('ALTER TABLE old_$table RENAME TO $table');
    for (final row in objects.where((r) => r['type'] != 'table')) {
      await db.execute(row['sql'] as String);
    }
  }
  if (foreignKeys == 1) await db.execute('PRAGMA foreign_keys=ON');
}

Future<void> removeProxySchema(Database db) async {
  await removeV15Schema(db);
  await db.execute('DROP INDEX ssh_proxy');
  await db.execute('ALTER TABLE ssh_configurations RENAME TO ssh_new');
  await db.execute('''CREATE TABLE ssh_configurations (
      server_id TEXT PRIMARY KEY REFERENCES servers(id) ON DELETE CASCADE,
      host TEXT NOT NULL, port INTEGER NOT NULL CHECK(port BETWEEN 1 AND 65535),
      username TEXT NOT NULL, credential_id TEXT REFERENCES credentials(id),
      revision INTEGER NOT NULL DEFAULT 0)''');
  await db.execute('''INSERT INTO ssh_configurations
      SELECT server_id, host, port, username, credential_id, revision
      FROM ssh_new''');
  await db.execute('DROP TABLE ssh_new');
  await db.execute(
    'CREATE INDEX ssh_credential ON ssh_configurations(credential_id)',
  );
  await db.execute('DROP TABLE proxies');
}

Future<void> removeProviderSchema(Database db) async {
  await removeProxySchema(db);
  await db.execute('ALTER TABLE servers DROP COLUMN provider_id');
  await db.execute('DROP TABLE providers');
  await db.execute(
    'ALTER TABLE app_settings DROP COLUMN provider_directory_auto',
  );
}

Map<String, Object?> legacyProviderProjection(Map<String, Object?> row) =>
    Map.of(row)
      ..remove('panel_url')
      ..remove('tags_json')
      ..remove('provider_id')
      ..remove('package_id')
      ..remove('package_snapshot');
