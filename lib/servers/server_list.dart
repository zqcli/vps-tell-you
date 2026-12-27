import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/ledger_store.dart';
import '../finance/finance_snapshot.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../providers/provider_lists.dart';
import '../settings/reminder_page.dart';
import '../settings/reminder_scheduler.dart';
import 'ledger_controller.dart';
import 'refresh_failure_notice.dart';
import 'server_add.dart';
import 'server_list_state.dart';
import 'server_management_pages.dart';
import 'server_record.dart';
import 'server_row.dart';

String _sortLabel(AppLocalizations l10n, ServerSort sort) => switch (sort) {
  ServerSort.favorites => l10n.serverSortFavorites,
  ServerSort.due => l10n.serverSortDue,
  ServerSort.name => l10n.serverSortName,
  ServerSort.updated => l10n.serverSortUpdated,
};

class ServerList extends StatefulWidget {
  const ServerList({super.key, required this.controller, this.onOpenCosts});
  final LedgerController controller;
  final VoidCallback? onOpenCosts;
  @override
  State<ServerList> createState() => _ServerListState();
}

class _ServerListState extends State<ServerList> {
  late final TextEditingController search;
  final _searchFocus = FocusNode();
  _GroupedIndex? _groupedIndex;
  LedgerController get c => widget.controller;
  double _beforeSearch = 0;
  bool openingCloud = false;
  bool openingAdd = false;

  Future<void> openAdd() async {
    if (openingAdd) return;
    openingAdd = true;
    try {
      await addServer(context, c);
    } finally {
      openingAdd = false;
    }
  }

  Future<void> openProviders() async {
    if (openingCloud) return;
    openingCloud = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => ProvidersPage(ledger: c)),
      );
    } finally {
      openingCloud = false;
    }
  }

  Future<void> _clearDemo() async {
    final l10n = context.l10n;
    final ok = await showAppConfirm(
      context,
      title: l10n.v2ClearDemoTitle,
      message: l10n.v2ClearDemoMessage,
      action: l10n.v2ClearDemo,
      dangerous: true,
    );
    if (!ok || !mounted) return;
    try {
      await c.clearDemoData();
      if (mounted) showAppToast(context, l10n.v2ClearDemoDone);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  void openMore() {
    final l10n = context.l10n;
    final hasDemo = c.records.any((s) => s.isDemo);
    showAppActionMenu<void>(
      context,
      title: l10n.v2NavManage,
      actions: [
        AppMenuAction(
          key: const ValueKey('manage-providers'),
          label: l10n.providerUiTitle,
          onPressed: openProviders,
        ),
        AppMenuAction(
          key: const ValueKey('manage-groups'),
          label: l10n.manageGroups,
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => GroupsPage(controller: c)),
          ),
        ),
        AppMenuAction(
          key: const ValueKey('manage-archived'),
          label: '${l10n.archivedRecords} (${c.archived.length})',
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => ArchivePage(controller: c)),
          ),
        ),
        if (hasDemo && c.canMutate)
          AppMenuAction(
            key: const ValueKey('server-clear-demo'),
            label: l10n.v2ClearDemo,
            destructive: true,
            onPressed: _clearDemo,
          ),
      ],
    );
  }

  Future<void> _pickGroup() async {
    final l10n = context.l10n;
    const allSentinel = '\u0000all';
    final picked = await showAppPicker<String>(
      context,
      title: l10n.serverGroup,
      selected: c.listState.groupFilter ?? allSentinel,
      options: [
        AppPickerOption(
          key: const ValueKey('server-filter-group-all'),
          value: allSentinel,
          title: l10n.serverAllGroups,
        ),
        for (final g in c.groups)
          AppPickerOption(
            key: ValueKey('server-filter-group:${g.id}'),
            value: g.id,
            title: g.name,
            icon: Icons.folder_outlined,
          ),
        AppPickerOption(
          key: const ValueKey('server-filter-group-ungrouped'),
          value: '',
          title: l10n.ungrouped,
          icon: Icons.folder_off_outlined,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    c.listState.setGroup(picked == allSentinel ? null : picked);
  }

  Future<void> _pickTag(List<String> allTags) async {
    final l10n = context.l10n;
    const allSentinel = '\u0000all';
    final picked = await showAppPicker<String>(
      context,
      title: l10n.v2FilterTag,
      selected: c.listState.tagFilter ?? allSentinel,
      options: [
        AppPickerOption(value: allSentinel, title: l10n.v2FilterAllTags),
        for (final tag in allTags)
          AppPickerOption(
            value: tag,
            title: '#$tag',
            icon: Icons.sell_outlined,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    c.listState.setTagFilter(picked == allSentinel ? null : picked);
  }

  Future<void> _pickSort() async {
    final picked = await showAppPicker<ServerSort>(
      context,
      titleBuilder: (l10n) => l10n.serverSort,
      selected: c.listState.sort,
      optionsBuilder: (l10n) => [
        for (final sort in ServerSort.values)
          AppPickerOption(
            key: ValueKey('server-sort:${sort.name}'),
            value: sort,
            title: _sortLabel(l10n, sort),
          ),
      ],
    );
    if (picked != null && mounted) {
      c.listState.updateFilters(order: picked);
    }
  }

  @override
  void initState() {
    super.initState();
    search = TextEditingController(text: c.listState.search);
    c.listState.addListener(_syncSearch);
  }

  @override
  void didUpdateWidget(ServerList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != c) {
      _groupedIndex = null;
      oldWidget.controller.listState.removeListener(_syncSearch);
      c.listState.addListener(_syncSearch);
      _syncSearch();
    }
  }

  void _syncSearch() {
    final state = c.listState;
    if (search.text != state.search) search.text = state.search;
  }

  @override
  void dispose() {
    c.listState.removeListener(_syncSearch);
    _searchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> loadDemo() async {
    final ok = await showAppConfirm(
      context,
      title: LocalizedText((l10n) => l10n.serverLoadDemoQuestion),
      message: LocalizedText((l10n) => l10n.serverLoadDemoHelp),
      action: LocalizedText((l10n) => l10n.serverLoadDemo),
    );
    if (!ok || !mounted) return;
    try {
      await c.mutate(c.store.loadDemo);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  void selectCategory(ServerFilter category) {
    c.listState.updateFilters(category: category);
  }

  void searchChanged(String value) {
    final scroll = PrimaryScrollController.maybeOf(context);
    final wasSearching = c.listState.search.trim().isNotEmpty;
    final searching = value.trim().isNotEmpty;
    c.listState.updateFilters(query: value);
    if (wasSearching == searching || scroll == null || !scroll.hasClients) {
      return;
    }
    if (searching) {
      _beforeSearch = scroll.offset;
      scroll.jumpTo(0);
    } else {
      final restore = _beforeSearch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        scroll.jumpTo(restore.clamp(0, scroll.position.maxScrollExtent));
      });
    }
  }

  void toggleDue(DueFilter due) {
    final next = c.listState.dueFilter == due ? DueFilter.all : due;
    c.listState.updateFilters(category: ServerFilter.all, due: next);
  }

  void clearFilters() => c.listState.resetFilters();

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([c, c.listState]),
    builder: (context, _) {
      final l10n = context.l10n;
      final p = context.palette;
      final all = c.active;
      final empty = all.isEmpty && c.records.isEmpty;
      final hasReminderAlert =
          c.reminders.state == ReminderSyncState.denied ||
          c.reminders.notCovered.isNotEmpty;
      return AppScaffold(
        controller: PrimaryScrollController.maybeOf(context),
        title: l10n.servers,
        actions: [
          AppNavButton.icon(
            hasReminderAlert
                ? Icons.notifications_active_outlined
                : Icons.notifications_none_rounded,
            key: const ValueKey('server-list-reminders'),
            tooltip: l10n.v2NavReminders,
            color: hasReminderAlert ? p.amber : null,
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => NotificationPage(controller: c)),
            ),
          ),
          AppNavButton.icon(
            Icons.more_horiz_rounded,
            key: const ValueKey('server-list-more'),
            tooltip: l10n.serverMoreActions,
            onPressed: openMore,
          ),
          AppNavButton.icon(
            Icons.add_rounded,
            key: const ValueKey('add-server'),
            primary: true,
            tooltip: l10n.serverAdd,
            onPressed: c.canMutate ? openAdd : null,
          ),
        ],
        slivers: [
          if (empty)
            _sliverOf([
              if (c.refreshFailed) RefreshFailureNotice(controller: c),
              ..._emptyLedger(context),
            ])
          else
            ..._ledger(context, all),
        ],
      );
    },
  );

  static Widget _sliverOf(List<Widget> children) =>
      SliverList(delegate: SliverChildListDelegate(children));

  List<Widget> _emptyLedger(BuildContext context) {
    final l10n = context.l10n;
    return [
      AppEmptyState(
        icon: Icons.dns_outlined,
        title: l10n.serverFirstTitle,
        message: l10n.serverFirstDescription,
        actions: [
          AppButton(
            label: l10n.serverAddFirst,
            icon: Icons.add_rounded,
            onPressed: c.canMutate ? openAdd : null,
          ),
          AppButton(
            label: l10n.serverViewDemo,
            kind: AppButtonKind.plain,
            onPressed: c.canMutate ? loadDemo : null,
          ),
        ],
      ),
    ];
  }

  List<Widget> _ledger(BuildContext context, List<ServerRecord> all) {
    final l10n = context.l10n;
    final p = context.palette;
    final summary = c.projection;
    final visible = summary.rows;
    final agenda = c.listState.filter == ServerFilter.pending;
    final searching = c.listState.search.trim().isNotEmpty;
    final today = c.today;
    final monthly = all.isNotEmpty ? FinanceScope.of(c, null).monthly : null;
    final showMonthlyAmount =
        monthly != null && monthly.covered > 0 && monthly.missingFx == 0;
    final partialMonthly =
        monthly != null && showMonthlyAmount && !monthly.complete;
    final big = MediaQuery.textScalerOf(context).scale(14) > 20;
    final hasDemo = all.any((s) => s.isDemo);
    final allTags = {
      for (final s in all) ...s.tags,
    }.toList()..sort();

    final groupLabel = c.listState.groupFilter == null
        ? l10n.serverGroup
        : c.groupName(c.listState.groupFilter, l10n: l10n);
    final sortShort = switch (c.listState.sort) {
      ServerSort.favorites => l10n.r22ListSortFavorites,
      ServerSort.due => l10n.r22ListSortDue,
      ServerSort.name => l10n.serverSortName,
      ServerSort.updated => l10n.r22ListSortUpdated,
    };

    final activeFilters = <String>[
      if (c.listState.groupFilter != null)
        c.groupName(c.listState.groupFilter, l10n: l10n),
      if (c.listState.tagFilter != null) '#${c.listState.tagFilter}',
      if (c.listState.dueFilter != DueFilter.all)
        switch (c.listState.dueFilter) {
          DueFilter.overdue => l10n.serverExpired,
          DueFilter.next30 => l10n.serverDueNext30,
          DueFilter.unknown => l10n.serverCostDateUnknown,
          DueFilter.all => l10n.serverAllStatuses,
        },
    ];

    final top = <Widget>[
      if (c.refreshFailed) RefreshFailureNotice(controller: c),
      if (monthly != null) ...[
        const SizedBox(height: 6),
        AppKpiStrip(
          items: [
            AppKpiItem(
              label: l10n.r21ServersOverdueShort,
              value: '${summary.overdue}',
              dotColor: summary.overdue > 0 ? p.red : p.text3,
              valueColor: summary.overdue > 0 ? p.red : null,
              highlighted: c.listState.dueFilter == DueFilter.overdue,
              semanticLabel: l10n.r21ServersOverdueSemantics(summary.overdue),
              onTap: () => toggleDue(DueFilter.overdue),
            ),
            AppKpiItem(
              label: l10n.uiServersDueSoon,
              value: '${summary.upcoming}',
              dotColor: summary.upcoming > 0 ? p.amberSolid : p.text3,
              valueColor: summary.upcoming > 0 ? p.amber : null,
              highlighted: c.listState.dueFilter == DueFilter.next30,
              semanticLabel: l10n.r21ServersDueSoonSemantics(summary.upcoming),
              onTap: () => toggleDue(DueFilter.next30),
            ),
            AppKpiItem(
              label: l10n.r20ServersMonthlyCost,
              value: showMonthlyAmount
                  ? '${monthly.formatted}${partialMonthly ? '*' : ''}'
                  : '—',
              dotColor: p.primary,
              semanticLabel: partialMonthly
                  ? '${l10n.r21ServersMonthlyKnownPart} ${monthly.formatted}'
                  : showMonthlyAmount
                  ? '${l10n.financeMonthlyReference} ${monthly.formatted}'
                  : '${l10n.financeMonthlyReference}. ${l10n.financeUnknownZeroNote}',
              onTap: widget.onOpenCosts,
            ),
          ],
        ),
        if (partialMonthly)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(
              '* ${l10n.r21ServersMonthlyKnownPart}',
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 11.5, color: p.amber),
            ),
          ),
      ],
      const SizedBox(height: 10),
      AppSearchField(
        key: const ValueKey('server-search'),
        controller: search,
        focusNode: _searchFocus,
        placeholder: big
            ? MaterialLocalizations.of(context).searchFieldLabel
            : l10n.r22ListSearch,
        onChanged: searchChanged,
      ),
      const SizedBox(height: 10),
      AppFilterBar(
        trailing: agenda
            ? null
            : Tooltip(
                message: c.listState.grouped
                    ? l10n.r25ListFlat
                    : l10n.r25ListGroup,
                child: Material(
                  color: c.listState.grouped ? p.primarySoft : p.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: c.listState.grouped ? p.primary : p.border,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('server-toggle-grouping'),
                    onTap: c.listState.toggleGrouping,
                    child: SizedBox(
                      width: 36,
                      height: 34,
                      child: Icon(
                        c.listState.grouped
                            ? Icons.folder_copy_rounded
                            : Icons.view_agenda_outlined,
                        size: 18,
                        color: c.listState.grouped ? p.primary : p.text2,
                      ),
                    ),
                  ),
                ),
              ),
        children: [
          AppFilterPill(
            key: const ValueKey('filter-cat-all'),
            label: '${l10n.serverAll} ${summary.total}',
            selected: c.listState.filter == ServerFilter.all,
            onTap: () => selectCategory(ServerFilter.all),
          ),
          AppFilterPill(
            key: const ValueKey('filter-cat-favorites'),
            label: '${l10n.serverFavorites} ${summary.favorites}',
            icon: Icons.star_rounded,
            selected: c.listState.filter == ServerFilter.favorites,
            onTap: () => selectCategory(ServerFilter.favorites),
          ),
          AppFilterPill(
            key: const ValueKey('filter-cat-due'),
            label: l10n.v2FilterDueSchedule,
            icon: Icons.event_outlined,
            selected: c.listState.filter == ServerFilter.pending,
            onTap: () => selectCategory(ServerFilter.pending),
          ),
          AppFilterPill(
            key: const ValueKey('server-filter-group'),
            label: groupLabel,
            dropdown: true,
            selected: c.listState.groupFilter != null,
            onTap: _pickGroup,
          ),
          if (allTags.isNotEmpty || c.listState.tagFilter != null)
            AppFilterPill(
              key: const ValueKey('server-filter-tag'),
              label: c.listState.tagFilter == null
                  ? l10n.v2FilterTag
                  : '#${c.listState.tagFilter}',
              dropdown: true,
              selected: c.listState.tagFilter != null,
              onTap: () => _pickTag(allTags),
            ),
          if (summary.unknown > 0 || c.listState.dueFilter == DueFilter.unknown)
            AppFilterPill(
              key: const ValueKey('server-filter-due-unknown'),
              label: l10n.serverCostDateUnknown,
              selected: c.listState.dueFilter == DueFilter.unknown,
              onTap: () => toggleDue(DueFilter.unknown),
            ),
          Tooltip(
            message: l10n.serverSort,
            child: AppFilterPill(
              key: const ValueKey('server-sort'),
              label: sortShort,
              icon: Icons.swap_vert_rounded,
              dropdown: true,
              onTap: _pickSort,
            ),
          ),
        ],
      ),
      if (hasDemo && !searching && c.canMutate) ...[
        const SizedBox(height: 10),
        AppBanner(
          key: const ValueKey('demo-clear-banner'),
          tone: AppTone.blue,
          icon: Icons.science_outlined,
          text: '${l10n.serverDemo} · ${l10n.v2ClearDemo}',
          onTap: _clearDemo,
        ),
      ],
      if (activeFilters.isNotEmpty || searching)
        Padding(
          key: const ValueKey('server-filter-state'),
          padding: const EdgeInsets.fromLTRB(20, 8, 12, 2),
          child: Row(
            children: [
              Icon(Icons.filter_alt_outlined, size: 15, color: p.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (activeFilters.isNotEmpty)
                      Text(
                        activeFilters.join(' · '),
                        style: TextStyle(fontSize: 13, color: p.text2),
                      ),
                    if (searching)
                      Text(
                        l10n.r25ListMatches(visible.length),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                        ),
                      ),
                  ],
                ),
              ),
              if (visible.isNotEmpty)
                TextButton(
                  key: const ValueKey('server-clear-filters'),
                  onPressed: clearFilters,
                  child: Text(l10n.serverClearFilters),
                ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      if (visible.isEmpty && agenda && all.isNotEmpty)
        AppEmptyState(
          compact: true,
          title: l10n.r22ListNoDue,
          message: summary.nextDate == null
              ? l10n.r22ListOther
              : l10n.r22ListNext('${summary.nextDate}'),
          actions: [
            AppButton(
              key: const ValueKey('server-view-all'),
              label: l10n.r22ListViewAll,
              kind: AppButtonKind.tonal,
              compact: true,
              onPressed: () => selectCategory(ServerFilter.all),
            ),
          ],
        )
      else if (visible.isEmpty)
        AppEmptyState(
          compact: true,
          kind: all.isEmpty ? AppEmptyKind.nothing : AppEmptyKind.noResults,
          title: all.isEmpty ? l10n.serverNoUnarchived : l10n.serverNoMatches,
          message: c.archived.isEmpty ? null : l10n.serverNoMatchesHelp,
          actions: [
            if (all.isNotEmpty)
              AppButton(
                key: const ValueKey('server-empty-clear-filters'),
                label: l10n.serverClearFilters,
                kind: AppButtonKind.tonal,
                compact: true,
                onPressed: clearFilters,
              ),
          ],
        ),
    ];

    Widget row(ServerRecord record, int i, int count) => AppGroupedRow(
      first: i == 0,
      last: i == count - 1,
      inset: big
          ? 16
          : agenda
          ? 74
          : 70,
      child: ServerRow(
        key: ValueKey('server-row:${record.id}'),
        record: record,
        agenda: agenda,
        match: summary.matches[record.id],
        controller: c,
      ),
    );
    Widget rows(int offset, int count) => SliverList.builder(
      itemCount: count,
      itemBuilder: (context, i) => row(visible[offset + i], i, count),
    );
    Widget heading(String title, int count, String note) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 12, 22, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(l10n.r25ListCount(count), style: context.footnoteStyle),
                ],
              ),
            ),
            Text(note, style: context.footnoteStyle),
          ],
        ),
      ),
    );

    final split = summary.laterStart;
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: top,
        ),
      ),
      if (!agenda && visible.isNotEmpty)
        if (c.listState.grouped)
          _groupedDirectory(context, summary, searching, row)
        else
          rows(0, visible.length),
      if (agenda && summary.overdue > 0) ...[
        heading(l10n.serverExpired, summary.overdue, l10n.r22ListVerify),
        rows(0, summary.overdue),
      ],
      if (split != null) ...[
        heading(
          l10n.r25ListWeek,
          split - summary.overdue,
          l10n.r22ListUntil('${today.addDays(6)}'),
        ),
        rows(summary.overdue, split - summary.overdue),
        heading(
          l10n.r25ListLater,
          visible.length - split,
          l10n.r25ListRange('${today.addDays(7)}', '${today.addDays(29)}'),
        ),
        rows(split, visible.length - split),
      ] else if (agenda && summary.upcoming > 0) ...[
        heading(
          l10n.r22ListUpcoming,
          summary.upcoming,
          l10n.r22ListUntil('${today.addDays(29)}'),
        ),
        rows(summary.overdue, summary.upcoming),
      ],
      if (agenda &&
          summary.unknown > 0 &&
          c.listState.dueFilter == DueFilter.all)
        SliverToBoxAdapter(
          child: AppSection(
            children: [
              Semantics(
                button: true,
                child: AppRow(
                  key: const ValueKey('server-agenda-missing'),
                  title: l10n.r22ListMissing,
                  value: '${summary.unknown}',
                  chevron: true,
                  onTap: () => toggleDue(DueFilter.unknown),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _groupedDirectory(
    BuildContext context,
    ServerListProjection projection,
    bool searching,
    Widget Function(ServerRecord, int, int) buildRow,
  ) {
    final p = context.palette;
    final l10n = context.l10n;
    final key = (
      projection,
      c.groups,
      searching ? null : c.listState.collapseRevision,
    );
    var index = _groupedIndex;
    if (index == null || index.key != key) {
      index = _groupedIndex = _GroupedIndex(key, c.listState);
    }
    return SliverList.builder(
      itemCount: index.items.length,
      itemBuilder: (context, i) {
        final (groupId, rowIndex) = index!.items[i];
        final records = index.buckets[groupId]!;
        if (rowIndex != null) {
          return buildRow(records[rowIndex], rowIndex, records.length);
        }
        final name = index.names[groupId] ?? l10n.ungrouped;
        final expanded = searching || !c.listState.isCollapsed(groupId);
        return Padding(
          padding: EdgeInsets.fromLTRB(22, i == 0 ? 4 : 16, 18, 6),
          child: Semantics(
            button: !searching,
            expanded: expanded,
            child: InkWell(
              key: ValueKey('server-group-header:$groupId'),
              borderRadius: BorderRadius.circular(8),
              onTap: searching ? null : () => c.listState.toggleGroup(groupId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.folder_outlined,
                      size: 16,
                      color: p.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                    ),
                    Text(
                      l10n.r25ListCount(records.length),
                      style: context.footnoteStyle,
                    ),
                    if (!searching) ...[
                      const SizedBox(width: 4),
                      AppDisclosureIcon(expanded: expanded),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GroupedIndex {
  final (ServerListProjection, List<ServerGroup>, int?) key;
  final names = <String, String?>{};
  final buckets = <String, List<ServerRecord>>{};
  final items = <(String, int?)>[];

  _GroupedIndex(this.key, ServerListState state) {
    final (projection, groups, collapseRevision) = key;
    for (final group in groups) {
      names[group.id] = group.name;
    }
    names[''] = null;
    for (final record in projection.rows) {
      final id = names.containsKey(record.groupId) ? record.groupId! : '';
      (buckets[id] ??= []).add(record);
    }
    for (final id in names.keys) {
      final records = buckets[id];
      if (records == null) continue;
      items.add((id, null));
      if (collapseRevision != null && state.isCollapsed(id)) continue;
      for (var i = 0; i < records.length; i++) {
        items.add((id, i));
      }
    }
  }
}
