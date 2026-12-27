import '../l10n/localized_message.dart';

import 'dart:async';
import 'dart:convert';

import '../connections/terminal_scheme.dart';
import '../connections/terminal_font.dart';

import 'package:flutter/foundation.dart';

import '../core/net_address.dart';
import '../core/value_types.dart';
import '../data/ledger_store.dart';
import '../l10n/locale_preference.dart';
import '../l10n/generated/app_localizations.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../finance/fx_rate_service.dart';
import '../providers/provider_directory.dart';
import '../providers/provider_record.dart';
import '../security/security_controller.dart';
import '../settings/reminder_rule.dart';
import '../settings/reminder_scheduler.dart';
import 'server_list_state.dart';
import 'server_record.dart';

part 'server_list_index.dart';

class LedgerController extends ChangeNotifier {
  LedgerController(
    this.store, {
    DateTime Function()? clock,
    SecurityController? security,
    ReminderPlatform? reminderPlatform,
    ProviderDirectory? directory,
    this.fxRateSource,
  }) : clock = clock ?? DateTime.now,
       directory = directory ?? ProviderDirectory.memory(),
       security = security ?? SecurityController(store: store) {
    reminders = ReminderScheduler(
      store,
      platform: reminderPlatform,
      clock: this.clock,
    );
    reminders.addListener(notifyListeners);
    this.directory.addListener(notifyListeners);
  }
  final SecurityController security;

  /// The public provider directory (names, logos, descriptions). It is
  /// independent of the ledger: a slow or failed download never affects it.
  final ProviderDirectory directory;

  /// Whether the directory refreshes itself on launch (persisted setting).
  bool directoryAuto = true;
  bool _directoryStarted = false;

  /// Reads the cached directory, then — if the setting allows and the cache is
  /// older than 12 hours — refreshes it in the background. Never throws.
  Future<void> startDirectory() async {
    if (_directoryStarted) return;
    _directoryStarted = true;
    await directory.load();
    await directory.autoRefresh(enabled: directoryAuto);
  }

  /// Persists the "Update on Launch" switch. A preference-only write like
  /// [setLanguage]: it does not reload the ledger.
  Future<void> setDirectoryAuto(bool enabled) async {
    if (_disposed || enabled == directoryAuto) return;
    await store.saveProviderDirectoryAuto(enabled);
    if (_disposed) return;
    directoryAuto = enabled;
    notifyListeners();
  }

  late final ReminderScheduler reminders;
  List<ReminderRule> reminderRules = const [];
  String themeMode = 'system';
  LocalePreference languagePreference = LocalePreference.chinese;
  bool savingLanguage = false;
  int _languageRevision = 0;
  int _themeRevision = 0;
  bool _disposed = false;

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

  ReminderRule? reminderFor(String id) =>
      reminderRules.where((r) => r.serverId == id).firstOrNull;

  @override
  void dispose() {
    _disposed = true;
    for (final source in _preferenceSources) {
      source.removeListener(_saveViewPreferences);
    }
    reminders.removeListener(notifyListeners);
    directory.removeListener(notifyListeners);
    reminders.dispose();
    security.dispose();
    listState.dispose();
    super.dispose();
  }

  final LedgerStore store;
  final DateTime Function() clock;
  List<ServerRecord> records = [];
  List<ServerGroup> groups = [];
  List<ServicePeriod> periods = [];
  List<PaymentRecord> payments = [];
  List<ProviderRecord> providers = const [];
  FxSettings fx = const FxSettings();
  final FxRateSource? fxRateSource;
  CurrencyDisplayMode currencyDisplayMode =
      CurrencyDisplayMode.convertedWithOriginal;
  bool fxAutoUpdate = true;
  FxRateOrigin fxOrigin = FxRateOrigin.none;
  DateTime? fxLastSyncedAt;
  String? fxSourceHost;
  FxSyncState fxSyncState = FxSyncState.idle;
  FxSyncFailureKind fxFailureKind = FxSyncFailureKind.none;
  String? fxLastError;
  bool _fxAutoStarted = false;
  int _fxRevision = 0, _displayRevision = 0, _autoRevision = 0;
  // Display-only writes must not invalidate a pending public rate download.
  int _fxRatesRevision = 0;
  bool get canRefreshFx =>
      fxRateSource != null && canMutate && fxSyncState != FxSyncState.syncing;

  List<ServicePeriod> periodsFor(String serverId) =>
      periods.where((p) => p.serverId == serverId).toList(growable: false);
  bool hasPaymentPeriods(String serverId) =>
      periods.any((p) => p.serverId == serverId && p.paymentId != null);

  /// Whether deleting [payment] may also roll back its renewal: an account
  /// bill always can (nothing to roll back); a server renewal only while its
  /// periods are the tail of the server's term. Unrelated server edits do not
  /// matter (see [canRollbackPayment]).
  bool canUndoPayment(PaymentRecord payment) {
    if (payment.voided) {
      return false;
    }
    if (payment.isAccount) {
      return true;
    }
    return canRollbackPayment(byId(payment.serverId!), periods, payment);
  }

  /// The tail of [server]'s term when its payment was deleted (offered for
  /// repair), else null.
  TermTail? orphanTermFor(ServerRecord server) =>
      orphanTail(server, periods, payments);

  /// Live renewals of [payment]'s server that end after it, oldest first.
  List<PaymentRecord> laterRenewals(PaymentRecord payment) =>
      payments
          .where(
            (p) =>
                !p.voided &&
                !p.isAccount &&
                p.serverId == payment.serverId &&
                p.until!.compareTo(payment.until!) > 0,
          )
          .toList()
        ..sort((a, b) => a.until!.compareTo(b.until!));

  /// Deletes [payment]. With [rollbackRenewal] the renewal is rolled back too;
  /// [expectedServerRevision] is the server revision the user was looking at.
  Future<void> deletePayment(
    PaymentRecord payment, {
    bool rollbackRenewal = false,
    int? expectedServerRevision,
    String? expectedGroupId,
  }) => mutate(
    () => store.deletePayment(
      original: payment,
      expectedGroupId: expectedGroupId,
      rollbackRenewal: rollbackRenewal,
      expectedServerRevision: expectedServerRevision,
    ),
  );

  /// Repairs the term left behind by a deleted payment (see
  /// [LedgerFinance.rollbackOrphanTerm]); returns the restored due date.
  Future<LedgerDate> rollbackOrphanTerm(ServerRecord server) => mutate(
    () => store.rollbackOrphanTerm(
      serverId: server.id,
      expectedRevision: server.revision,
      expectedGroupId: server.groupId ?? '',
    ),
  );

  final listState = ServerListState();
  bool busy = false;
  bool refreshFailed = false;
  bool get canMutate => !busy && !refreshFailed;
  List<ServerRecord> get active => _index.active;
  List<ServerRecord> get archived => _index.archived;
  LedgerDate get today => LedgerDate.today(clock());
  int? dueIn(ServerRecord s) => _dueIn(s, today);
  static int? _dueIn(ServerRecord s, LedgerDate today) =>
      s.billing == BillingKind.prepaid && s.dueDate != null
      ? today.daysUntil(s.dueDate!)
      : null;
  bool isPending(ServerRecord s) => (dueIn(s) ?? 30) < 30;
  String groupName(String? id, {AppLocalizations? l10n}) =>
      _index.groupNames[id] ?? (l10n ?? defaultLocalizations).ungrouped;

  _LedgerIndex? _indexCache;

  /// Lookup tables rebuilt when a snapshot list is replaced, never per row.
  _LedgerIndex get _index {
    final cached = _indexCache;
    if (cached != null &&
        identical(cached.records, records) &&
        identical(cached.groups, groups) &&
        identical(cached.providers, providers)) {
      return cached;
    }
    return _indexCache = _LedgerIndex(records, providers, groups);
  }

  Set<ServerRowField>? nameDifferences(ServerRecord s) =>
      _index.differences[s.name.trim().toLowerCase()];

  String? rowIdentifier(ServerRecord s) => _index.identifiers[s.id];

  /// Servers (active and archived) per local provider id.
  /// Providers without servers are absent. Rebuilt only when [records] change,
  /// so lists of hundreds of providers stay cheap.
  Map<String, List<ServerRecord>> get providerUsage => _index.usage;

  ProviderRecord? providerById(String? id) => _index.providerById[id];

  ProviderRecord? providerFor(ServerRecord server) =>
      providerById(server.providerId);

  ProviderRecord? localProviderForCatalog(String catalogId) =>
      providers.where((p) => p.catalogId == catalogId).firstOrNull;

  DirectoryProvider? directoryProviderFor(ProviderRecord provider) =>
      provider.catalogId == null
      ? null
      : directory.provider(provider.catalogId!);

  String providerNameFor(ServerRecord server, {AppLocalizations? l10n}) {
    return _providerName(providerFor(server), server, l10n);
  }

  // Separate actual provider identity from legacy labels and the unassigned
  // group. A rename must not merge providers or change a drill-down's scope.
  String providerGroupKey(ServerRecord server) => server.providerId == null
      ? 'legacy:${server.vendor.trim().isEmpty || server.vendor.trim() == legacyUnknownVendor ? '' : server.vendor}'
      : 'provider:${server.providerId}';

  ServerRecord? byId(String id) => _index.byId[id];

  (
    Object,
    String,
    ServerFilter,
    DueFilter,
    ServerSort,
    String?,
    String?,
    LedgerDate,
  )?
  _visibleKey;
  late ServerListProjection _projection;

  /// Active servers matching the search, filters and group, in the chosen
  /// order. Cached until the ledger, a filter or the date changes, so the many
  /// reads of one frame (and filter-sheet previews) filter and sort once.
  List<ServerRecord> get visible => projection.rows;

  ServerListProjection get projection {
    final day = today;
    final key = (
      // Group names and positions only affect the grouped presentation.
      // Membership is on each record; search also depends on provider names.
      (records, providers),
      listState.search,
      listState.filter,
      listState.dueFilter,
      listState.sort,
      listState.groupFilter,
      listState.tagFilter,
      day,
    );
    if (key != _visibleKey) {
      _projection = _index.project(listState, day);
      _visibleKey = key;
    }
    return _projection;
  }

  /// How many servers would be listed with another group / due selection
  /// (the filter sheet's "Show N"), without touching the live filters.
  int countMatching({required String? group, required DueFilter due}) =>
      group == listState.groupFilter && due == listState.dueFilter
      ? projection.rows.length
      : _index.countMatching(listState, today, group, due);

  DefaultReminderTemplate defaultReminderTemplate =
      const DefaultReminderTemplate();
  Map<String, List<String>> _bookmarks = const {};
  List<String> sftpBookmarks(String serverId) =>
      _bookmarks[serverId] ?? const [];
  Future<void> addSftpBookmark(String serverId, String path) =>
      mutate(() => store.changeSftpBookmark(serverId, path, add: true));
  Future<void> removeSftpBookmark(String serverId, String path) =>
      mutate(() => store.changeSftpBookmark(serverId, path, add: false));
  Future<void> saveDefaultReminderTemplate(DefaultReminderTemplate template) =>
      mutate(() => store.saveDefaultReminderTemplate(template));
  Future<void> batchUpdateReminders(
    List<String> serverIds, {
    required bool enabled,
  }) => mutate(() => store.batchUpdateReminders(serverIds, enabled: enabled));
  Future<void> clearDemoData() =>
      _mutate(store.clearDemoData, _reloadAfterDeletion);
  Future<BackupRestoreResult> restoreLedgerBackup(
    LedgerBackupSnapshot snapshot, {
    BackupRestoreMode mode = BackupRestoreMode.emptyOnly,
  }) async {
    var started = false;
    try {
      return await mutate(() async {
        // Invalidate only once the mutation gate has admitted this restore.
        security.invalidate();
        started = true;
        final result = await store.restoreLedgerBackup(snapshot, mode: mode);
        _fxRevision++;
        if (result.replacedFx) {
          _fxRatesRevision++;
          if (fxSyncState == FxSyncState.failed &&
              fxFailureKind != FxSyncFailureKind.reloadFailed) {
            fxFailureKind = FxSyncFailureKind.none;
            fxSyncState = FxSyncState.idle;
            fxLastError = null;
          }
        }
        return result;
      });
    } finally {
      // The initiating page may be gone, or the transaction rolled back.
      if (started && !await security.reload()) security.needsReload = true;
    }
  }

  Future<void> permanentlyDeleteArchivedServer(ServerRecord record) => _mutate(
    () => store.permanentlyDeleteArchivedServer(record),
    _reloadAfterDeletion,
  );

  Future<void> _reloadAfterDeletion() async {
    await refresh();
    if (!_disposed &&
        security.sshConfigurations.any(
          (config) => byId(config.serverId) == null,
        )) {
      if (!await security.reload()) security.needsReload = true;
    }
  }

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
  Map<String, String>? _lastView;
  int _viewRevision = 0;
  void _saveViewPreferences() {
    final values = _viewPreferences;
    if (mapEquals(_lastView, values)) return;
    _lastView = values;
    final revision = ++_viewRevision;
    unawaited(
      store.setPreferences(values).catchError((Object error, StackTrace stack) {
        if (!_disposed && revision == _viewRevision) {
          refreshFailed = true;
          notifyListeners();
        }
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack),
        );
      }),
    );
  }

  void _restoreViewPreferences(Map<String, String> values) {
    for (final source in _preferenceSources) {
      source.removeListener(_saveViewPreferences);
    }
    listState.restorePreferences(values);
    terminalSchemeChoice.value = TerminalScheme.byId(
      values['terminal_scheme'] ?? '',
    );
    terminalSmartHighlight.value =
        values['terminal_smart_highlight'] != 'false';
    terminalFontSize.value =
        double.tryParse(values['terminal_font_size'] ?? '') ?? 14;
    _lastView = _viewPreferences;
    for (final source in _preferenceSources) {
      source.addListener(_saveViewPreferences);
    }
  }

  Future<void> refresh() async {
    final viewRevision = _viewRevision;
    final languageRevision = _languageRevision;
    final themeRevision = _themeRevision;
    final fxRevision = _fxRevision;
    final displayRevision = _displayRevision;
    final autoRevision = _autoRevision;
    // Publish the complete loaded ledger only after every read succeeds.
    final (
      loadedRecords,
      loadedGroups,
      loadedPeriods,
      loadedPayments,
      loadedFx,
      loadedRules,
      (loadedTheme, loadedDirectoryAuto),
      loadedLanguage,
      (loadedProviders, preferences, template),
    ) = await (
      store.servers(),
      store.groups(),
      store.servicePeriods(),
      store.payments(),
      store.fxSettings(),
      store.reminderRules(),
      (store.themeMode(), store.providerDirectoryAuto()).wait,
      store.languagePreference(),
      (
        store.providers(),
        store.preferences(),
        store.defaultReminderTemplate(),
      ).wait,
    ).wait;
    if (_disposed) return;
    final bookmarks = {
      for (final e in preferences.entries)
        if (e.key.startsWith('sftp_bookmarks:'))
          e.key.substring('sftp_bookmarks:'.length): List<String>.unmodifiable(
            jsonDecode(e.value) as List,
          ),
    };
    if (viewRevision == _viewRevision) _restoreViewPreferences(preferences);
    _bookmarks = bookmarks;
    defaultReminderTemplate = template;
    refreshFailed = false;
    providers = List.unmodifiable(loadedProviders);
    directoryAuto = loadedDirectoryAuto;
    periods = List.unmodifiable(loadedPeriods);
    payments = List.unmodifiable(loadedPayments);
    if (displayRevision == _displayRevision) {
      currencyDisplayMode = CurrencyDisplayMode.parse(
        preferences['fx_display_mode'],
      );
    }
    if (autoRevision == _autoRevision) {
      fxAutoUpdate = preferences['fx_auto_update'] != 'false';
    }
    if (fxRevision == _fxRevision) {
      final origin = preferences['fx_rate_origin'];
      final loadedOrigin = origin == null && loadedFx.ratesToCny.isNotEmpty
          ? FxRateOrigin.manual
          : FxRateOrigin.parse(origin);
      _publishFx(loadedFx, loadedOrigin);
      fxLastSyncedAt = DateTime.tryParse(preferences['fx_last_synced_at'] ?? '')
          ?.toUtc();
      fxSourceHost = preferences['fx_source_host'];
      if (fxFailureKind == FxSyncFailureKind.reloadFailed) {
        fxFailureKind = FxSyncFailureKind.none;
        fxSyncState = FxSyncState.ready;
        fxLastError = null;
      }
    }
    reminderRules = List.unmodifiable(loadedRules);
    if (themeRevision == _themeRevision) themeMode = loadedTheme;
    // A slower pre-existing reload must not overwrite a newer preference-only
    // write or publish a pre-commit read while that write is pending.
    if (languageRevision == _languageRevision && !savingLanguage) {
      languagePreference = loadedLanguage;
      reminders.languagePreference = loadedLanguage;
    }
    records = loadedRecords;
    groups = loadedGroups;
    _clearMissingGroup();
    notifyListeners();
    // Native permission/scheduling errors must never turn a committed ledger
    // mutation into a failed save or block access to local data.
    unawaited(reminders.reconcile());
  }

  Future<void> setFavorite(ServerRecord record, bool favorite) =>
      _mutate(() => store.setFavorite(record, favorite), () async {
        records = await store.servers();
      });

  Future<void> setThemeMode(String mode) =>
      _mutate(() => store.saveThemeMode(mode), () async {
        _themeRevision++;
        themeMode = mode;
      });

  Future<void> setCurrencyDisplayMode(CurrencyDisplayMode mode) async {
    if (_disposed) return;
    await store.setPreference('fx_display_mode', mode.storageValue);
    if (_disposed) return;
    _displayRevision++;
    currencyDisplayMode = mode;
    notifyListeners();
  }

  Future<void> setFxAutoUpdate(bool enabled) async {
    if (_disposed) return;
    await store.setPreference('fx_auto_update', enabled.toString());
    if (_disposed) return;
    _autoRevision++;
    fxAutoUpdate = enabled;
    notifyListeners();
  }

  Future<void> saveFx(FxSettings settings, {bool markManual = true}) =>
      _writeFx(
        settings,
        origin: !markManual
            ? null
            : settings.ratesToCny.isEmpty
            ? FxRateOrigin.none
            : FxRateOrigin.manual,
      );

  void _publishFx(
    FxSettings settings,
    FxRateOrigin origin, {
    bool manualSave = false,
  }) {
    final ratesChanged =
        manualSave ||
        origin != fxOrigin ||
        settings.rateDate != fx.rateDate ||
        !mapEquals(settings.ratesToCny, fx.ratesToCny);
    if (ratesChanged) {
      _fxRatesRevision++;
    }
    fx = settings;
    fxOrigin = origin;
    if (ratesChanged &&
        fxSyncState == FxSyncState.failed &&
        fxFailureKind != FxSyncFailureKind.reloadFailed) {
      fxFailureKind = FxSyncFailureKind.none;
      fxSyncState = settings.ratesToCny.isEmpty
          ? FxSyncState.idle
          : FxSyncState.ready;
      fxLastError = null;
    }
  }

  Future<void> _writeFx(
    FxSettings settings, {
    FxRateOrigin? origin,
    DateTime? syncedAt,
    String? host,
  }) => _mutate(
    () {
      _fxRevision++;
      return store.saveFx(
        settings,
        preferences: {
          'fx_rate_origin': ?origin?.storageValue,
          'fx_last_synced_at': ?syncedAt?.toIso8601String(),
          'fx_source_host': ?host,
        },
      );
    },
    () async {
      final saved = await store.fxSettings();
      _fxRevision++;
      _publishFx(
        saved,
        origin ?? fxOrigin,
        manualSave:
            origin == FxRateOrigin.manual || origin == FxRateOrigin.none,
      );
      if (syncedAt != null) fxLastSyncedAt = syncedAt;
      if (host != null) fxSourceHost = host;
    },
  );

  Future<void> startFxAutoUpdate() async {
    if (_fxAutoStarted) return;
    _fxAutoStarted = true;
    await refreshFxRates(manual: false);
  }

  Future<bool> refreshFxRates({bool manual = true}) async {
    final source = fxRateSource;
    if (_disposed ||
        source == null ||
        refreshFailed ||
        fxSyncState == FxSyncState.syncing) {
      return false;
    }
    if (!manual) {
      if (!fxAutoUpdate) return false;
      final rates = fx.ratesToCny;
      if (fxOrigin == FxRateOrigin.manual && rates.isNotEmpty) return false;
      final last = fxLastSyncedAt;
      if (rates.length >= Money.currencies.length - 1 &&
          last != null &&
          clock().toUtc().difference(last) < const Duration(hours: 12)) {
        return false;
      }
    }
    final startRatesRev = _fxRatesRevision;
    fxSyncState = FxSyncState.syncing;
    fxFailureKind = FxSyncFailureKind.none;
    fxLastError = null;
    notifyListeners();
    try {
      final result = await source.fetchLatest(today: today);
      // Only the database commit needs the ledger's mutation gate.
      while (!_disposed && _mutationDone != null) {
        await _mutationDone!.future;
      }
      if (_disposed ||
          refreshFailed ||
          startRatesRev != _fxRatesRevision ||
          (!manual && !fxAutoUpdate)) {
        fxSyncState = fx.ratesToCny.isEmpty
            ? FxSyncState.idle
            : FxSyncState.ready;
        fxFailureKind = FxSyncFailureKind.none;
        fxLastError = null;
        return false;
      }
      await _writeFx(
        FxSettings(
          displayCurrency: fx.displayCurrency,
          ratesToCny: result.ratesToCny,
          rateDate: result.rateDate,
        ),
        origin: FxRateOrigin.publicAuto,
        syncedAt: clock().toUtc(),
        host: result.sourceHost,
      );
      if (refreshFailed) {
        fxFailureKind = FxSyncFailureKind.reloadFailed;
        fxSyncState = FxSyncState.failed;
        fxLastError = 'Could not reload saved rates';
        return false;
      }
      fxSyncState = FxSyncState.ready;
      return true;
    } catch (error) {
      while (!_disposed && _mutationDone != null) {
        await _mutationDone!.future;
      }
      if (_disposed ||
          refreshFailed ||
          startRatesRev != _fxRatesRevision ||
          (!manual && !fxAutoUpdate)) {
        fxSyncState = fx.ratesToCny.isEmpty
            ? FxSyncState.idle
            : FxSyncState.ready;
        fxFailureKind = FxSyncFailureKind.none;
        fxLastError = null;
        return false;
      }
      fxFailureKind = fx.ratesToCny.isEmpty
          ? FxSyncFailureKind.networkNoCache
          : FxSyncFailureKind.networkKeptCache;
      fxSyncState = FxSyncState.failed;
      fxLastError = error.toString();
      return false;
    } finally {
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> saveGroup(String name, {String? id}) =>
      _mutate(() => store.saveGroup(name, id: id), _reloadGroups);

  Future<void> moveGroup(String id, int delta) =>
      _mutate(() => store.moveGroup(id, delta), _reloadGroups);

  Future<void> deleteGroup(String id) =>
      _mutate(() => store.deleteGroup(id), () async {
        final (loadedRecords, loadedGroups) = await (
          store.servers(),
          store.groups(),
        ).wait;
        records = loadedRecords;
        groups = loadedGroups;
        _clearMissingGroup();
      });

  Future<void> _reloadGroups() async {
    groups = await store.groups();
    _clearMissingGroup();
  }

  void _clearMissingGroup() {
    final selected = listState.groupFilter;
    if (selected != null &&
        selected != '' &&
        !groups.any((g) => g.id == selected)) {
      listState.setGroup(null);
    }
  }

  /// Cross-table mutations publish a complete ledger and reconcile reminders.
  Future<T> mutate<T>(Future<T> Function() action) => _mutate(action, refresh);

  Completer<void>? _mutationDone;
  Future<T> _mutate<T>(
    Future<T> Function() action,
    Future<void> Function() reload,
  ) async {
    if (busy) {
      throw LocalizedStateError((l10n) => l10n.serverWaitForOperation);
    }
    if (refreshFailed) {
      throw LocalizedStateError((l10n) => l10n.serverReloadSavedFirst);
    }
    busy = true;
    _mutationDone = Completer<void>();
    notifyListeners();
    try {
      final result = await action();
      try {
        await reload();
      } catch (_) {
        // The write has committed. Return its result, never invite a duplicate
        // submission; the UI exposes a retry notice instead.
        refreshFailed = true;
      }
      return result;
    } finally {
      busy = false;
      _mutationDone!.complete();
      _mutationDone = null;
      if (!_disposed) notifyListeners();
    }
  }
}

String _providerName(
  ProviderRecord? provider,
  ServerRecord server,
  AppLocalizations? l10n,
) {
  if (provider != null) return provider.name;
  final vendor = server.vendor.trim();
  return vendor.isNotEmpty && vendor != legacyUnknownVendor
      ? server.vendor
      : (l10n ?? defaultLocalizations).providerUiUnspecified;
}
