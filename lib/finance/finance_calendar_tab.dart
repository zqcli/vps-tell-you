import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'finance_cards.dart';
import 'finance_detail_pages.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';
import 'finance_widgets.dart';

/// Builds the slivers for Ledger's interactive Calendar sub-tab using
/// [FinanceScope.forecastEventsByDay] so forecast dates are grouped once per
/// ledger revision rather than rebuilt on every frame.
List<Widget> buildFinanceCalendarSlivers({
  required BuildContext context,
  required LedgerController controller,
  required FinanceScope scope,
  required int monthIndex,
  required LedgerDate? selectedDay,
  required ValueChanged<int> onSelectMonth,
  required ValueChanged<LedgerDate?> onSelectDay,
  required VoidCallback onOpenDueReview,
}) {
  final l10n = context.l10n;
  final p = context.palette;
  final forecast = scope.forecast;
  final activeIndex = monthIndex.clamp(0, forecast.length - 1);
  final activeForecast = forecast[activeIndex];
  final today = controller.today;
  final firstMonth = forecast.first.month;
  final rangeEnd = firstMonth.addMonths(forecast.length);
  final monthStart = activeForecast.month;
  final monthEnd = monthStart.addMonths(1);
  final allByDay = scope.forecastEventsByDay;

  final validSelectedDay =
      selectedDay != null &&
          selectedDay.compareTo(today) >= 0 &&
          selectedDay.compareTo(monthStart) >= 0 &&
          selectedDay.compareTo(monthEnd) < 0
      ? selectedDay
      : null;

  final visibleEvents = validSelectedDay == null
      ? activeForecast.events
      : allByDay[validSelectedDay] ?? const <RenewalEvent>[];

  final summaryTotal = validSelectedDay == null
      ? activeForecast.total
      : aggregateAmounts(visibleEvents.map((e) => e.amount), controller.fx);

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
                  onTap: onOpenDueReview,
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
                    child: _CalendarMonthPill(
                      controller: controller,
                      scope: scope,
                      month: forecast[i],
                      index: i,
                      selected: i == activeIndex,
                      onTap: () => onSelectMonth(i),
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
            selected: validSelectedDay,
            onMonthChanged: (nextMonth) {
              final idx = forecast.indexWhere((m) => m.month == nextMonth);
              if (idx >= 0) onSelectMonth(idx);
            },
            onChanged: onSelectDay,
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
                        validSelectedDay != null
                            ? l10n.r25CalendarDay(
                                validSelectedDay.toString(),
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
                    if (validSelectedDay != null)
                      AppLinkButton(
                        key: const ValueKey('calendar-clear-day'),
                        label: l10n.r25CalendarClear,
                        onPressed: () => onSelectDay(null),
                      )
                    else if (activeIndex != 0)
                      AppLinkButton(
                        key: const ValueKey('calendar-today'),
                        label: l10n.v2CalendarToday,
                        onPressed: () => onSelectMonth(0),
                      ),
                  ],
                ),
                if (validSelectedDay != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    [l10n.r25CalendarSubtotal, ?summaryKnown].join(' · '),
                    style: context.footnoteStyle,
                  ),
                ],
                const SizedBox(height: 4),
                FinanceTotalView(
                  total: summaryTotal,
                  fx: controller.fx,
                  compact: true,
                  emptyIsUnknown:
                      scope.records.isEmpty || scope.renewalEligibilityUnknown,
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
              controller,
              event,
              scope.groupId,
              (onTap) => FinanceRenewalRow(
                key: ValueKey('calendar-event-${event.server.id}-${event.date}'),
                event: event,
                controller: controller,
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

class _CalendarMonthPill extends StatelessWidget {
  const _CalendarMonthPill({
    required this.controller,
    required this.scope,
    required this.month,
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final LedgerController controller;
  final FinanceScope scope;
  final ForecastMonth month;
  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final m = month;
    final hasEvents = m.events.isNotEmpty;
    final monthLabel = m.month.year == controller.today.year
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
      final approx = m.total.usesRate(controller.fx)
          ? '${l10n.r25CostApprox} '
          : '';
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
          onTap: onTap,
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
}
