import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import 'server_resources.dart';

/// Reviewed hardware is local, optional and never replaced by cloud refreshes.
///
/// Shown as a grid of small tiles (three per row, fewer at large text sizes);
/// unknown values stay greyed "not entered" and are never rendered as zero.
class HardwareInformationCard extends StatelessWidget {
  const HardwareInformationCard(this.resources, {super.key});
  final ServerResources? resources;

  @override
  Widget build(BuildContext context) {
    final data = resources;
    String bytes(int? value) => value == null
        ? context.l10n.serverNotEntered
        : ServerResources.formatBytes(value);
    // Short period ("1000 GiB/mo") so the tile value stays on one line.
    String? shortPeriod(int? months) => switch (months) {
      1 => context.l10n.r20PeriodShortMonth,
      3 => context.l10n.r20PeriodShortQuarter,
      12 => context.l10n.r20PeriodShortYear,
      _ => null,
    };
    String trafficValue(String quota, int? months, bool known) => !known
        ? quota
        : shortPeriod(months) == null
        ? '$quota / ${context.l10n.resourcePeriodNotSet}'
        : context.l10n.r20TrafficPerPeriod(quota, shortPeriod(months)!);
    final traffic = data?.trafficUnlimited == true
        ? context.l10n.resourceUnlimitedConfirmed
        : bytes(data?.trafficBytes);
    final trafficKnown =
        data?.trafficUnlimited == true || data?.trafficBytes != null;
    final tiles = <_HardwareTile>[
      _HardwareTile(
        icon: Icons.memory_rounded,
        title: context.l10n.resourceVcpuCount,
        value: data?.vcpu?.toString(),
      ),
      _HardwareTile(
        icon: Icons.developer_board_rounded,
        title: context.l10n.resourceMemoryCapacity,
        value: data?.ramBytes == null ? null : bytes(data?.ramBytes),
      ),
      _HardwareTile(
        icon: Icons.storage_rounded,
        title: context.l10n.resourceDiskCapacity,
        value: data?.diskBytes == null ? null : bytes(data?.diskBytes),
      ),
      _HardwareTile(
        icon: Icons.swap_vert_rounded,
        title: context.l10n.resourceTrafficQuotaLabel,
        value: trafficValue(traffic, data?.trafficPeriodMonths, trafficKnown),
        known: trafficKnown,
      ),
      _HardwareTile(
        icon: Icons.public_rounded,
        title: context.l10n.r6IpIpv4,
        value: data?.ip,
        mono: true,
      ),
      _HardwareTile(
        icon: Icons.sell_outlined,
        title: context.l10n.resourceHostname,
        value: data?.hostname,
      ),
    ];
    // IPv6 can be 39 characters: it gets a full-width tile below the grid.
    final ipv6 = _HardwareTile(
      key: const ValueKey('hardware-ipv6'),
      icon: Icons.public_rounded,
      title: context.l10n.r6IpIpv6,
      value: data?.ipv6,
      mono: true,
      maxLines: 3,
    );
    // Three columns need ~100 px per tile; large text or narrow screens fall
    // back to two (then one) columns instead of clipping values.
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 32;
        final columns = width / scale >= 330 && scale <= 1.3
            ? 3
            : width / scale >= 210
            ? 2
            : 1;
        final rows = <Widget>[];
        for (var start = 0; start < tiles.length; start += columns) {
          final cells = tiles.skip(start).take(columns).toList();
          rows.add(
            Padding(
              padding: EdgeInsets.only(top: start == 0 ? 0 : 8),
              // No IntrinsicHeight (the tile's LayoutBuilder cannot answer it):
              // every tile has the same fixed-height value line, so rows
              // are even by construction.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < columns; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: i < cells.length
                          ? cells[i]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...rows,
              Padding(padding: const EdgeInsets.only(top: 8), child: ipv6),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
                child: Text(
                  context.l10n.resourceCardHelp,
                  style: context.footnoteStyle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HardwareTile extends StatelessWidget {
  const _HardwareTile({
    super.key,
    required this.icon,
    required this.title,
    required this.value,
    this.known = true,
    this.mono = false,
    this.maxLines = 1,
  });
  final IconData icon;
  final String title;

  /// `null` or empty renders the greyed "not entered" placeholder.
  final String? value;

  /// `false` greys a composite value (traffic) whose quota is unknown.
  final bool known;
  final bool mono;
  final int maxLines;

  /// Single-line tiles never break a value mid-token ("1000 GiB/" + "mo"):
  /// the value shrinks to fit, down to [_minFit] of its size, and only then
  /// ellipsizes (long user values such as a hostname). The multi-line IPv6
  /// tile ([maxLines] > 1) wraps instead.
  Widget _value(BuildContext context, String text, TextStyle style) {
    if (maxLines > 1) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    final lineHeight = MediaQuery.textScalerOf(context).scale(16) * 1.25;
    return SizedBox(
      height: lineHeight,
      child: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            // Measure with the inherited font / letter spacing the Text will use.
            text: TextSpan(
              text: text,
              style: DefaultTextStyle.of(context).style.merge(style),
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          final natural = painter.width;
          painter.dispose();
          final fit = natural <= box.maxWidth || !box.hasBoundedWidth
              ? 1.0
              : (box.maxWidth / natural * .99).clamp(_minFit, 1.0);
          return Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: fit == 1
                ? style
                : style.copyWith(fontSize: style.fontSize! * fit),
          );
        },
      ),
    );
  }

  static const _minFit = .7;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final empty = value == null || value!.isEmpty;
    final unknown = empty || !known;
    final text = empty ? context.l10n.serverNotEntered : value!;
    // The "Not entered" placeholder is prose, not an address: keep it in the
    // proportional font so it fits a narrow tile on one line.
    final valueStyle = (mono && !empty ? kMonoTextStyle : const TextStyle())
        .copyWith(
          fontSize: mono && !empty ? 14 : 16,
          height: 1.25,
          fontWeight: unknown ? FontWeight.w400 : FontWeight.w600,
          color: unknown ? p.text3 : p.text,
          fontFeatures: kTabularFigures,
        );
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 14, color: p.text2),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: p.text2),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _value(context, text, valueStyle),
          ],
        ),
      ),
    );
  }
}
