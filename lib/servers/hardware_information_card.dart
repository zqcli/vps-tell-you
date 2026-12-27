import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import 'server_resources.dart';

/// Displays hardware specs as crisp nested subtle tiles inside a single
/// card surface (eliminating white-on-white card nesting).
class HardwareInformationCard extends StatelessWidget {
  const HardwareInformationCard(
    this.resources, {
    super.key,
    this.showAddresses = true,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
  });
  final ServerResources? resources;
  final bool showAddresses;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final data = resources;
    final l10n = context.l10n;
    String bytes(int? value) =>
        value == null ? l10n.serverNotEntered : ServerResources.formatBytes(value);
    String? shortPeriod(int? months) => switch (months) {
      1 => l10n.r20PeriodShortMonth,
      3 => l10n.r20PeriodShortQuarter,
      12 => l10n.r20PeriodShortYear,
      _ => null,
    };
    String trafficValue(String quota, int? months, bool known) => !known
        ? quota
        : shortPeriod(months) == null
        ? '$quota / ${l10n.resourcePeriodNotSet}'
        : l10n.r20TrafficPerPeriod(quota, shortPeriod(months)!);
    final traffic = data?.trafficUnlimited == true
        ? l10n.resourceUnlimitedConfirmed
        : bytes(data?.trafficBytes);
    final trafficKnown =
        data?.trafficUnlimited == true || data?.trafficBytes != null;

    final tiles = <_HardwareTile>[
      _HardwareTile(
        icon: Icons.memory_rounded,
        title: l10n.resourceVcpuCount,
        value: data?.vcpu == null ? null : '${data!.vcpu} vCPU',
      ),
      _HardwareTile(
        icon: Icons.developer_board_rounded,
        title: l10n.resourceMemoryCapacity,
        value: data?.ramBytes == null ? null : bytes(data?.ramBytes),
      ),
      _HardwareTile(
        icon: Icons.storage_rounded,
        title: l10n.resourceDiskCapacity,
        value: data?.diskBytes == null ? null : bytes(data?.diskBytes),
      ),
      _HardwareTile(
        icon: Icons.swap_vert_rounded,
        title: l10n.resourceTrafficQuotaLabel,
        value: trafficValue(traffic, data?.trafficPeriodMonths, trafficKnown),
        known: trafficKnown,
      ),
      if (showAddresses) ...[
        _HardwareTile(
          icon: Icons.public_rounded,
          title: l10n.r6IpIpv4,
          value: data?.ip,
          mono: true,
        ),
        _HardwareTile(
          icon: Icons.sell_outlined,
          title: l10n.resourceHostname,
          value: data?.hostname,
        ),
      ],
    ];

    final ipv6 = _HardwareTile(
      key: const ValueKey('hardware-ipv6'),
      icon: Icons.public_rounded,
      title: l10n.r6IpIpv6,
      value: data?.ipv6,
      mono: true,
      wrap: true,
    );

    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 32;
        final columns = width / scale >= 240 ? 2 : 1;
        final rows = <Widget>[];
        for (var start = 0; start < tiles.length; start += columns) {
          final cells = tiles.skip(start).take(columns).toList();
          rows.add(
            Padding(
              padding: EdgeInsets.only(top: start == 0 ? 0 : 8),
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
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...rows,
              if (showAddresses && (data?.ipv6.isNotEmpty ?? false))
                Padding(padding: const EdgeInsets.only(top: 8), child: ipv6),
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
    this.wrap = false,
  });
  final IconData icon;
  final String title;
  final String? value;
  final bool known;
  final bool mono;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final empty = value == null || value!.isEmpty;
    final unknown = empty || !known;
    final text = empty ? context.l10n.serverNotEntered : value!;
    final style = (mono && !empty ? kMonoTextStyle : const TextStyle()).copyWith(
      fontSize: mono && !empty ? 13 : 15,
      height: 1.25,
      fontWeight: unknown ? FontWeight.w400 : FontWeight.w600,
      color: unknown ? p.text3 : p.text,
      fontFeatures: kTabularFigures,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 10),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border, width: .8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13.5, color: p.text2),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: p.text2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (wrap)
            Text(text, style: style)
          else
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
        ],
      ),
    );
  }
}
