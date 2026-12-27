part of 'ledger_controller.dart';

/// Segment counts include group, search and status; the missing-data link
/// replaces status. Agenda rows are split at [overdue] even after reordering.
class ServerListProjection {
  final rows = <ServerRecord>[];
  final matches = <String, ServerSearchHit>{};
  int total = 0, favorites = 0, overdue = 0, upcoming = 0, unknown = 0;
  LedgerDate? nextDate;
  int _thisWeek = 0;

  /// Only split a date-ordered agenda when both windows have rows.
  int? get laterStart =>
      _thisWeek > 0 && _thisWeek < upcoming ? overdue + _thisWeek : null;
}

typedef ServerSearchHit = ({ServerRowField field, String value});

enum ServerRowField {
  name,
  group,
  purpose,
  provider,
  region,
  address,
  historicalVendor,
  tag,
  panelUrl,
}

/// Lookup tables over one snapshot of the records, groups and providers.
class _LedgerIndex {
  _LedgerIndex(this.records, this.providers, this.groups)
    : groupNames = {for (final g in groups) g.id: g.name},
      providerById = {for (final p in providers) p.id: p} {
    final live = <ServerRecord>[], past = <ServerRecord>[];
    for (final s in records) {
      (s.archived ? past : live).add(s);
      byId[s.id] = s;
      if (s.providerId != null) (usage[s.providerId!] ??= []).add(s);
    }
    active = List.unmodifiable(live);
    archived = List.unmodifiable(past);
  }
  final List<ServerRecord> records;
  final List<ProviderRecord> providers;
  final List<ServerGroup> groups;
  final Map<String, String> groupNames;
  late final List<ServerRecord> active, archived;
  final byId = <String, ServerRecord>{};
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

  int countMatching(
    ServerListState state,
    LedgerDate today,
    String? group,
    DueFilter due,
  ) {
    final counts = project(state, today, preview: (group, due));
    return switch (state.categoryFor(due)) {
      ServerFilter.all => counts.total,
      ServerFilter.favorites => counts.favorites,
      ServerFilter.pending => counts.overdue + counts.upcoming,
    };
  }

  // The filter sheet only needs segment counts, never matches or sorted rows.
  ServerListProjection project(
    ServerListState listState,
    LedgerDate today, {
    (String?, DueFilter)? preview,
  }) {
    final result = ServerListProjection();
    final (groupFilter, dueFilter) =
        preview ?? (listState.groupFilter, listState.dueFilter);
    final filter = listState.categoryFor(dueFilter);
    final query = listState.search.trim().toLowerCase();
    // A pasted IPv6 in any spelling also finds its canonical stored form.
    final address = NetAddress.tryParse(query);
    final canonicalQuery = address?.isIpv6 == true
        ? address!.host.toLowerCase()
        : null;
    final daysById = dueDays(today);
    final sort = listState.sort;
    int? nextDays;
    final upcoming = <ServerRecord>[];
    for (var i = 0; i < active.length; i++) {
      final s = active[i];
      if (listState.tagFilter != null &&
          !s.tags.contains(listState.tagFilter)) {
        continue;
      }
      if (groupFilter != null && (s.groupId ?? '') != groupFilter) continue;
      if (query.isNotEmpty) {
        final hit = _match(i, query, canonicalQuery);
        if (hit == null) continue;
        if (preview == null) result.matches[s.id] = hit;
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
      if (preview != null) continue;
      if (filter == ServerFilter.favorites && !s.favorite) continue;
      if (filter == ServerFilter.pending) {
        if (status == DueFilter.next30) {
          if (sort == ServerSort.due && days! < 7) result._thisWeek++;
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
    if (preview != null) return result;
    int compare(ServerRecord a, ServerRecord b) {
      final result = switch (sort) {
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

    result.rows.sort(compare);
    upcoming.sort(compare);
    result.rows.addAll(upcoming);
    return result;
  }

  // A third sibling with a different group must not hide a collision between
  // the other two. Only reveal an address within an otherwise identical set.
  late final _duplicates = serversByRepeatedName(
    active,
    (name) => name.toLowerCase(),
  );
  late final identifiers = _rowIdentifiers();
  Map<String, String> _rowIdentifiers() {
    final siblings =
        <(String, String?, String, String, String?), List<ServerRecord>>{};
    for (final entry in _duplicates.entries) {
      for (final s in entry.value) {
        final key = (
          entry.key,
          groupNames[s.groupId],
          s.purpose.trim(),
          s.region.trim(),
          providerById[s.providerId]?.name,
        );
        (siblings[key] ??= []).add(s);
      }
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
    final result = <String, Set<ServerRowField>>{};
    for (final entry in _duplicates.entries) {
      final other = entry.value.first;
      final fields = result[entry.key] = <ServerRowField>{};
      for (final s in entry.value.skip(1)) {
        if (s.groupId != other.groupId) fields.add(ServerRowField.group);
        if (s.purpose != other.purpose) fields.add(ServerRowField.purpose);
        if (s.region != other.region) fields.add(ServerRowField.region);
        if (providerById[s.providerId]?.name !=
            providerById[other.providerId]?.name) {
          fields.add(ServerRowField.provider);
        }
      }
    }
    return result;
  }

  ServerSearchHit? _match(int index, String query, String? canonicalQuery) {
    for (final entry in searchFields[index]) {
      if (entry.lower.contains(query) ||
          (canonicalQuery != null &&
              entry.field == ServerRowField.address &&
              (entry.lower.contains(canonicalQuery) ||
                  entry.canonical == canonicalQuery))) {
        return (field: entry.field, value: entry.value);
      }
    }
    return null;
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
        for (final tag in s.tags) (ServerRowField.tag, tag),
        (ServerRowField.panelUrl, s.panelUrl),
        for (final address in s.addressFields)
          (ServerRowField.address, address),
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
