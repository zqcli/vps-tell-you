import 'package:flutter/material.dart';

import '../core/search_match.dart';
import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import 'server_record.dart';

/// Preserves the caller's scope and order. Null means cancel; [first] can
/// supply a distinct value such as '' for a temporary target or all servers.
/// Pass [sshHosts] (even if empty) to show the host the SSH form will use.
Future<String?> showServerPicker(
  BuildContext context, {
  required String title,
  required List<ServerRecord> servers,
  String? selected,
  Map<String, String>? sshHosts,
  AppPickerOption<String>? first,
  String Function(ServerRecord)? serverTitle,
  String? Function(ServerRecord)? serverSubtitle,
  Key Function(ServerRecord)? serverKey,
  String? footnote,
}) {
  String target(ServerRecord s) => sshHosts?[s.id] ?? s.primaryAddress;
  final targetLabel = sshHosts == null ? null : context.l10n.uiConnTarget;
  final names = <String>{};
  final duplicates = <String>{};
  for (final server in servers) {
    final name = foldSearch(server.name.trim());
    if (!names.add(name)) duplicates.add(name);
  }
  final groups = <(String, String), List<ServerRecord>>{};
  if (duplicates.isNotEmpty) {
    for (final server in servers) {
      final name = foldSearch(server.name.trim());
      if (!duplicates.contains(name)) continue;
      final key = (name, foldSearch(target(server)));
      (groups[key] ??= []).add(server);
    }
  }

  // Compare each field once per group, not each row against every peer.
  final hints = <String, List<String>>{};
  for (final group in groups.values) {
    if (group.length < 2) continue;
    for (final field in <String Function(ServerRecord)>[
      (s) => s.resources?.ip ?? '',
      (s) => s.resources?.ipv6 ?? '',
      (s) => s.resources?.hostname ?? '',
      (s) => s.host,
      (s) => s.region,
      (s) => s.vendor,
    ]) {
      final firstValue = field(group.first);
      if (group.every((s) => field(s) == firstValue)) continue;
      for (final s in group) {
        final value = field(s);
        if (value.isNotEmpty) (hints[s.id] ??= []).add(value);
      }
    }
  }

  AppPickerOption<String> option(ServerRecord s, String query) {
    final subtitle = serverSubtitle?.call(s);
    final duplicate = duplicates.contains(foldSearch(s.name.trim()));
    final details = <String>{};
    if (subtitle == null || duplicate || query.isNotEmpty) {
      final host = target(s);
      final address = query.isEmpty || foldSearch(host).contains(query)
          ? host
          : _addresses(s).firstWhere(
              (a) => foldSearch(a).contains(query),
              orElse: () => host,
            );
      if (address.isNotEmpty) details.add(address);
      if (address != host && targetLabel != null) {
        details.add('$targetLabel: $host');
      } else if (duplicate && host.isNotEmpty) {
        details.add(host);
      }
      for (final hint in hints[s.id] ?? const <String>[]) {
        if (hint != host) details.add(hint);
      }
    }
    if (subtitle != null) details.add(subtitle);
    return AppPickerOption(
      value: s.id,
      key: serverKey?.call(s) ?? ValueKey('server-picker-${s.id}'),
      title: serverTitle?.call(s) ?? s.name,
      subtitle: details.isEmpty ? null : details.join(' · '),
    );
  }

  if (servers.length <= 8) {
    return showAppPicker<String>(
      context,
      title: title,
      selected: selected,
      footnote: footnote,
      options: [?first, for (final s in servers) option(s, '')],
    );
  }
  return showAppModal<String>(
    context,
    builder: (_) => _ServerSearch(
      title: title,
      servers: servers,
      sshHosts: sshHosts,
      selected: selected,
      first: first,
      option: option,
      footnote: footnote,
    ),
  );
}

Iterable<String> _addresses(ServerRecord s) => [
  s.resources?.ip,
  s.resources?.ipv6,
  s.resources?.hostname,
  s.host,
].whereType<String>();

class _ServerSearch extends StatefulWidget {
  const _ServerSearch({
    required this.title,
    required this.servers,
    required this.sshHosts,
    required this.selected,
    required this.first,
    required this.option,
    required this.footnote,
  });

  final String title;
  final List<ServerRecord> servers;
  final Map<String, String>? sshHosts;
  final String? selected, footnote;
  final AppPickerOption<String>? first;
  final AppPickerOption<String> Function(ServerRecord, String) option;

  @override
  State<_ServerSearch> createState() => _ServerSearchState();
}

class _ServerSearchState extends State<_ServerSearch> {
  final query = TextEditingController();
  final searchText = <String, String>{};

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = foldSearch(query.text.trim());
    final first = text.isEmpty ? widget.first : null;
    final results = text.isEmpty
        ? widget.servers
        : widget.servers.where((s) {
            final fields = searchText.putIfAbsent(
              s.id,
              () => foldSearch(
                [s.name, ..._addresses(s), ?widget.sshHosts?[s.id]].join('\n'),
              ),
            );
            return fields.contains(text);
          }).toList();
    return AppScaffold(
      title: widget.title,
      largeTitle: false,
      leading: AppNavButton.icon(
        Icons.close_rounded,
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        onPressed: () => Navigator.maybePop(context),
      ),
      slivers: [
        AppPinnedSearch(
          controller: query,
          placeholder: context.l10n.r22ListSearch,
          onChanged: (_) => setState(() {}),
        ),
        if (results.isEmpty)
          AppListMessage(context.l10n.r8NoMatches)
        else
          AppLazySections(
            sections: [
              AppListSection(
                footer: widget.footnote,
                count: results.length + (first == null ? 0 : 1),
                itemBuilder: (context, index) {
                  final item = first != null && index == 0
                      ? first
                      : widget.option(
                          results[first == null ? index : index - 1],
                          text,
                        );
                  final selected = item.value == widget.selected;
                  return AppRow(
                    selected: selected,
                    key: item.key,
                    icon: item.icon,
                    iconColor: item.iconColor,
                    title: item.title,
                    subtitle: item.subtitle,
                    trailing: selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 22,
                            color: context.palette.primary,
                          )
                        : null,
                    onTap: () => Navigator.pop(context, item.value),
                  );
                },
              ),
            ],
          ),
      ],
    );
  }
}
