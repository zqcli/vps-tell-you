part of 'ledger_store.dart';

Future<BackupRestoreResult> _restoreLedgerBackup(
  Database db,
  DateTime Function() clock,
  LedgerBackupSnapshot snapshot,
  BackupRestoreMode mode,
) async {
  _checkEncodedBackupSize(snapshot);
  return db.transaction((txn) async {
    _checkRestoreDates(snapshot, LedgerDate.today(clock()));
    if (mode == BackupRestoreMode.emptyOnly &&
        _backupConflicts(await _localCounts(txn), snapshot).isNotEmpty) {
      throw LocalizedStateError((l10n) => l10n.restoreRequiresEmptyLedger);
    }
    final merge = mode == BackupRestoreMode.merge;
    if (mode == BackupRestoreMode.overwrite) {
      for (final table in [
        'service_periods',
        'payments',
        'servers',
        'server_groups',
        'providers',
        if (snapshot.extras.containsKey('snippets')) 'snippets',
      ]) {
        await txn.delete(table);
      }
      await txn.delete(
        'app_preferences',
        where: 'instr(key,?)=1 OR key=?',
        whereArgs: [_bookmarkPrefix, _demoGroupKey],
      );
      if (snapshot.extras.containsKey('app_preferences')) {
        for (final key in _portableViewKeys) {
          await txn.delete('app_preferences', where: 'key=?', whereArgs: [key]);
        }
      }
    }
    var inserted = 0, skipped = 0;
    Future<Set<Object?>> existing(String table, {String key = 'id'}) async =>
        merge
        ? (await txn.query(
            table,
            columns: [key],
          )).map((row) => row[key]).toSet()
        : {};
    // Merge each server's billing chain as a unit. Mixing periods from two
    // independent histories could silently change renewal/rollback semantics.
    final blocked = await existing('servers');
    final paymentIds = await existing('payments'),
        periodIds = await existing('service_periods');
    for (final row in snapshot.payments) {
      if (row['server_id'] != null && paymentIds.contains(row['id'])) {
        blocked.add(row['server_id']);
      }
    }
    for (final row in snapshot.servicePeriods) {
      if (periodIds.contains(row['id'])) blocked.add(row['server_id']);
    }
    final providerPlan = await _restoreParents(
      txn,
      'providers',
      snapshot.providers,
      merge,
    );
    final groupPlan = await _restoreParents(
      txn,
      'server_groups',
      snapshot.groups,
      merge,
    );
    final providers = providerPlan.mapped, groups = groupPlan.mapped;
    inserted += providerPlan.inserted + groupPlan.inserted;
    skipped += providerPlan.skipped + groupPlan.skipped;
    final batch = txn.batch();
    final rules = {
      for (final row
          in snapshot.extras['reminder_rules'] ??
              const <Map<String, Object?>>[])
        row['server_id']: row,
    };
    for (final row in snapshot.servers) {
      if (blocked.contains(row['id']) ||
          (row['group_id'] != null && !groups.containsKey(row['group_id'])) ||
          (row['provider_id'] != null &&
              !providers.containsKey(row['provider_id']))) {
        blocked.add(row['id']);
        skipped++;
        continue;
      }
      batch.insert('servers', {
        'notes': '',
        ...row,
        'group_id': groups[row['group_id']],
        'provider_id': providers[row['provider_id']],
      });
      inserted++;
      // The trigger allocates a fresh device-local notification ID.
      final rule = rules[row['id']];
      batch.update(
        'reminder_rules',
        rule ?? {'enabled': 0},
        where: 'server_id=?',
        whereArgs: [row['id']],
      );
    }
    for (final row in snapshot.payments) {
      if (blocked.contains(row['server_id']) ||
          paymentIds.contains(row['id'])) {
        skipped++;
        continue;
      }
      batch.insert('payments', {
        'note': '',
        ...row,
        'request_fingerprint': _backupPaymentFingerprint(row),
      });
      inserted++;
    }
    for (final row in snapshot.servicePeriods) {
      if (blocked.contains(row['server_id'])) {
        skipped++;
        continue;
      }
      batch.insert('service_periods', row);
      inserted++;
    }
    for (final entry in snapshot.extras.entries) {
      final table = entry.key;
      final key = _extraColumns[table]!.first;
      final ids = await existing(table, key: key);
      for (final row in entry.value) {
        final pref = row['key'] as String?;
        if (ids.contains(row[key]) ||
            blocked.contains(row['server_id']) ||
            (pref != null &&
                pref.startsWith(_bookmarkPrefix) &&
                blocked.contains(pref.substring(_bookmarkPrefix.length)))) {
          skipped++;
          continue;
        }
        if (table != 'reminder_rules') {
          batch.insert(
            table,
            row,
            conflictAlgorithm: table == 'app_preferences'
                ? ConflictAlgorithm.replace
                : ConflictAlgorithm.abort,
          );
        }
        inserted++;
      }
    }
    await batch.commit(noResult: true);
    if (!merge && snapshot.appSettings != null) {
      if (await txn.update(
            'app_settings',
            snapshot.appSettings!,
            where: 'id=1',
          ) !=
          1) {
        throw const LedgerConflict();
      }
    }
    // Rates share one as-of date. Never mix independently dated rate sets.
    final replacedFx =
        !merge ||
        (await txn.query(
          'finance_settings',
          where: "id=1 AND display_currency='CNY' AND rate_date IS NULL AND NOT EXISTS (SELECT 1 FROM fx_rates)",
        )).isNotEmpty;
    if (replacedFx) {
      if (await txn.update('finance_settings', snapshot.fx, where: 'id=1') !=
          1) {
        throw LocalizedStateError((l10n) => l10n.restoreMissingRateSettings);
      }
      await txn.delete('fx_rates');
      for (final row in snapshot.fxRates) {
        await txn.insert('fx_rates', row);
      }
      // Sync metadata is device-local (excluded by _portablePreference).
      // Imported rates must not inherit the previous cache's public origin.
      await txn.delete(
        'app_preferences',
        where: 'key IN (?, ?, ?)',
        whereArgs: ['fx_rate_origin', 'fx_last_synced_at', 'fx_source_host'],
      );
    }
    return BackupRestoreResult(inserted, skipped, replacedFx: replacedFx);
  });
}

// Resolve parent identity before inserting children. A duplicate name reuses
// the local row without renaming it or changing its catalog link.
Future<({Map<String, String> mapped, int inserted, int skipped})>
_restoreParents(
  Transaction txn,
  String table,
  List<Map<String, Object?>> rows,
  bool merge,
) async {
  var inserted = 0, skipped = 0;
  final mapped = <String, String>{};
  final localCatalogById = <String, String?>{};
  final names = <String, ({String id, String? catalog})>{};
  final catalogs = <String, String>{};
  if (merge && rows.isNotEmpty) {
    for (final local in await txn.query(
      table,
      columns: ['id', 'name', if (table == 'providers') 'catalog_id'],
    )) {
      final id = local['id'] as String;
      mapped[id] = id;
      final catalog = local['catalog_id'] as String?;
      localCatalogById[id] = catalog;
      names[_foldBackupName(local['name'] as String)] = (
        id: id,
        catalog: catalog,
      );
      if (catalog != null && catalog.isNotEmpty) catalogs[catalog] = id;
    }
  }
  for (final row in rows) {
    final id = row['id'] as String;
    final catalog = row['catalog_id'] as String?;
    final hasCatalog = catalog != null && catalog.isNotEmpty;
    if (mapped.containsKey(id)) {
      final localCatalog = localCatalogById[id];
      final localHasCatalog = localCatalog != null && localCatalog.isNotEmpty;
      if (hasCatalog && localHasCatalog && localCatalog != catalog) {
        // Same local ID diverged to different catalog identities: refuse
        // automatic attachment so dependent servers are blocked safely.
        mapped.remove(id);
      }
      skipped++;
    } else if (hasCatalog && catalogs[catalog] != null) {
      final localId = catalogs[catalog]!;
      mapped[id] = localId;
      skipped++;
    } else if (names[_foldBackupName(row['name'] as String)]
        case final sameName?) {
      // No matching catalog above: two different directory identities
      // must not be joined by label. Unmapped parents block their chain.
      if (!hasCatalog ||
          sameName.catalog == null ||
          sameName.catalog!.isEmpty) {
        mapped[id] = sameName.id;
      }
      skipped++;
    } else {
      await txn.insert(table, row);
      mapped[id] = id;
      inserted++;
    }
  }
  return (mapped: mapped, inserted: inserted, skipped: skipped);
}

String _backupPaymentFingerprint(Map<String, Object?> row) => jsonEncode(
  row['server_id'] == null
      ? [
          'account',
          row['account_label'],
          row['currency'],
          row['amount_minor'],
          row['paid_date'],
          row['from_date'],
          row['until_date'],
          row['note'] ?? '',
        ]
      : [
          'server',
          row['server_id'],
          row['currency'],
          row['amount_minor'],
          row['paid_date'],
          row['cycle_count'],
          row['until_date'],
          row['note'] ?? '',
        ],
);
