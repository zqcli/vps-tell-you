import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';

extension CostConversion on FinanceTotal {
  bool usesRate(FxSettings fx) =>
      covered > 0 &&
      originals.entries.any(
        (entry) =>
            entry.key != currency && fx.convert(entry.value, entry.key) != null,
      );
}

/// Keep the hero's scale-down behavior and the tile's coverage explanation.
class _CostTotal extends StatelessWidget {
  const _CostTotal(this.total, this.fx, this.layout);
  final FinanceTotal total;
  final FxSettings fx;
  final FinanceTotalLayout layout;

  @override
  Widget build(BuildContext context) {
    final hero = layout == FinanceTotalLayout.hero;
    final view = FinanceTotalView(
      total: total,
      fx: fx,
      layout: layout,
      emptyIsUnknown: !hero,
    );
    if (!total.usesRate(fx)) return view;
    final prefix = Text(
      context.l10n.r25CostApprox,
      style: TextStyle(
        color: context.palette.text,
        fontSize: hero ? 20 : 16,
        height: 1.3,
        fontWeight: FontWeight.w600,
      ),
    );
    if (MediaQuery.textScalerOf(context).scale(16) > 22) {
      return Wrap(spacing: 4, children: [prefix, view]);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: hero
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        prefix,
        const SizedBox(width: 4),
        Flexible(child: view),
      ],
    );
  }
}

/// Monthly reference and the actions needed to complete it.
class FinanceSummary extends StatelessWidget {
  const FinanceSummary({
    super.key,
    required this.monthly,
    required this.includesMetered,
    required this.review,
    required this.fx,
    required this.incomplete,
    required this.scopeLabel,
    required this.showRates,
    required this.needsRates,
    required this.onMonthly,
    required this.onReview,
    required this.onFx,
    required this.onIncomplete,
  });
  final FinanceTotal monthly;
  final bool includesMetered;
  final FxSettings fx;
  final int incomplete, review;
  final String? scopeLabel;
  final bool showRates, needsRates;
  final VoidCallback onMonthly, onReview, onFx, onIncomplete;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final secondary = TextStyle(color: p.text2, fontSize: 13, height: 1.35);
    final title = [
      l10n.financeMonthlyReference,
      if (!monthly.complete && monthly.covered > 0) l10n.r21FinanceKnownPart,
      fx.displayCurrency,
      ?scopeLabel,
    ].join(' · ');
    final coverage = [
      if (monthly.covered > 0 && !monthly.complete)
        l10n.r22CostIncluded(monthly.covered, monthly.total),
      if (includesMetered) l10n.r22CostMetered,
    ].join(' · ');
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    Widget action(String key, String label, int count, VoidCallback onTap) =>
        AppRow(
          key: ValueKey(key),
          title: label,
          subtitle: largeText ? l10n.r22CostServers(count) : null,
          trailing: largeText
              ? null
              : Text(
                  l10n.r22CostServers(count),
                  style: TextStyle(color: p.amber),
                ),
          chevron: true,
          onTap: onTap,
        );
    return Padding(
      key: const ValueKey('finance-summary'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const ValueKey('metric-monthly'),
              borderRadius: BorderRadius.circular(8),
              onTap: onMonthly,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Wrap(
                            spacing: 10,
                            children: [
                              Text(title, style: secondary),
                              if (scopeLabel == null)
                                Text(l10n.financeAllGroups, style: secondary),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        const AppChevron(size: 12),
                      ],
                    ),
                    const SizedBox(height: 6),
                    _CostTotal(monthly, fx, FinanceTotalLayout.hero),
                    if (coverage.isNotEmpty) Text(coverage, style: secondary),
                    if (monthly.missingFx > 0)
                      Text(
                        l10n.financeOriginalSubtotals(
                          originalSubtotals(monthly),
                        ),
                        style: secondary.copyWith(
                          fontSize: monthly.covered == 0 ? 16 : 13,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (showRates)
            InkWell(
              key: const ValueKey('finance-fx-status'),
              onTap: onFx,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l10n.financeFxOverview(
                          fx.rateDate?.toString() ?? l10n.financeNotSet,
                        ),
                        style: secondary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const AppChevron(size: 12),
                  ],
                ),
              ),
            ),
          if (incomplete + review > 0 || needsRates)
            AppSection(
              margin: EdgeInsets.zero,
              topSpacing: 10,
              children: [
                if (incomplete > 0)
                  action(
                    'finance-incomplete',
                    l10n.r22CostData,
                    incomplete,
                    onIncomplete,
                  ),
                if (monthly.missingFx > 0)
                  action(
                    'finance-missing-fx',
                    l10n.r22CostFx,
                    monthly.missingFx,
                    onFx,
                  )
                else if (needsRates)
                  AppRow(
                    key: const ValueKey('finance-missing-fx'),
                    title: l10n.r22CostFx,
                    chevron: true,
                    onTap: onFx,
                  ),
                if (review > 0)
                  action(
                    'finance-due-review',
                    l10n.r22CostReview,
                    review,
                    onReview,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

enum CostMetric { renewals, paid, value }

class FinanceMetricRow extends StatelessWidget {
  const FinanceMetricRow({
    super.key,
    required this.label,
    required this.total,
    required this.fx,
    required this.onTap,
    required this.metric,
    this.eligibilityUnknown = false,
    this.emptyScope = false,
  });
  final String label;
  final FinanceTotal total;
  final FxSettings fx;
  final VoidCallback onTap;
  final CostMetric metric;
  final bool eligibilityUnknown, emptyScope;

  Widget _figure(BuildContext context) {
    if (metric == CostMetric.value) {
      return _CostTotal(total, fx, FinanceTotalLayout.tile);
    }
    final renewals = metric == CostMetric.renewals;
    final amount = overviewAmount(
      total,
      emptyIsUnknown: emptyScope || eligibilityUnknown,
    );
    return Text(
      total.usesRate(fx) ? '${context.l10n.r25CostApprox} $amount' : amount,
      style: TextStyle(
        color: context.palette.text,
        fontSize: renewals ? 28 : 16,
        fontWeight: renewals ? FontWeight.w700 : FontWeight.w600,
        height: 1.2,
        fontFeatures: kTabularFigures,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final l10n = context.l10n;
    final renewals = metric == CostMetric.renewals;
    final title = Text(
      [
        label,
        if ((!total.complete || eligibilityUnknown) && total.covered > 0)
          l10n.r21FinanceKnownPart,
      ].join(' · '),
      style: TextStyle(
        color: p.text,
        fontWeight: renewals ? FontWeight.w600 : FontWeight.w400,
        fontSize: renewals ? 17 : 16,
      ),
    );
    final secondary = TextStyle(color: p.text2, fontSize: 13, height: 1.35);
    return AppRow.custom(
      chevron: !renewals,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (renewals) ...[
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 8),
                  const AppChevron(),
                ],
              ),
              const SizedBox(height: 4),
              _figure(context),
            ] else
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  title,
                  if (metric != CostMetric.paid || total.total > 0)
                    _figure(context),
                ],
              ),
            if (metric != CostMetric.value && !total.complete) ...[
              Text(
                l10n.financeCoverage(
                  total.covered,
                  total.total,
                  total.missingFx,
                ),
                style: secondary,
              ),
              if (total.missingFx > 0 && total.covered > 0)
                Text(
                  l10n.financeOriginalSubtotals(originalSubtotals(total)),
                  style: secondary,
                ),
            ],
            if (eligibilityUnknown)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  context.l10n.r21FinanceRenewalsUnknown,
                  style: secondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class FinanceRenewalRow extends StatelessWidget implements AppSectionItem {
  const FinanceRenewalRow({
    super.key,
    required this.event,
    required this.controller,
    required this.onTap,
  });
  final RenewalEvent event;
  final LedgerController controller;
  final VoidCallback onTap;
  @override
  double get separatorInset => 74;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final fx = controller.fx;
    final days = controller.today.daysUntil(event.date);
    final projected = event.date != event.server.dueDate;
    final dueColor = projected ? p.text2 : p.tone(expiryTone(days)).$1;
    final amount = event.amount;
    final converted = convertedAmountOrNull(amount, fx, l10n: l10n);
    return AppRow.custom(
      key: ValueKey(
        projected
            ? 'finance-renewal-${event.server.id}-${event.date}'
            : 'finance-renewal-${event.server.id}',
      ),
      leading: AppDateBlock(
        date: event.date,
        today: controller.today,
        color: dueColor,
      ),
      chevron: true,
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          Widget info() => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.server.name,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              Text(
                projected
                    ? l10n.r22CostProjected
                    : days == 0
                    ? l10n.serverDueToday
                    : l10n.serverDueInDays(days),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: dueColor,
                  fontWeight: !projected && days >= 0 && days < 7
                      ? FontWeight.w600
                      : FontWeight.w400,
                ),
              ),
            ],
          );
          Widget amounts(CrossAxisAlignment align, TextAlign textAlign) =>
              Column(
                crossAxisAlignment: align,
                children: [
                  Text(
                    amount.formatted,
                    semanticsLabel: '${amount.formatted} ${amount.currency}',
                    textAlign: textAlign,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  if (converted != null)
                    Text(
                      converted,
                      textAlign: textAlign,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.3,
                        color: p.text2,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                ],
              );
          // Large text or a narrow screen: amounts go under the name.
          final stacked =
              box.maxWidth < 200 * MediaQuery.textScalerOf(context).scale(1);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      info(),
                      const SizedBox(height: 4),
                      amounts(CrossAxisAlignment.start, TextAlign.start),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: info()),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 6,
                        child: amounts(CrossAxisAlignment.end, TextAlign.end),
                      ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

/// Horizontal stacked share bar.
class FinanceStackBar extends StatelessWidget {
  const FinanceStackBar({
    super.key,
    required this.ratios,
    required this.colors,
  });
  final List<double> ratios;
  final List<Color> colors;
  @override
  Widget build(BuildContext context) {
    final shown = [
      for (var i = 0; i < ratios.length; i++)
        if (ratios[i] > 0) i,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        // Keep separators from exceeding the bar when there are many slices.
        final gap = (box.maxWidth / (shown.length * 4)).clamp(0.0, 2.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var k = 0; k < shown.length; k++) ...[
                  if (k > 0) SizedBox(width: gap),
                  Expanded(
                    flex: (ratios[shown[k]] * 10000).round().clamp(1, 10000),
                    child: ColoredBox(color: colors[shown[k]]),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Six-month prepaid renewal chart: tappable bars, the selected month's
/// amount and renewal count above. Months whose total is partial (missing
/// exchange rate, unknown amount or unknown eligibility) are drawn in amber.
class FinanceForecastChart extends StatelessWidget {
  const FinanceForecastChart({
    super.key,
    required this.forecast,
    required this.selected,
    required this.eligibilityUnknown,
    required this.onSelect,
    this.emptyScope = false,
  });
  final List<ForecastMonth> forecast;
  final int selected;
  final bool eligibilityUnknown;
  final ValueChanged<int> onSelect;
  final bool emptyScope;

  static bool _gaps(FinanceTotal t) => t.missingFx > 0 || t.unknown > 0;

  /// Compact bar caption with the display-currency symbol: `¥676`, `¥1.2k`,
  /// `¥3.4M`; '—' when nothing in the month could be converted.
  static String _caption(FinanceTotal t, bool eligibilityUnknown) {
    if ((t.covered == 0 && t.total > 0) ||
        (eligibilityUnknown && t.total == 0)) {
      return '—';
    }
    final symbol = currencySymbol(t.currency);
    final whole = (t.convertedMinor / Rational.of(100)).round();
    if (whole == BigInt.zero && !t.convertedMinor.isZero) return t.formatted;
    String scaled(int divisor, String unit) {
      final tenths =
          (whole * BigInt.from(10) + BigInt.from(divisor ~/ 2)) ~/
          BigInt.from(divisor);
      final text = tenths % BigInt.from(10) == BigInt.zero
          ? '${tenths ~/ BigInt.from(10)}'
          : '${tenths ~/ BigInt.from(10)}.${tenths % BigInt.from(10)}';
      return '$symbol$text$unit';
    }

    if (whole.abs() >= BigInt.from(999500)) return scaled(1000000, 'M');
    if (whole.abs() >= BigInt.from(1000)) return scaled(1000, 'k');
    return '$symbol$whole';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final sel = forecast[selected];
    final monthLabel = l10n.financeForecastMonth(
      sel.month.year,
      sel.month.month,
      sel.events.length,
    );
    final title =
        (!sel.total.complete || eligibilityUnknown) && sel.total.covered > 0
        ? '$monthLabel · ${l10n.r21FinanceKnownPart}'
        : monthLabel;
    final maxValue = forecast.fold<double>(
      0,
      (m, f) => f.total.convertedMinor.toDouble() > m
          ? f.total.convertedMinor.toDouble()
          : m,
    );
    final gapParts = [
      if (eligibilityUnknown) l10n.r21FinanceRenewalsUnknown,
      if (sel.total.missingFx > 0)
        l10n.uiFinanceGapMissingFx(sel.total.missingFx),
      if (sel.total.unknown > 0) l10n.uiFinanceGapUnknown(sel.total.unknown),
    ];
    // On narrow screens or large text, let the basis wrap below the amount.
    final inlineBasis =
        gapParts.isEmpty &&
        MediaQuery.sizeOf(context).width >=
            360 * MediaQuery.textScalerOf(context).scale(12) / 12;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 13, color: p.text2)),
                    Text(
                      overviewAmount(
                        sel.total,
                        emptyIsUnknown: eligibilityUnknown || emptyScope,
                      ),
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: p.text,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
              if (inlineBasis) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .55,
                  ),
                  child: StatusPill(l10n.uiFinanceForecastBasis),
                ),
              ],
            ],
          ),
          if (gapParts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: p.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final part in gapParts)
                          Text(
                            part,
                            style: TextStyle(fontSize: 12.5, color: p.amber),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else if (!inlineBasis)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                l10n.uiFinanceForecastBasis,
                style: TextStyle(fontSize: 12.5, color: p.text2),
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            height: maxValue > 0 ? 140 : 48,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < forecast.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: _ForecastBar(
                      month: forecast[i],
                      ratio: maxValue <= 0
                          ? 0
                          : forecast[i].total.convertedMinor.toDouble() /
                                maxValue,
                      selected: i == selected,
                      caption: maxValue > 0
                          ? _caption(forecast[i].total, eligibilityUnknown)
                          : null,
                      gaps: _gaps(forecast[i].total) || eligibilityUnknown,
                      eligibilityUnknown: eligibilityUnknown || emptyScope,
                      onTap: () => onSelect(i),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ForecastBar extends StatelessWidget {
  const _ForecastBar({
    required this.month,
    required this.ratio,
    required this.selected,
    required this.caption,
    required this.gaps,
    required this.eligibilityUnknown,
    required this.onTap,
  });
  final ForecastMonth month;
  final double ratio;
  final bool selected, gaps, eligibilityUnknown;
  final String? caption;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final base = gaps ? p.amberSolid : p.primary;
    final monthLabel = l10n.uiFinanceMonthShort('${month.month.month}');
    final total = month.total;
    final amount = overviewAmount(total, emptyIsUnknown: eligibilityUnknown);
    final knownPart =
        (!total.complete || eligibilityUnknown) && total.covered > 0
        ? '${l10n.r21FinanceKnownPart} '
        : '';
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: '$monthLabel $knownPart$amount',
      onTap: onTap,
      child: GestureDetector(
        key: ValueKey('forecast-${month.month}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (caption != null) ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  caption!,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                    color: selected ? p.text : p.text2,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              if (ratio == 0)
                const Spacer()
              else
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) => Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        height: (ratio.clamp(0, 1) * box.maxHeight).clamp(
                          4,
                          box.maxHeight,
                        ),
                        decoration: BoxDecoration(
                          color: base.withValues(alpha: selected ? 1 : .3),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(6),
                            bottom: Radius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
            ],
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                monthLabel,
                maxLines: 1,
                style: TextStyle(
                  fontSize: caption == null ? 14 : 11,
                  decoration: selected ? TextDecoration.underline : null,
                  color: selected ? p.primary : p.text2,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
