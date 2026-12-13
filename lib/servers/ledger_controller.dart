import '../l10n/localized_message.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/net_address.dart';
import '../core/value_types.dart';
import '../data/ledger_store.dart';
import '../l10n/locale_preference.dart';
import '../l10n/generated/app_localizations.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../providers/provider_directory.dart';
import '../providers/provider_record.dart';
import '../security/security_controller.dart';
import '../settings/reminder_rule.dart';
import '../settings/reminder_scheduler.dart';
import 'server_list_state.dart';
import 'server_record.dart';

class LedgerController extends ChangeNotifier {
  LedgerController(
    this.store, {
    DateTime Function()? clock,
    SecurityController? security,
    ReminderPlatform? reminderPlatform,
    ProviderDirectory? directory,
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

  ProviderRecord? providerFor(ServerRecord server) =>
      _index.providerById[server.providerId];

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

  (Object, String, ServerFilter, DueFilter, ServerSort, String?, LedgerDate)?
  _visibleKey;
  late ServerListProjection _projection;

  /// Active servers matching the search, filters and group, in the chosen
  /// order. Cached until the ledger, a filter or the date changes, so the many
  /// reads of one frame (and filter-sheet previews) filter and sort once.
  List<ServerRecord> get visible => projection.rows;

  ServerListProjection get projection {
    final key = (
      // Group names and positions only affect the grouped presentation.
      // Membership is on each record; search also depends on provider names.
      (records, providers),
      listState.search,
      listState.filter,
      listState.dueFilter,
      listState.sort,
      listState.groupFilter,
      today,
    );
    if (key != _visibleKey) {
      _projection = _project(
        listState.groupFilter,
        listState.dueFilter,
        key.$7,
      );
      _visibleKey = key;
    }
    return _projection;
  }

  /// How many servers would be listed with another group / due selection
  /// (the filter sheet's "Show N"), without touching the live filters.
  int countMatching({required String? group, required DueFilter due}) =>
      group == listState.groupFilter && due == listState.dueFilter
      ? projection.rows.length
      : _project(group, due, today, preview: true).rows.length;

  ServerListProjection _project(
    String? groupFilter,
    DueFilter dueFilter,
    LedgerDate today, {
    bool preview = false,
  }) {
    final filter = listState.categoryFor(dueFilter);
    final query = listState.search.trim().toLowerCase();
    // A pasted IPv6 in any spelling also finds its canonical stored form.
    final address = NetAddress.tryParse(query);
    final canonicalQuery = address?.isIpv6 == true
        ? address!.host.toLowerCase()
        : null;
    final index = _index;
    final daysById = index.dueDays(today);
    final result = ServerListProjection();
    int? nextDays;
    final upcoming = <ServerRecord>[];
    for (var i = 0; i < index.active.length; i++) {
      final s = index.active[i];
      if (groupFilter != null && (s.groupId ?? '') != groupFilter) continue;
      if (query.isNotEmpty) {
        final hit = index.searchFields[i]
            .where(
              (entry) =>
                  entry.lower.contains(query) ||
                  (canonicalQuery != null &&
                      entry.field == ServerRowField.address &&
                      (entry.lower.contains(canonicalQuery) ||
                          entry.canonical == canonicalQuery)),
            )
            .firstOrNull;
        if (hit == null) continue;
        if (!preview) {
          result.matches[s.id] = (field: hit.field, value: hit.value);
        }
      }
      final days = daysById[s.id];
      final status = switch (days) {
        null => s.billing == BillingKind.metered ? null : DueFilter.unknown,
        < 0 => DueFilter.overdue,
        < 30 => DueFilter.next30,
        _ => null,
      };
      if (status == DueFilter.unknown) result.unknown++;
      if (dueFilter != DueFilter.all && dueFilter != status) continue;
      result.total++;
      if (s.favorite) result.favorites++;
      if (status == DueFilter.overdue) result.overdue++;
      if (status == DueFilter.next30) result.upcoming++;
      if (filter == ServerFilter.favorites && !s.favorite) continue;
      if (filter == ServerFilter.pending) {
        if (status == DueFilter.next30) {
          upcoming.add(s);
          continue;
        }
        if (status != DueFilter.overdue) {
          if (days != null && (nextDays == null || days < nextDays)) {
            nextDays = days;
            result.nextDate = s.dueDate;
          }
          continue;
        }
      }
      result.rows.add(s);
    }
    int compare(ServerRecord a, ServerRecord b) {
      final result = switch (listState.sort) {
        ServerSort.favorites => (b.favorite ? 1 : 0).compareTo(
          a.favorite ? 1 : 0,
        ),
        ServerSort.due => (daysById[a.id] ?? 1 << 30).compareTo(
          daysById[b.id] ?? 1 << 30,
        ),
        ServerSort.name => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        ServerSort.updated => b.updatedAt.compareTo(a.updatedAt),
      };
      return result != 0 ? result : a.name.compareTo(b.name);
    }

    if (!preview) {
      result.rows.sort(compare);
      upcoming.sort(compare);
    }
    result.rows.addAll(upcoming);
    return result;
  }

  Future<void> refresh() async {
    final languageRevision = _languageRevision;
    final themeRevision = _themeRevision;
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
      loadedProviders,
    ) = await (
      store.servers(),
      store.groups(),
      store.servicePeriods(),
      store.payments(),
      store.fxSettings(),
      store.reminderRules(),
      (store.themeMode(), store.providerDirectoryAuto()).wait,
      store.languagePreference(),
      store.providers(),
    ).wait;
    refreshFailed = false;
    providers = List.unmodifiable(loadedProviders);
    directoryAuto = loadedDirectoryAuto;
    periods = List.unmodifiable(loadedPeriods);
    payments = List.unmodifiable(loadedPayments);
    fx = loadedFx;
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

  Future<void> saveFx(FxSettings settings) =>
      _mutate(() => store.saveFx(settings), () async {
        fx = await store.fxSettings();
      });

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
      notifyListeners();
    }
  }
}

/// Segment counts include group, search and status; the missing-data link
/// replaces status. Agenda rows are split at [overdue] even after reordering.
class ServerListProjection {
  final rows = <ServerRecord>[];
  final matches = <String, ({ServerRowField field, String value})>{};
  int total = 0, favorites = 0, overdue = 0, upcoming = 0, unknown = 0;
  LedgerDate? nextDate;
}

enum ServerRowField {
  name,
  group,
  purpose,
  provider,
  region,
  address,
  historicalVendor,
}

/// Lookup tables over one snapshot of the records, groups and providers.
class _LedgerIndex {
  _LedgerIndex(this.records, this.providers, this.groups)
    : active = List.unmodifiable(records.where((s) => !s.archived)),
      archived = List.unmodifiable(records.where((s) => s.archived)),
      byId = {for (final s in records) s.id: s},
      groupNames = {for (final g in groups) g.id: g.name},
      providerById = {for (final p in providers) p.id: p} {
    for (final s in records) {
      if (s.providerId != null) (usage[s.providerId!] ??= []).add(s);
    }
  }
  final List<ServerRecord> records;
  final List<ProviderRecord> providers;
  final List<ServerGroup> groups;
  final Map<String, String> groupNames;
  final List<ServerRecord> active;
  final List<ServerRecord> archived;
  final Map<String, ServerRecord> byId;
  final Map<String, ProviderRecord> providerById;
  final Map<String, List<ServerRecord>> usage = {};

  LedgerDate? _day;
  late Map<String, int> _days;
  Map<String, int> dueDays(LedgerDate today) {
    if (today != _day) {
      _days = {
        for (final s in active) s.id: ?LedgerController._dueIn(s, today),
      };
      _day = today;
    }
    return _days;
  }

  // A third sibling with a different group must not hide a collision between
  // the other two. Only reveal an address within an otherwise identical set.
  late final identifiers = _rowIdentifiers();
  Map<String, String> _rowIdentifiers() {
    final siblings =
        <(String, String?, String, String, String?), List<ServerRecord>>{};
    for (final s in active) {
      final name = s.name.trim().toLowerCase();
      if (!differences.containsKey(name)) continue;
      final key = (
        name,
        groupNames[s.groupId],
        s.purpose.trim(),
        s.region.trim(),
        providerById[s.providerId]?.name,
      );
      (siblings[key] ??= []).add(s);
    }
    final result = <String, String>{};
    for (final records in siblings.values) {
      if (records.length < 2) continue;
      final addresses = <String, int>{};
      final suffixes = <String, int>{};
      String suffix(String id) =>
          id.length > 8 ? id.substring(id.length - 8) : id;
      for (final s in records) {
        final address = s.primaryAddress.toLowerCase();
        addresses[address] = (addresses[address] ?? 0) + 1;
        final id = suffix(s.id);
        suffixes[id] = (suffixes[id] ?? 0) + 1;
      }
      for (final s in records) {
        final address = s.primaryAddress;
        final id = suffix(s.id);
        result[s.id] =
            address.isNotEmpty && addresses[address.toLowerCase()] == 1
            ? address
            : '#${suffixes[id] == 1 ? id : s.id}';
      }
    }
    return result;
  }

  late final differences = _nameDifferences();
  Map<String, Set<ServerRowField>> _nameDifferences() {
    final first = <String, ServerRecord>{};
    final result = <String, Set<ServerRowField>>{};
    for (final s in active) {
      final key = s.name.trim().toLowerCase();
      final other = first.putIfAbsent(key, () => s);
      if (identical(s, other)) continue;
      final fields = result[key] ??= {};
      if (s.groupId != other.groupId) fields.add(ServerRowField.group);
      if (s.purpose != other.purpose) fields.add(ServerRowField.purpose);
      if (s.region != other.region) fields.add(ServerRowField.region);
      if (providerById[s.providerId]?.name !=
          providerById[other.providerId]?.name) {
        fields.add(ServerRowField.provider);
      }
    }
    return result;
  }

  // Preserve the original display value. A query must fit within one field;
  // joining fields with spaces can invent a phrase that no field contains.
  late final searchFields = [for (final s in active) _fields(s)];
  List<({ServerRowField field, String value, String lower, String? canonical})>
  _fields(ServerRecord s) {
    final provider = providerById[s.providerId]?.name;
    final vendor = s.vendor.trim();
    return [
      for (final (field, value) in [
        (ServerRowField.provider, provider),
        (ServerRowField.region, s.region),
        (ServerRowField.purpose, s.purpose),
        (ServerRowField.name, s.name),
        (ServerRowField.address, s.resources?.ip),
        (ServerRowField.address, s.resources?.ipv6),
        (ServerRowField.address, s.resources?.hostname),
        (ServerRowField.address, s.host),
        if (vendor != legacyUnknownVendor && vendor != provider)
          (ServerRowField.historicalVendor, vendor),
      ])
        if (value != null && value.isNotEmpty)
          (
            field: field,
            value: value,
            lower: value.toLowerCase(),
            canonical: field == ServerRowField.address && value.contains(':')
                ? NetAddress.tryParse(value)?.host.toLowerCase()
                : null,
          ),
    ];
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
