import 'package:flutter/material.dart';

import '../l10n/locale_preference.dart';
import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import 'calculator_page.dart';
import 'finance_cards.dart';
import 'finance_detail_pages.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';
import 'fx_page.dart';
import 'payment_pages.dart';

/// The ⓘ sheet of the Costs pages: how the numbers are calculated.
void showFinanceRules(BuildContext context, {bool groupScoped = false}) =>
    showAppSheet<void>(
      context,
      builder: (context) {
        final l10n = context.l10n;
        final p = context.palette;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(
                l10n.financeRulesTitle,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: p.text,
                ),
              ),
            ),
            AppCard(
              child: Text(
                l10n.financeRulesBody,
                style: TextStyle(fontSize: 14, height: 1.65, color: p.text),
              ),
            ),
            FinanceNote(
              groupScoped
                  ? l10n.financeGroupDistributionNote
                  : l10n.financeDistributionNote,
            ),
            FinanceNote(l10n.financeUnknownZeroNote),
            const SizedBox(height: 16),
          ],
        );
      },
    );

class FinancePage extends StatefulWidget {
  const FinancePage({super.key, required this.controller});
  final LedgerController controller;
  @override
  State<FinancePage> createState() => FinancePageState();
}

class FinancePageState extends State<FinancePage> {
  String? _groupId;

  void showAllGroups() {
    if (_groupId != null) setState(() => _groupId = null);
  }

  bool byVendor = true;
  bool calculatorOpen = false;
  int forecastIndex = 0;

  Future<void> openCalculator() async {
    if (calculatorOpen) return;
    calculatorOpen = true;
    try {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => CalculatorPage(controller: widget.controller),
        ),
      );
    } finally {
      calculatorOpen = false;
    }
  }

  Future<void> openFx() => showAppModal<void>(
    context,
    builder: (_) => FxPage(controller: widget.controller),
  );

  void open(WidgetBuilder builder) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: builder));

  void detail(
    FinanceMetric metric, {
    String? vendor,
    String? sliceGroup,
    String? label,
  }) => open(
    (_) => FinanceDetailPage(
      controller: widget.controller,
      metric: metric,
      groupId: sliceGroup ?? _groupId,
      vendor: vendor,
      label: label,
    ),
  );

  Future<void> showScopeAndCurrency() async {
    final c = widget.controller;
    final initialCurrency = c.fx.displayCurrency;
    var currency = initialCurrency;
    var groupId = _groupId;
    // Keep the current group in view on opening, without moving rows on tap.
    final groups = [...c.groups];
    final current = groups.indexWhere((g) => g.id == groupId);
    if (current > 0) groups.insert(0, groups.removeAt(current));

    final applied = await showAppSheet<bool>(
      context,
      title: context.l10n.r21FinanceScopeCurrency,
      scrollable: false,
      builder: (_) => StatefulBuilder(
        builder: (context, update) {
          final l10n = context.l10n;
          Widget groupRow(String? id, String label) {
            final key = id == '' ? 'none' : id ?? 'all';
            final selected = id == groupId;
            return Semantics(
              selected: selected,
              inMutuallyExclusiveGroup: true,
              child: AppRow(
                key: ValueKey('finance-group-$key'),
                title: label,
                trailing: selected
                    ? Icon(Icons.check_rounded, color: context.palette.primary)
                    : null,
                onTap: () => update(() => groupId = id),
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: CustomScrollView(
                  key: const ValueKey('finance-filter-list'),
                  shrinkWrap: true,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Semantics(
                        label: l10n.financeDisplayCurrency,
                        child: AppSegmented<String>(
                          key: const ValueKey('finance-currency'),
                          options: {
                            for (final code in Money.currencies) code: code,
                          },
                          value: currency,
                          onChanged: (value) => update(() => currency = value),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: FinanceNote(l10n.uiFinanceCurrencyNote),
                    ),
                    AppLazySections(
                      sections: [
                        AppListSection(
                          header: l10n.financeScope,
                          topSpacing: 16,
                          count: groups.length + 2,
                          itemBuilder: (_, index) {
                            if (index == 0) {
                              return groupRow(null, l10n.financeAllGroups);
                            }
                            if (index == 1) {
                              return groupRow('', l10n.financeUngrouped);
                            }
                            final group = groups[index - 2];
                            return groupRow(group.id, group.name);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: AppButton(
                  key: const ValueKey('finance-filter-apply'),
                  label: l10n.uiFormDone,
                  expand: true,
                  onPressed: () => Navigator.pop(context, true),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (applied != true || !mounted) return;
    final fx = c.fx;
    if (currency != initialCurrency && currency != fx.displayCurrency) {
      try {
        await c.saveFx(
          FxSettings(
            displayCurrency: currency,
            usdToCny: fx.usdToCny,
            eurToCny: fx.eurToCny,
            rateDate: fx.rateDate,
          ),
        );
      } catch (error) {
        if (mounted) showFailure(context, error);
        return;
      }
    }
    if (mounted && groupId != _groupId) setState(() => _groupId = groupId);
  }

  Future<void> showMore() => showAppActionMenu<void>(
    context,
    actions: [
      AppMenuAction(
        key: const ValueKey('finance-fx'),
        label: context.l10n.financeFxTitle,
        onPressed: openFx,
      ),
      AppMenuAction(
        key: const ValueKey('finance-rules'),
        label: context.l10n.financeCalculationRules,
        onPressed: () =>
            showFinanceRules(context, groupScoped: _groupId != null),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final l10n = context.l10n;
      if (_groupId != null &&
          _groupId != '' &&
          !c.groups.any((g) => g.id == _groupId)) {
        _groupId = null;
      }
      final groupId = _groupId;
      final scope = FinanceScope.of(c, groupId);
      final monthly = scope.monthly;
      final incomplete = scope.incomplete.length;
      final scopeLabel = groupId == null
          ? l10n.financeAllGroups
          : groupId == ''
          ? l10n.financeUngrouped
          : c.groupName(groupId, l10n: l10n);
      return AppScaffold(
        title: l10n.financeTitle,
        actions: [
          AppNavButton.icon(
            Icons.tune_rounded,
            key: const ValueKey('finance-filter'),
            tooltip: l10n.r21FinanceScopeCurrency,
            color: groupId == null ? null : context.palette.primary,
            onPressed: showScopeAndCurrency,
          ),
          AppNavButton.icon(
            Icons.more_horiz_rounded,
            key: const ValueKey('finance-more'),
            tooltip: l10n.serverMoreActions,
            onPressed: showMore,
          ),
        ],
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (c.refreshFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: RefreshFailureNotice(controller: c),
                  ),
                FinanceSummary(
                  monthly: monthly,
                  includesMetered: scope.includesMetered,
                  review: scope.dueForReview.length,
                  fx: c.fx,
                  incomplete: incomplete,
                  scopeLabel: groupId == null ? null : scopeLabel,
                  onMonthly: () => detail(FinanceMetric.monthly),
                  onReview: () => detail(FinanceMetric.dueReview),
                  onFx: openFx,
                  onIncomplete: () => detail(FinanceMetric.incomplete),
                ),
              ],
            ),
          ),
          SliverList(
            delegate: SliverChildListDelegate([
              _upcoming(context, c, scope),
              _tools(context, c, scope),
              if (scope.records.isNotEmpty) ...[
                _distribution(context, c, scope),
                _forecast(context, c, scope),
              ],
            ]),
          ),
        ],
      );
    },
  );

  Widget _upcoming(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
    final l10n = context.l10n;
    const previewCount = 3;
    final events = scope.events;
    void viewAll() =>
        open((_) => RenewalsPage(controller: c, groupId: scope.groupId));
    return AppSection(
      key: const ValueKey('finance-upcoming'),
      topSpacing: 12,
      children: [
        FinanceMetricRow(
          key: const ValueKey('metric-renewals'),
          label: events.isEmpty
              ? l10n.financeUpcomingRenewals
              : l10n.r22CostEvents(events.length),
          renewals: true,
          total: scope.renewals,
          fx: c.fx,
          emptyScope: scope.records.isEmpty,
          eligibilityUnknown: scope.renewalEligibilityUnknown,
          onTap: viewAll,
        ),
        for (final event in events.take(previewCount))
          FinanceRenewalRow(
            key: ValueKey('upcoming-${event.server.id}-${event.date}'),
            event: event,
            controller: c,
            onTap: () => openRenewal(context, c, event),
          ),
        if (events.length > previewCount)
          AppRow(
            key: const ValueKey('finance-renewals-all'),
            title: l10n.r23AllRenewals(events.length),
            center: true,
            onTap: viewAll,
          ),
      ],
    );
  }

  Widget _distribution(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
    final l10n = context.l10n;
    final p = context.palette;
    final monthly = scope.monthly;
    final entries = scope.slices(byVendor: byVendor);
    final largeText = MediaQuery.textScalerOf(context).scale(13.5) > 20;
    final ratios = monthly.convertedMinor.isZero
        ? null
        : [
            for (final slice in entries)
              (slice.total.convertedMinor / monthly.convertedMinor).toDouble(),
          ];
    return AppSection(
      header: l10n.financeMonthlyDistribution,
      children: [
        Padding(
          padding: largeText
              ? const EdgeInsets.fromLTRB(8, 12, 8, 4)
              : const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSegmented<bool>(
                key: const ValueKey('finance-split'),
                margin: EdgeInsets.zero,
                maxLines: largeText ? 2 : 1,
                options: {
                  true: l10n.financeByVendor,
                  false: l10n.financeByGroup,
                },
                value: byVendor,
                onChanged: (v) => setState(() => byVendor = v),
              ),
              if (ratios != null)
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 4),
                  child: FinanceStackBar(
                    ratios: ratios,
                    colors: [
                      for (var i = 0; i < entries.length; i++)
                        _sliceColor(p, i),
                    ],
                  ),
                ),
              for (var i = 0; i < entries.length; i++)
                _sliceRow(context, c, i, entries[i], ratios?[i]),
            ],
          ),
        ),
      ],
    );
  }

  /// Every provider or group keeps its own label and drilldown.
  static Color _sliceColor(AppPalette p, int index) {
    const ramp = [1.0, .74, .55, .4, .28];
    if (index >= ramp.length) return Color.alphaBlend(p.fill, p.bg);
    return Color.alphaBlend(p.primary.withValues(alpha: ramp[index]), p.bg);
  }

  Widget _sliceRow(
    BuildContext context,
    LedgerController c,
    int index,
    FinanceSlice slice,
    double? ratio,
  ) {
    final total = slice.total;
    final l10n = context.l10n;
    final p = context.palette;
    final label = byVendor
        ? financeProviderName(context, c, slice.servers.first)
        : c.groupName(slice.key, l10n: l10n);
    final partial = total.covered < total.total;
    return Column(
      children: [
        if (index > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 42),
            child: SizedBox(height: .5, child: ColoredBox(color: p.separator)),
          ),
        Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey(
              'finance-slice-${byVendor ? 'vendor' : 'group'}-${slice.key}',
            ),
            onTap: () => detail(
              FinanceMetric.monthly,
              vendor: byVendor ? slice.key : null,
              sliceGroup: byVendor ? null : slice.key,
              label: byVendor ? label : null,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: LayoutBuilder(
                builder: (context, box) {
                  final scale = MediaQuery.textScalerOf(context).scale(1);
                  final stacked = box.maxWidth < 320 * scale;
                  final figures = Wrap(
                    alignment: stacked
                        ? WrapAlignment.start
                        : WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        overviewAmount(total),
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      if (total.covered > 0 && ratio != null)
                        Text(
                          '${(ratio * 100).round()}%',
                          style: TextStyle(
                            fontSize: 13,
                            color: p.text2,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                    ],
                  );
                  return Row(
                    crossAxisAlignment: stacked
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(top: stacked ? 5 * scale : 0),
                        child: Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: _sliceColor(p, index),
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.financeSliceLabel(
                                label,
                                slice.servers.length,
                              ),
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.3,
                                color: p.text,
                              ),
                            ),
                            if (partial)
                              Text(
                                l10n.financeCoverage(
                                  total.covered,
                                  total.total,
                                  total.missingFx,
                                ),
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.3,
                                  color: p.text2,
                                ),
                              ),
                            if (stacked) ...[
                              const SizedBox(height: 4),
                              figures,
                            ],
                          ],
                        ),
                      ),
                      if (!stacked) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .48,
                          ),
                          child: figures,
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _forecast(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
    final l10n = context.l10n;
    final forecast = scope.forecast;
    final selected = forecast[forecastIndex.clamp(0, forecast.length - 1)];
    return AppSection(
      header: l10n.financeSixMonthTitle,
      children: [
        FinanceForecastChart(
          forecast: forecast,
          selected: forecast.indexOf(selected),
          eligibilityUnknown: scope.renewalEligibilityUnknown,
          emptyScope: scope.records.isEmpty,
          onSelect: (i) => setState(() => forecastIndex = i),
        ),
        AppRow(
          key: const ValueKey('forecast-open'),
          title: l10n.financeRenewalsMonthTitle(
            selected.month.year,
            selected.month.month,
          ),
          chevron: true,
          onTap: () => open(
            (_) => RenewalsPage(
              controller: c,
              groupId: _groupId,
              month: selected.month,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tools(BuildContext context, LedgerController c, FinanceScope scope) {
    final l10n = context.l10n;
    final paymentCount = scope.payments.length;
    final paid = scope.paid;
    final paidPartial = paymentCount > 0 && paid.covered < paid.total;
    return AppSection(
      topSpacing: 14,
      children: [
        AppRow(
          key: const ValueKey('finance-recent-payments'),
          title: l10n.financeRecentPayments,
          subtitle: paymentCount == 0
              ? l10n.financeUnrecordedNotZero
              : [
                  l10n.r3FinanceRecentSub(paymentCount),
                  if (paidPartial)
                    l10n.financeCoverage(
                      paid.covered,
                      paid.total,
                      paid.missingFx,
                    ),
                ].join('\n'),
          trailing: paymentCount == 0
              ? null
              : Text(
                  overviewAmount(paid),
                  style: TextStyle(color: context.palette.text),
                ),
          chevron: true,
          onTap: () => open(
            (_) => PaymentListPage(
              controller: c,
              groupId: _groupId,
              period: PaymentPeriod.month,
            ),
          ),
        ),
        FinanceMetricRow(
          key: const ValueKey('metric-value'),
          label: l10n.uiFinanceTileRemaining,
          fx: c.fx,
          total: scope.value,
          onTap: () => detail(FinanceMetric.value),
        ),
        Semantics(
          button: true,
          hint: l10n.calculatorDescription,
          child: AppRow(
            key: const ValueKey('finance-calculator-entry'),
            title: l10n.remainingValueCalculator,
            chevron: true,
            onTap: openCalculator,
          ),
        ),
      ],
    );
  }
}
