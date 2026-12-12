import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/ledger_store.dart';
import '../finance/finance_snapshot.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers/provider_pages.dart';
import 'server_management_pages.dart';
import 'ledger_controller.dart';
import 'server_list_state.dart';
import 'refresh_failure_notice.dart';
import 'server_record.dart';
import 'server_add.dart';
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
    if (openingCloud) {
      return;
    }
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

  void openMore() {
    showAppActionMenu<void>(
      context,
      actions: [
        AppMenuAction(
          key: const ValueKey('manage-providers'),
          label: context.l10n.providerUiTitle,
          onPressed: openProviders,
        ),
        AppMenuAction(
          key: const ValueKey('manage-groups'),
          label: context.l10n.manageGroups,
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => GroupsPage(controller: c)),
          ),
        ),
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    c.listState.open(newEmptyLedger: c.store.isNewLedger && c.records.isEmpty);
    search = TextEditingController(text: c.listState.search);
  }

  @override
  void dispose() {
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
      if (mounted) {
        showFailure(context, error);
      }
    }
  }

  Future<void> openFilters() async {
    final result = await showAppSheet<_FilterResult>(
      context,
      title: context.l10n.serverFilterTitle,
      builder: (_) => _FilterSheet(controller: c),
    );
    if (result == null || !mounted) return;
    c.listState.applyPanel(result.group, result.due);
  }

  Future<void> openSort() async {
    final picked = await showAppSheet<ServerSort>(
      context,
      title: context.l10n.serverSort,
      builder: (sheetContext) {
        final p = sheetContext.palette;
        return AppSection(
          topSpacing: 4,
          children: [
            for (final sort in ServerSort.values)
              AppRow(
                key: ValueKey('server-sort:${sort.name}'),
                title: _sortLabel(sheetContext.l10n, sort),
                trailing: sort == c.listState.sort
                    ? Icon(Icons.check_rounded, size: 22, color: p.primary)
                    : null,
                onTap: () => Navigator.pop(sheetContext, sort),
              ),
          ],
        );
      },
    );
    if (mounted && picked != null) {
      c.listState.updateFilters(order: picked);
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
    if (searching) _beforeSearch = scroll.offset;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients) return;
      final position = scroll.position;
      position.jumpTo(
        (searching ? 0.0 : _beforeSearch).clamp(
          position.minScrollExtent,
          position.maxScrollExtent,
        ),
      );
    });
  }

  void selectDue(DueFilter due) {
    c.listState.updateFilters(category: ServerFilter.all, due: due);
  }

  void clearFilters() {
    search.clear();
    c.listState.resetFilters();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([c, c.listState]),
    builder: (context, _) {
      final l10n = context.l10n;
      final all = c.active;
      final empty = all.isEmpty && c.records.isEmpty;
      return AppScaffold(
        title: l10n.servers,
        actions: [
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
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
        child: Text(
          l10n.serverManualStartHelp,
          textAlign: TextAlign.center,
          style: context.footnoteStyle,
        ),
      ),
    ];
  }

  /// The ledger as slivers: the controls and stats above the list, then the
  /// rows (built lazily, only those on screen), then the hint.
  List<Widget> _ledger(BuildContext context, List<ServerRecord> all) {
    final l10n = context.l10n;
    final p = context.palette;
    final summary = c.projection;
    final visible = summary.rows;
    final agenda = c.listState.filter == ServerFilter.pending;
    final today = c.today;
    final filterCount =
        (c.listState.groupFilter != null ? 1 : 0) +
        (c.listState.dueFilter != DueFilter.all ? 1 : 0);
    final showStats =
        c.listState.filter != ServerFilter.favorites &&
        c.listState.groupFilter == null &&
        c.listState.search.trim().isEmpty &&
        c.listState.dueFilter == DueFilter.all;
    final monthly = showStats && all.isNotEmpty
        ? FinanceScope.of(c, null).monthly
        : null;
    final showMonthlyAmount =
        monthly != null && monthly.covered > 0 && monthly.missingFx == 0;
    final partialMonthly =
        monthly != null && showMonthlyAmount && !monthly.complete;
    final big = MediaQuery.textScalerOf(context).scale(14) > 20;
    final activeFilters = <String>[
      if (c.listState.search.trim().isNotEmpty &&
          c.listState.filter == ServerFilter.all &&
          c.listState.groupFilter == null)
        l10n.serverAllServers,
      if (c.listState.groupFilter != null)
        c.groupName(c.listState.groupFilter, l10n: l10n),
      if (c.listState.dueFilter != DueFilter.all)
        switch (c.listState.dueFilter) {
          DueFilter.overdue => l10n.serverExpired,
          DueFilter.next30 => l10n.serverDueNext30,
          DueFilter.unknown => l10n.serverCostDateUnknown,
          DueFilter.all => l10n.serverAllStatuses,
        },
    ];
    final sortLabel = switch (c.listState.sort) {
      ServerSort.favorites => l10n.r22ListSortFavorites,
      ServerSort.due => l10n.r22ListSortDue,
      ServerSort.name => l10n.serverSortName,
      ServerSort.updated => l10n.r22ListSortUpdated,
    };
    final sortButton = Tooltip(
      message: l10n.serverSort,
      child: InkWell(
        key: const ValueKey('server-sort'),
        borderRadius: BorderRadius.circular(8),
        onTap: openSort,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  sortLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: p.text2),
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.swap_vert_rounded, size: 18, color: p.text2),
            ],
          ),
        ),
      ),
    );
    final categories = {
      ServerFilter.pending: l10n.r22ListDue,
      ServerFilter.all: '${l10n.serverAll} ${summary.total}',
      ServerFilter.favorites: '${l10n.serverFavorites} ${summary.favorites}',
    };
    Widget segment(int lines) => AppSegmented<ServerFilter>(
      key: const ValueKey('server-category'),
      margin: EdgeInsets.zero,
      maxLines: lines,
      options: categories,
      value: c.listState.filter,
      onChanged: selectCategory,
    );
    final searchBar = Padding(
      key: const ValueKey('server-search-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: AppSearchField(
              key: const ValueKey('server-search'),
              margin: EdgeInsets.zero,
              controller: search,
              placeholder: big
                  ? MaterialLocalizations.of(context).searchFieldLabel
                  : l10n.r22ListSearch,
              onChanged: searchChanged,
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            key: const ValueKey('server-filter'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 44, height: 44),
            tooltip: l10n.serverFilterLabel(
              filterCount > 0 ? l10n.serverFilterSelectedSuffix : '',
            ),
            icon: const Icon(Icons.tune_rounded, size: 21),
            color: p.primary,
            onPressed: openFilters,
          ),
        ],
      ),
    );
    final top = [
      if (c.refreshFailed) RefreshFailureNotice(controller: c),
      if (monthly != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppMetricStrip(
                keepRow: true,
                metrics: [
                  AppMetric(
                    label: l10n.r21ServersOverdueShort,
                    value: '${summary.overdue}',
                    semanticLabel: l10n.r21ServersOverdueSemantics(
                      summary.overdue,
                    ),
                    valueColor: summary.overdue > 0 ? p.red : null,
                    onTap: () => selectDue(DueFilter.overdue),
                  ),
                  AppMetric(
                    label: l10n.uiServersDueSoon,
                    value: '${summary.upcoming}',
                    semanticLabel: l10n.r21ServersDueSoonSemantics(
                      summary.upcoming,
                    ),
                    valueColor: summary.upcoming > 0 ? p.amber : null,
                    onTap: () => selectDue(DueFilter.next30),
                  ),
                  AppMetric(
                    label: l10n.r20ServersMonthlyCost,
                    value: showMonthlyAmount ? monthly.formatted : '—',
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
                  padding: const EdgeInsets.only(top: 6),
                  child: ExcludeSemantics(
                    child: Text(
                      l10n.r21ServersMonthlyKnownPart,
                      textAlign: TextAlign.end,
                      style: TextStyle(fontSize: 12.5, color: p.amber),
                    ),
                  ),
                ),
            ],
          ),
        ),
      searchBar,
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: LayoutBuilder(
          builder: (context, box) {
            final style = DefaultTextStyle.of(context).style.merge(
              TextStyle(
                fontSize: 13.5,
                fontWeight: MediaQuery.boldTextOf(context)
                    ? FontWeight.w700
                    : FontWeight.w600,
              ),
            );
            double measure(String label) {
              final painter = TextPainter(
                text: TextSpan(text: label, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout();
              final width = painter.width;
              painter.dispose();
              return width * 1.02;
            }

            final widestLabel = categories.values
                .map(measure)
                .reduce((a, b) => a > b ? a : b);
            final segmentWidth = (widestLabel + 15) * categories.length;
            final stack =
                big || segmentWidth + measure(sortLabel) + 30 > box.maxWidth;
            final category = segment(
              segmentWidth > box.maxWidth ? (big ? 3 : 2) : 1,
            );
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  category,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: sortButton,
                  ),
                ],
              );
            }
            return Row(
              children: [
                SizedBox(width: segmentWidth, child: category),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: sortButton,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      if (activeFilters.isNotEmpty)
        Padding(
          key: const ValueKey('server-filter-state'),
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 6),
          child: Row(
            children: [
              Icon(Icons.filter_alt_outlined, size: 16, color: p.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  activeFilters.join(' · '),
                  style: TextStyle(fontSize: 13, color: p.text2),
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
      if (visible.isEmpty && agenda && showStats && all.isNotEmpty)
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
          message: l10n.serverNoMatchesHelp,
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
    Widget rows(int offset, int count) => SliverList.builder(
      itemCount: count,
      itemBuilder: (context, i) => AppGroupedRow(
        first: i == 0,
        last: i == count - 1,
        inset: big
            ? 16
            : agenda
            ? 74
            : 70,
        child: ServerRow(
          key: ValueKey('server-row:${visible[offset + i].id}'),
          record: visible[offset + i],
          agenda: agenda,
          controller: c,
        ),
      ),
    );
    Widget heading(String title, String note) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  color: p.text,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(note, style: context.footnoteStyle),
          ],
        ),
      ),
    );
    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: top,
        ),
      ),
      if (!agenda && visible.isNotEmpty) rows(0, visible.length),
      if (agenda && summary.overdue > 0) ...[
        heading(l10n.serverExpired, l10n.r22ListVerify),
        rows(0, summary.overdue),
      ],
      if (agenda && summary.upcoming > 0) ...[
        heading(
          l10n.r22ListUpcoming,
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
              AppRow(
                key: const ValueKey('server-agenda-missing'),
                title: l10n.r22ListMissing,
                value: '${summary.unknown}',
                chevron: true,
                onTap: () => selectDue(DueFilter.unknown),
              ),
            ],
          ),
        ),
      if (visible.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(32, 10, 32, 0),
            child: Text(
              agenda ? l10n.r22ListOther : l10n.uiServersRowHint,
              textAlign: TextAlign.center,
              style: context.footnoteStyle,
            ),
          ),
        ),
    ];
  }
}

class _FilterResult {
  const _FilterResult(this.group, this.due);
  final String? group;
  final DueFilter due;
}

/// Group / due-status chips. Nothing reaches the controller
/// until "Show N" is pressed.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.controller});
  final LedgerController controller;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? group = widget.controller.listState.groupFilter;
  late DueFilter due = widget.controller.listState.dueFilter;

  /// Result count with the pending selection.
  int get count => widget.controller.countMatching(group: group, due: due);

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 12, 16, 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: context.palette.text2),
    ),
  );

  Widget _chips(List<Widget> chips) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(spacing: 8, runSpacing: 8, children: chips),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final c = widget.controller;
    final dues = [
      (DueFilter.all, l10n.serverAllStatuses),
      (DueFilter.overdue, l10n.serverExpired),
      (DueFilter.next30, l10n.serverDueNext30),
      (DueFilter.unknown, l10n.serverCostDateUnknown),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _label(l10n.serverGroup),
        _chips([
          AppChip(
            key: const ValueKey('server-filter-group-all'),
            label: l10n.serverAllGroups,
            selected: group == null,
            onTap: () => setState(() => group = null),
          ),
          for (final g in c.groups)
            AppChip(
              key: ValueKey('server-filter-group:${g.id}'),
              label: g.name,
              selected: group == g.id,
              onTap: () => setState(() => group = g.id),
            ),
          AppChip(
            key: const ValueKey('server-filter-group-ungrouped'),
            label: l10n.ungrouped,
            selected: group == '',
            onTap: () => setState(() => group = ''),
          ),
        ]),
        _label(l10n.serverDueStatus),
        _chips([
          for (final (value, label) in dues)
            AppChip(
              key: ValueKey('server-filter-due:${value.name}'),
              label: label,
              wrap: true,
              selected: due == value,
              onTap: () => setState(() => due = value),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: AppButton(
                  key: const ValueKey('server-filter-reset'),
                  label: l10n.uiServersReset,
                  kind: AppButtonKind.tonal,
                  expand: true,
                  onPressed: () => setState(() {
                    group = null;
                    due = DueFilter.all;
                  }),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: AppButton(
                  key: const ValueKey('server-filter-apply'),
                  label: l10n.uiServersShowCount(count),
                  expand: true,
                  onPressed: () =>
                      Navigator.pop(context, _FilterResult(group, due)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
