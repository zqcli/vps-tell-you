part of 'ledger_store.dart';

/// Whitelisted plaintext interchange, normalized to v3 on read. Never reads
/// credentials or the SecretStore. Additional personal data is opt-in.
final class LedgerBackupSnapshot {
  LedgerBackupSnapshot._({
    required this.exportedAt,
    required this.providers,
    required this.groups,
    required this.servers,
    required this.payments,
    required this.servicePeriods,
    required this.fx,
    required this.fxRates,
    required this.extras,
    required this.includeNotes,
    required this.appSettings,
  });

  static const format = 'vps-tell-you-ledger';
  static const version = 3;
  static const _supportedVersions = [1, 2, 3];
  static const maxBytes = 10 * 1024 * 1024;
  static const maxRows = 20000;
  static List<String> exclusionsFor(AppLocalizations l10n) => [
    l10n.backupExcludedSecrets,
    l10n.backupExcludedConnections,
    l10n.backupExcludedNotes,
    l10n.backupExcludedPreferences,
  ];
  final String exportedAt;
  final List<Map<String, Object?>> providers,
      groups,
      servers,
      payments,
      servicePeriods;
  final Map<String, Object?> fx;
  final List<Map<String, Object?>> fxRates;
  final Map<String, List<Map<String, Object?>>> extras;
  final bool includeNotes;
  final Map<String, Object?>? appSettings;

  Map<String, int> get counts => Map.unmodifiable({
    'providers': providers.length,
    'groups': groups.length,
    'servers': servers.length,
    'payments': payments.length,
    'service_periods': servicePeriods.length,
    for (final entry in extras.entries) entry.key: entry.value.length,
  });

  /// Total non-empty SFTP bookmark paths carried in `app_preferences`.
  int get sftpBookmarkCount {
    var total = 0;
    for (final row
        in extras['app_preferences'] ?? const <Map<String, Object?>>[]) {
      final key = row['key'] as String?;
      final raw = row['value'] as String?;
      if (key == null || !key.startsWith(_bookmarkPrefix) || raw == null) {
        continue;
      }
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          total += decoded.whereType<String>().where((p) => p.isNotEmpty).length;
        }
      } catch (_) {}
    }
    return total;
  }

  String encode() => _encoded;

  late final String _encoded = jsonEncode({
    'format': format,
    'version': version,
    'exported_at': exportedAt,
    'providers': providers,
    'groups': groups,
    'servers': servers,
    'payments': payments,
    'service_periods': servicePeriods,
    'fx': fx,
    'fx_rates': fxRates,
    if (includeNotes) 'include_notes': true,
    'app_settings': ?appSettings,
    ...extras,
  });

  factory LedgerBackupSnapshot.decode(String source) {
    if (source.length > maxBytes || utf8.encode(source).length > maxBytes) {
      throw LocalizedFormatException((l10n) => l10n.backupTooLarge);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(source);
    } catch (_) {
      throw LocalizedFormatException((l10n) => l10n.backupInvalidJson);
    }
    return LedgerBackupSnapshot._validated(decoded);
  }

  factory LedgerBackupSnapshot._validated(Object? decoded) {
    final declared = decoded is Map ? decoded['version'] : null;
    if (decoded is Map &&
        (decoded['format'] != format ||
            declared is! int ||
            !_supportedVersions.contains(declared))) {
      throw LocalizedFormatException((l10n) => l10n.backupUnsupportedFormat);
    }
    final v1 = declared == 1;
    final v3 = declared == 3;
    final currencies = v3 ? Money.currencies : const ['USD', 'CNY', 'EUR'];
    final root = _backupObject(
      decoded,
      [
        'format',
        'version',
        'exported_at',
        if (!v1) 'providers',
        'groups',
        'servers',
        'payments',
        'service_periods',
        'fx',
        if (v3) ...[
          'fx_rates',
          'include_notes',
          'app_settings',
          ..._extraColumns.keys,
        ],
      ],
      optional: ['include_notes', 'app_settings', ..._extraColumns.keys],
    );
    final notes = root['include_notes'] == true;
    if (root.containsKey('include_notes') && root['include_notes'] is! bool) {
      _invalidBackup();
    }
    _backupInstant(root, 'exported_at');
    List<Map<String, Object?>> rows(
      String key,
      List<String> columns, {
      String identity = 'id',
    }) {
      final value = root.containsKey(key) ? root[key] : const [];
      if (value is! List || value.length > maxRows) {
        throw LocalizedFormatException((l10n) => l10n.backupInvalidCollections);
      }
      final ids = <String>{};
      return List.unmodifiable(
        value.map((item) {
          final row = _backupObject(
            item,
            columns,
            optional: key == 'servers'
                ? const [
                    'resources_json',
                    'panel_url',
                    ..._backupRetiredServerColumns,
                  ]
                : const [],
          );
          _backupText(
            row,
            identity,
            max: identity == 'key' ? 256 : 160,
            nonempty: true,
          );
          if (!ids.add(row[identity] as String)) {
            throw LocalizedFormatException((l10n) => l10n.backupDuplicateIds);
          }
          return Map<String, Object?>.unmodifiable(row);
        }),
      );
    }

    final providers = rows('providers', _backupProviderColumns);
    final groups = rows('groups', _backupGroupColumns);
    // Version 1 rows have no provider key; it becomes an explicit null so
    // everything downstream uses the current format. Retired
    // package fields are dropped without being looked at.
    final servers = List<Map<String, Object?>>.unmodifiable([
      for (final row in rows(
        'servers',
        v1
            ? _backupServerColumns
            : v3
            ? [..._backupServerColumnsV3, if (notes) 'notes']
            : [..._backupServerColumnsV2, ..._backupRetiredServerColumns],
      ))
        Map<String, Object?>.unmodifiable(
          {
            'provider_id': null,
            'tags_json': '[]',
            ...row,
          }..removeWhere((key, _) => _backupRetiredServerColumns.contains(key)),
        ),
    ]);
    final payments = rows('payments', [
      ..._backupPaymentColumns,
      if (notes) 'note',
    ]);
    final periods = rows('service_periods', _backupPeriodColumns);
    final fx = _backupObject(root['fx'], _backupFxColumns);
    final providerNames = <String>{}, catalogIds = <String>{};
    final providerIds = <String>{};
    for (final row in providers) {
      _backupText(row, 'name', max: 80, nonempty: true);
      _backupText(row, 'catalog_id', max: 40, nullable: true, nonempty: true);
      _backupInstant(row, 'created_at');
      final name = row['name'] as String;
      final catalogId = row['catalog_id'] as String?;
      if (name != name.trim() ||
          !providerNames.add(_foldBackupName(name)) ||
          (catalogId != null &&
              (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(catalogId) ||
                  !catalogIds.add(catalogId)))) {
        throw LocalizedFormatException((l10n) => l10n.backupInvalidFields);
      }
      providerIds.add(row['id'] as String);
    }
    final names = <String>{};
    for (final row in groups) {
      _backupText(row, 'name', max: 40, nonempty: true);
      _backupInt(row, 'position', max: 1000000);
      final name = row['name'] as String;
      if (name == legacyReservedGroupName ||
          name != name.trim() ||
          !names.add(_foldBackupName(name))) {
        throw LocalizedFormatException((l10n) => l10n.backupGroupNameConflict);
      }
    }
    final groupIds = groups.map((r) => r['id']).toSet();
    final byServer = <String, ServerRecord>{};
    for (final row in servers) {
      _backupText(row, 'name', max: 80, nonempty: true);
      _backupText(row, 'vendor', max: 80, nonempty: true);
      _backupText(row, 'host', max: 253);
      for (final key in ['region', 'purpose', 'os', 'spec']) {
        // The existing editor/store does not cap these descriptive fields.
        // Preserve them losslessly; the whole-file byte cap remains enforced.
        _backupText(row, key, max: maxBytes);
      }
      _backupText(row, 'group_id', max: 160, nullable: true, nonempty: true);
      _backupEnum(row, 'billing', const ['unknown', 'prepaid', 'metered']);
      _backupEnum(row, 'currency', currencies);
      _backupInt(row, 'amount_minor', max: Money.maxMinor, nullable: true);
      _backupInt(row, 'cycle_months', min: 1, max: 36);
      _backupInt(row, 'revision');
      _backupInt(row, 'favorite', max: 1);
      _backupInt(row, 'is_demo', max: 1);
      for (final key in ['start_date', 'due_date', 'renewal_anchor_date']) {
        _backupDate(row, key, nullable: true);
      }
      _backupInstant(row, 'created_at');
      _backupInstant(row, 'updated_at');
      _backupInstant(row, 'archived_at', nullable: true);
      if (row['group_id'] != null && !groupIds.contains(row['group_id'])) {
        throw LocalizedFormatException((l10n) => l10n.backupMissingGroup);
      }
      _backupText(row, 'resources_json', max: 4096, nullable: true);
      _backupText(row, 'provider_id', max: 160, nullable: true, nonempty: true);
      if (row['provider_id'] != null &&
          !providerIds.contains(row['provider_id'])) {
        throw LocalizedFormatException((l10n) => l10n.backupInvalidServer);
      }
      // Strict decoding also prevents private/unknown fields from hitchhiking
      // inside an otherwise whitelisted local resources blob.
      if (row.containsKey('panel_url')) _backupText(row, 'panel_url', max: 500);
      _backupText(row, 'tags_json', max: maxBytes);
      if (notes) _backupText(row, 'notes', max: 4000);
      final tags = jsonDecode(row['tags_json'] as String);
      if (tags is! List ||
          tags.any((tag) => tag is! String || tag.contains('\x00'))) {
        _invalidBackup();
      }
      final server = ServerRecord.fromMap({'notes': '', ...row});
      if (server.validate() != null) {
        throw LocalizedFormatException((l10n) => l10n.backupInvalidServer);
      }
      if (server.billing == BillingKind.prepaid && server.dueDate != null) {
        try {
          renewalDate(server, 0);
        } catch (_) {
          throw LocalizedFormatException((l10n) => l10n.backupAnchorMismatch);
        }
      }
      byServer[server.id] = server;
    }

    final byPayment = <String, Map<String, Object?>>{};
    final activeUntil = <String>{};
    for (final row in payments) {
      if (notes) _backupText(row, 'note', max: 4000);
      _backupText(row, 'id', max: 128, nonempty: true);
      _backupText(row, 'server_id', max: 160, nullable: true, nonempty: true);
      _backupText(row, 'target_name', max: 80, nonempty: true);
      _backupText(
        row,
        'account_label',
        max: 80,
        nullable: true,
        nonempty: true,
      );
      _backupEnum(row, 'currency', currencies);
      _backupInt(row, 'amount_minor', max: Money.maxMinor);
      _backupInt(row, 'cycle_count', max: 3);
      _backupInt(row, 'applied_server_revision', min: 1, nullable: true);
      _backupDate(row, 'paid_date');
      for (final key in ['from_date', 'until_date', 'previous_due']) {
        _backupDate(row, key, nullable: true);
      }
      _backupInstant(row, 'created_at');
      _backupInstant(row, 'voided_at', nullable: true);
      final from = row['from_date'] as String?,
          until = row['until_date'] as String?;
      if ((from == null) != (until == null) ||
          (from != null && from.compareTo(until!) >= 0)) {
        throw LocalizedFormatException(
          (l10n) => l10n.backupInvalidPaymentPeriod,
        );
      }
      if (row['server_id'] == null) {
        if (row['account_label'] == null ||
            row['account_label'] != row['target_name'] ||
            row['account_label'] != (row['account_label'] as String).trim() ||
            row['cycle_count'] != 0 ||
            row['previous_due'] != null ||
            row['applied_server_revision'] != null) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupAccountBillMismatch,
          );
        }
      } else {
        final server = byServer[row['server_id']];
        if (server == null ||
            row['account_label'] != null ||
            from == null ||
            row['previous_due'] != from ||
            row['cycle_count'] == 0 ||
            row['applied_server_revision'] == null ||
            (row['applied_server_revision'] as int) > server.revision) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupInvalidServerPayment,
          );
        }
        if (row['voided_at'] == null &&
            (server.billing != BillingKind.prepaid ||
                server.dueDate == null ||
                until!.compareTo(server.dueDate.toString()) > 0 ||
                !activeUntil.add(jsonEncode([server.id, until])))) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupPaymentDateConflict,
          );
        }
      }
      byPayment[row['id'] as String] = row;
    }

    final periodsByServer = <String, List<Map<String, Object?>>>{};
    final periodsByPayment = <String, List<Map<String, Object?>>>{};
    final initialServers = <String>{};
    for (final row in periods) {
      _backupText(row, 'server_id', max: 160, nonempty: true);
      _backupText(row, 'payment_id', max: 128, nonempty: true, nullable: true);
      _backupDate(row, 'start_date');
      _backupDate(row, 'end_date');
      _backupInt(row, 'inferred', max: 1);
      final server = byServer[row['server_id']];
      if (server == null ||
          server.billing != BillingKind.prepaid ||
          server.dueDate == null ||
          (row['start_date'] as String).compareTo(row['end_date'] as String) >=
              0 ||
          (row['end_date'] as String).compareTo(server.dueDate.toString()) >
              0) {
        throw LocalizedFormatException(
          (l10n) => l10n.backupServiceDateMismatch,
        );
      }
      (periodsByServer[server.id] ??= []).add(row);
      final paymentId = row['payment_id'];
      if (paymentId == null) {
        if (!initialServers.add(server.id)) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupDuplicateInitialPeriod,
          );
        }
      } else {
        // A deleted payment keeps its periods when the user chose to delete
        // only the record (store.deletePayment without rollback), so the
        // owning payment may be voided.
        final payment = byPayment[paymentId];
        if (payment == null ||
            payment['server_id'] != server.id ||
            row['inferred'] != 0) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupInvalidPeriodPayment,
          );
        }
        (periodsByPayment[paymentId as String] ??= []).add(row);
      }
    }
    for (final list in periodsByServer.values) {
      list.sort(
        (a, b) =>
            (a['start_date'] as String).compareTo(b['start_date'] as String),
      );
      for (var i = 1; i < list.length; i++) {
        if ((list[i - 1]['end_date'] as String).compareTo(
              list[i]['start_date'] as String,
            ) >
            0) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupOverlappingPeriods,
          );
        }
      }
    }
    for (final payment in payments) {
      if (payment['server_id'] == null || payment['voided_at'] != null) {
        continue;
      }
      final list = periodsByPayment[payment['id']] ?? [];
      list.sort(
        (a, b) =>
            (a['start_date'] as String).compareTo(b['start_date'] as String),
      );
      if (list.length != payment['cycle_count'] ||
          list.first['start_date'] != payment['from_date'] ||
          list.last['end_date'] != payment['until_date']) {
        throw LocalizedFormatException(
          (l10n) => l10n.backupIncompletePaymentPeriod,
        );
      }
      final server = byServer[payment['server_id']]!;
      final anchor = server.renewalAnchorDate ?? server.dueDate!;
      for (var i = 0; i < list.length; i++) {
        final start = LedgerDate.tryParse(list[i]['start_date'] as String)!;
        final months =
            (start.year - anchor.year) * 12 + start.month - anchor.month;
        if ((i > 0 && list[i - 1]['end_date'] != list[i]['start_date']) ||
            months < 0 ||
            months % server.cycleMonths != 0 ||
            anchor.addMonths(months) != start ||
            anchor.addMonths(months + server.cycleMonths).toString() !=
                list[i]['end_date']) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupPaymentCycleMismatch,
          );
        }
      }
    }
    // Initial periods and every active renewal form the same contiguous chain
    // that the ordinary transaction writer would produce. A truncated backup
    // must not silently discard an initial period or introduce unearned gaps.
    for (final server in byServer.values) {
      if (server.billing != BillingKind.prepaid || server.dueDate == null) {
        continue;
      }
      final chain = periodsByServer[server.id] ?? [];
      final paid = chain.where((r) => r['payment_id'] != null).toList();
      final firstDue = paid.isEmpty
          ? server.dueDate!
          : LedgerDate.tryParse(paid.first['start_date'] as String)!;
      final knownStart = server.startDate;
      final hasStart = knownStart != null && knownStart.compareTo(firstDue) < 0;
      final start = hasStart
          ? knownStart
          : firstDue.addMonths(-server.cycleMonths);
      final initial = chain.where((r) => r['payment_id'] == null).toList();
      if (start.isValid && start.compareTo(firstDue) < 0) {
        if (initial.length != 1 ||
            initial.single['start_date'] != start.toString() ||
            initial.single['end_date'] != firstDue.toString() ||
            initial.single['inferred'] != (hasStart ? 0 : 1)) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupInitialPeriodMismatch,
          );
        }
      } else if (initial.isNotEmpty) {
        throw LocalizedFormatException(
          (l10n) => l10n.backupInitialPeriodOutOfRange,
        );
      }
      for (var i = 1; i < chain.length; i++) {
        if (chain[i - 1]['end_date'] != chain[i]['start_date']) {
          throw LocalizedFormatException(
            (l10n) => l10n.backupPeriodsNotContinuous,
          );
        }
      }
      if (chain.isNotEmpty &&
          chain.last['end_date'] != server.dueDate.toString()) {
        throw LocalizedFormatException(
          (l10n) => l10n.backupPeriodsDoNotCoverDue,
        );
      }
    }
    _backupEnum(fx, 'display_currency', currencies);
    for (final key in ['usd_to_cny', 'eur_to_cny']) {
      _backupText(fx, key, max: 18, nullable: true);
    }
    _backupDate(fx, 'rate_date', nullable: true);
    final legacy = FxSettings.fromMap(fx);
    final fxRates = v3
        ? rows('fx_rates', const [
            'currency',
            'rate_to_cny',
          ], identity: 'currency')
        : List<Map<String, Object?>>.unmodifiable([
            for (final entry in legacy.ratesToCny.entries)
              Map<String, Object?>.unmodifiable({
                'currency': entry.key,
                'rate_to_cny': entry.value,
              }),
          ]);
    final rates = <String, String>{};
    for (final rate in fxRates) {
      _backupText(rate, 'rate_to_cny', max: 18, nonempty: true);
      rates[rate['currency'] as String] = rate['rate_to_cny'] as String;
    }
    if (rates['USD'] != legacy.usdToCny ||
        rates['EUR'] != legacy.eurToCny ||
        FxSettings.fromMap(fx, ratesToCny: rates).validate() != null) {
      throw LocalizedFormatException((l10n) => l10n.backupInvalidRates);
    }
    final extras = <String, List<Map<String, Object?>>>{};
    for (final entry in _extraColumns.entries) {
      if (!root.containsKey(entry.key)) continue;
      final values = rows(entry.key, entry.value, identity: entry.value.first);
      for (final row in values) {
        _validateExtra(entry.key, row, byServer);
      }
      extras[entry.key] = values;
    }
    Map<String, Object?>? settings;
    if (root.containsKey('app_settings')) {
      settings = _backupObject(root['app_settings'], _settingsColumns);
      _backupEnum(settings, 'theme_mode', const ['system', 'light', 'dark']);
      _backupEnum(settings, 'language', const ['en', 'zh', 'system']);
      _backupInt(settings, 'provider_directory_auto', max: 1);
    }
    return LedgerBackupSnapshot._(
      appSettings: settings == null ? null : Map.unmodifiable(settings),
      extras: Map.unmodifiable(extras),
      includeNotes: notes,
      fxRates: fxRates,
      exportedAt: root['exported_at'] as String,
      providers: providers,
      groups: groups,
      servers: servers,
      payments: payments,
      servicePeriods: periods,
      fx: Map.unmodifiable(fx),
    );
  }
}

// SQLite's built-in NOCASE folds ASCII, not arbitrary Unicode.
String _foldBackupName(String name) =>
    name.replaceAllMapped(RegExp('[A-Z]'), (m) => m[0]!.toLowerCase());

class LedgerRestorePreview {
  LedgerRestorePreview(
    this.snapshot,
    Iterable<LocalizedText> conflicts, {
    Map<String, int> localCounts = const {},
  }) : localCounts = Map.unmodifiable(localCounts),
       _conflicts = List.unmodifiable(conflicts);
  final Map<String, int> localCounts;
  final LedgerBackupSnapshot snapshot;
  final List<LocalizedText> _conflicts;
  List<String> conflictsFor(AppLocalizations l10n) => [
    for (final conflict in _conflicts) conflict.messageFor(l10n),
  ];
  Map<String, int> get counts => snapshot.counts;
  bool get canRestore => _conflicts.isEmpty;
}

extension LedgerBackupStore on LedgerStore {
  Future<LedgerBackupSnapshot> exportLedgerBackup({
    bool includeNotes = false,
    bool includeSnippets = false,
    bool includeSshConfigs = false,
    bool includeReminderRules = false,
    bool includePreferences = false,
  }) async {
    final data = await _db.transaction((txn) async {
      Future<List<Map<String, Object?>>> rows(
        String table,
        List<String> columns,
      ) async => (await txn.query(
        table,
        columns: columns,
        orderBy: columns.first,
      )).map((r) => Map<String, Object?>.from(r)).toList();
      final serverRows = await rows('servers', [
        for (final column in _backupServerColumnsV3)
          if (includeSshConfigs || column != 'panel_url') column,
        if (includeNotes) 'notes',
      ]);
      // Keep the v1 nonempty-label contract without changing the local ledger.
      for (final server in serverRows) {
        if ((server['vendor'] as String).trim().isEmpty) {
          server['vendor'] = legacyUnknownVendor;
        }
      }
      return {
        'format': LedgerBackupSnapshot.format,
        'version': LedgerBackupSnapshot.version,
        'exported_at': clock().toUtc().toIso8601String(),
        'providers': await rows('providers', _backupProviderColumns),
        'groups': await rows('server_groups', _backupGroupColumns),
        'servers': serverRows,
        'payments': await rows('payments', [
          ..._backupPaymentColumns,
          if (includeNotes) 'note',
        ]),
        if (includeNotes) 'include_notes': true,
        'fx_rates': await rows('fx_rates', ['currency', 'rate_to_cny']),
        if (includePreferences)
          'app_settings': (await txn.query(
            'app_settings',
            columns: _settingsColumns,
            where: 'id=1',
          )).single,
        if (includePreferences)
          'app_preferences': (await rows(
            'app_preferences',
            _extraColumns['app_preferences']!,
          )).where((row) => _portablePreference(row['key'] as String)).toList(),
        for (final key in [
          if (includeSnippets) 'snippets',
          if (includeSshConfigs) 'ssh_configurations',
          if (includeReminderRules) 'reminder_rules',
        ])
          key: await rows(key, _extraColumns[key]!),
        'service_periods': await rows('service_periods', _backupPeriodColumns),
        'fx': (await txn.query(
          'finance_settings',
          columns: _backupFxColumns,
          where: 'id = 1',
        )).single,
      };
    });
    final snapshot = LedgerBackupSnapshot._validated(data);
    _checkEncodedBackupSize(snapshot);
    return snapshot;
  }

  Future<LedgerRestorePreview> previewLedgerRestore(
    LedgerBackupSnapshot snapshot, {
    BackupRestoreMode mode = BackupRestoreMode.emptyOnly,
  }) async {
    _checkRestoreDates(snapshot, LedgerDate.today(clock()));
    final localCounts = await _db.transaction((txn) async {
      final counts = await _localCounts(txn);
      // One preference holds a JSON array of paths per server. Decode it
      // here just as the controller does, without requiring SQLite JSON1.
      var bookmarks = 0;
      for (final row in await txn.query(
        'app_preferences',
        columns: ['value'],
        where: 'instr(key,?)=1',
        whereArgs: [_bookmarkPrefix],
      )) {
        final paths = (jsonDecode(row['value'] as String) as List)
            .cast<String>();
        bookmarks += paths.where((path) => path.isNotEmpty).length;
      }
      return {...counts, 'sftp_bookmarks': bookmarks};
    });
    return LedgerRestorePreview(
      snapshot,
      mode == BackupRestoreMode.emptyOnly
          ? _backupConflicts(localCounts, snapshot)
          : const [],
      localCounts: localCounts,
    );
  }

  Future<BackupRestoreResult> restoreLedgerBackup(
    LedgerBackupSnapshot snapshot, {
    BackupRestoreMode mode = BackupRestoreMode.emptyOnly,
  }) async {
    _checkEncodedBackupSize(snapshot);
    return _db.transaction((txn) async {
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
            await txn.delete(
              'app_preferences',
              where: 'key=?',
              whereArgs: [key],
            );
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
      // Resolve parent identity before inserting children. A duplicate name
      // reuses the local row without renaming it or changing its catalog link.
      Future<Map<String, String>> parents(
        String table,
        List<Map<String, Object?>> rows,
      ) async {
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
            final localHasCatalog =
                localCatalog != null && localCatalog.isNotEmpty;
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
        return mapped;
      }

      final providers = await parents('providers', snapshot.providers);
      final groups = await parents('server_groups', snapshot.groups);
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
            where:
                "id=1 AND display_currency='CNY' AND rate_date IS NULL AND NOT EXISTS (SELECT 1 FROM fx_rates)",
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
}

enum BackupRestoreMode { emptyOnly, overwrite, merge }

class BackupRestoreResult {
  const BackupRestoreResult(
    this.inserted,
    this.skipped, {
    this.replacedFx = false,
  });
  final int inserted, skipped;
  final bool replacedFx;
}

const _settingsColumns = ['theme_mode', 'language', 'provider_directory_auto'];
// Only explicitly portable preferences cross devices. Future device-local
// settings and credential references must never be exported implicitly.
const _portableViewKeys = {
  _templateKey,
  'server_list_grouped',
  'server_list_sort',
  'server_agenda_sort',
  'terminal_scheme',
  'terminal_smart_highlight',
  'terminal_font_size',
};
bool _portablePreference(String key) =>
    _portableViewKeys.contains(key) || key.startsWith(_bookmarkPrefix);
const _extraColumns = {
  'snippets': ['id', 'name', 'content', 'revision'],
  'ssh_configurations': ['server_id', 'host', 'port', 'username'],
  'reminder_rules': [
    'server_id',
    'enabled',
    'lead_days',
    'minute_of_day',
    'usage_plan',
    'revision',
  ],
  'app_preferences': ['key', 'value'],
};
Never _invalidBackup() =>
    throw LocalizedFormatException((l10n) => l10n.backupInvalidFields);
void _validateExtra(
  String table,
  Map<String, Object?> row,
  Map<String, ServerRecord> servers,
) {
  if (row.containsKey('server_id') && !servers.containsKey(row['server_id'])) {
    _invalidBackup();
  }
  switch (table) {
    case 'snippets':
      _backupText(
        row,
        'name',
        max: CommandSnippet.maxNameLength,
        nonempty: true,
      );
      _backupText(
        row,
        'content',
        max: CommandSnippet.maxContentLength,
        nonempty: true,
      );
      _backupInt(row, 'revision');
      if (CommandSnippet.fromMap(row).validate() != null) _invalidBackup();
    case 'ssh_configurations':
      _backupText(row, 'host', max: 253, nonempty: true);
      _backupInt(row, 'port', min: 1, max: 65535);
      _backupText(row, 'username', max: 128, nonempty: true);
      if (!ServerRecord.validHost(row['host'] as String) ||
          RegExp(r'[\x00-\x20\x7f]').hasMatch(row['username'] as String)) {
        _invalidBackup();
      }
    case 'reminder_rules':
      _backupInt(row, 'enabled', max: 1);
      _backupInt(row, 'minute_of_day', max: 1439);
      _backupInt(row, 'revision');
      _backupEnum(
        row,
        'usage_plan',
        UsagePlan.values.map((v) => v.name).toList(),
      );
      _backupText(row, 'lead_days', max: 128);
      final days = jsonDecode(row['lead_days'] as String);
      if (days is! List ||
          days.any(
            (day) => day is! int || !ReminderRule.allowedLeadDays.contains(day),
          )) {
        _invalidBackup();
      }
    case 'app_preferences':
      _backupText(row, 'value', max: LedgerBackupSnapshot.maxBytes);
      final key = row['key'] as String, value = row['value'] as String;
      if (!_portablePreference(key)) _invalidBackup();
      if (key == _templateKey) {
        try {
          _template(value);
        } catch (_) {
          _invalidBackup();
        }
      } else if (key.startsWith(_bookmarkPrefix)) {
        final paths = jsonDecode(value);
        if (!servers.containsKey(key.substring(_bookmarkPrefix.length)) ||
            paths is! List ||
            paths.any(
              (path) =>
                  path is! String || path.isEmpty || path.contains('\x00'),
            )) {
          _invalidBackup();
        }
      } else if (key == 'terminal_font_size') {
        final size = double.tryParse(value);
        if (size == null || !size.isFinite || size < 11 || size > 20) {
          _invalidBackup();
        }
      }
  }
}

void _checkEncodedBackupSize(LedgerBackupSnapshot snapshot) {
  if (utf8.encode(snapshot.encode()).length > LedgerBackupSnapshot.maxBytes) {
    throw LocalizedFormatException((l10n) => l10n.backupTooLarge);
  }
}

// Decoding is independent of device time. Check the destination's local date
// at preview and again before any write, just like recordPayment/saveFx.
void _checkRestoreDates(LedgerBackupSnapshot snapshot, LedgerDate today) {
  // Validated yyyy-MM-dd strings sort chronologically.
  final limit = today.toString();
  if (snapshot.payments.any(
    (p) => (p['paid_date'] as String).compareTo(limit) > 0,
  )) {
    throw LocalizedFormatException((l10n) => l10n.futurePaymentDate);
  }
  final date = snapshot.fx['rate_date'] as String?;
  if (date != null && date.compareTo(limit) > 0) {
    throw LocalizedFormatException((l10n) => l10n.futureRateDate);
  }
}

// One SQL statement gives the preview a single consistent read snapshot.
Future<Map<String, int>> _localCounts(DatabaseExecutor db) async {
  const tables = [
    'providers',
    'server_groups',
    'servers',
    'payments',
    'service_periods',
    'snippets',
    'ssh_configurations',
    'reminder_rules',
    'app_preferences',
  ];
  final fields = tables
      .map((table) => '(SELECT COUNT(*) FROM $table) AS $table')
      .join(',');
  final row = (await db.rawQuery('SELECT $fields')).single;
  return row.cast<String, int>();
}

List<LocalizedText> _backupConflicts(
  Map<String, int> counts,
  LedgerBackupSnapshot snapshot,
) {
  final conflicts = <LocalizedText>[];
  for (final entry in {
    if (snapshot.extras['snippets']?.isNotEmpty == true)
      'snippets': (AppLocalizations l10n) => l10n.commandSnippets,
    if (snapshot.providers.isNotEmpty)
      'providers': (AppLocalizations l10n) => l10n.r6CatBackupProviders,
    'server_groups': (AppLocalizations l10n) => l10n.backupGroups,
    'servers': (AppLocalizations l10n) => l10n.backupServersIncludingArchived,
    'payments': (AppLocalizations l10n) => l10n.backupPaymentsIncludingVoided,
    'service_periods': (AppLocalizations l10n) => l10n.backupServicePeriods,
  }.entries) {
    if (counts[entry.key]! > 0) {
      conflicts.add(
        LocalizedText((l10n) => l10n.restoreExistingRecords(entry.value(l10n))),
      );
    }
  }
  return conflicts;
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

const _backupProviderColumns = ['id', 'name', 'catalog_id', 'created_at'];
const _backupGroupColumns = ['id', 'name', 'position'];
const _backupServerColumns = [
  'id',
  'name',
  'vendor',
  'host',
  'region',
  'purpose',
  'os',
  'spec',
  'resources_json',
  'group_id',
  'favorite',
  'billing',
  'currency',
  'amount_minor',
  'cycle_months',
  'start_date',
  'due_date',
  'renewal_anchor_date',
  'archived_at',
  'created_at',
  'updated_at',
  'revision',
  'is_demo',
];
const _backupServerColumnsV2 = [..._backupServerColumns, 'provider_id'];

const _backupServerColumnsV3 = [
  ..._backupServerColumnsV2,
  'panel_url',
  'tags_json',
];

/// Written by app versions 6–8 into version 2 files; accepted and ignored.
const _backupRetiredServerColumns = ['package_id', 'package_snapshot'];
const _backupPaymentColumns = [
  'id',
  'server_id',
  'target_name',
  'account_label',
  'amount_minor',
  'currency',
  'paid_date',
  'from_date',
  'until_date',
  'cycle_count',
  'previous_due',
  'applied_server_revision',
  'created_at',
  'voided_at',
];
const _backupPeriodColumns = [
  'id',
  'server_id',
  'start_date',
  'end_date',
  'inferred',
  'payment_id',
];
const _backupFxColumns = [
  'display_currency',
  'usd_to_cny',
  'eur_to_cny',
  'rate_date',
];

Map<String, Object?> _backupObject(
  Object? value,
  List<String> keys, {
  List<String> optional = const [],
}) {
  if (value is! Map ||
      value.keys.any((k) => k is! String || !keys.contains(k)) ||
      !keys.where((key) => !optional.contains(key)).every(value.containsKey)) {
    throw LocalizedFormatException((l10n) => l10n.backupInvalidFields);
  }
  return Map<String, Object?>.from(value);
}

void _backupText(
  Map<String, Object?> row,
  String key, {
  required int max,
  bool nullable = false,
  bool nonempty = false,
}) {
  final value = row[key];
  if (value == null && nullable) {
    return;
  }
  if (value is! String ||
      value.length > max ||
      (nonempty && value.trim().isEmpty) ||
      value.contains('\u0000')) {
    throw LocalizedFormatException((l10n) => l10n.backupInvalidText);
  }
}

void _backupInt(
  Map<String, Object?> row,
  String key, {
  int min = 0,
  int max = 2147483647,
  bool nullable = false,
}) {
  final value = row[key];
  if (value == null && nullable) {
    return;
  }
  if (value is! int || value < min || value > max) {
    throw LocalizedFormatException((l10n) => l10n.backupNumberOutOfRange);
  }
}

void _backupEnum(Map<String, Object?> row, String key, List<String> values) {
  if (row[key] is! String || !values.contains(row[key])) {
    throw LocalizedFormatException((l10n) => l10n.backupInvalidEnum);
  }
}

void _backupDate(
  Map<String, Object?> row,
  String key, {
  bool nullable = false,
}) {
  final value = row[key];
  if (value == null && nullable) {
    return;
  }
  if (value is! String || LedgerDate.tryParse(value) == null) {
    throw LocalizedFormatException((l10n) => l10n.backupInvalidDate);
  }
}

void _backupInstant(
  Map<String, Object?> row,
  String key, {
  bool nullable = false,
}) {
  final value = row[key];
  if (value == null && nullable) {
    return;
  }
  if (value is! String ||
      value.length > 32 ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}(\d{3})?Z$')
          .hasMatch(value)) {
    throw LocalizedFormatException((l10n) => l10n.backupTimeRequiresUtc);
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.year < 1 || parsed.toIso8601String() != value) {
    throw LocalizedFormatException((l10n) => l10n.backupInvalidTime);
  }
}
