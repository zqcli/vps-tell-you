import 'package:flutter/material.dart';

import '../core/net_address.dart';
import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'snippet.dart' show escapedCommandPreview;
import 'ssh_service.dart';

/// Display-only snapshot taken when starting SSH, before any prompts. Never
/// retain the ledger, credential or proxy in the file manager.
class SftpIdentity {
  const SftpIdentity({required this.title, required this.endpoint});

  factory SftpIdentity.capture(SshTarget target, LedgerController ledger) {
    final id = target.serverId;
    final groupId = id == null || target.isTemporary
        ? null
        : ledger.byId(id)?.groupId;
    final group = ledger.groups.where((g) => g.id == groupId).firstOrNull;
    final title = target.isTemporary || target.name.trim().isEmpty
        ? formatHostPort(target.host, target.port)
        : [target.name, if (group != null) group.name].join(' · ');
    return SftpIdentity(
      title: escapedCommandPreview(title),
      endpoint: escapedCommandPreview(target.label),
    );
  }

  final String title, endpoint;
  String get details => '$title\n$endpoint';
}

String sftpOperation(SftpIdentity? identity, String path, [String? warning]) =>
    [
      if (identity != null) identity.details,
      escapedCommandPreview(path),
      if (warning != null) '\n$warning',
    ].join('\n');

/// The browser already has a pinned host title. In the editor the same
/// disclosure also identifies the file, independently of its basename.
class SftpConnectionDetails extends StatefulWidget {
  const SftpConnectionDetails({super.key, required this.identity, this.path});
  final SftpIdentity identity;
  final String? path;

  @override
  State<SftpConnectionDetails> createState() => _SftpConnectionDetailsState();
}

class _SftpConnectionDetailsState extends State<SftpConnectionDetails> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palette = context.palette;
    final path = widget.path;
    final identity = widget.identity;
    return Semantics(
      button: true,
      expanded: _expanded,
      child: InkWell(
        key: const ValueKey('sftp-connection'),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  [
                    if (path != null || _expanded) identity.title,
                    if (_expanded) identity.endpoint,
                    if (path != null) escapedCommandPreview(path),
                    if (path == null && !_expanded) l10n.r25FilesConnection,
                  ].join('\n'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: palette.primary,
                  ),
                ),
              ),
              Icon(
                _expanded ? Icons.expand_less : Icons.expand_more,
                size: 20,
                color: palette.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
