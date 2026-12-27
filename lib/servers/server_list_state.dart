import 'package:flutter/foundation.dart';

enum ServerFilter { all, favorites, pending }

enum DueFilter { all, overdue, next30, unknown }

enum ServerSort { favorites, due, name, updated }

/// Filters are session-only. The agenda and directory remember their own order.
class ServerListState extends ChangeNotifier {
  String _search = '';
  ServerFilter _filter = ServerFilter.all;
  DueFilter _dueFilter = DueFilter.all;
  ServerSort _directorySort = ServerSort.favorites;
  ServerSort _agendaSort = ServerSort.due;
  String? _groupFilter;
  String? _tagFilter;
  String? get tagFilter => _tagFilter;
  void setTagFilter(String? tag) {
    if (_tagFilter == tag) return;
    _tagFilter = tag;
    notifyListeners();
  }

  Map<String, String> get preferences => {
    'server_list_grouped': _grouped.toString(),
    'server_list_sort': _directorySort.name,
    'server_agenda_sort': _agendaSort.name,
  };
  void restorePreferences(Map<String, String> values) {
    final before = preferences;
    _grouped = values['server_list_grouped'] == 'true';
    ServerSort? readSort(String key) =>
        ServerSort.values.where((v) => v.name == values[key]).firstOrNull;
    _directorySort = readSort('server_list_sort') ?? ServerSort.favorites;
    _agendaSort = readSort('server_agenda_sort') ?? ServerSort.due;
    if (!mapEquals(before, preferences)) notifyListeners();
  }

  (ServerFilter, DueFilter)? _beforeSearch;
  bool _grouped = false;
  final _collapsed = <String>{};
  int _collapseRevision = 0;

  bool get grouped => _grouped;
  int get collapseRevision => _collapseRevision;
  bool isCollapsed(String id) => _collapsed.contains(id);

  void toggleGrouping() {
    _grouped = !_grouped;
    notifyListeners();
  }

  void toggleGroup(String id) {
    if (!_collapsed.remove(id)) _collapsed.add(id);
    _collapseRevision++;
    notifyListeners();
  }

  String get search => _search;
  ServerFilter get filter => _filter;
  DueFilter get dueFilter => _dueFilter;
  ServerSort get sort =>
      _filter == ServerFilter.pending ? _agendaSort : _directorySort;

  /// null = all groups; empty string = ungrouped.
  String? get groupFilter => _groupFilter;

  // Missing data has no date and therefore belongs in the directory.
  ServerFilter categoryFor(DueFilter due) =>
      _filter == ServerFilter.pending && due == DueFilter.unknown
      ? ServerFilter.all
      : _filter;

  void updateFilters({
    String? query,
    ServerFilter? category,
    DueFilter? due,
    ServerSort? order,
  }) {
    final previous = (_search, _filter, _dueFilter, sort);
    if (query != null) {
      if (_search.trim().isEmpty && query.trim().isNotEmpty) {
        _beforeSearch = (_filter, _dueFilter);
        // A date drill-down must not hide a distant match. Keep group and
        // favorite scope; status can still be narrowed while searching.
        _dueFilter = DueFilter.all;
        if (_filter == ServerFilter.pending) {
          _filter = ServerFilter.all;
        }
      } else if (query.trim().isEmpty && _beforeSearch != null) {
        _filter = _beforeSearch!.$1;
        _dueFilter = _beforeSearch!.$2;
        _beforeSearch = null;
      }
      _search = query;
    }
    if (category != null) {
      _filter = category;
      if (category == ServerFilter.pending) _dueFilter = DueFilter.all;
    }
    if (due != null) {
      _filter = categoryFor(due);
      _dueFilter = due;
    }
    if (order != null) {
      if (_filter == ServerFilter.pending) {
        _agendaSort = order;
      } else {
        _directorySort = order;
      }
    }
    if (previous != (_search, _filter, _dueFilter, sort)) notifyListeners();
  }

  void applyPanel(String? group, DueFilter due) {
    final category = categoryFor(due);
    if (_groupFilter == group && _dueFilter == due) return;
    _groupFilter = group;
    _filter = category;
    _dueFilter = due;
    notifyListeners();
  }

  void setGroup(String? id) => applyPanel(id, _dueFilter);

  void resetFilters() {
    if (_search.isEmpty &&
        _filter == ServerFilter.all &&
        _dueFilter == DueFilter.all &&
        _tagFilter == null &&
        _groupFilter == null) {
      return;
    }
    _beforeSearch = null;
    _search = '';
    _filter = ServerFilter.all;
    _dueFilter = DueFilter.all;
    _groupFilter = null;
    _tagFilter = null;
    notifyListeners();
  }
}
