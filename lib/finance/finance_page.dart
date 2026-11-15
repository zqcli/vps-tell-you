import 'package:flutter/material.dart';

import '../l10n/locale_preference.dart';
import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_detail.dart';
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
            FinanceNote(l10n.financeMonthlyNotPaid),
            FinanceNote(
              groupScoped
                  ? l10n.financeGroupDistributionNote
                  : l10n.financeDistributionNote,
            ),
            FinanceNote(l10n.financeForecastNote),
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
  State<FinancePage> createState() => _FinancePageState();
}

class _FinancePageState extends State<FinancePage> {
  String? groupId;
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

  void openServer(String id) =>
      open((_) => ServerDetail(controller: widget.controller, id: id));

  void detail(
    FinanceMetric metric, {
    String? vendor,
    String? sliceGroup,
    String? label,
  }) => open(
    (_) => FinanceDetailPage(
      controller: widget.controller,
      metric: metric,
      groupId: sliceGroup ?? groupId,
      vendor: vendor,
      label: label,
    ),
  );

  Future<void> pickScope() async {
    final c = widget.controller;
    final l10n = context.l10n;
    final picked = await showAppPicker<String>(
      context,
      title: l10n.financeScope,
      selected: groupId ?? '*',
      options: [
        AppPickerOption(
          key: const ValueKey('finance-group-all'),
          value: '*',
          title: l10n.financeAllGroups,
          icon: Icons.folder_outlined,
        ),
        AppPickerOption(
          key: const ValueKey('finance-group-none'),
          value: '',
          title: l10n.financeUngrouped,
          icon: Icons.folder_off_outlined,
        ),
        for (final g in c.groups)
          AppPickerOption(
            key: ValueKey('finance-group-${g.id}'),
            value: g.id,
            title: g.name,
            icon: Icons.folder_outlined,
          ),
      ],
    );
    if (picked != null && mounted) {
      setState(() => groupId = picked == '*' ? null : picked);
    }
  }

  Future<void> pickCurrency() async {
    final c = widget.controller;
    final fx = c.fx;
    final picked = await showAppPicker<String>(
      context,
      title: context.l10n.financeDisplayCurrency,
      selected: fx.displayCurrency,
      footnote: context.l10n.uiFinanceCurrencyNote,
      options: [
        for (final code in Money.currencies)
          AppPickerOption(
            key: ValueKey('finance-currency-$code'),
            value: code,
            title: '${currencySymbol(code)}  $code',
          ),
      ],
    );
    if (picked == null || picked == fx.displayCurrency || !mounted) return;
    try {
      await c.saveFx(
        FxSettings(
          displayCurrency: picked,
          usdToCny: fx.usdToCny,
          eurToCny: fx.eurToCny,
          rateDate: fx.rateDate,
        ),
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> showScopeAndCurrency(String scopeLabel) =>
      showAppActionMenu<void>(
        context,
        title: context.l10n.r21FinanceScopeCurrency,
        actions: [
          AppMenuAction(
            key: const ValueKey('finance-scope'),
            label: '${context.l10n.financeScope} · $scopeLabel',
            onPressed: pickScope,
          ),
          AppMenuAction(
            key: const ValueKey('finance-currency'),
            label: context.l10n.uiFinanceDisplayChip(
              widget.controller.fx.displayCurrency,
            ),
            onPressed: pickCurrency,
          ),
        ],
      );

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
            showFinanceRules(context, groupScoped: groupId != null),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final l10n = context.l10n;
      if (groupId != null &&
          groupId != '' &&
          !c.groups.any((g) => g.id == groupId)) {
        groupId = null;
      }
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
            onPressed: () => showScopeAndCurrency(scopeLabel),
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
                  values: scope.value,
                  renewals: scope.renewals,
                  renewalEligibilityUnknown: scope.renewalEligibilityUnknown,
                  fx: c.fx,
                  incomplete: incomplete,
                  scopeLabel: groupId == null ? null : scopeLabel,
                  onMonthly: () => detail(FinanceMetric.monthly),
                  onValue: () => detail(FinanceMetric.value),
                  onRenewals: () => open(
                    (_) => RenewalsPage(controller: c, groupId: groupId),
                  ),
                  onFx: openFx,
                  onIncomplete: incomplete > 0
                      ? () => detail(FinanceMetric.incomplete)
                      : openFx,
                ),
              ],
            ),
          ),
          SliverToBoxAdapter(
            child: _sectionTitle(context, l10n.financeUpcomingRenewals),
          ),
          _upcoming(context, c, scope.events),
          SliverList(
            delegate: SliverChildListDelegate([
              _distribution(context, c, scope),
              _tools(context, c, scope.payments.length, scope.paid),
              _forecast(context, c, scope),
              FinanceNote(
                l10n.uiFinanceFootnote,
                padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
              ),
            ]),
          ),
        ],
      );
    },
  );

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        color: context.palette.text,
      ),
    ),
  );

  Widget _upcoming(
    BuildContext context,
    LedgerController c,
    List<RenewalEvent> events,
  ) {
    final l10n = context.l10n;
    return AppLazySections(
      key: const ValueKey('finance-upcoming'),
      sections: [
        AppListSection(
          footer: l10n.financeRenewalEventNote(events.length),
          topSpacing: 8,
          count: events.isEmpty ? 1 : events.length,
          itemKey: (i) => events.isEmpty
              ? const ValueKey('upcoming-empty')
              : ValueKey('upcoming-${events[i].server.id}-${events[i].date}'),
          itemBuilder: (context, i) {
            if (events.isEmpty) {
              return AppRow.custom(
                child: AppEmptyState(
                  compact: true,
                  icon: Icons.event_available_outlined,
                  message: l10n.financeNoKnownRenewals,
                ),
              );
            }
            final e = events[i];
            return FinanceRenewalRow(
              event: e,
              controller: c,
              onTap: () => openServer(e.server.id),
            );
          },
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
    double ratioOf(FinanceTotal total) => monthly.convertedMinor.isZero
        ? 0.0
        : (total.convertedMinor / monthly.convertedMinor)
              .toDouble()
              .clamp(0, 1)
              .toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(context, l10n.financeMonthlyDistribution),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSegmented<bool>(
                key: const ValueKey('finance-split'),
                margin: EdgeInsets.zero,
                maxLines: MediaQuery.textScalerOf(context).scale(13.5) > 20
                    ? 2
                    : 1,
                options: {
                  true: l10n.financeByVendor,
                  false: l10n.financeByGroup,
                },
                value: byVendor,
                onChanged: (v) => setState(() => byVendor = v),
              ),
              if (entries.isEmpty)
                AppEmptyState(
                  compact: true,
                  icon: Icons.pie_chart_outline_rounded,
                  message: l10n.financeDistributionEmpty,
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 4),
                  child: FinanceStackBar(
                    ratios: [for (final e in entries) ratioOf(e.total)],
                    colors: [
                      for (var i = 0; i < entries.length; i++)
                        _sliceColor(p, i),
                    ],
                  ),
                ),
                for (var i = 0; i < entries.length; i++)
                  _sliceRow(context, c, i, entries[i], ratioOf),
              ],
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
    double Function(FinanceTotal) ratioOf,
  ) {
    final total = slice.total;
    final l10n = context.l10n;
    final p = context.palette;
    final label = byVendor
        ? c.providerNameFor(slice.servers.first, l10n: l10n)
        : c.groupName(slice.key, l10n: l10n);
    final ratio = ratioOf(total);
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
                        total.formatted,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.text,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      Text(
                        total.covered == 0 && total.total > 0
                            ? '—'
                            : '${(ratio * 100).round()}%',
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
              groupId: groupId,
              month: selected.month,
            ),
          ),
        ),
      ],
    );
  }

  Widget _tools(
    BuildContext context,
    LedgerController c,
    int paymentCount,
    FinanceTotal paid,
  ) {
    final l10n = context.l10n;
    final paidPartial = paymentCount > 0 && paid.covered < paid.total;
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        children: [
          SizedBox(height: .5, child: ColoredBox(color: p.separator)),
          AppRow(
            key: const ValueKey('finance-recent-payments'),
            leading: Icon(
              Icons.receipt_long_outlined,
              size: 21,
              color: p.text2,
            ),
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
            value: paymentCount == 0 ? '—' : paid.formatted,
            chevron: true,
            onTap: () => open(
              (_) => PaymentListPage(
                controller: c,
                groupId: groupId,
                period: PaymentPeriod.month,
              ),
            ),
          ),
          SizedBox(height: .5, child: ColoredBox(color: p.separator)),
          _CalculatorEntry(onTap: openCalculator),
        ],
      ),
    );
  }
}

/// The remaining-value calculator row. `finance-calculator-entry` is on the
/// row that performs the action; the wrapper only adds button semantics.
class _CalculatorEntry extends StatelessWidget implements AppSectionItem {
  const _CalculatorEntry({required this.onTap});
  final VoidCallback onTap;
  @override
  double get separatorInset => 58;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: AppRow(
      key: const ValueKey('finance-calculator-entry'),
      leading: Icon(
        Icons.calculate_outlined,
        size: 21,
        color: context.palette.text2,
      ),
      title: context.l10n.remainingValueCalculator,
      subtitle: context.l10n.calculatorDescription,
      chevron: true,
      onTap: onTap,
    ),
  );
}
