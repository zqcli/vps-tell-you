import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../finance/finance_snapshot.dart';
import '../core/value_types.dart';
import '../l10n/generated/app_localizations.dart';
import '../providers/provider_pages.dart';
import '../data/ledger_store.dart';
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
  _ServerSummary? _summary;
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
      ],
    );
  }

  @override
  void initState() {
    super.initState();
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

  Future<void> openFilters(int pendingCount) async {
    final result = await showAppSheet<_FilterResult>(
      context,
      title: context.l10n.serverFilterTitle,
      builder: (_) => _FilterSheet(controller: c, pendingCount: pendingCount),
    );
    if (result == null) return;
    if (result.pending) {
      selectCategory(ServerFilter.pending);
      return;
    }
    c.listState.updateFilters(
      category: ServerFilter.all,
      due: result.due,
      order: result.sort,
    );
    c.listState.setGroup(result.group);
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
    if (picked != null) {
      c.listState.updateFilters(order: picked);
    }
  }

  void selectCategory(ServerFilter category) {
    c.listState.setGroup(null);
    c.listState.updateFilters(category: category);
  }

  void selectDue(DueFilter due) {
    c.listState.setGroup(null);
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
          if (empty)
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
    final visible = c.visible;
    final today = c.today;
    final cached = _summary;
    final summary =
        cached != null &&
            identical(cached.records, all) &&
            cached.today == today
        ? cached
        : _summary = _ServerSummary(all, today);
    final filterCount =
        (c.listState.groupFilter != null ? 1 : 0) +
        (c.listState.dueFilter != DueFilter.all ? 1 : 0);
    final showStats =
        c.listState.filter == ServerFilter.all &&
        c.listState.groupFilter == null &&
        c.listState.search.isEmpty &&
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
      if (c.listState.filter == ServerFilter.favorites) l10n.serverFavorites,
      if (c.listState.filter == ServerFilter.pending)
        l10n.serverExpiryNeedsCheck,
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
                  _sortLabel(l10n, c.listState.sort),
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
      ServerFilter.all: '${l10n.serverAll} ${all.length}',
      ServerFilter.favorites: '${l10n.serverFavorites} ${summary.favorites}',
    };
    Widget segment({required bool multiline}) => AppSegmented<ServerFilter>(
      key: const ValueKey('server-category'),
      margin: EdgeInsets.zero,
      maxLines: multiline ? 2 : 1,
      options: categories,
      // A group or the independent pending view must not highlight "All".
      value: c.listState.groupFilter != null
          ? ServerFilter.pending
          : c.listState.filter,
      onChanged: selectCategory,
    );
    final more = IconButton(
      key: const ValueKey('server-list-more'),
      tooltip: l10n.serverMoreActions,
      icon: const Icon(Icons.more_horiz_rounded),
      color: p.text2,
      onPressed: openMore,
    );
    final top = [
      if (c.refreshFailed) RefreshFailureNotice(controller: c),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
        child: Row(
          children: [
            Expanded(
              child: AppSearchField(
                key: const ValueKey('server-search'),
                margin: EdgeInsets.zero,
                controller: search,
                placeholder: l10n.serverSearchHint,
                onChanged: (value) => c.listState.updateFilters(query: value),
              ),
            ),
            IconButton(
              key: const ValueKey('server-filter'),
              tooltip: l10n.serverFilterLabel(
                filterCount > 0 ? l10n.serverFilterSelectedSuffix : '',
              ),
              icon: const Icon(Icons.tune_rounded),
              color: filterCount > 0 ? p.primary : p.text,
              onPressed: () => openFilters(summary.pending),
            ),
          ],
        ),
      ),
      if (monthly != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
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
                    value: '${summary.pending - summary.overdue}',
                    semanticLabel: l10n.r21ServersDueSoonSemantics(
                      summary.pending - summary.overdue,
                    ),
                    valueColor: summary.pending - summary.overdue > 0
                        ? p.amber
                        : null,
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
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: LayoutBuilder(
          builder: (context, box) {
            // The segment receives 5/9 of the row after More (48pt) and the
            // 8pt gap; each half has 2pt outer and 6pt label insets plus
            // Cupertino's 0.5pt divider allowance.
            final style = DefaultTextStyle.of(context).style.merge(
              TextStyle(
                fontSize: 13.5,
                fontWeight: MediaQuery.boldTextOf(context)
                    ? FontWeight.w700
                    : FontWeight.w600,
              ),
            );
            var widestLabel = 0.0;
            for (final label in categories.values) {
              final painter = TextPainter(
                text: TextSpan(text: label, style: style),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
                maxLines: 1,
              )..layout();
              if (painter.width > widestLabel) widestLabel = painter.width;
              painter.dispose();
            }
            widestLabel *= 1.02;
            final rowLabelWidth = (box.maxWidth - 56) * 5 / 9 / 2 - 14.5;
            final fullLabelWidth = box.maxWidth / 2 - 14.5;
            final stack =
                big || box.maxWidth < 320 || widestLabel > rowLabelWidth;
            final multiline =
                big || widestLabel > (stack ? fullLabelWidth : rowLabelWidth);
            final category = segment(multiline: multiline);
            if (stack) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  category,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(child: sortButton),
                      more,
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(flex: 5, child: category),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: sortButton,
                  ),
                ),
                more,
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
              TextButton(
                key: const ValueKey('server-clear-filters'),
                onPressed: clearFilters,
                child: Text(l10n.serverClearFilters),
              ),
            ],
          ),
        ),
      if (visible.isEmpty)
        AppEmptyState(
          compact: true,
          kind: all.isEmpty ? AppEmptyKind.nothing : AppEmptyKind.noResults,
          title: all.isEmpty ? l10n.serverNoUnarchived : l10n.serverNoMatches,
          message: l10n.serverNoMatchesHelp,
          actions: [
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
    return [
      _sliverOf(top),
      if (visible.isNotEmpty)
        SliverList.builder(
          itemCount: visible.length,
          itemBuilder: (context, i) => AppGroupedRow(
            first: i == 0,
            last: i == visible.length - 1,
            inset: big ? 16 : 70,
            child: ServerRow(
              key: ValueKey('server-row:${visible[i].id}'),
              record: visible[i],
              controller: c,
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 10, 32, 0),
          child: Text(
            l10n.uiServersRowHint,
            textAlign: TextAlign.center,
            style: context.footnoteStyle,
          ),
        ),
      ),
    ];
  }
}

class _FilterResult {
  const _FilterResult(this.group, this.due, this.sort, {this.pending = false});
  final String? group;
  final DueFilter due;
  final ServerSort sort;
  final bool pending;
}

/// Group / due-status chips and sort rows. Nothing reaches the controller
/// until "Show N" is pressed.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.controller, required this.pendingCount});
  final LedgerController controller;
  final int pendingCount;
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late String? group = widget.controller.listState.groupFilter;
  late DueFilter due = widget.controller.listState.dueFilter;
  late ServerSort sort = widget.controller.listState.sort;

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
    final p = context.palette;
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
        AppSection(
          topSpacing: 4,
          children: [
            AppRow(
              key: const ValueKey('server-pending-shortcut'),
              title: l10n.serverExpiryNeedsCheck,
              value: '${widget.pendingCount}',
              chevron: true,
              onTap: () => Navigator.pop(
                context,
                _FilterResult(group, due, sort, pending: true),
              ),
            ),
          ],
        ),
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
        AppSection(
          header: l10n.serverSort,
          children: [
            for (final option in ServerSort.values)
              AppRow(
                key: ValueKey('server-filter-sort:${option.name}'),
                title: _sortLabel(l10n, option),
                trailing: option == sort
                    ? Icon(Icons.check_rounded, size: 22, color: p.primary)
                    : null,
                onTap: () => setState(() => sort = option),
              ),
          ],
        ),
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
                    sort = ServerSort.favorites;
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
                      Navigator.pop(context, _FilterResult(group, due, sort)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Counts shared by the category controls and summary, once per ledger/date.
class _ServerSummary {
  _ServerSummary(this.records, this.today) {
    for (final server in records) {
      if (server.favorite) favorites++;
      final due = server.billing == BillingKind.prepaid ? server.dueDate : null;
      if (due == null) continue;
      final days = today.daysUntil(due);
      if (days < 30) pending++;
      if (days < 0) overdue++;
    }
  }
  final List<ServerRecord> records;
  final LedgerDate today;
  int favorites = 0, pending = 0, overdue = 0;
}
