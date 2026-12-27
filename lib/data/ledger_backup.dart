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
  static const maxBytes = 10 * 1024 * 1024;
  static const maxRows = 20000;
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
      if (!(row['key'] as String).startsWith(_bookmarkPrefix)) continue;
      // _validateExtra requires a list of non-empty paths before publication.
      total += (jsonDecode(row['value'] as String) as List).length;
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
    return _validateBackup(decoded);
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
    final snapshot = _validateBackup(data);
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
  }) => _restoreLedgerBackup(_db, clock, snapshot, mode);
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
