import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../finance/finance_snapshot.dart';
import '../l10n/locale_preference.dart';
import 'ledger_controller.dart';
import 'refresh_failure_notice.dart';
import 'server_list_state.dart';
import 'server_record.dart';

/// Top section of [ServerList]: KPI strip, search bar, filter pills, demo
/// banner, active filter summary and empty-state feedback.
class ServerListHeader extends StatelessWidget {
  const ServerListHeader({
    super.key,
    required this.controller,
    required this.all,
    required this.summary,
    required this.searchController,
    required this.searchFocus,
    required this.onSearchChanged,
    required this.onSelectCategory,
    required this.onToggleDue,
    required this.onPickGroup,
    required this.onPickTag,
    required this.onPickSort,
    required this.onClearFilters,
    required this.onClearDemo,
    this.onOpenCosts,
  });

  final LedgerController controller;
  final List<ServerRecord> all;
  final ServerListProjection summary;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<ServerFilter> onSelectCategory;
  final ValueChanged<DueFilter> onToggleDue;
  final VoidCallback onPickGroup;
  final ValueChanged<List<String>> onPickTag;
  final VoidCallback onPickSort;
  final VoidCallback onClearFilters;
  final VoidCallback onClearDemo;
  final VoidCallback? onOpenCosts;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final l10n = context.l10n;
    final p = context.palette;
    final visible = summary.rows;
    final agenda = c.listState.filter == ServerFilter.pending;
    final searching = c.listState.search.trim().isNotEmpty;
    final monthly = all.isNotEmpty ? FinanceScope.of(c, null).monthly : null;
    final showMonthlyAmount =
        monthly != null && monthly.covered > 0 && monthly.missingFx == 0;
    final partialMonthly =
        monthly != null && showMonthlyAmount && !monthly.complete;
    final big = MediaQuery.textScalerOf(context).scale(14) > 20;
    final hasDemo = all.any((s) => s.isDemo);
    final allTags = c.activeTags;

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (c.refreshFailed) RefreshFailureNotice(controller: c),
        if (c.viewPreferencesSaveFailed)
          PreferencesSaveFailureNotice(controller: c),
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
                onTap: () => onToggleDue(DueFilter.overdue),
              ),
              AppKpiItem(
                label: l10n.uiServersDueSoon,
                value: '${summary.upcoming}',
                dotColor: summary.upcoming > 0 ? p.amberSolid : p.text3,
                valueColor: summary.upcoming > 0 ? p.amber : null,
                highlighted: c.listState.dueFilter == DueFilter.next30,
                semanticLabel: l10n.r21ServersDueSoonSemantics(
                  summary.upcoming,
                ),
                onTap: () => onToggleDue(DueFilter.next30),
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
                onTap: onOpenCosts,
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
          controller: searchController,
          focusNode: searchFocus,
          placeholder: big
              ? MaterialLocalizations.of(context).searchFieldLabel
              : l10n.r22ListSearch,
          onChanged: onSearchChanged,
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
              onTap: () => onSelectCategory(ServerFilter.all),
            ),
            AppFilterPill(
              key: const ValueKey('filter-cat-favorites'),
              label: '${l10n.serverFavorites} ${summary.favorites}',
              icon: Icons.star_rounded,
              selected: c.listState.filter == ServerFilter.favorites,
              onTap: () => onSelectCategory(ServerFilter.favorites),
            ),
            AppFilterPill(
              key: const ValueKey('filter-cat-due'),
              label: l10n.v2FilterDueSchedule,
              icon: Icons.event_outlined,
              selected: c.listState.filter == ServerFilter.pending,
              onTap: () => onSelectCategory(ServerFilter.pending),
            ),
            AppFilterPill(
              key: const ValueKey('server-filter-group'),
              label: groupLabel,
              dropdown: true,
              selected: c.listState.groupFilter != null,
              onTap: onPickGroup,
            ),
            if (allTags.isNotEmpty || c.listState.tagFilter != null)
              AppFilterPill(
                key: const ValueKey('server-filter-tag'),
                label: c.listState.tagFilter == null
                    ? l10n.v2FilterTag
                    : '#${c.listState.tagFilter}',
                dropdown: true,
                selected: c.listState.tagFilter != null,
                onTap: () => onPickTag(allTags),
              ),
            if (summary.unknown > 0 ||
                c.listState.dueFilter == DueFilter.unknown)
              AppFilterPill(
                key: const ValueKey('server-filter-due-unknown'),
                label: l10n.serverCostDateUnknown,
                selected: c.listState.dueFilter == DueFilter.unknown,
                onTap: () => onToggleDue(DueFilter.unknown),
              ),
            Tooltip(
              message: l10n.serverSort,
              child: AppFilterPill(
                key: const ValueKey('server-sort'),
                label: sortShort,
                icon: Icons.swap_vert_rounded,
                dropdown: true,
                onTap: onPickSort,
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
            onTap: onClearDemo,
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
                    onPressed: onClearFilters,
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
                onPressed: () => onSelectCategory(ServerFilter.all),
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
                  onPressed: onClearFilters,
                ),
            ],
          ),
      ],
    );
  }
}
