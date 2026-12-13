import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/ledger_store.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_detail.dart';
import '../servers/server_form.dart';
import '../servers/server_record.dart';
import 'directory_widgets.dart';
import 'provider_directory.dart';
import 'provider_editor.dart';
import 'provider_record.dart';

class ProviderDetailsPage extends StatefulWidget {
  /// A local provider ([providerId]) or a catalog provider ([catalogId]); a
  /// catalog provider which has not been added yet shows an "Add" action.
  const ProviderDetailsPage({
    super.key,
    required this.ledger,
    this.providerId,
    this.catalogId,
  }) : assert(providerId != null || catalogId != null);
  final LedgerController ledger;
  final String? providerId, catalogId;
  @override
  State<ProviderDetailsPage> createState() => _ProviderDetailsPageState();
}

class _ProviderDetailsPageState extends State<ProviderDetailsPage> {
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

  Future<void> menu(
    LedgerController ledger,
    ProviderRecord provider,
    bool editable,
  ) => showAppActionMenu<void>(
    context,
    title: provider.name,
    actions: [
      AppMenuAction(
        key: const ValueKey('provider-rename'),
        label: context.l10n.providerUiRename,
        onPressed: editable
            ? () => open(() async {
                await editProvider(context, ledger, provider: provider);
              })
            : null,
      ),
      AppMenuAction(
        key: const ValueKey('provider-delete'),
        label: context.l10n.r9ProviderDelete,
        destructive: true,
        onPressed: editable
            ? () => open(() => _delete(ledger, provider))
            : null,
      ),
    ],
  );

  Future<void> _delete(LedgerController ledger, ProviderRecord provider) async {
    final count = ledger.providerUsage[provider.id]?.length ?? 0;
    final confirmed = await showAppConfirm(
      context,
      title: LocalizedText((l10n) => l10n.r9ProviderDeleteTitle(provider.name)),
      message: LocalizedText((l10n) => l10n.r9ProviderDeleteMessage(count)),
      action: LocalizedText((l10n) => l10n.r9ProviderDelete),
      dangerous: true,
    );
    if (!confirmed || !mounted) return;
    try {
      await ledger.mutate(() => ledger.store.deleteProvider(provider));
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  void _copyWebsite(DirectoryProvider provider) {
    Clipboard.setData(ClipboardData(text: provider.website));
    showAppToast(context, context.l10n.r9WebsiteCopied);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.ledger,
    builder: (context, _) {
      final ledger = widget.ledger;
      final l10n = context.l10n;
      final local = widget.providerId != null
          ? ledger.providers.where((p) => p.id == widget.providerId).firstOrNull
          : ledger.localProviderForCatalog(widget.catalogId!);
      final catalog = local != null
          ? ledger.directoryProviderFor(local)
          : ledger.directory.provider(widget.catalogId ?? '');
      final name = local?.name ?? catalog?.displayName(l10n);
      if (name == null) {
        return AppScaffold(
          title: l10n.providerUiDetails,
          largeTitle: false,
          children: [
            ProviderNotices(ledger),
            if (widget.providerId != null || ledger.directory.loaded)
              AppBanner(
                text: l10n.providerUiUnavailable,
                tone: AppTone.amber,
                icon: Icons.warning_amber_rounded,
              ),
          ],
        );
      }
      final servers = ledger.providerUsage[local?.id] ?? const <ServerRecord>[];
      final description = catalog?.displayDescription(l10n) ?? '';
      final editable = !opening && ledger.canMutate;
      final pendingCatalog = local == null ? catalog?.refIn(l10n) : null;
      return AppScaffold(
        title: l10n.providerUiDetails,
        largeTitle: false,
        actions: [
          if (local != null)
            AppNavButton.icon(
              Icons.more_horiz_rounded,
              key: const ValueKey('provider-menu'),
              tooltip: l10n.serverMoreActions,
              onPressed: editable ? () => menu(ledger, local, editable) : null,
            ),
        ],
        children: [
          ProviderNotices(ledger),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Row(
              children: [
                ProviderLogo(
                  ledger: ledger,
                  provider: local,
                  directoryId: widget.catalogId,
                  name: name,
                  size: 60,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 22,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: context.palette.text,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l10n.r6CatProviderSummary(servers.length),
                        style: TextStyle(
                          fontSize: 14,
                          color: context.palette.text2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      StatusPill(
                        key: const ValueKey('provider-badge'),
                        catalog != null
                            ? l10n.r8BadgeCatalog
                            : l10n.r8BadgeCustom,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (catalog != null) ...[
            if (description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                child: Text(
                  description,
                  key: const ValueKey('provider-description'),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: context.palette.text,
                  ),
                ),
              ),
            AppSection(
              topSpacing: 8,
              children: [
                AppRow(
                  key: const ValueKey('provider-website'),
                  icon: Icons.language_rounded,
                  title: l10n.r9Website,
                  subtitle: catalog.website,
                  subtitleMaxLines: 2,
                  trailing: Icon(
                    Icons.copy_outlined,
                    size: 18,
                    color: context.palette.text3,
                  ),
                  onTap: () => _copyWebsite(catalog),
                ),
              ],
            ),
          ],
          if (local == null) ...[
            AppBanner(
              text: l10n.r6CatCatalogProviderHelp,
              icon: Icons.info_outline_rounded,
            ),
            AppSection(
              topSpacing: 10,
              children: [
                AppRow(
                  key: const ValueKey('provider-add-catalog'),
                  center: true,
                  title: l10n.providerUiAdd,
                  enabled: editable,
                  onTap: editable
                      ? () => open(() async {
                          try {
                            await ledger.mutate(
                              () => ledger.store.addCatalogProvider(
                                pendingCatalog!,
                              ),
                            );
                          } catch (error) {
                            if (context.mounted) showFailure(context, error);
                          }
                        })
                      : null,
                ),
              ],
            ),
          ],
          if (servers.isNotEmpty)
            AppSection(
              header: l10n.providerUiDevices,
              children: [
                for (final server in servers)
                  AppRow(
                    key: ValueKey('provider-device-${server.id}'),
                    icon: Icons.dns_outlined,
                    title: server.name,
                    subtitle: [
                      if (server.archived) l10n.archivedRecords,
                      server.primaryAddress,
                    ].where((s) => s.isNotEmpty).join(' · '),
                    chevron: true,
                    onTap: opening
                        ? null
                        : () => open(() async {
                            await Navigator.push<void>(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ServerDetail(
                                  controller: ledger,
                                  id: server.id,
                                ),
                              ),
                            );
                          }),
                  ),
              ],
            ),
          AppSection(
            children: [
              AppRow(
                key: const ValueKey('provider-add-server'),
                center: true,
                title: l10n.serverAdd,
                enabled: editable,
                onTap: editable
                    ? () => open(() async {
                        final id = await showAppModal<String>(
                          context,
                          builder: (_) => ServerForm(
                            controller: ledger,
                            businessProvider: local,
                            catalogProvider: pendingCatalog,
                          ),
                        );
                        if (id != null &&
                            context.mounted &&
                            ledger.byId(id) != null) {
                          await Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ServerDetail(controller: ledger, id: id),
                            ),
                          );
                        }
                      })
                    : null,
              ),
            ],
          ),
        ],
      );
    },
  );
}
