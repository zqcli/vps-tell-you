import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'finance_cards.dart';
import 'finance_detail_pages.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';

typedef FinanceDetailOpener =
    void Function(
      FinanceMetric metric, {
      String? vendor,
      String? sliceGroup,
      String? label,
    });

/// Overview sub-tab of Ledger:
/// 1. Monthly Reference Hero (+ Due Soon / Remaining Value shortcuts + honest coverage)
/// 2. Optional 1-row collapsible Health Issues banner
/// 3. Spending Breakdown (By provider / By group)
class FinanceOverviewTab extends StatelessWidget {
  const FinanceOverviewTab({
    super.key,
    required this.controller,
    required this.scope,
    required this.byVendor,
    required this.healthExpanded,
    required this.onToggleHealth,
    required this.onByVendorChanged,
    required this.onOpenDetail,
    required this.onOpenRenewals,
    required this.onOpenFx,
  });

  final LedgerController controller;
  final FinanceScope scope;
  final bool byVendor;
  final bool healthExpanded;
  final VoidCallback onToggleHealth;
  final ValueChanged<bool> onByVendorChanged;
  final FinanceDetailOpener onOpenDetail;
  final VoidCallback onOpenRenewals;
  final VoidCallback onOpenFx;

  Color _sliceColor(AppPalette p, int index) {
    final colors = [
      p.primary,
      p.teal,
      p.indigo,
      p.amberSolid,
      p.green,
      p.text3,
    ];
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final l10n = context.l10n;
    final p = context.palette;
    final monthly = scope.monthly;
    final totals = [monthly, scope.renewals, scope.paid, scope.value];
    final needsFx = totals.any((t) => t.missingFx > 0);
    final reviewCount = scope.dueForReview.length;
    final incompleteCount = scope.incomplete.length;
    final healthCount =
        (reviewCount > 0 ? 1 : 0) +
        (needsFx ? 1 : 0) +
        (incompleteCount > 0 ? 1 : 0);

    final approx = monthly.usesRate(c.fx) ? '${l10n.r25CostApprox} ' : '';
    final monthlyText = monthly.covered == 0
        ? (monthly.total == 0
              ? l10n.financeNoServersInRange
              : monthly.missingFx > 0
              ? l10n.r22CostNoFx(c.fx.displayCurrency)
              : l10n.r22CostNoMonthly)
        : '$approx${monthly.formatted}';
    final showFxOverview = totals.any((t) => t.usesRate(c.fx));

    String metricText(
      FinanceTotal t, {
      bool emptyIsUnknown = false,
      bool eligibilityUnknown = false,
    }) {
      if (t.covered == 0 && t.originals.isEmpty && t.total > 0) return '—';
      final raw = overviewAmount(t, emptyIsUnknown: emptyIsUnknown);
      final base = t.usesRate(c.fx) ? '${l10n.r25CostApprox} $raw' : raw;
      final partial =
          t.covered > 0 && (!t.complete || eligibilityUnknown) && raw != '—';
      return partial ? '$base*' : base;
    }

    String metricLabel(
      String base,
      FinanceTotal t, {
      bool eligibilityUnknown = false,
    }) {
      final known = t.knownPartLabel(
        l10n,
        eligibilityUnknown: eligibilityUnknown,
      );
      return known == null ? base : '$base · $known';
    }

    final heroSubNotes = <String>[
      if ((scope.renewals.total > 0 && !scope.renewals.complete) ||
          scope.renewalEligibilityUnknown)
        [
          l10n.uiServersDueSoon,
          if (scope.renewals.total > 0 && !scope.renewals.complete)
            scope.renewals.coverageLabel(l10n),
          if (scope.renewals.missingFx > 0)
            l10n.financeOriginalSubtotals(originalSubtotals(scope.renewals)),
          if (scope.renewalEligibilityUnknown) l10n.r21FinanceRenewalsUnknown,
        ].join(' · '),
      if (scope.value.total > 0 && !scope.value.complete)
        [
          l10n.uiFinanceTileRemaining,
          scope.value.coverageLabel(l10n),
          if (scope.value.missingFx > 0)
            l10n.financeOriginalSubtotals(originalSubtotals(scope.value)),
        ].join(' · '),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        AppHeroCard(
          key: const ValueKey('finance-summary'),
          onTap: () => onOpenDetail(FinanceMetric.monthly),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          [
                            l10n.financeMonthlyReference,
                            ?monthly.knownPartLabel(l10n),
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.heroMuted,
                          ),
                        ),
                        if (monthly.covered > 0 && !monthly.complete)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: p.heroBadgeBg,
                              borderRadius: AppRadius.pillShape,
                            ),
                            child: Text(
                              l10n.r22CostIncluded(
                                monthly.covered,
                                monthly.total,
                              ),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.heroBadgeFg,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: p.heroMuted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  monthlyText,
                  key: const ValueKey('metric-monthly'),
                  style: TextStyle(
                    fontSize: 34,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: p.heroFg,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              if (scope.includesMetered) ...[
                const SizedBox(height: 4),
                Text(
                  l10n.r22CostMetered,
                  style: TextStyle(fontSize: 12, color: p.heroMuted),
                ),
              ],
              if (monthly.missingFx > 0) ...[
                const SizedBox(height: 4),
                Text(
                  l10n.financeOriginalSubtotals(originalSubtotals(monthly)),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: p.heroMuted,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
              if (showFxOverview) ...[
                const SizedBox(height: 4),
                Text(
                  fxOverviewStatusText(l10n, c.fx, c.fxOrigin),
                  key: const ValueKey('finance-fx-status'),
                  style: TextStyle(fontSize: 11.5, color: p.heroMuted),
                ),
              ],
              const SizedBox(height: 14),
              AppMetricStrip(
                onGradient: true,
                metrics: [
                  AppMetric(
                    label: metricLabel(
                      l10n.uiServersDueSoon,
                      scope.renewals,
                      eligibilityUnknown: scope.renewalEligibilityUnknown,
                    ),
                    value: metricText(
                      scope.renewals,
                      emptyIsUnknown:
                          scope.records.isEmpty ||
                          scope.renewalEligibilityUnknown,
                      eligibilityUnknown: scope.renewalEligibilityUnknown,
                    ),
                    onTap: onOpenRenewals,
                  ),
                  AppMetric(
                    label: metricLabel(l10n.uiFinanceTileRemaining, scope.value),
                    value: metricText(scope.value, emptyIsUnknown: true),
                    onTap: () => onOpenDetail(FinanceMetric.value),
                  ),
                ],
              ),
              if (heroSubNotes.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final note in heroSubNotes)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      note,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: p.heroMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (healthCount > 0) ...[
          const SizedBox(height: 10),
          AppSection(
            topSpacing: 0,
            children: [
              AppRow(
                key: const ValueKey('finance-health-toggle'),
                icon: Icons.warning_amber_rounded,
                iconColor: AppTints.amber,
                title: l10n.v2LedgerHealthIssues(healthCount),
                trailing: AppDisclosureIcon(expanded: healthExpanded),
                onTap: onToggleHealth,
              ),
              if (healthExpanded) ...[
                if (reviewCount > 0)
                  AppRow(
                    key: const ValueKey('finance-fix-review'),
                    title: l10n.r22CostReview,
                    value: l10n.r22CostServers(reviewCount),
                    chevron: true,
                    onTap: () => onOpenDetail(FinanceMetric.dueReview),
                  ),
                if (needsFx)
                  AppRow(
                    key: const ValueKey('finance-fix-fx'),
                    title: l10n.r22CostFx,
                    chevron: true,
                    onTap: onOpenFx,
                  ),
                if (incompleteCount > 0)
                  AppRow(
                    key: const ValueKey('finance-fix-data'),
                    title: l10n.r22CostData,
                    value: l10n.r22CostServers(incompleteCount),
                    chevron: true,
                    onTap: () => onOpenDetail(FinanceMetric.incomplete),
                  ),
              ],
            ],
          ),
        ],
        if (scope.records.isNotEmpty) _distribution(context),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _distribution(BuildContext context) {
    final c = controller;
    final l10n = context.l10n;
    final p = context.palette;
    final monthly = scope.monthly;
    final entries = scope.slices(byVendor: byVendor);
    final ratios = monthly.convertedMinor.isZero
        ? null
        : [
            for (final slice in entries)
              (slice.total.convertedMinor / monthly.convertedMinor).toDouble(),
          ];
    final largeText = MediaQuery.textScalerOf(context).scale(13.5) > 20;
    return AppSection(
      header: l10n.financeMonthlyDistribution,
      margin: EdgeInsets.symmetric(horizontal: largeText ? 10 : 16),
      children: [
        Padding(
          padding: largeText
              ? const EdgeInsets.fromLTRB(8, 12, 8, 4)
              : const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSegmented<bool>(
                key: const ValueKey('finance-split'),
                margin: EdgeInsets.zero,
                maxLines: MediaQuery.textScalerOf(context).scale(1) > 1 ? 2 : 1,
                options: {
                  true: l10n.financeByVendor,
                  false: l10n.financeByGroup,
                },
                value: byVendor,
                onChanged: onByVendorChanged,
              ),
              if (ratios != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: FinanceStackBar(
                    ratios: ratios,
                    colors: [
                      for (var i = 0; i < entries.length; i++) _sliceColor(p, i),
                    ],
                  ),
                ),
            ],
          ),
        ),
        for (var i = 0; i < entries.length; i++)
          Builder(
            builder: (context) {
              final slice = entries[i];
              final label = byVendor
                  ? (slice.servers.isEmpty
                        ? slice.key
                        : financeProviderName(context, c, slice.servers.first))
                  : (slice.key == ''
                        ? l10n.financeUngrouped
                        : c.groupName(slice.key, l10n: l10n));
              final sliceVal = overviewAmount(slice.total);
              final sliceDisplay = slice.total.usesRate(c.fx)
                  ? '${l10n.r25CostApprox} $sliceVal'
                  : sliceVal;
              final sliceNotes = <String>[
                if (!slice.total.complete) slice.total.coverageLabel(l10n),
                if (slice.total.missingFx > 0 && slice.total.covered > 0)
                  l10n.financeOriginalSubtotals(originalSubtotals(slice.total)),
              ];
              return AppRow.custom(
                leading: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _sliceColor(p, i),
                    shape: BoxShape.circle,
                  ),
                ),
                chevron: true,
                onTap: () => onOpenDetail(
                  FinanceMetric.monthly,
                  vendor: byVendor ? slice.key : null,
                  sliceGroup: byVendor ? null : slice.key,
                  label: label,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 3,
                        children: [
                          Text(
                            l10n.financeSliceLabel(label, slice.servers.length),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: p.text,
                            ),
                          ),
                          Text(
                            sliceDisplay,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.text2,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ),
                      if (sliceNotes.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          sliceNotes.join(' · '),
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: p.text2,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
