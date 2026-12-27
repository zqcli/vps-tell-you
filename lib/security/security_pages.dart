import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'credential_form.dart';
import 'credential_pages.dart';
import 'host_trust_pages.dart';
import 'security_controller.dart';
import 'security_models.dart';
import 'security_widgets.dart';

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key, required this.ledger});
  final LedgerController ledger;
  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  String search = '';
  CredentialKind? filter;
  bool loading = true;
  SecurityController get security => widget.ledger.security;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    await security.initialize();
    if (mounted) setState(() => loading = false);
  }

  Future<void> add() async {
    final kind = await showAppPicker<CredentialKind>(
      context,
      title: context.l10n.securityAddLoginCredential,
      options: [
        AppPickerOption(
          value: CredentialKind.privateKey,
          title: context.l10n.securityImportKey,
          subtitle: context.l10n.securityImportKeySubtitle,
          icon: credentialIcon(CredentialKind.privateKey),
        ),
        AppPickerOption(
          value: CredentialKind.password,
          title: context.l10n.securitySaveUsernamePassword,
          subtitle: context.l10n.securityReusableCredential,
          icon: credentialIcon(CredentialKind.password),
        ),
      ],
    );
    if (kind != null && mounted) {
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => CredentialForm(ledger: widget.ledger, kind: kind),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: security,
    builder: (context, _) {
      final l10n = context.l10n;
      final query = search.trim().toLowerCase();
      final linked = referenceCounts(security, (s) => s.credentialId);
      final visible = security.credentials
          .where(
            (c) =>
                (filter == null || c.kind == filter) &&
                '${c.name} ${c.defaultUsername}'.toLowerCase().contains(query),
          )
          .toList();
      return AppScaffold(
        title: l10n.securityTitle,
        actions: [
          AppNavButton.icon(
            Icons.add_rounded,
            tooltip: l10n.securityAddCredential,
            primary: true,
            onPressed: security.busy || security.needsReload ? null : add,
          ),
        ],
        children: loading
            ? securityLoadingChildren
            : [
                SecurityNotice(controller: security),
                const SizedBox(height: 10),
                AppSearchField(
                  key: const ValueKey('credential-search'),
                  placeholder: l10n.securitySearchCredentials,
                  onChanged: (value) => setState(() => search = value),
                ),
                const SizedBox(height: 12),
                AppChipRow(
                  children: [
                    for (final entry in <CredentialKind?, String>{
                      null: l10n.securityAll,
                      CredentialKind.privateKey: l10n.securityPrivateKeyKind,
                      CredentialKind.password: l10n.securityPasswordKind,
                    }.entries)
                      AppChip(
                        label: entry.value,
                        selected: filter == entry.key,
                        onTap: () => setState(() => filter = entry.key),
                      ),
                  ],
                ),
                AppSection(
                  header: l10n.securityCredentialCount(
                    security.credentials.length,
                  ),
                  footer: l10n.securityCredentialStorageNotice,
                  children: [
                    if (visible.isEmpty)
                      securityEmptyRow(
                        context,
                        l10n.securityNoMatchingCredentials,
                        kind: AppEmptyKind.noResults,
                      ),
                    for (final c in visible)
                      AppRow(
                        icon: credentialIcon(c.kind),
                        title: c.name,
                        subtitle:
                            '${credentialKind(c, l10n: l10n)}${c.defaultUsername.isEmpty ? '' : ' · ${c.defaultUsername}'}',
                        trailing: StatusPill(
                          l10n.securityLinkedServerCount(linked[c.id] ?? 0),
                        ),
                        chevron: true,
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CredentialDetailPage(
                              ledger: widget.ledger,
                              credentialId: c.id,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                AppSection(
                  header: l10n.securityDeviceConnectionSecurity,
                  footer: l10n.securityLocalCredentialNotice,
                  children: [
                    AppRow(
                      icon: Icons.verified_user_outlined,
                      title: l10n.securityTrustedHosts,
                      subtitle: l10n.securityTrustedHostsSubtitle,
                      chevron: true,
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => HostTrustPage(ledger: widget.ledger),
                        ),
                      ),
                    ),
                    AppRow(
                      icon: Icons.lock_outline,
                      title: l10n.securityCredentialProtection,
                      subtitle: l10n.securityCredentialProtectionSubtitle,
                      chevron: true,
                      onTap: () => showAppSheet<void>(
                        context,
                        title: l10n.securityCredentialProtection,
                        builder: (sheetContext) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppCard(
                              child: Text(
                                sheetContext
                                    .l10n
                                    .securityCredentialProtectionDetail,
                                style: TextStyle(
                                  fontSize: 15,
                                  height: 1.45,
                                  color: sheetContext.palette.text,
                                ),
                              ),
                            ),
                            SecurityAction(
                              child: AppButton(
                                label: sheetContext.l10n.gotIt,
                                expand: true,
                                onPressed: () => Navigator.pop(sheetContext),
                              ),
                            ),
                            const SizedBox(height: 16),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
      );
    },
  );
}
