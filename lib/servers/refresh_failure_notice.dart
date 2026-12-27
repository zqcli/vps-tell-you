import '../l10n/locale_preference.dart';

import 'package:flutter/material.dart';

import '../core/ui/ui.dart';
import 'ledger_controller.dart';

/// The write committed, but the visible snapshot is stale until a read succeeds.
class RefreshFailureNotice extends StatelessWidget {
  const RefreshFailureNotice({super.key, required this.controller});
  final LedgerController controller;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: AppCard(
        color: p.amberSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: p.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.serverSavedDisplayStale,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: p.amber,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.serverReloadBeforeEditing,
              style: context.footnoteStyle,
            ),
            const SizedBox(height: 12),
            AppButton(
              label: context.l10n.serverReload,
              kind: AppButtonKind.tonal,
              compact: true,
              onPressed: controller.busy
                  ? null
                  : () async {
                      try {
                        await controller.refresh();
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Builder(
                                builder: (context) =>
                                    Text(context.l10n.serverReloadStillFailed),
                              ),
                            ),
                          );
                        }
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}

/// Non-blocking notice shown when persisting sort, filter, or terminal display
/// preferences failed locally. Ledger mutations remain available while this
/// notice lets the user retry saving preferences.
class PreferencesSaveFailureNotice extends StatefulWidget {
  const PreferencesSaveFailureNotice({super.key, required this.controller});
  final LedgerController controller;

  @override
  State<PreferencesSaveFailureNotice> createState() =>
      _PreferencesSaveFailureNoticeState();
}

class _PreferencesSaveFailureNoticeState
    extends State<PreferencesSaveFailureNotice> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.controller.retryViewPreferences();
      if (mounted && widget.controller.viewPreferencesSaveFailed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Builder(
              builder: (context) =>
                  Text(context.l10n.viewPreferencesRetryStillFailed),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final l10n = context.l10n;
    return Padding(
      key: const ValueKey('view-preferences-save-failed'),
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: AppCard(
        color: p.amberSoft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.warning_amber_rounded, size: 20, color: p.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.viewPreferencesSaveFailedTitle,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: p.amber,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(l10n.viewPreferencesSaveFailedHelp, style: context.footnoteStyle),
            const SizedBox(height: 12),
            AppButton(
              key: const ValueKey('view-preferences-retry'),
              label: l10n.viewPreferencesRetry,
              kind: AppButtonKind.tonal,
              compact: true,
              onPressed: _retrying ? null : _retry,
            ),
          ],
        ),
      ),
    );
  }
}
