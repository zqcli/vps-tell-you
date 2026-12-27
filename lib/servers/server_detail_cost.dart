import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../finance/finance_math.dart';
import '../finance/finance_models.dart';
import '../finance/finance_widgets.dart';
import '../finance/fx_rate_service.dart';
import '../l10n/locale_preference.dart';
import 'ledger_controller.dart';
import 'server_record.dart';

/// Billing, term progress, inline residual value & renewal actions block for
/// [ServerDetail].
class ServerDetailCostSection extends StatelessWidget {
  const ServerDetailCostSection({
    super.key,
    required this.controller,
    required this.server,
    required this.onFillCosts,
    required this.onRecordPayment,
    required this.onOpenPayments,
    required this.onOpenCalculator,
  });

  final LedgerController controller;
  final ServerRecord server;
  final VoidCallback onFillCosts;
  final VoidCallback onRecordPayment;
  final VoidCallback onOpenPayments;
  final VoidCallback onOpenCalculator;

  @override
  Widget build(BuildContext context) {
    final s = server;
    final l10n = context.l10n;
    final p = context.palette;

    if (s.billing == BillingKind.unknown) {
      final editable = controller.canMutate && !s.archived;
      return AppSection(
        header: l10n.r22DetailTerm,
        children: [
          AppRow(
            key: const ValueKey('server-fill-costs'),
            icon: Icons.payments_outlined,
            title: l10n.serverCostsMissing,
            value: editable ? l10n.uiDetailFillIn : null,
            valueMaxLines: 2,
            chevron: editable,
            onTap: editable ? onFillCosts : null,
          ),
        ],
      );
    }

    final prepaid = s.billing == BillingKind.prepaid;
    final money = s.money;
    final mode = controller.currencyDisplayMode;
    final displayPrice = displayServerMoney(s, controller.fx, mode, l10n);
    final valuation = prepaid
        ? serverValuation(s, controller.periodsFor(s.id), controller.today)
        : null;
    final convertedVal =
        valuation != null &&
            mode != CurrencyDisplayMode.originalOnly &&
            valuation.amount.known &&
            valuation.amount.currency != controller.fx.displayCurrency
        ? controller.fx.convert(
            valuation.amount.minor!,
            valuation.amount.currency,
          )
        : null;
    final convertedDaily =
        valuation != null &&
            mode != CurrencyDisplayMode.originalOnly &&
            valuation.amount.currency != controller.fx.displayCurrency
        ? controller.fx.convert(valuation.dailyMinor, valuation.amount.currency)
        : null;
    final start = s.startDate ?? valuation?.activePeriod.start;
    final due = s.dueDate;
    final paymentCount = controller.payments
        .where((pay) => !pay.voided && pay.serverId == s.id)
        .length;

    return AppSection(
      header: prepaid ? l10n.r22DetailTerm : l10n.serverMeteredBilling,
      headerAction: Wrap(
        spacing: 4,
        runSpacing: 2,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (prepaid)
            Text(
              s.cycleMonths == 12
                  ? l10n.serverEveryYear
                  : l10n.serverEveryMonths(s.cycleMonths),
              style: context.footnoteStyle,
            ),
          AppHelpButton(
            title: l10n.r22DetailValuation,
            items: [
              prepaid
                  ? l10n.serverRenewalValueHelp
                  : l10n.serverMeteredValueHelp,
              if (valuation != null && valuation.futurePeriods > 0)
                l10n.financeFuturePeriodsNote(valuation.futurePeriods),
              if (valuation?.inferred == true) l10n.financeInferredPeriods,
            ],
          ),
        ],
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Flexible(
                            child: Text(
                              displayPrice.primary,
                              key: const ValueKey('server-detail-price'),
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                                color: p.text,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                          if (money != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              displayPrice.currency,
                              style: context.footnoteStyle,
                            ),
                          ],
                        ],
                      ),
                      if (displayPrice.secondary != null)
                        Text(
                          '${displayPrice.secondary} ${s.currency}',
                          key: const ValueKey('server-detail-price-original'),
                          style: context.footnoteStyle.copyWith(
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                    ],
                  ),
                  if (prepaid)
                    Text(
                      due == null
                          ? l10n.serverDueUnknown
                          : l10n.uiDetailDueOn(due.toString()),
                      style: TextStyle(
                        fontSize: 13.5,
                        color: p.text2,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                ],
              ),
              if (prepaid &&
                  start != null &&
                  due != null &&
                  start.daysUntil(due) > 0) ...[
                const SizedBox(height: 10),
                AppProgressBar(
                  value: (start.daysUntil(controller.today) / start.daysUntil(due))
                      .clamp(0.0, 1.0),
                  tone: expiryTone(controller.dueIn(s)) == AppTone.neutral
                      ? AppTone.blue
                      : expiryTone(controller.dueIn(s)),
                ),
              ],
              if (valuation != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.border, width: .8),
                  ),
                  child: AppMetricStrip(
                    metrics: [
                      AppMetric(
                        label: l10n.r2DetailMetricValue,
                        value: convertedVal != null
                            ? '${l10n.r25CostApprox} ${formatMinor(convertedVal.round(), currency: controller.fx.displayCurrency)}'
                            : valuation.amount.formatted,
                      ),
                      AppMetric(
                        label: l10n.r2DetailMetricDays,
                        value: l10n.financeDaysValue(valuation.remainingDays),
                      ),
                      AppMetric(
                        label: l10n.r2DetailMetricDaily,
                        value: convertedDaily != null
                            ? '${l10n.r25CostApprox} ${currencySymbol(controller.fx.displayCurrency)}${formatRational(convertedDaily, digits: 4)}'
                            : '${currencySymbol(valuation.amount.currency)}${formatRational(valuation.dailyMinor, digits: 4)}',
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (prepaid) ...[
          AppRow(
            key: const ValueKey('server-quick-payment'),
            icon: Icons.receipt_long_outlined,
            iconColor: AppTints.accent,
            title: l10n.serverRecordPayment,
            chevron: true,
            onTap: onRecordPayment,
          ),
          AppRow(
            key: const ValueKey('server-payments'),
            icon: Icons.history_rounded,
            title: l10n.uiDetailPayments,
            value: paymentCount > 0 ? '$paymentCount' : null,
            chevron: true,
            onTap: onOpenPayments,
          ),
          AppRow(
            key: const ValueKey('server-valuation'),
            icon: Icons.calculate_outlined,
            title: l10n.uiDetailValuation,
            chevron: true,
            enabled: !controller.refreshFailed,
            onTap: onOpenCalculator,
          ),
        ],
      ],
    );
  }
}
