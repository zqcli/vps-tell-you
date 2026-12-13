part of 'finance_detail_pages.dart';

class _RenewalCalendar extends StatefulWidget {
  const _RenewalCalendar({
    super.key,
    required this.firstMonth,
    required this.start,
    required this.end,
    required this.byDay,
    required this.selected,
    required this.onChanged,
  });

  final LedgerDate firstMonth, start, end;
  final Map<LedgerDate, List<RenewalEvent>> byDay;
  final LedgerDate? selected;
  final ValueChanged<LedgerDate?> onChanged;

  @override
  State<_RenewalCalendar> createState() => _RenewalCalendarState();
}

class _RenewalCalendarState extends State<_RenewalCalendar> {
  late LedgerDate month = widget.firstMonth;

  @override
  void didUpdateWidget(_RenewalCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (month.compareTo(widget.firstMonth) < 0 ||
        month.compareTo(widget.end) >= 0) {
      month = widget.firstMonth;
    }
  }

  void move(int delta) {
    setState(() => month = month.addMonths(delta));
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final first = local.firstDayOfWeekIndex;
    final offset = (month.ordinal.weekday - first) % 7;
    final next = month.addMonths(1);
    final days = month.daysUntil(next);
    final multiple = widget.firstMonth.addMonths(1).compareTo(widget.end) < 0;

    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              if (multiple)
                AppNavButton.icon(
                  Icons.chevron_left_rounded,
                  bare: true,
                  tooltip: local.previousMonthTooltip,
                  onPressed: month == widget.firstMonth ? null : () => move(-1),
                ),
              Expanded(
                child: Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    local.formatMonthYear(month.ordinal),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: context.palette.text,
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
                      : () => move(1),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Table(
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                children: [
                  for (var i = 0; i < 7; i++)
                    ExcludeSemantics(
                      child: Text(
                        local.narrowWeekdays[(first + i) % 7],
                        textAlign: TextAlign.center,
                        style: context.footnoteStyle,
                      ),
                    ),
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
    final local = MaterialLocalizations.of(context);
    final label = local.formatFullDate(date.ordinal);
    final accent = selected ? p.onPrimarySoft : p.primary;
    final dayColor = !active
        ? p.text3
        : count > 0 || selected
        ? accent
        : p.text;
    return Semantics(
      key: ValueKey('renewal-day-$date'),
      button: true,
      enabled: active,
      selected: selected,
      label: active ? context.l10n.r25CalendarDay(label, count) : label,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: active ? () => widget.onChanged(selected ? null : date) : null,
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            margin: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              color: selected ? p.primarySoft : null,
              border: selected ? Border.all(color: p.primary) : null,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${date.day}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: count > 0 || selected
                          ? FontWeight.w700
                          : FontWeight.w400,
                      color: dayColor,
                    ),
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    count > 0 ? '×$count' : ' ',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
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
