part of 'ledger_store.dart';

const _templateKey = 'default_reminder_template';
const _bookmarkPrefix = 'sftp_bookmarks:';
DefaultReminderTemplate _template(String? json) => json == null
    ? const DefaultReminderTemplate()
    : DefaultReminderTemplate.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );

extension LedgerSettings on LedgerStore {
  Future<Map<String, String>> preferences() async => {
    for (final row in await _db.query('app_preferences'))
      row['key'] as String: row['value'] as String,
  };
  Future<void> setPreference(String key, String value) =>
      setPreferences({key: value});
  Future<void> setPreferences(Map<String, String> values) async {
    final batch = _db.batch();
    for (final e in values.entries) {
      batch.insert('app_preferences', {
        'key': e.key,
        'value': e.value,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> saveDefaultReminderTemplate(DefaultReminderTemplate template) =>
      setPreference(_templateKey, jsonEncode(template.toJson()));
  Future<DefaultReminderTemplate> defaultReminderTemplate() =>
      _loadTemplate(_db);
  Future<void> batchUpdateReminders(
    List<String> serverIds, {
    required bool enabled,
  }) => _db.transaction((txn) async {
    for (final id in serverIds.toSet()) {
      final changed = await txn.rawUpdate(
        'UPDATE reminder_rules SET enabled=?, revision=revision+1 WHERE server_id=? AND EXISTS (SELECT 1 FROM servers WHERE id=server_id AND archived_at IS NULL)',
        [enabled ? 1 : 0, id],
      );
      if (changed != 1) throw const LedgerConflict();
    }
  });
  Future<void> changeSftpBookmark(
    String serverId,
    String path, {
    required bool add,
  }) => _db.transaction((txn) async {
    if (path.isEmpty || path.contains('\x00')) {
      throw ArgumentError('Invalid path');
    }
    if ((await txn.query(
      'servers',
      columns: ['id'],
      where: 'id=?',
      whereArgs: [serverId],
    )).isEmpty) {
      throw const LedgerConflict();
    }
    final key = '$_bookmarkPrefix$serverId';
    final rows = await txn.query(
      'app_preferences',
      where: 'key=?',
      whereArgs: [key],
    );
    final paths = rows.isEmpty
        ? <String>{}
        : Set<String>.from(jsonDecode(rows.single['value'] as String) as List);
    if (add) {
      paths.add(path);
    } else {
      paths.remove(path);
    }
    await txn.insert('app_preferences', {
      'key': key,
      'value': jsonEncode(paths.toList()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });
  Future<LocalePreference> languagePreference() async =>
      LocalePreference.fromStorage(
        (await _db.query(
          'app_settings',
          columns: ['language'],
        )).single['language'],
      );

  Future<void> saveLanguagePreference(LocalePreference preference) async {
    final changed = await _db.update('app_settings', {
      'language': preference.storageValue,
    }, where: 'id=1');
    if (changed != 1) {
      throw StateError('Language preference row is missing');
    }
  }

  Future<bool> providerDirectoryAuto() async =>
      (await _db.query(
        'app_settings',
        columns: ['provider_directory_auto'],
      )).single['provider_directory_auto'] ==
      1;

  Future<void> saveProviderDirectoryAuto(bool enabled) async {
    final changed = await _db.update('app_settings', {
      'provider_directory_auto': enabled ? 1 : 0,
    }, where: 'id=1');
    if (changed != 1) {
      throw StateError('Settings row is missing');
    }
  }

  Future<String> themeMode() async =>
      (await _db.query('app_settings')).single['theme_mode'] as String;

  Future<void> saveThemeMode(String mode) async {
    if (!const ['system', 'light', 'dark'].contains(mode)) {
      throw ArgumentError('Invalid theme');
    }
    await _db.update('app_settings', {'theme_mode': mode}, where: 'id=1');
  }

  Future<List<ReminderRule>> reminderRules() async => [
    for (final row in await _db.query('reminder_rules', orderBy: 'id'))
      ReminderRule(
        id: row['id'] as int,
        serverId: row['server_id'] as String,
        enabled: row['enabled'] == 1,
        leadDays: (jsonDecode(row['lead_days'] as String) as List).cast<int>(),
        minuteOfDay: row['minute_of_day'] as int,
        usagePlan: UsagePlan.values.byName(row['usage_plan'] as String),
        revision: row['revision'] as int,
      ),
  ];

  Future<void> saveReminderRule(ReminderRule rule) async {
    await _db.transaction((txn) async {
      final server = await txn.query(
        'servers',
        columns: ['archived_at'],
        where: 'id = ?',
        whereArgs: [rule.serverId],
      );
      if (server.isEmpty || server.single['archived_at'] != null) {
        throw const LedgerConflict();
      }
      final changed = await txn.update(
        'reminder_rules',
        {
          'enabled': rule.enabled ? 1 : 0,
          'lead_days': jsonEncode(rule.leadDays),
          'minute_of_day': rule.minuteOfDay,
          'usage_plan': rule.usagePlan.name,
          'revision': rule.revision + 1,
        },
        where: 'id = ? AND server_id = ? AND revision = ?',
        whereArgs: [rule.id, rule.serverId, rule.revision],
      );
      if (changed != 1) {
        throw const LedgerConflict();
      }
    });
  }
}

Future<DefaultReminderTemplate> _loadTemplate(DatabaseExecutor db) async {
  final rows = await db.query(
    'app_preferences',
    where: 'key=?',
    whereArgs: [_templateKey],
  );
  return _template(rows.firstOrNull?['value'] as String?);
}
