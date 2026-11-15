import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../core/value_types.dart';
import '../servers/ledger_controller.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';

/// Monthly reference and its coverage, followed by two smaller drilldowns.
class FinanceSummary extends StatelessWidget {
  const FinanceSummary({
    super.key,
    required this.monthly,
    required this.values,
    required this.renewals,
    required this.renewalEligibilityUnknown,
    required this.fx,
    required this.incomplete,
    required this.scopeLabel,
    required this.onMonthly,
    required this.onValue,
    required this.onRenewals,
    required this.onFx,
    required this.onIncomplete,
  });
  final FinanceTotal monthly, values, renewals;
  final bool renewalEligibilityUnknown;
  final FxSettings fx;
  final int incomplete;
  final String? scopeLabel;
  final VoidCallback onMonthly, onValue, onRenewals, onFx, onIncomplete;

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
    final showOriginals =
        monthly.originals.length > 1 ||
        (monthly.originals.isNotEmpty &&
            !monthly.originals.containsKey(monthly.currency));
    final originals = monthly.originals.entries
        .map((e) => '${e.key} ${formatRational(e.value)}')
        .join(' · ');
    Widget divider() =>
        SizedBox(height: .5, child: ColoredBox(color: p.separator));
    return Padding(
      key: const ValueKey('finance-summary'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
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
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.account_balance_wallet_outlined,
                          size: 17,
                          color: p.primary,
                        ),
                        const SizedBox(width: 7),
                        Flexible(child: Text(title, style: secondary)),
                        const SizedBox(width: 4),
                        const AppChevron(size: 12),
                      ],
                    ),
                    const SizedBox(height: 6),
                    FinanceTotalView(
                      total: monthly,
                      fx: fx,
                      layout: FinanceTotalLayout.hero,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text(
                l10n.financeCoverage(
                  monthly.covered,
                  monthly.total,
                  monthly.missingFx,
                ),
                style: secondary,
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('finance-fx-status'),
                  onTap: onFx,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Align(
                      widthFactor: 1,
                      child: Text(
                        l10n.financeFxOverview(
                          fx.displayCurrency,
                          fx.rateDate?.toString() ?? l10n.financeNotSet,
                        ),
                        style: secondary.copyWith(color: p.primary),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (monthly.unknown + monthly.notApplicable > 0)
            Text(
              l10n.financeUnknownExcluded(
                monthly.unknown,
                monthly.notApplicable,
              ),
              style: secondary,
            ),
          if (showOriginals)
            Text(l10n.financeOriginalSubtotals(originals), style: secondary),
          if (incomplete > 0 || monthly.missingFx > 0) ...[
            const SizedBox(height: 12),
            AppBanner(
              key: const ValueKey('finance-incomplete'),
              margin: EdgeInsets.zero,
              tone: AppTone.amber,
              icon: Icons.warning_amber_rounded,
              text: [
                if (incomplete > 0) l10n.financeIncompleteCount(incomplete),
                if (monthly.missingFx > 0)
                  l10n.uiFinanceBannerMissingFx(monthly.missingFx),
              ].join(' · '),
              onTap: onIncomplete,
            ),
          ],
          const SizedBox(height: 12),
          divider(),
          LayoutBuilder(
            builder: (context, box) {
              final renewalTile = _SummaryTile(
                key: const ValueKey('metric-renewals'),
                label: l10n.uiFinanceTileRenewals,
                total: renewals,
                eligibilityUnknown: renewalEligibilityUnknown,
                fx: fx,
                onTap: onRenewals,
              );
              final valueTile = _SummaryTile(
                key: const ValueKey('metric-value'),
                label: l10n.uiFinanceTileRemaining,
                total: values,
                fx: fx,
                onTap: onValue,
              );
              final scale = MediaQuery.textScalerOf(context).scale(1);
              if ((box.maxWidth - 20) / 2 < 110 * scale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [renewalTile, divider(), valueTile],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: renewalTile),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: SizedBox(
                        width: .5,
                        child: ColoredBox(color: p.separator),
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: valueTile),
                  ],
                ),
              );
            },
          ),
          divider(),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({
    super.key,
    required this.label,
    required this.total,
    required this.fx,
    required this.onTap,
    this.eligibilityUnknown = false,
  });
  final String label;
  final FinanceTotal total;
  final FxSettings fx;
  final VoidCallback onTap;
  final bool eligibilityUnknown;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (!total.complete || eligibilityUnknown) && total.covered > 0
                    ? '$label · ${context.l10n.r21FinanceKnownPart}'
                    : label,
                style: TextStyle(color: p.text2, fontSize: 13, height: 1.3),
              ),
              const SizedBox(height: 5),
              FinanceTotalView(
                total: total,
                fx: fx,
                layout: FinanceTotalLayout.tile,
                emptyIsUnknown: eligibilityUnknown,
              ),
              if (eligibilityUnknown)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    context.l10n.r21FinanceRenewalsUnknown,
                    style: TextStyle(
                      color: p.text2,
                      fontSize: 11.5,
                      height: 1.3,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateBlock extends StatelessWidget implements AppLeading {
  const _DateBlock({required this.date});
  final LedgerDate date;
  @override
  double get leadingExtent => 46;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: 46,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            date.day.toString().padLeft(2, '0'),
            style: TextStyle(
              fontSize: 19,
              height: 1,
              fontWeight: FontWeight.w700,
              color: p.text,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              context.l10n.uiFinanceMonthShort('${date.month}'),
              maxLines: 1,
              style: TextStyle(fontSize: 11, color: p.text2),
            ),
          ),
        ],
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
    final tone = days == 0 ? p.red : p.amber;
    final amount = event.amount;
    final converted = amount.currency == fx.displayCurrency
        ? null
        : convertedAmount(amount, fx, l10n: l10n);
    return AppRow.custom(
      key: ValueKey('finance-renewal-${event.server.id}'),
      leading: _DateBlock(date: event.date),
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
                days == 0 ? l10n.serverDueToday : l10n.serverDueInDays(days),
                style: TextStyle(fontSize: 13, height: 1.35, color: tone),
              ),
            ],
          );
          Widget amounts(CrossAxisAlignment align, TextAlign textAlign) =>
              Column(
                crossAxisAlignment: align,
                children: [
                  Text(
                    '${amount.formatted} ${amount.currency}',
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
                      Expanded(child: info()),
                      const SizedBox(width: 8),
                      Flexible(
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
    return LayoutBuilder(
      builder: (context, box) {
        // Keep separators from exceeding the bar when there are many slices.
        final gap = shown.isEmpty
            ? 0.0
            : (box.maxWidth / (shown.length * 4)).clamp(0.0, 2.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: shown.isEmpty
                ? ColoredBox(color: context.palette.fill)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var k = 0; k < shown.length; k++) ...[
                        if (k > 0) SizedBox(width: gap),
                        Expanded(
                          flex: (ratios[shown[k]] * 10000).round().clamp(
                            1,
                            10000,
                          ),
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
  });
  final List<ForecastMonth> forecast;
  final int selected;
  final bool eligibilityUnknown;
  final ValueChanged<int> onSelect;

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
                      eligibilityUnknown && sel.total.total == 0
                          ? '—'
                          : sel.total.formatted,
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
                    maxWidth: MediaQuery.sizeOf(context).width * .45,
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
            height: 140,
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
                      caption: _caption(forecast[i].total, eligibilityUnknown),
                      gaps: _gaps(forecast[i].total) || eligibilityUnknown,
                      eligibilityUnknown: eligibilityUnknown,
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
  final String caption;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final base = gaps ? p.amberSolid : p.primary;
    final monthLabel = l10n.uiFinanceMonthShort('${month.month.month}');
    final total = month.total;
    final amount = eligibilityUnknown && total.total == 0
        ? '—'
        : total.formatted;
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
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                caption,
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
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                monthLabel,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? p.text : p.text2,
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
