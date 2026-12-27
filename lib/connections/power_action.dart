import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../core/ui/app_swipe_row.dart' show swipeForegroundFor;
import 'ssh_service.dart';
import 'snippet.dart';

/// Two independent confirmations bind to a single live connection generation.
/// A lost connection invalidates either dialog; reconnect never resumes it.
Future<PowerResult?> confirmSshPower(
  BuildContext context, {
  required SshService service,
  required SshPowerAction action,
}) async {
  final target = service.target;
  if (!service.connected || target == null) {
    return null;
  }
  final generation = service.generation;
  bool current() => service.connected && service.generation == generation;
  final label = LocalizedText(
    (l10n) => action == SshPowerAction.reboot
        ? l10n.powerRestart
        : l10n.powerShutdown,
  );
  final command = powerCommand(action);
  final first = await confirmAction(
    context,
    title: LocalizedText(
      (l10n) => l10n.powerImpactTitle(label.messageFor(l10n)),
    ),
    message: LocalizedText(
      (l10n) => l10n.powerImpactHelp(
        escapedCommandPreview(target.displayNameFor(l10n)),
        escapedCommandPreview(target.label),
        command,
      ),
    ),
    action: LocalizedText((l10n) => l10n.powerUnderstandContinue),
    dangerous: true,
  );
  if (!first || !context.mounted || !current()) {
    return null;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _PowerTargetDialog(
      service: service,
      generation: generation,
      label: label,
      target: escapedCommandPreview(target.label),
      shortTarget: target.name.trim().isEmpty
          ? escapedCommandPreview(target.host)
          : escapedCommandPreview(target.name.trim()),
      command: command,
    ),
  );
  if (confirmed != true || !context.mounted || !current()) {
    return null;
  }
  return service.power(action, expectedGeneration: generation);
}

class _PowerTargetDialog extends StatefulWidget {
  const _PowerTargetDialog({
    required this.service,
    required this.generation,
    required this.label,
    required this.target,
    required this.shortTarget,
    required this.command,
  });
  final SshService service;
  final int generation;
  final LocalizedMessage label;
  final String target;
  final String shortTarget;
  final String command;
  @override
  State<_PowerTargetDialog> createState() => _PowerTargetDialogState();
}

class _PowerTargetDialogState extends State<_PowerTargetDialog> {
  final _input = TextEditingController();
  bool _submitted = false;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.service,
    builder: (context, _) {
      final current =
          widget.service.connected &&
          widget.service.generation == widget.generation;
      final l10n = context.l10n;
      final p = context.palette;
      final typed = _input.text.trim();
      final matched = typed == widget.target || typed == widget.shortTarget;
      return AlertDialog(
        scrollable: true,
        title: Text(
          l10n.v2PowerSheetTitle(widget.label.messageFor(l10n)),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.v2PowerTargetServer,
                        style: TextStyle(fontSize: 11.5, color: p.text2),
                      ),
                      Text(
                        widget.shortTarget,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.v2PowerTargetEndpoint,
                        style: TextStyle(fontSize: 11.5, color: p.text2),
                      ),
                      SelectableText(
                        widget.target,
                        textDirection: TextDirection.ltr,
                        style: kMonoTextStyle.copyWith(fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.v2PowerCommandPreview,
                        style: TextStyle(fontSize: 11.5, color: p.text2),
                      ),
                      SelectableText(
                        widget.command,
                        textDirection: TextDirection.ltr,
                        style: kMonoTextStyle.copyWith(
                          fontSize: 12.5,
                          color: p.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                l10n.v2PowerConfirmNameHint(widget.shortTarget),
                style: TextStyle(fontSize: 13, color: p.text2),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const ValueKey('power-confirm-target'),
                controller: _input,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: widget.shortTarget,
                ),
              ),
              if (!current)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    l10n.powerConfirmationInvalidated,
                    style: context.footnoteStyle.copyWith(color: p.red),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('power-confirm-submit'),
            style: FilledButton.styleFrom(
              backgroundColor: p.red,
              foregroundColor: swipeForegroundFor(p.red),
            ),
            onPressed: current && !_submitted && matched
                ? () {
                    setState(() => _submitted = true);
                    Navigator.pop(context, true);
                  }
                : null,
            child: Text(
              l10n.powerExecuteOnce(widget.label.messageFor(l10n)),
            ),
          ),
        ],
      );
    },
  );
}
