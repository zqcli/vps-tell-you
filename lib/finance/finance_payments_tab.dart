import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';

/// Dedicated Payments sub-tab of Ledger using the shared cached
/// [FinanceScope.projectPayments] projection.
class FinancePaymentsTab extends StatelessWidget {
  const FinancePaymentsTab({
    super.key,
    required this.controller,
    required this.scope,
    required this.period,
    required this.showVoided,
    required this.onPeriodChanged,
    required this.onToggleVoided,
    required this.onQuickRecord,
    required this.onViewAll,
    required this.onOpenPayment,
  });

  final LedgerController controller;
  final FinanceScope scope;
  final PaymentPeriod period;
  final bool showVoided;
  final ValueChanged<PaymentPeriod> onPeriodChanged;
  final VoidCallback onToggleVoided;
  final VoidCallback onQuickRecord;
  final VoidCallback onViewAll;
  final ValueChanged<PaymentRecord> onOpenPayment;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final l10n = context.l10n;
    final p = context.palette;
    final projection = scope.projectPayments(
      period: period,
      showVoided: showVoided,
    );
    final filtered = projection.rows;
    final periodTotal = projection.total;
    final summaryTitle = [
      l10n.v2PayPeriodSummary(period.label(l10n), periodTotal.total),
      ?periodTotal.knownPartLabel(l10n),
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        AppCard(
          key: const ValueKey('finance-payments-summary'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    summaryTitle,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: p.text2,
                    ),
                  ),
                  AppButton(
                    key: const ValueKey('finance-record-payment'),
                    kind: AppButtonKind.tonal,
                    compact: true,
                    icon: Icons.add_rounded,
                    label: l10n.v2PayRecordQuick,
                    onPressed: c.canMutate ? onQuickRecord : null,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (periodTotal.total > 0)
                FinanceTotalView(
                  key: const ValueKey('metric-paid'),
                  total: periodTotal,
                  fx: c.fx,
                  compact: true,
                )
              else
                Text(
                  '—',
                  key: const ValueKey('metric-paid'),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: p.text3,
                    fontFeatures: kTabularFigures,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppFilterBar(
          children: [
            for (final item in const [
              PaymentPeriod.month,
              PaymentPeriod.quarter,
              PaymentPeriod.year,
              PaymentPeriod.all,
            ])
              AppFilterPill(
                label: item.label(l10n),
                selected: period == item,
                onTap: () => onPeriodChanged(item),
              ),
            AppFilterPill(
              label: l10n.v2PayShowVoided,
              selected: showVoided,
              onTap: onToggleVoided,
            ),
          ],
        ),
        AppSection(
          headerAction: AppLinkButton(
            label: l10n.r22ListViewAll,
            onPressed: onViewAll,
          ),
          header: l10n.uiDetailPayments,
          children: [
            if (filtered.isEmpty)
              AppEmptyState(
                compact: true,
                icon: Icons.receipt_long_outlined,
                message: l10n.financeNoPaymentsInRange,
              )
            else
              for (final pay in filtered.take(30))
                AppRow.custom(
                  key: ValueKey('ledger-payment-${pay.id}'),
                  leading: AppRowIcon(
                    icon: Icons.receipt_long_outlined,
                    color: pay.voided ? AppTints.red : AppTints.accent,
                  ),
                  chevron: true,
                  onTap: () => onOpenPayment(pay),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              pay.targetName,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w500,
                                color: p.text,
                              ),
                            ),
                            Text(
                              '${pay.amount.formatted} ${pay.amount.currency}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: pay.voided ? p.text3 : p.text,
                                decoration: pay.voided
                                    ? TextDecoration.lineThrough
                                    : null,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ],
                        ),
                        if (pay.voided) ...[
                          const SizedBox(height: 4),
                          StatusPill(
                            l10n.uiFinanceVoidedPill,
                            tone: AppTone.red,
                          ),
                        ],
                        const SizedBox(height: 3),
                        Text(
                          '${pay.paidDate}${pay.until == null ? '' : ' → ${pay.until}'}',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: p.text2,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}
