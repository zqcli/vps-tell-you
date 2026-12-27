part of 'ledger_controller.dart';

/// Preferences can fail independently from a committed ledger mutation.
mixin ViewPreferencesCoordinator on LedgerMutations {
  ReminderScheduler get reminders;

  /// Whether the directory refreshes itself on launch (persisted setting).
  bool directoryAuto = true;

  /// Persists the "Update on Launch" switch. A preference-only write like
  /// [setLanguage]: it does not reload the ledger.
  Future<void> setDirectoryAuto(bool enabled) async {
    if (_disposed || enabled == directoryAuto) return;
    await store.saveProviderDirectoryAuto(enabled);
    if (_disposed) return;
    _directoryRevision++;
    directoryAuto = enabled;
    notifyListeners();
  }

  String themeMode = 'system';
  LocalePreference languagePreference = LocalePreference.chinese;
  bool savingLanguage = false;
  int _languageRevision = 0;
  int _themeRevision = 0;

  /// A language change is a preference-only write. Do not call mutate/refresh:
  /// those reload domain controllers and would disturb in-flight local drafts.
  Future<void> setLanguage(LocalePreference preference) async {
    if (_disposed || savingLanguage || preference == languagePreference) {
      return;
    }
    _languageRevision++;
    savingLanguage = true;
    notifyListeners();
    try {
      await store.saveLanguagePreference(preference);
      if (_disposed) return;
      languagePreference = preference;
      reminders.languagePreference = preference;
      // Resubmit existing reminder content in the saved language. This does
      // not reload ledger/SSH state, and native failures stay separate.
      unawaited(reminders.reconcile());
    } finally {
      savingLanguage = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> setThemeMode(String mode) =>
      _mutate(() => store.saveThemeMode(mode), () async {
        _themeRevision++;
        themeMode = mode;
      });

  Map<String, List<String>> _bookmarks = const {};
  List<String> sftpBookmarks(String serverId) =>
      _bookmarks[serverId] ?? const [];
  Future<void> addSftpBookmark(String serverId, String path) =>
      mutate(() => store.changeSftpBookmark(serverId, path, add: true));
  Future<void> removeSftpBookmark(String serverId, String path) =>
      mutate(() => store.changeSftpBookmark(serverId, path, add: false));

  (int, int, int, int) get _viewRevision =>
      (_revision, _languageRevision, _themeRevision, _directoryRevision);
  int _directoryRevision = 0;

  void _loadViewPreferences(
    (int, int, int, int) revision,
    Map<String, String> preferences,
    String loadedTheme,
    bool loadedDirectoryAuto,
    LocalePreference loadedLanguage,
  ) {
    final (viewRevision, languageRevision, themeRevision, directoryRevision) =
        revision;
    final bookmarks = {
      for (final e in preferences.entries)
        if (e.key.startsWith('sftp_bookmarks:'))
          e.key.substring('sftp_bookmarks:'.length): List<String>.unmodifiable(
            jsonDecode(e.value) as List,
          ),
    };
    _loadListAndTerminal(viewRevision, preferences);
    _bookmarks = bookmarks;
    if (directoryRevision == _directoryRevision) {
      directoryAuto = loadedDirectoryAuto;
    }
    if (themeRevision == _themeRevision) themeMode = loadedTheme;
    // A slower pre-existing reload must not overwrite a newer preference-only
    // write or publish a pre-commit read while that write is pending.
    if (languageRevision == _languageRevision && !savingLanguage) {
      languagePreference = loadedLanguage;
      reminders.languagePreference = loadedLanguage;
    }
  }

  bool get viewPreferencesSaveFailed => _saveFailed;
  Future<void> retryViewPreferences() async {
    if (_saveFailed) await _save();
  }

  void _onViewRestore() {
    // An in-flight edit queued after the restore still owns its result.
    if (_pending != null) return;
    _saveFailed = false;
    _revision++;
    _confirmed = null;
  }

  final listState = ServerListState();
  List<Listenable> get _preferenceSources => [
    listState,
    terminalSchemeChoice,
    terminalSmartHighlight,
    terminalFontSize,
  ];
  Map<String, String> get _viewPreferences => {
    ...listState.preferences,
    'terminal_scheme': terminalSchemeChoice.value.id,
    'terminal_smart_highlight': terminalSmartHighlight.value.toString(),
    'terminal_font_size': terminalFontSize.value.toString(),
  };

  Map<String, String>? _confirmed, _pending;
  bool _saveFailed = false;
  int _revision = 0;

  void _onChange() => unawaited(_save());

  Future<void> _save() async {
    if (_disposed) return;
    final values = _viewPreferences;
    if (mapEquals(_pending ?? _confirmed, values)) {
      if (_saveFailed && _pending == null) {
        _saveFailed = false;
        notifyListeners();
      }
      return;
    }
    _pending = values;
    final revision = ++_revision;
    var failed = false;
    try {
      // SQLite commits these batches in submission order. Even when another
      // batch is pending this commit is the last known durable snapshot.
      await store.setPreferences(values);
      _confirmed = values;
    } catch (error, stack) {
      failed = true;
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    } finally {
      if (!_disposed && revision == _revision) {
        _pending = null;
        if (failed != _saveFailed) {
          _saveFailed = failed;
          notifyListeners();
        }
      }
    }
  }

  void _detachViewListeners() {
    for (final source in _preferenceSources) {
      source.removeListener(_onChange);
    }
  }

  void _loadListAndTerminal(int revision, Map<String, String> values) {
    if (revision != _revision || _pending != null || _saveFailed) return;
    _detachViewListeners();
    listState.restorePreferences(values);
    terminalSchemeChoice.value = TerminalScheme.byId(
      values['terminal_scheme'] ?? '',
    );
    terminalSmartHighlight.value =
        values['terminal_smart_highlight'] != 'false';
    terminalFontSize.value =
        double.tryParse(values['terminal_font_size'] ?? '') ?? 14;
    _confirmed = _viewPreferences;
    for (final source in _preferenceSources) {
      source.addListener(_onChange);
    }
  }
}
