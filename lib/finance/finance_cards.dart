import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';

export 'finance_widgets.dart' show CostConversion;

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
