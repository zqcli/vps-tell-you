import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../providers/directory_widgets.dart';
import '../providers/provider_pages.dart';
import 'ledger_controller.dart';
import 'server_record.dart';

/// Small grey caption above a free-form card (same metrics as the
/// [AppSection] header).
class DetailSectionHeader extends StatelessWidget {
  const DetailSectionHeader(this.title, {super.key, this.action});
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 22, 32, 7),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        Text(
          title,
          style: TextStyle(fontSize: 13, color: context.palette.text2),
        ),
        ?action,
      ],
    ),
  );
}

class DetailDisclosure extends StatefulWidget {
  const DetailDisclosure({
    super.key,
    required this.rowKey,
    required this.title,
    this.summary = const [],
    this.builder,
    this.childrenBuilder,
  }) : assert(builder != null || childrenBuilder != null);
  final Key rowKey;
  final String title;
  final List<String> summary;
  final WidgetBuilder? builder;
  final List<Widget> Function(BuildContext)? childrenBuilder;

  @override
  State<DetailDisclosure> createState() => _DetailDisclosureState();
}

class _DetailDisclosureState extends State<DetailDisclosure> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Semantics(
        expanded: expanded,
        child: AppRow.custom(
          key: widget.rowKey,
          trailing: AppDisclosureIcon(expanded: expanded),
          onTap: () => setState(() => expanded = !expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    color: context.palette.text,
                  ),
                ),
                if (!expanded && widget.summary.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 3,
                    children: [
                      for (final part in widget.summary)
                        Text(
                          part,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            color: context.palette.text2,
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      if (expanded && widget.builder != null) widget.builder!(context),
      if (expanded && widget.childrenBuilder != null)
        ...widget.childrenBuilder!(context),
    ],
  );
}

class ServerProviderCard extends StatefulWidget {
  const ServerProviderCard({
    super.key,
    required this.controller,
    required this.server,
  });
  final LedgerController controller;
  final ServerRecord server;
  @override
  State<ServerProviderCard> createState() => _ServerProviderCardState();
}

class _ServerProviderCardState extends State<ServerProviderCard> {
  bool opening = false;

  Future<void> open(Future<void> Function() action) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final server = widget.server;
    final l10n = context.l10n;
    final provider = controller.providerFor(server);
    return AppSection(
      header: l10n.r6CatServerSection,
      footer: l10n.r6CatServerFooter,
      children: [
        AppRow(
          key: const ValueKey('server-provider-link'),
          leading: ProviderLogo(
            ledger: controller,
            provider: provider,
            mark: provider == null
                ? null
                : serverProviderMark(controller, server),
            size: 30,
          ),
          title: provider?.name ?? l10n.providerUiUnspecified,
          subtitle: l10n.providerUiOpenProvider,
          chevron: true,
          onTap: provider == null || opening
              ? null
              : () => open(() async {
                  await Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ProviderDetailsPage(
                        ledger: controller,
                        providerId: provider.id,
                      ),
                    ),
                  );
                }),
        ),
      ],
    );
  }
}
