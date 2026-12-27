import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_picker.dart';
import 'calculator_page.dart';
import 'finance_cards.dart';
import 'finance_detail_pages.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';
import 'fx_page.dart';
import 'payment_detail_page.dart';
import 'payment_pages.dart';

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

  void showAllGroups() {
    if (_groupId != null) {
      setState(() {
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
    final picked = await showAppPicker<String>(
      context,
      title: context.l10n.financeDisplayCurrency,
      selected: c.fx.displayCurrency,
      options: [
        for (final code in Money.currencies)
          AppPickerOption(
            key: ValueKey('ledger-currency-$code'),
            value: code,
            title: '$code · ${currencySymbol(code)}',
          ),
      ],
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
    if (picked == null || !mounted || !c.canMutate) return;
    if (picked == accountSentinel) {
      if (groupId != null) return;
      await showAppModal<bool>(
        context,
        builder: (_) => PaymentForm(controller: c),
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
              SliverToBoxAdapter(child: _overviewBody(context, c, scope)),
            ],
            _LedgerSubTab.calendar => _calendarSlivers(context, c, scope),
            _LedgerSubTab.payments => [
              SliverToBoxAdapter(child: _paymentsBody(context, c, scope)),
            ],
            _LedgerSubTab.valuation => [
              SliverToBoxAdapter(child: LiveCalculatorBody(controller: c)),
            ],
          },
        ],
      );
    },
  );

  /// Clean, zero-duplication Overview:
  /// 1. Monthly Reference Hero (+ Due Soon / Remaining Value shortcuts + honest coverage)
  /// 2. Optional 1-row collapsible Health Issues banner
  /// 3. Spending Breakdown (By provider / By group)
  Widget _overviewBody(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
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
          onTap: () => detail(FinanceMetric.monthly),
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
                    onTap: () => open(
                      (_) => RenewalsPage(controller: c, groupId: _groupId),
                    ),
                  ),
                  AppMetric(
                    label: metricLabel(l10n.uiFinanceTileRemaining, scope.value),
                    value: metricText(scope.value, emptyIsUnknown: true),
                    onTap: () => detail(FinanceMetric.value),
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
                onTap: () => setState(() => healthExpanded = !healthExpanded),
              ),
              if (healthExpanded) ...[
                if (reviewCount > 0)
                  AppRow(
                    key: const ValueKey('finance-fix-review'),
                    title: l10n.r22CostReview,
                    value: l10n.r22CostServers(reviewCount),
                    chevron: true,
                    onTap: () => detail(FinanceMetric.dueReview),
                  ),
                if (needsFx)
                  AppRow(
                    key: const ValueKey('finance-fix-fx'),
                    title: l10n.r22CostFx,
                    chevron: true,
                    onTap: openFx,
                  ),
                if (incompleteCount > 0)
                  AppRow(
                    key: const ValueKey('finance-fix-data'),
                    title: l10n.r22CostData,
                    value: l10n.r22CostServers(incompleteCount),
                    chevron: true,
                    onTap: () => detail(FinanceMetric.incomplete),
                  ),
              ],
            ],
          ),
        ],
        if (scope.records.isNotEmpty) _distribution(context, c, scope),
        const SizedBox(height: 16),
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
                onChanged: (v) => setState(() => byVendor = v),
              ),
              if (ratios != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: FinanceStackBar(
                    ratios: ratios,
                    colors: [
                      for (var i = 0; i < entries.length; i++)
                        _sliceColor(p, i),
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
                onTap: () => detail(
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

  /// Real interactive Calendar tab:
  /// 1. Optional overdue / due-today warning row
  /// 2. 6-month quick-jump strip (with compact amount previews)
  /// 3. Interactive 7-column monthly calendar grid (RenewalCalendar)
  /// 4. Selected-day or active-month summary card (full honest disclosure)
  /// 5. Lazy sliver list of matching renewal rows (tap to inspect, swipe to pay)
  List<Widget> _calendarSlivers(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
    final l10n = context.l10n;
    final p = context.palette;
    final forecast = scope.forecast;
    final activeIndex = _calendarMonthIndex.clamp(0, forecast.length - 1);
    final activeForecast = forecast[activeIndex];
    final today = c.today;
    final firstMonth = forecast.first.month;
    final rangeEnd = firstMonth.addMonths(forecast.length);
    final monthStart = activeForecast.month;
    final monthEnd = monthStart.addMonths(1);

    final allByDay = <LedgerDate, List<RenewalEvent>>{};
    for (final m in forecast) {
      for (final event in m.events) {
        (allByDay[event.date] ??= []).add(event);
      }
    }

    final rawSelected = _calendarSelectedDay;
    final selectedDay =
        rawSelected != null &&
            rawSelected.compareTo(today) >= 0 &&
            rawSelected.compareTo(monthStart) >= 0 &&
            rawSelected.compareTo(monthEnd) < 0
        ? rawSelected
        : null;

    final visibleEvents = selectedDay == null
        ? activeForecast.events
        : allByDay[selectedDay] ?? const <RenewalEvent>[];

    final summaryTotal = selectedDay == null
        ? activeForecast.total
        : aggregateAmounts(visibleEvents.map((e) => e.amount), c.fx);

    final summaryKnown = summaryTotal.knownPartLabel(
      l10n,
      eligibilityUnknown: scope.renewalEligibilityUnknown,
    );

    return [
      SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (scope.dueForReview.isNotEmpty) ...[
              const SizedBox(height: 8),
              AppSection(
                topSpacing: 0,
                children: [
                  AppRow(
                    key: const ValueKey('calendar-overdue-banner'),
                    icon: Icons.warning_amber_rounded,
                    iconColor: AppTints.amber,
                    title: l10n.v2CalendarOverdueBanner(
                      scope.dueForReview.length,
                    ),
                    chevron: true,
                    onTap: () => detail(FinanceMetric.dueReview),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            SingleChildScrollView(
              key: const ValueKey('calendar-month-strip'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (var i = 0; i < forecast.length; i++)
                    Padding(
                      padding: EdgeInsets.only(
                        right: i == forecast.length - 1 ? 0 : 8,
                      ),
                      child: _monthPill(
                        context,
                        c,
                        scope,
                        forecast[i],
                        index: i,
                        selected: i == activeIndex,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            RenewalCalendar(
              key: const ValueKey('ledger-renewal-calendar'),
              firstMonth: firstMonth,
              start: today,
              end: rangeEnd,
              today: today,
              displayedMonth: activeForecast.month,
              byDay: allByDay,
              selected: selectedDay,
              onMonthChanged: (nextMonth) {
                final idx = forecast.indexWhere((m) => m.month == nextMonth);
                if (idx >= 0) {
                  setState(() {
                    _calendarMonthIndex = idx;
                    _calendarSelectedDay = null;
                  });
                }
              },
              onChanged: (day) => setState(() => _calendarSelectedDay = day),
            ),
            const SizedBox(height: 10),
            AppCard(
              key: const ValueKey('calendar-summary'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          selectedDay != null
                              ? l10n.r25CalendarDay(
                                  selectedDay.toString(),
                                  visibleEvents.length,
                                )
                              : [
                                  l10n.financeForecastMonth(
                                    activeForecast.month.year,
                                    activeForecast.month.month,
                                    activeForecast.events.length,
                                  ),
                                  ?summaryKnown,
                                ].join(' · '),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.text,
                          ),
                        ),
                      ),
                      if (selectedDay != null)
                        AppLinkButton(
                          key: const ValueKey('calendar-clear-day'),
                          label: l10n.r25CalendarClear,
                          onPressed: () =>
                              setState(() => _calendarSelectedDay = null),
                        )
                      else if (activeIndex != 0)
                        AppLinkButton(
                          key: const ValueKey('calendar-today'),
                          label: l10n.v2CalendarToday,
                          onPressed: () => setState(() {
                            _calendarMonthIndex = 0;
                            _calendarSelectedDay = null;
                          }),
                        ),
                    ],
                  ),
                  if (selectedDay != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      [
                        l10n.r25CalendarSubtotal,
                        ?summaryKnown,
                      ].join(' · '),
                      style: context.footnoteStyle,
                    ),
                  ],
                  const SizedBox(height: 4),
                  FinanceTotalView(
                    total: summaryTotal,
                    fx: c.fx,
                    compact: true,
                    emptyIsUnknown:
                        scope.records.isEmpty ||
                        scope.renewalEligibilityUnknown,
                  ),
                  if (scope.renewalEligibilityUnknown) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.r21FinanceRenewalsUnknown,
                      style: context.footnoteStyle,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      AppLazySections(
        key: const ValueKey('calendar-events'),
        sections: [
          AppListSection(
            topSpacing: 10,
            count: visibleEvents.isEmpty ? 1 : visibleEvents.length,
            itemKey: (i) => visibleEvents.isEmpty
                ? const ValueKey('calendar-events-empty')
                : ValueKey(
                    'calendar-event-slot-${visibleEvents[i].server.id}-${visibleEvents[i].date}',
                  ),
            itemBuilder: (context, i) {
              if (visibleEvents.isEmpty) {
                return AppRow.custom(
                  child: AppEmptyState(
                    compact: true,
                    icon: Icons.event_available_outlined,
                    message: scope.renewalEligibilityUnknown
                        ? l10n.r21FinanceRenewalsUnknown
                        : l10n.financeNoKnownRenewals,
                  ),
                );
              }
              final event = visibleEvents[i];
              return renewalRow(
                context,
                c,
                event,
                scope.groupId,
                (onTap) => FinanceRenewalRow(
                  key: ValueKey(
                    'calendar-event-${event.server.id}-${event.date}',
                  ),
                  event: event,
                  controller: c,
                  onTap: onTap,
                ),
              );
            },
          ),
        ],
      ),
      const SliverToBoxAdapter(child: SizedBox(height: 16)),
    ];
  }

  Widget _monthPill(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
    ForecastMonth m, {
    required int index,
    required bool selected,
  }) {
    final l10n = context.l10n;
    final p = context.palette;
    final hasEvents = m.events.isNotEmpty;
    final monthLabel = m.month.year == c.today.year
        ? l10n.uiFinanceMonthShort('${m.month.month}')
        : '${m.month.year}/${m.month.month}';
    final String amountLabel;
    if (!hasEvents) {
      amountLabel = '—';
    } else if (m.total.covered == 0 && m.total.originals.isEmpty) {
      amountLabel = '×${m.events.length}';
    } else {
      final raw = overviewAmount(
        m.total,
        emptyIsUnknown: scope.renewalEligibilityUnknown,
      );
      final approx = m.total.usesRate(c.fx) ? '${l10n.r25CostApprox} ' : '';
      final partial =
          m.total.covered > 0 &&
              (!m.total.complete || scope.renewalEligibilityUnknown) &&
              raw != '—'
          ? '*'
          : '';
      amountLabel = '$approx$raw$partial';
    }

    final pillKnown = m.total.knownPartLabel(
      l10n,
      eligibilityUnknown: scope.renewalEligibilityUnknown,
    );
    final semanticLabel = [
      l10n.financeForecastMonth(m.month.year, m.month.month, m.events.length),
      ?pillKnown,
      amountLabel,
      if (scope.renewalEligibilityUnknown) l10n.r21FinanceRenewalsUnknown,
    ].join(' · ');

    return Semantics(
      button: true,
      selected: selected,
      label: semanticLabel,
      child: Material(
        color: selected ? p.primarySoft : p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? p.primary : p.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('calendar-month-$index'),
          onTap: () => setState(() {
            _calendarMonthIndex = index;
            _calendarSelectedDay = null;
          }),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 78, minHeight: 54),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      monthLabel,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: selected ? p.onPrimarySoft : p.text2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      amountLabel,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? p.onPrimarySoft
                            : hasEvents
                            ? p.text
                            : p.text3,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Dedicated Payments tab:
  /// 1. Period payment total card (honest coverage/FX) + quick "+ Record" CTA
  /// 2. Period & voided filter pills
  /// 3. Payment history list + "View All" drilldown
  Widget _paymentsBody(
    BuildContext context,
    LedgerController c,
    FinanceScope scope,
  ) {
    final l10n = context.l10n;
    final p = context.palette;
    final today = c.today;
    final filtered = c.payments.where((pay) {
      if (!showVoidedPayments && pay.voided) return false;
      if (!paymentInPeriod(pay, paymentPeriod, today)) return false;
      if (_groupId != null) {
        if (pay.isAccount) return false;
        final server = c.byId(pay.serverId!);
        if (server == null || (server.groupId ?? '') != _groupId) return false;
      }
      return true;
    }).toList()..sort((a, b) => b.paidDate.compareTo(a.paidDate));

    final periodTotal = aggregateAmounts(
      filtered.where((pay) => !pay.voided).map((pay) => FinanceAmount.money(pay.amount)),
      c.fx,
    );
    final summaryTitle = [
      l10n.v2PayPeriodSummary(paymentPeriod.label(l10n), periodTotal.total),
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
                    onPressed: c.canMutate
                        ? () => _recordQuickPayment(c, scope)
                        : null,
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
            for (final period in const [
              PaymentPeriod.month,
              PaymentPeriod.quarter,
              PaymentPeriod.year,
              PaymentPeriod.all,
            ])
              AppFilterPill(
                label: period.label(l10n),
                selected: paymentPeriod == period,
                onTap: () => setState(() => paymentPeriod = period),
              ),
            AppFilterPill(
              label: l10n.v2PayShowVoided,
              selected: showVoidedPayments,
              onTap: () =>
                  setState(() => showVoidedPayments = !showVoidedPayments),
            ),
          ],
        ),
        AppSection(
          headerAction: AppLinkButton(
            label: l10n.r22ListViewAll,
            onPressed: () => open(
              (_) => PaymentListPage(
                controller: c,
                groupId: _groupId,
                period: paymentPeriod,
                initialShowVoided: showVoidedPayments,
              ),
            ),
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
                  onTap: () => open(
                    (_) => PaymentDetailPage(
                      controller: c,
                      id: pay.id,
                      groupId: _groupId,
                    ),
                  ),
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
