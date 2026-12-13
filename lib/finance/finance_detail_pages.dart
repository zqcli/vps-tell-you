import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../core/value_types.dart';
import '../data/ledger_store.dart' show legacyUnknownVendor;
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_detail.dart';
import '../servers/server_record.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_page.dart' show showFinanceRules;
import 'finance_snapshot.dart';
import 'finance_widgets.dart';

enum FinanceMetric { monthly, value, incomplete, dueReview }

String financeProviderName(
  BuildContext context,
  LedgerController c,
  ServerRecord s,
) {
  final l10n = context.l10n;
  final provider = c.providerFor(s);
  if (provider != null) return provider.name;
  final name = s.vendor.trim();
  return name.isEmpty || name == legacyUnknownVendor
      ? l10n.providerUiUnspecified
      : l10n.r22CostHistory(name);
}

void openRenewal(
  BuildContext context,
  LedgerController c,
  RenewalEvent event,
) async {
  final server = event.server;
  if (event.date != server.dueDate) {
    final l10n = context.l10n;
    final viewServer = await showAppSheet<bool>(
      context,
      title: server.name,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSection(
            topSpacing: 0,
            children: [
              AppRow(
                title: l10n.r22CostSelected(event.date.toString()),
                subtitle:
                    '${event.amount.formatted} ${event.amount.currency} · ${l10n.r22CostProjected}',
              ),
              AppRow(
                title: l10n.r22CostActual(
                  server.dueDate.toString(),
                  renewalDate(server, 1).toString(),
                ),
                subtitle: l10n.serverDetails,
                chevron: true,
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ],
      ),
    );
    if (viewServer != true || !context.mounted) return;
  }
  Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => ServerDetail(controller: c, id: server.id),
    ),
  );
}

class FinanceDetailPage extends StatelessWidget {
  const FinanceDetailPage({
    super.key,
    required this.controller,
    required this.metric,
    this.groupId,
    this.vendor,
    this.label,
  });
  final LedgerController controller;
  final FinanceMetric metric;
  final String? groupId, vendor, label;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final l10n = context.l10n;
      final scope = FinanceScope.of(c, groupId);
      final records = switch (metric) {
        FinanceMetric.incomplete => scope.incomplete,
        FinanceMetric.dueReview => scope.dueForReview,
        _ => scope.servers(vendor: vendor),
      };
      return AppScaffold(
        largeTitle: false,
        title: switch (metric) {
          FinanceMetric.monthly => l10n.financeMonthlyDetail,
          FinanceMetric.value => l10n.financeValueDetail,
          FinanceMetric.incomplete => l10n.r22CostData,
          FinanceMetric.dueReview => l10n.r22CostReview,
        },
        actions: [
          AppNavButton.icon(
            Icons.info_outline_rounded,
            tooltip: l10n.financeCalculationRules,
            onPressed: () =>
                showFinanceRules(context, groupScoped: groupId != null),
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
                FinanceNote(
                  l10n.financeDetailScope(
                    label ??
                        (groupId == null
                            ? l10n.financeAllGroups
                            : c.groupName(groupId, l10n: l10n)),
                    records.length,
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                ),
                if (metric == FinanceMetric.monthly &&
                    vendor == null &&
                    scope.monthly.originals.keys.any(
                      (code) => code != c.fx.displayCurrency,
                    ))
                  FinanceNote(
                    l10n.financeOriginalSubtotals(
                      originalSubtotals(scope.monthly),
                    ),
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                  ),
              ],
            ),
          ),
          AppLazySections(
            sections: [
              AppListSection(
                topSpacing: 16,
                count: records.isEmpty ? 1 : records.length,
                itemKey: (i) => records.isEmpty
                    ? const ValueKey('finance-detail-empty')
                    : ValueKey('finance-detail-${records[i].id}'),
                itemBuilder: (context, i) => records.isEmpty
                    ? AppRow.custom(
                        child: AppEmptyState(
                          compact: true,
                          icon: Icons.dns_outlined,
                          message: l10n.financeNoServersInRange,
                        ),
                      )
                    : _detailRow(context, c, scope, records[i]),
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget _detailRow(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
    ServerRecord s,
  ) {
    final l10n = context.l10n;
    final amount = metric == FinanceMetric.value
        ? scope.remaining(s)
        : monthlyAmount(s, c.today);
    return _financeRow(
      context,
      name: s.name,
      captions: [
        '${financeProviderName(context, c, s)} · ${c.groupName(s.groupId, l10n: l10n)}',
        l10n.localeName.startsWith('zh') && s.billing != BillingKind.unknown
            ? '${s.billingLabelFor(l10n)} ${s.currency}'
            : s.billingLabelFor(l10n),
      ],
      gap: 6,
      figure: metric == FinanceMetric.dueReview
          ? l10n.financeExpiredMonthlyExcluded
          : amount.known
          ? l10n.financeAmountMetric(
              amount.formatted,
              amount.currency,
              metric == FinanceMetric.value ? 'value' : 'monthly',
            )
          : s.billing == BillingKind.metered && metric == FinanceMetric.value
          ? l10n.financeMeteredValueNa
          : amount.status == AmountStatus.notApplicable
          ? l10n.financeExpiredMonthlyExcluded
          : l10n.financeUnknownAmount,
      converted: amount.known
          ? convertedAmountOrNull(amount, c.fx, l10n: l10n)
          : null,
      trailing: s.dueDate == null
          ? null
          : metric == FinanceMetric.dueReview && s.dueDate == c.today
          ? '${l10n.serverDueToday} · ${s.dueDate}'
          : l10n.financeDueDateValue(s.dueDate.toString()),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ServerDetail(controller: c, id: s.id),
        ),
      ),
    );
  }
}

/// A tappable server row of the Costs detail pages: bold name, then caption
/// lines; [figure] and [converted] are the bold amount and its conversion.
/// [gap] (between the captions and the figure) is only used by the detail row.
Widget _financeRow(
  BuildContext context, {
  required String name,
  required List<String> captions,
  required String figure,
  required String? converted,
  String? trailing,
  double gap = 0,
  required VoidCallback onTap,
}) {
  final p = context.palette;
  final secondary = TextStyle(fontSize: 13, height: 1.4, color: p.text2);
  return AppRow.custom(
    onTap: onTap,
    chevron: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            name,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: p.text,
            ),
          ),
          for (final caption in captions) Text(caption, style: secondary),
          if (gap > 0) SizedBox(height: gap),
          Text(
            figure,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: p.text,
              fontFeatures: kTabularFigures,
            ),
          ),
          if (converted != null) Text(converted, style: secondary),
          if (trailing != null) Text(trailing, style: secondary),
        ],
      ),
    ),
  );
}

class RenewalsPage extends StatelessWidget {
  const RenewalsPage({
    super.key,
    required this.controller,
    this.groupId,
    this.month,
  });
  final LedgerController controller;
  final String? groupId;
  final LedgerDate? month;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      final l10n = context.l10n;
      final scope = FinanceScope.of(c, groupId);
      final forecast = month == null
          ? null
          : scope.forecast.where((f) => f.month == month).firstOrNull;
      final events = month == null
          ? scope.events
          : forecast?.events ?? const <RenewalEvent>[];
      final total = month == null
          ? scope.renewals
          : forecast?.total ?? aggregateAmounts(const <FinanceAmount>[], c.fx);
      final expired = month == null ? scope.expired : const <ServerRecord>[];
      void openServer(String id) => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ServerDetail(controller: c, id: id),
        ),
      );
      return AppScaffold(
        largeTitle: false,
        title: month == null
            ? l10n.financeRenewals30Title
            : l10n.financeRenewalsMonthTitle(month!.year, month!.month),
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
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if ((!total.complete ||
                              scope.renewalEligibilityUnknown) &&
                          total.covered > 0)
                        Text(
                          l10n.r21FinanceKnownPart,
                          style: context.footnoteStyle,
                        ),
                      FinanceTotalView(
                        total: total,
                        fx: c.fx,
                        emptyIsUnknown:
                            scope.records.isEmpty ||
                            scope.renewalEligibilityUnknown,
                      ),
                      if (scope.renewalEligibilityUnknown)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            l10n.r21FinanceRenewalsUnknown,
                            style: context.footnoteStyle,
                          ),
                        ),
                    ],
                  ),
                ),
                FinanceNote(
                  l10n.financeRenewalsScopeNote(
                    events.length,
                    groupId == null
                        ? l10n.financeAllGroups
                        : c.groupName(groupId, l10n: l10n),
                  ),
                ),
              ],
            ),
          ),
          AppLazySections(
            sections: [
              AppListSection(
                topSpacing: 16,
                count: events.isEmpty ? 1 : events.length,
                itemKey: (i) => events.isEmpty
                    ? const ValueKey('renewal-empty')
                    : ValueKey(
                        'renewal-${events[i].server.id}-${events[i].date}',
                      ),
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
                  return _financeRow(
                    context,
                    name: e.server.name,
                    captions: [
                      if (e.date != e.server.dueDate) l10n.r22CostProjected,
                      l10n.financeRenewalEventDate(
                        e.date.toString(),
                        e.server.cycleMonths,
                      ),
                    ],
                    figure: '${e.amount.formatted} ${e.amount.currency}',
                    converted: convertedAmountOrNull(
                      e.amount,
                      c.fx,
                      l10n: l10n,
                    ),
                    onTap: () => openRenewal(context, c, e),
                  );
                },
              ),
              AppListSection(
                header: l10n.financeExpiredCheck,
                topSpacing: 22,
                count: expired.length,
                itemKey: (i) => ValueKey('renewal-expired-${expired[i].id}'),
                itemBuilder: (context, i) {
                  final s = expired[i];
                  return AppRow(
                    title: s.name,
                    subtitle: l10n.financeExpiredDate(s.dueDate.toString()),
                    chevron: true,
                    onTap: () => openServer(s.id),
                  );
                },
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: FinanceNote(
              l10n.financeMeteredRenewalNote,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            ),
          ),
        ],
      );
    },
  );
}
