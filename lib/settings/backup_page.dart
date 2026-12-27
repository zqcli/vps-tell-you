import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/backup_crypto.dart';
import '../data/ledger_store.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import 'backup_transfer.dart';
import 'settings_widgets.dart';

export 'backup_transfer.dart';

part 'backup_sections.dart';

class BackupPage extends StatefulWidget {
  const BackupPage({super.key, required this.controller, this.transfer});
  final LedgerController controller;
  final BackupTransfer? transfer;
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  late final transfer = widget.transfer ?? LedgerBackupTransfer();
  LedgerBackupSnapshot? exportSnapshot;
  LedgerRestorePreview? restorePreview;
  bool busy = false;
  LocalizedMessage? status;

  // Export options (v3)
  bool encryptedExport = false;
  final _extras = <_BackupExtra>{};
  final _passphrase = TextEditingController();
  final _confirmPassphrase = TextEditingController();
  String? _passphraseError;

  // Restore options
  BackupRestoreMode restoreMode = BackupRestoreMode.emptyOnly;

  @override
  void dispose() {
    _passphrase.dispose();
    _confirmPassphrase.dispose();
    super.dispose();
  }

  bool _validatePassphrase() {
    if (!encryptedExport) return true;
    final l10n = context.l10n;
    final error = _passphrase.text.length < 6
        ? l10n.v2BackupPasswordTooShort
        : _passphrase.text != _confirmPassphrase.text
        ? l10n.v2BackupPasswordMismatch
        : null;
    if (error != null) setState(() => _passphraseError = error);
    return error == null;
  }

  Future<void> prepareExport() async {
    if (busy || !_validatePassphrase()) return;
    setState(() {
      _passphraseError = null;
      busy = true;
      status = null;
      exportSnapshot = null;
    });
    try {
      final snapshot = await widget.controller.store.exportLedgerBackup(
        includeNotes: _extras.contains(_BackupExtra.notes),
        includeSnippets: _extras.contains(_BackupExtra.snippets),
        includeSshConfigs: _extras.contains(_BackupExtra.ssh),
        includeReminderRules: _extras.contains(_BackupExtra.reminders),
        includePreferences: _extras.contains(_BackupExtra.preferences),
      );
      if (mounted) {
        setState(() => exportSnapshot = snapshot);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => status = LocalizedText((l10n) => l10n.backupExportInvalid),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> writeExport(BuildContext buttonContext) async {
    final snapshot = exportSnapshot;
    final l10n = context.l10n;
    if (busy || snapshot == null || !_validatePassphrase()) return;
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() {
      _passphraseError = null;
      busy = true;
      status = null;
    });
    try {
      final encryptedPayload = encryptedExport
          ? await BackupCrypto.encrypt(snapshot.encode(), _passphrase.text)
          : null;
      if (!mounted) return;
      final result = await transfer.writeBackup(
        snapshot,
        l10n: l10n,
        encryptedPayload: encryptedPayload,
        origin: origin,
      );
      if (mounted) setState(() => status = result);
    } catch (_) {
      if (mounted) {
        setState(() => status = LocalizedText((l10n) => l10n.backupSaveFailed));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _promptDecryptPassword() {
    final controller = TextEditingController();
    return showAppSheet<String>(
      context,
      title: context.l10n.v2BackupEnterPassword,
      builder: (sheetContext) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSection(
            topSpacing: 4,
            children: [
              AppFieldBox(
                label: sheetContext.l10n.v2BackupPassword,
                controller: controller,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onSubmitted: (_) =>
                    Navigator.pop(sheetContext, controller.text),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: AppButton(
              label: sheetContext.l10n.v2Done,
              expand: true,
              onPressed: () => Navigator.pop(sheetContext, controller.text),
            ),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  Future<void> pickRestore() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
      restorePreview = null;
    });
    try {
      var source = await transfer.pickBackup(l10n: context.l10n);
      if (!mounted) return;
      if (source == null) {
        setState(
          () => status = LocalizedText((l10n) => l10n.backupSelectionCancelled),
        );
        return;
      }
      if (BackupCrypto.isEncrypted(source)) {
        setState(() => busy = false);
        final password = await _promptDecryptPassword();
        if (!mounted || password == null || password.isEmpty) return;
        setState(() => busy = true);
        try {
          source = await BackupCrypto.decrypt(source, password);
          if (!mounted) return;
        } catch (_) {
          if (mounted) {
            setState(
              () =>
                  status = LocalizedText((l10n) => l10n.v2BackupWrongPassword),
            );
          }
          return;
        }
      }
      final snapshot = LedgerBackupSnapshot.decode(source);
      final preview = await widget.controller.store.previewLedgerRestore(
        snapshot,
      );
      if (mounted) setState(() => restorePreview = preview);
    } catch (error) {
      if (mounted) {
        setState(
          () => status = error is LocalizedMessage
              ? error
              : LocalizedText((l10n) => l10n.backupReadInvalid),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _clearDemoAndRefresh() async {
    final l10n = context.l10n;
    final ok = await showAppConfirm(
      context,
      title: l10n.v2ClearDemoTitle,
      message: l10n.v2ClearDemoMessage,
      action: l10n.v2ClearDemo,
      dangerous: true,
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.controller.clearDemoData();
      if (restorePreview != null && mounted) {
        final refreshed = await widget.controller.store.previewLedgerRestore(
          restorePreview!.snapshot,
        );
        if (mounted) setState(() => restorePreview = refreshed);
      }
      if (mounted) showAppToast(context, l10n.v2ClearDemoDone);
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restore() async {
    final preview = restorePreview;
    final mode = restoreMode;
    if (busy || preview == null) return;
    if (mode == BackupRestoreMode.emptyOnly && !preview.canRestore) {
      return;
    }
    final l10n = context.l10n;
    final snap = preview.snapshot;
    final overwrite = mode == BackupRestoreMode.overwrite;
    final counts = _counts(
      l10n,
      snap,
      localCounts: preview.localCounts,
      overwrite: overwrite,
      includeTitle: true,
    );
    final String confirmTitle;
    final String confirmMessage;
    final String confirmAction;
    switch (mode) {
      case BackupRestoreMode.overwrite:
        confirmTitle = l10n.v2BackupRestoreOverwrite;
        confirmMessage = '${l10n.v2BackupRestoreOverwriteConfirm}\n$counts';
        confirmAction = l10n.v2BackupRestoreOverwrite;
      case BackupRestoreMode.merge:
        confirmTitle = l10n.v2BackupRestoreMerge;
        confirmMessage = '$counts\n${l10n.backupExcludedSecrets}';
        confirmAction = l10n.v2BackupRestoreMerge;
      case BackupRestoreMode.emptyOnly:
        confirmTitle = l10n.restoreEmptyLedgerQuestion;
        confirmMessage = !_hasOptionalExtras(snap)
            ? l10n.restoreConfirmation(counts)
            : '$counts\n${l10n.backupExcludedSecrets}';
        confirmAction = l10n.confirmRestore;
    }
    final confirmed = await showAppConfirm(
      context,
      title: confirmTitle,
      message: confirmMessage,
      action: confirmAction,
      dangerous: overwrite,
    );
    if (!confirmed || !mounted) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final result = await widget.controller.restoreLedgerBackup(
        preview.snapshot,
        mode: mode,
      );
      if (mounted) {
        setState(() {
          restorePreview = null;
          status = mode == BackupRestoreMode.merge
              ? LocalizedText(
                  (l10n) => l10n.v2BackupRestoreMerged(
                    result.inserted,
                    result.skipped,
                  ),
                )
              : LocalizedText((l10n) => l10n.ledgerRestored);
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => status = error is LocalizedMessage
              ? error
              : LocalizedText((l10n) => l10n.restoreFailed),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final hasOnlyDemo =
          widget.controller.records.isNotEmpty &&
          widget.controller.records.every((r) => r.isDemo);

      return AppScaffold(
        title: l10n.ledgerBackupRestore,
        largeTitle: false,
        actions: [
          AppHelpButton(
            title: l10n.v2BackupHelpTitle,
            items: [
              if (!encryptedExport) l10n.backupContentsWarning,
              if (encryptedExport)
                '${l10n.v2BackupModeEncrypted} · ${l10n.v2BackupPasswordTooShort}',
              l10n.backupExcludedSecrets,
              if (_extras.isNotEmpty)
                '${l10n.v2BackupIncludeTitle}: ${_extras.map((extra) => extra.label(l10n)).join(' · ')}',
              if (!_extras.contains(_BackupExtra.ssh))
                l10n.backupExcludedConnections,
              if (!_extras.contains(_BackupExtra.notes) &&
                  !_extras.contains(_BackupExtra.snippets))
                l10n.backupExcludedNotes,
              if (!_extras.contains(_BackupExtra.reminders) &&
                  !_extras.contains(_BackupExtra.preferences))
                l10n.backupExcludedPreferences,
              switch (restoreMode) {
                BackupRestoreMode.emptyOnly => l10n.restoreEmptyOnlyHelp,
                BackupRestoreMode.merge => l10n.v2BackupRestoreMerge,
                BackupRestoreMode.overwrite =>
                  l10n.v2BackupRestoreOverwriteConfirm,
              },
            ],
          ),
        ],
        children: [
          if (widget.controller.refreshFailed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: RefreshFailureNotice(controller: widget.controller),
            ),
          const SizedBox(height: 10),
          _ExportSection(
            encryptedExport: encryptedExport,
            extras: _extras,
            passphrase: _passphrase,
            confirmPassphrase: _confirmPassphrase,
            error: _passphraseError,
            export: exportSnapshot,
            canShare: transfer.canShare,
            busy: busy,
            onEncryptionChanged: (value) => setState(() {
              encryptedExport = value;
              _passphraseError = null;
              exportSnapshot = null;
            }),
            onExtraChanged: (extra, enabled) => setState(() {
              enabled ? _extras.add(extra) : _extras.remove(extra);
              exportSnapshot = null;
            }),
            onPasswordChanged: (_) => setState(() => _passphraseError = null),
            onPrepare: busy || widget.controller.busy ? null : prepareExport,
            onWrite: writeExport,
          ),
          if (hasOnlyDemo) ...[
            const SizedBox(height: 14),
            AppBanner(
              tone: AppTone.amber,
              icon: Icons.cleaning_services_outlined,
              text: l10n.v2ClearDemo,
              onTap: busy ? null : _clearDemoAndRefresh,
            ),
          ],
          _RestoreSection(
            preview: restorePreview,
            restoreMode: restoreMode,
            enabled: !busy && widget.controller.canMutate,
            onModeChanged: (mode) => setState(() => restoreMode = mode),
            onPick: pickRestore,
            onRestore: restore,
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: LinearProgressIndicator(),
            ),
          if (status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 0),
              child: SelectableText(
                status!.messageFor(l10n),
                style: context.footnoteStyle,
              ),
            ),
        ],
      );
    },
  );
}
