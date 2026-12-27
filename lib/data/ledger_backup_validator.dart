part of 'ledger_store.dart';

/// Accept legacy shapes only at this boundary. Every consumer receives the
/// same immutable, validated v3 snapshot, including exports from this device.
LedgerBackupSnapshot _validateBackup(Object? decoded) {
  const supportedVersions = [1, 2, 3];
  final declared = decoded is Map ? decoded['version'] : null;
  if (decoded is Map &&
      (decoded['format'] != LedgerBackupSnapshot.format ||
          declared is! int ||
          !supportedVersions.contains(declared))) {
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
    if (value is! List || value.length > LedgerBackupSnapshot.maxRows) {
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
        {'provider_id': null, 'tags_json': '[]', ...row}
          ..removeWhere((key, _) => _backupRetiredServerColumns.contains(key)),
      ),
  ]);
  final payments = rows('payments', [
    ..._backupPaymentColumns,
    if (notes) 'note',
  ]);
  final periods = rows('service_periods', _backupPeriodColumns);
  final fx = _backupObject(root['fx'], _backupFxColumns);
  final providerIds = _validateProviders(providers);
  _validateGroups(groups);
  final byServer = _validateServers(
    servers,
    groups,
    providerIds,
    currencies,
    notes,
  );
  final byPayment = _validatePayments(payments, byServer, currencies, notes);
  _validatePeriods(periods, byServer, byPayment);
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

Set<String> _validateProviders(List<Map<String, Object?>> providers) {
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
  return providerIds;
}

void _validateGroups(List<Map<String, Object?>> groups) {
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
}

Map<String, ServerRecord> _validateServers(
  List<Map<String, Object?>> servers,
  List<Map<String, Object?>> groups,
  Set<String> providerIds,
  List<String> currencies,
  bool notes,
) {
  final groupIds = groups.map((r) => r['id']).toSet();
  final byServer = <String, ServerRecord>{};
  for (final row in servers) {
    _backupText(row, 'name', max: 80, nonempty: true);
    _backupText(row, 'vendor', max: 80, nonempty: true);
    _backupText(row, 'host', max: 253);
    for (final key in ['region', 'purpose', 'os', 'spec']) {
      // The existing editor/store does not cap these descriptive fields.
      // Preserve them losslessly; the whole-file byte cap remains enforced.
      _backupText(row, key, max: LedgerBackupSnapshot.maxBytes);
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
    _backupText(row, 'tags_json', max: LedgerBackupSnapshot.maxBytes);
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

  return byServer;
}

Map<String, Map<String, Object?>> _validatePayments(
  List<Map<String, Object?>> payments,
  Map<String, ServerRecord> byServer,
  List<String> currencies,
  bool notes,
) {
  final byPayment = <String, Map<String, Object?>>{};
  final activeUntil = <String>{};
  for (final row in payments) {
    if (notes) _backupText(row, 'note', max: 4000);
    _backupText(row, 'id', max: 128, nonempty: true);
    _backupText(row, 'server_id', max: 160, nullable: true, nonempty: true);
    _backupText(row, 'target_name', max: 80, nonempty: true);
    _backupText(row, 'account_label', max: 80, nullable: true, nonempty: true);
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
      throw LocalizedFormatException((l10n) => l10n.backupInvalidPaymentPeriod);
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

  return byPayment;
}

void _validatePeriods(
  List<Map<String, Object?>> periods,
  Map<String, ServerRecord> byServer,
  Map<String, Map<String, Object?>> byPayment,
) {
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
        (row['end_date'] as String).compareTo(server.dueDate.toString()) > 0) {
      throw LocalizedFormatException((l10n) => l10n.backupServiceDateMismatch);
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
        throw LocalizedFormatException((l10n) => l10n.backupOverlappingPeriods);
      }
    }
  }
  for (final payment in byPayment.values) {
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
      throw LocalizedFormatException((l10n) => l10n.backupPeriodsDoNotCoverDue);
    }
  }
}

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
      } else if (key == 'server_list_grouped' ||
          key == 'terminal_smart_highlight') {
        _backupEnum(row, 'value', const ['true', 'false']);
      } else if (key == 'server_list_sort' || key == 'server_agenda_sort') {
        if (!ServerSort.values.any((sort) => sort.name == value)) {
          _invalidBackup();
        }
      } else if (key == 'terminal_scheme') {
        if (!TerminalScheme.all.any((scheme) => scheme.id == value)) {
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
