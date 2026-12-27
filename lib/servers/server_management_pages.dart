import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../data/ledger_store.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../providers/directory_widgets.dart';
import 'ledger_controller.dart';
import 'refresh_failure_notice.dart';
import 'server_record.dart';

Widget _refreshNotice(LedgerController controller) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
  child: RefreshFailureNotice(controller: controller),
);

class GroupsPage extends StatelessWidget {
  const GroupsPage({super.key, required this.controller});
  final LedgerController controller;
  Future<void> edit(BuildContext context, [ServerGroup? group]) async {
    final result = await showAppModal<String>(
      context,
      builder: (_) => _GroupNameSheet(name: group?.name),
    );
    if (result != null) {
      try {
        await controller.saveGroup(result, id: group?.id);
      } catch (error) {
        if (context.mounted) {
          showFailure(
            context,
            error,
            fallbackMessage: LocalizedText((l10n) => l10n.groupSaveFailed),
          );
        }
      }
    }
  }

  Future<void> _delete(BuildContext context, ServerGroup group) async {
    final ok = await showAppConfirm(
      context,
      title: LocalizedText((l10n) => l10n.deleteGroupQuestion(group.name)),
      message: LocalizedText((l10n) => l10n.deleteGroupHelp),
      action: LocalizedText((l10n) => l10n.deleteGroup),
      dangerous: true,
    );
    if (!ok) return;
    try {
      await controller.deleteGroup(group.id);
    } catch (error) {
      if (context.mounted) showFailure(context, error);
    }
  }

  Future<void> _move(BuildContext context, ServerGroup group, int delta) async {
    if (!controller.canMutate || delta == 0) return;
    try {
      await controller.moveGroup(group.id, delta);
    } catch (error) {
      if (context.mounted) {
        showFailure(context, error);
      }
    }
  }

  void openMenu(BuildContext context, ServerGroup group) {
    final l10n = context.l10n;
    final index = controller.groups.indexOf(group);
    showAppActionMenu<void>(
      context,
      title: group.name,
      actions: [
        AppMenuAction(
          label: l10n.rename,
          onPressed: () => edit(context, group),
        ),
        if (index != 0)
          AppMenuAction(
            label: l10n.moveUp,
            onPressed: () => _move(context, group, -1),
          ),
        if (index != controller.groups.length - 1)
          AppMenuAction(
            label: l10n.moveDown,
            onPressed: () => _move(context, group, 1),
          ),
        AppMenuAction(
          label: l10n.deleteGroup,
          destructive: true,
          onPressed: () => _delete(context, group),
        ),
      ],
    );
  }

  Widget _groupRow(BuildContext context, ServerGroup group, int count) {
    final l10n = context.l10n;
    final enabled = controller.canMutate;
    final row = AppRow(
      icon: Icons.folder_outlined,
      title: group.name,
      subtitle: l10n.unarchivedServerCount(count.toString()),
      enabled: enabled,
      onTap: () => edit(context, group),
      trailing: IconButton(
        tooltip: l10n.actionsForGroup(group.name),
        visualDensity: VisualDensity.compact,
        onPressed: enabled ? () => openMenu(context, group) : null,
        icon: Icon(Icons.more_horiz_rounded, color: context.palette.text2),
      ),
    );
    if (!enabled) return row;
    return AppSwipeRow(
      trailing: [
        AppSwipeAction(
          key: ValueKey('group-rename-${group.id}'),
          color: context.palette.primary,
          icon: Icons.edit_outlined,
          label: l10n.rename,
          onTap: () => edit(context, group),
        ),
        AppSwipeAction(
          key: ValueKey('group-delete-${group.id}'),
          color: context.palette.red,
          icon: Icons.delete_outline_rounded,
          label: l10n.deleteGroup,
          onTap: () => _delete(context, group),
        ),
      ],
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      final counts = <String?, int>{};
      for (final s in controller.active) {
        counts[s.groupId] = (counts[s.groupId] ?? 0) + 1;
      }
      final groups = controller.groups;
      final reorder = controller.canMutate && groups.length > 1;
      Widget groupRow(BuildContext context, int index) {
        final group = groups[index];
        final key = ValueKey('group-${group.id}');
        final row = AppGroupedRow(
          key: reorder ? null : key,
          first: index == 0,
          last: index == groups.length - 1,
          inset: 52,
          child: _groupRow(context, group, counts[group.id] ?? 0),
        );
        if (!reorder) return row;
        return ReorderableDelayedDragStartListener(
          key: key,
          index: index,
          child: row,
        );
      }

      return AppScaffold(
        title: l10n.manageGroups,
        largeTitle: false,
        actions: [
          AppNavButton.icon(
            Icons.add_rounded,
            tooltip: l10n.addGroup,
            primary: true,
            onPressed: controller.canMutate ? () => edit(context) : null,
          ),
        ],
        slivers: [
          if (controller.refreshFailed)
            SliverToBoxAdapter(child: _refreshNotice(controller)),
          if (groups.isEmpty)
            SliverToBoxAdapter(
              child: AppEmptyState(
                compact: true,
                icon: Icons.folder_outlined,
                message: l10n.noGroupsHelp,
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.only(top: 16),
              sliver: !reorder
                  ? SliverList.builder(
                      itemCount: groups.length,
                      itemBuilder: groupRow,
                    )
                  : SliverReorderableList(
                      itemCount: groups.length,
                      onReorderItem: (from, to) =>
                          _move(context, groups[from], to - from),
                      itemBuilder: groupRow,
                    ),
            ),
          SliverToBoxAdapter(
            child: AppSection(
              children: [
                AppRow(
                  icon: Icons.folder_off_outlined,
                  title: l10n.ungrouped,
                  subtitle: l10n.ungroupedCountHelp(
                    (counts[null] ?? 0).toString(),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class ArchivePage extends StatelessWidget {
  const ArchivePage({super.key, required this.controller});
  final LedgerController controller;

  Future<void> restore(BuildContext context, ServerRecord s) async {
    try {
      await controller.mutate(
        () => controller.store.undoArchive(ArchiveUndo(s.id, s.revision)),
      );
    } catch (error) {
      if (context.mounted) {
        showFailure(context, error);
      }
    }
  }

  Future<void> deletePermanently(BuildContext context, ServerRecord s) async {
    final l10n = context.l10n;
    final ok = await showAppConfirm(
      context,
      title: l10n.v2ArchiveDeleteTitle(s.name),
      message: l10n.v2ArchiveDeleteMessage,
      action: l10n.v2ArchivePermanentDelete,
      dangerous: true,
    );
    if (!ok || !context.mounted) return;
    try {
      await controller.permanentlyDeleteArchivedServer(s);
      if (context.mounted) showAppToast(context, l10n.v2ArchiveDeleted);
    } catch (error) {
      if (context.mounted) showFailure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final l10n = context.l10n;
      return AppScaffold(
        title: l10n.archivedRecords,
        largeTitle: false,
        slivers: [
          if (controller.refreshFailed)
            SliverToBoxAdapter(child: _refreshNotice(controller)),
          AppLazySections(
            sections: [
              AppListSection(
                topSpacing: 16,
                footer: controller.archived.isEmpty
                    ? null
                    : '${l10n.serverArchived}\n${l10n.archiveHelp}',
                count: controller.archived.isEmpty
                    ? 1
                    : controller.archived.length,
                itemKey: (i) => controller.archived.isEmpty
                    ? const ValueKey('archive-empty')
                    : ValueKey('archive-${controller.archived[i].id}'),
                itemBuilder: (context, i) {
                  if (controller.archived.isEmpty) {
                    return AppEmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: l10n.noArchivedRecords,
                      message: l10n.appLocalDataHelp,
                    );
                  }
                  final s = controller.archived[i];
                  final subtitle =
                      '${serverProviderLabel(context, controller, s)} · ${controller.groupName(s.groupId)}';
                  final p = context.palette;
                  final actions = Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppLinkButton(
                        label: l10n.restoreRecord,
                        onPressed: controller.canMutate
                            ? () => restore(context, s)
                            : null,
                      ),
                      IconButton(
                        key: ValueKey('archive-delete-${s.id}'),
                        tooltip: l10n.v2ArchivePermanentDelete,
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 40,
                          minHeight: 40,
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                          color: p.red,
                        ),
                        onPressed: controller.canMutate
                            ? () => deletePermanently(context, s)
                            : null,
                      ),
                    ],
                  );
                  final info = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.name,
                        style: TextStyle(
                          fontSize: 16,
                          height: 1.3,
                          color: p.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.35,
                          color: p.text2,
                        ),
                      ),
                    ],
                  );
                  return AppRow.custom(
                    leading: const AppRowIcon(
                      icon: Icons.inventory_2_outlined,
                    ),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final scale = MediaQuery.textScalerOf(context).scale(1);
                        final stack =
                            scale > 1.25 || box.maxWidth < 290 * scale;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: stack
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    info,
                                    const SizedBox(height: 6),
                                    actions,
                                  ],
                                )
                              : Row(
                                  children: [
                                    Expanded(child: info),
                                    const SizedBox(width: 8),
                                    actions,
                                  ],
                                ),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      );
    },
  );
}

class _GroupNameSheet extends StatefulWidget {
  const _GroupNameSheet({this.name});
  final String? name;
  @override
  State<_GroupNameSheet> createState() => _GroupNameSheetState();
}

class _GroupNameSheetState extends State<_GroupNameSheet> {
  late final TextEditingController field = TextEditingController(
    text: widget.name,
  );
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScaffold.modal(
    title: widget.name == null
        ? context.l10n.addGroup
        : context.l10n.renameGroup,
    actionLabel: context.l10n.save,
    onAction: () => Navigator.pop(context, field.text),
    children: [
      AppSection(
        children: [
          AppFormRow(
            label: context.l10n.groupName,
            child: AppTextField(
              key: const ValueKey('group-name'),
              controller: field,
              autofocus: true,
              maxLength: 40,
              label: context.l10n.groupName,
            ),
          ),
        ],
      ),
    ],
  );
}
