import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_picker.dart';
import 'calculator_page.dart';
import 'finance_calendar_tab.dart';
import 'finance_detail_pages.dart';
import 'finance_models.dart';
import 'finance_overview_tab.dart';
import 'finance_payments_tab.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';
import 'fx_page.dart';
import 'payment_detail_page.dart';
import 'payment_pages.dart';
import 'valuation_draft.dart';

export 'finance_widgets.dart' show showFinanceRules;

enum _LedgerSubTab { overview, calendar, payments, valuation }

class FinancePage extends StatefulWidget {
  const FinancePage({super.key, required this.controller});
  final LedgerController controller;
  @override
  State<FinancePage> createState() => FinancePageState();
}

class FinancePageState extends State<FinancePage> {
  String? _groupId;
  _LedgerSubTab _subTab = _LedgerSubTab.overview;
  bool byVendor = true;
  int _calendarMonthIndex = 0;
  LedgerDate? _calendarSelectedDay;
  bool healthExpanded = false;
  bool showVoidedPayments = false;
  PaymentPeriod paymentPeriod = PaymentPeriod.month;
  late final ValuationDraft _valuationDraft;

  @override
  void initState() {
    super.initState();
    _valuationDraft = ValuationDraft(widget.controller);
  }

  @override
  void didUpdateWidget(FinancePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _valuationDraft.attachController(widget.controller);
  }

  @override
  void dispose() {
    _valuationDraft.dispose();
    super.dispose();
  }

  /// Navigates from the Servers monthly-cost KPI directly into the all-groups
  /// Overview sub-tab while preserving any in-progress Valuation draft.
  void showMonthlyOverview() {
    if (_subTab != _LedgerSubTab.overview ||
        _groupId != null ||
        _calendarSelectedDay != null) {
      setState(() {
        _subTab = _LedgerSubTab.overview;
        _groupId = null;
        _calendarSelectedDay = null;
      });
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

  Future<void> _pickCurrency() async {
    final c = widget.controller;
    final picked = await showCurrencyPicker(
      context,
      title: context.l10n.financeDisplayCurrency,
      selected: c.fx.displayCurrency,
      keyPrefix: 'ledger-currency-',
    );
    if (picked == null || picked == c.fx.displayCurrency || !mounted) return;
    try {
      await c.saveFx(
        FxSettings(
          displayCurrency: picked,
          ratesToCny: c.fx.ratesToCny,
          rateDate: c.fx.rateDate,
        ),
        markManual: false,
      );
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _pickGroup() async {
    final c = widget.controller;
    final l10n = context.l10n;
    const allSentinel = '\u0000all';
    final picked = await showAppPicker<String>(
      context,
      title: l10n.financeScope,
      selected: _groupId ?? allSentinel,
      options: [
        AppPickerOption(
          key: const ValueKey('finance-group-all'),
          value: allSentinel,
          title: l10n.financeAllGroups,
        ),
        for (final g in c.groups)
          AppPickerOption(
            key: ValueKey('finance-group-${g.id}'),
            value: g.id,
            title: g.name,
            icon: Icons.folder_outlined,
          ),
        AppPickerOption(
          key: const ValueKey('finance-group-none'),
          value: '',
          title: l10n.financeUngrouped,
          icon: Icons.folder_off_outlined,
        ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _groupId = picked == allSentinel ? null : picked;
      _calendarSelectedDay = null;
    });
  }

  Future<void> _recordQuickPayment(
    LedgerController c,
    FinanceScope scope,
  ) async {
    if (!c.canMutate) return;
    final l10n = context.l10n;
    final groupId = _groupId;
    if (groupId != null && scope.records.isEmpty) {
      showAppToast(context, l10n.financeNoServersInRange);
      return;
    }
    const accountSentinel = '';
    final picked = await showServerPicker(
      context,
      title: l10n.financeRecordPayment,
      servers: scope.records,
      first: groupId == null
          ? AppPickerOption(
              key: const ValueKey('pay-quick-account'),
              value: accountSentinel,
              title: l10n.financeRecordAccountBill,
              icon: Icons.receipt_long_outlined,
            )
          : null,
      serverKey: (s) => ValueKey('pay-quick-${s.id}'),
      serverSubtitle: (s) => s.billingLabelFor(l10n),
    );
    if (picked == null || !mounted) return;
    if (picked == accountSentinel) {
      await showAppModal<bool>(
        context,
        builder: (_) => PaymentForm(controller: c, groupId: groupId),
      );
      return;
    }
    final latest = c.byId(picked);
    if (latest == null ||
        latest.archived ||
        (groupId != null && (latest.groupId ?? '') != groupId)) {
      showAppToast(context, l10n.serverRecordUnavailable);
      return;
    }
    await showAppModal<bool>(
      context,
      builder: (_) =>
          PaymentForm(controller: c, server: latest, groupId: groupId),
    );
  }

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
        _calendarSelectedDay = null;
      }
      final groupId = _groupId;
      final scope = FinanceScope.of(c, groupId);
      final scopeLabel = groupId == null
          ? l10n.financeAllGroups
          : groupId == ''
          ? l10n.financeUngrouped
          : c.groupName(groupId, l10n: l10n);

      return AppScaffold(
        title: l10n.v2TabLedger,
        actions: [
          AppNavButton.icon(
            Icons.currency_exchange_rounded,
            key: const ValueKey('finance-fx'),
            tooltip: l10n.financeFxTitle,
            onPressed: openFx,
          ),
          AppNavButton.icon(
            Icons.info_outline_rounded,
            key: const ValueKey('finance-rules'),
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
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: RefreshFailureNotice(controller: c),
                  ),
                const SizedBox(height: 6),
                AppFilterBar(
                  children: [
                    AppFilterPill(
                      key: const ValueKey('finance-currency-pill'),
                      label:
                          '${c.fx.displayCurrency} ${currencySymbol(c.fx.displayCurrency)}',
                      icon: Icons.payments_outlined,
                      dropdown: true,
                      selected: true,
                      onTap: _pickCurrency,
                    ),
                    AppFilterPill(
                      key: const ValueKey('finance-group-pill'),
                      label: scopeLabel,
                      icon: Icons.folder_outlined,
                      dropdown: true,
                      selected: groupId != null,
                      onTap: _pickGroup,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AppSubTabs<_LedgerSubTab>(
                  options: {
                    _LedgerSubTab.overview: l10n.v2LedgerTabOverview,
                    _LedgerSubTab.calendar: l10n.v2LedgerTabCalendar,
                    _LedgerSubTab.payments: l10n.v2LedgerTabPayments,
                    _LedgerSubTab.valuation: l10n.v2LedgerTabValuation,
                  },
                  value: _subTab,
                  onChanged: (tab) => setState(() => _subTab = tab),
                ),
                const SizedBox(height: 4),
              ],
            ),
          ),
          ...switch (_subTab) {
            _LedgerSubTab.overview => [
              SliverToBoxAdapter(
                child: FinanceOverviewTab(
                  controller: c,
                  scope: scope,
                  byVendor: byVendor,
                  healthExpanded: healthExpanded,
                  onToggleHealth: () =>
                      setState(() => healthExpanded = !healthExpanded),
                  onByVendorChanged: (v) => setState(() => byVendor = v),
                  onOpenDetail: detail,
                  onOpenRenewals: () =>
                      open((_) => RenewalsPage(controller: c, groupId: groupId)),
                  onOpenFx: openFx,
                ),
              ),
            ],
            _LedgerSubTab.calendar => buildFinanceCalendarSlivers(
              context: context,
              controller: c,
              scope: scope,
              monthIndex: _calendarMonthIndex,
              selectedDay: _calendarSelectedDay,
              onSelectMonth: (idx) => setState(() {
                _calendarMonthIndex = idx;
                _calendarSelectedDay = null;
              }),
              onSelectDay: (day) => setState(() => _calendarSelectedDay = day),
              onOpenDueReview: () => detail(FinanceMetric.dueReview),
            ),
            _LedgerSubTab.payments => [
              SliverToBoxAdapter(
                child: FinancePaymentsTab(
                  controller: c,
                  scope: scope,
                  period: paymentPeriod,
                  showVoided: showVoidedPayments,
                  onPeriodChanged: (next) =>
                      setState(() => paymentPeriod = next),
                  onToggleVoided: () => setState(
                    () => showVoidedPayments = !showVoidedPayments,
                  ),
                  onQuickRecord: () => _recordQuickPayment(c, scope),
                  onViewAll: () => open(
                    (_) => PaymentListPage(
                      controller: c,
                      groupId: groupId,
                      period: paymentPeriod,
                      initialShowVoided: showVoidedPayments,
                    ),
                  ),
                  onOpenPayment: (pay) => open(
                    (_) => PaymentDetailPage(
                      controller: c,
                      id: pay.id,
                      groupId: groupId,
                    ),
                  ),
                ),
              ),
            ],
            _LedgerSubTab.valuation => [
              SliverToBoxAdapter(
                child: LiveCalculatorBody(
                  controller: c,
                  draft: _valuationDraft,
                ),
              ),
            ],
          },
        ],
      );
    },
  );
}
