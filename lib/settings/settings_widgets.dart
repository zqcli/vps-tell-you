import 'package:flutter/material.dart';

import '../core/ui/ui.dart';

class SettingsButtonBlock extends StatelessWidget {
  const SettingsButtonBlock(this.button, {super.key});
  final Widget button;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: button);
}

/// Free-form paragraph row inside a grouped section.
class SettingsNoteRow extends StatelessWidget {
  const SettingsNoteRow(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 14,
        height: 1.4,
        color: color ?? context.palette.text2,
      ),
    ),
  );
}
