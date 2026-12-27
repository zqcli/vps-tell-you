part of 'finance_detail_pages.dart';

class RenewalCalendar extends StatefulWidget {
  const RenewalCalendar({
    super.key,
    required this.firstMonth,
    required this.start,
    required this.end,
    required this.byDay,
    required this.selected,
    required this.onChanged,
    this.today,
    this.displayedMonth,
    this.onMonthChanged,
  });

  final LedgerDate firstMonth, start, end;
  final Map<LedgerDate, List<RenewalEvent>> byDay;
  final LedgerDate? selected;
  final ValueChanged<LedgerDate?> onChanged;
  final LedgerDate? today;
  final LedgerDate? displayedMonth;
  final ValueChanged<LedgerDate>? onMonthChanged;

  @override
  State<RenewalCalendar> createState() => _RenewalCalendarState();
}

class _RenewalCalendarState extends State<RenewalCalendar> {
  late LedgerDate _month = _clampMonth(
    widget.displayedMonth ?? widget.firstMonth,
  );

  LedgerDate _clampMonth(LedgerDate candidate) {
    final normalized = LedgerDate(candidate.year, candidate.month, 1);
    if (normalized.compareTo(widget.firstMonth) < 0 ||
        normalized.compareTo(widget.end) >= 0) {
      return widget.firstMonth;
    }
    return normalized;
  }

  LedgerDate get _effectiveMonth =>
      widget.displayedMonth != null ? _clampMonth(widget.displayedMonth!) : _month;

  @override
  void didUpdateWidget(RenewalCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.displayedMonth != null) {
      _month = _clampMonth(widget.displayedMonth!);
    } else if (_month.compareTo(widget.firstMonth) < 0 ||
        _month.compareTo(widget.end) >= 0) {
      _month = widget.firstMonth;
    }
  }

  void _move(int delta) {
    final next = _effectiveMonth.addMonths(delta);
    if (next.compareTo(widget.firstMonth) < 0 ||
        next.compareTo(widget.end) >= 0) {
      return;
    }
    setState(() => _month = next);
    widget.onMonthChanged?.call(next);
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final p = context.palette;
    final month = _effectiveMonth;
    final first = local.firstDayOfWeekIndex;
    final offset = (month.ordinal.weekday - first) % 7;
    final next = month.addMonths(1);
    final days = month.daysUntil(next);
    final multiple = widget.firstMonth.addMonths(1).compareTo(widget.end) < 0;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Column(
        children: [
          Row(
            children: [
              if (multiple)
                AppNavButton.icon(
                  Icons.chevron_left_rounded,
                  bare: true,
                  tooltip: local.previousMonthTooltip,
                  onPressed: month == widget.firstMonth ? null : () => _move(-1),
                ),
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    local.formatMonthYear(month.ordinal),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ),
              ),
              if (multiple)
                AppNavButton.icon(
                  Icons.chevron_right_rounded,
                  bare: true,
                  tooltip: local.nextMonthTooltip,
                  onPressed: next.compareTo(widget.end) >= 0
                      ? null
                      : () => _move(1),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                children: [
                  for (var i = 0; i < 7; i++)
                    ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          local.narrowWeekdays[(first + i) % 7],
                          textAlign: TextAlign.center,
                          style: context.footnoteStyle.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const TableRow(
                children: [
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                  SizedBox(height: 4),
                ],
              ),
              for (var week = -offset; week < days; week += 7)
                TableRow(
                  children: [
                    for (var i = week; i < week + 7; i++)
                      if (i < 0 || i >= days)
                        const SizedBox.shrink()
                      else
                        _day(context, month.addDays(i)),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, LedgerDate date) {
    final count = widget.byDay[date]?.length ?? 0;
    final p = context.palette;
    final active =
        date.compareTo(widget.start) >= 0 && date.compareTo(widget.end) < 0;
    final selected = date == widget.selected;
    final isToday = widget.today != null && date == widget.today;
    final hasEvents = active && count > 0;
    final local = MaterialLocalizations.of(context);
    final label = local.formatFullDate(date.ordinal);

    final Color? fill = selected
        ? p.primary
        : hasEvents
        ? p.primarySoft
        : null;
    final BoxBorder? border = selected
        ? null
        : isToday
        ? Border.all(color: p.primary.withValues(alpha: .6), width: 1.25)
        : hasEvents
        ? Border.all(color: p.primary.withValues(alpha: .22))
        : null;
    final Color dayColor = !active
        ? p.text3
        : selected
        ? p.onPrimary
        : hasEvents
        ? p.onPrimarySoft
        : isToday
        ? p.primary
        : p.text;
    final Color badgeColor = selected
        ? p.onPrimary
        : hasEvents
        ? p.onPrimarySoft
        : p.primary;

    return Semantics(
      key: ValueKey('renewal-day-$date'),
      button: true,
      enabled: active,
      selected: selected,
      label: active ? context.l10n.r25CalendarDay(label, count) : label,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: active ? () => widget.onChanged(selected ? null : date) : null,
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            margin: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: fill,
              border: border,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: (hasEvents || selected || isToday)
                          ? FontWeight.w700
                          : FontWeight.w400,
                      color: dayColor,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: hasEvents
                      ? Text(
                          '×$count',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: badgeColor,
                            fontFeatures: kTabularFigures,
                          ),
                        )
                      : isToday
                      ? Container(
                          width: 4.5,
                          height: 4.5,
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          decoration: BoxDecoration(
                            color: badgeColor,
                            shape: BoxShape.circle,
                          ),
                        )
                      : const Text(
                          ' ',
                          style: TextStyle(fontSize: 11.5),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
