part of 'sftp_pages.dart';

/// The browser owns directory versions, selection and remote operations.
extension _SftpMenus on _SftpBrowserPageState {
  Future<void> _showActions(SftpEntry entry) {
    final l10n = context.l10n;
    final canEdit =
        !entry.isDir &&
        (entry.isFile || !entry.isLink) &&
        (entry.size == null || entry.size! <= sftpDefaultTextLimit);
    return showAppActionMenu<void>(
      context,
      title: escapedCommandPreview(entry.name),
      actions: [
        if (entry.isDir)
          AppMenuAction(
            key: const ValueKey('sftp-action-open'),
            label: l10n.r3SftpOpen,
            onPressed: () => _open(entry.path),
          ),
        if (canEdit)
          AppMenuAction(
            key: const ValueKey('sftp-action-edit'),
            label: l10n.r3SftpView,
            onPressed: () => _edit(entry),
          ),
        if (entry.isFile)
          AppMenuAction(
            key: const ValueKey('sftp-action-download'),
            label: l10n.r3SftpDownload,
            onPressed: () => _download(entry),
          ),
        AppMenuAction(
          key: const ValueKey('sftp-action-rename'),
          label: l10n.r3SftpRename,
          onPressed: () => _rename(entry),
        ),
        AppMenuAction(
          key: const ValueKey('sftp-action-copy'),
          label: l10n.r3SftpCopyPath,
          onPressed: () => _copyPath(entry),
        ),
        AppMenuAction(
          key: const ValueKey('sftp-action-delete'),
          label: l10n.r3SftpDelete,
          destructive: true,
          onPressed: () => _delete(entry),
        ),
      ],
    );
  }

  Future<void> _addMenu() async {
    final directory = _path;
    if (!_checkTarget(directory)) return;
    final l10n = context.l10n;
    await showAppActionMenu<void>(
      context,
      actions: [
        AppMenuAction(
          key: const ValueKey('sftp-new-folder'),
          label: l10n.r3SftpNewFolder,
          onPressed: () => _create(directory, folder: true),
        ),
        AppMenuAction(
          key: const ValueKey('sftp-new-file'),
          label: l10n.r3SftpNewFile,
          onPressed: () => _create(directory, folder: false),
        ),
        AppMenuAction(
          key: const ValueKey('sftp-upload'),
          label: l10n.r3SftpUpload,
          onPressed: () => _upload(directory),
        ),
      ],
    );
  }

  Future<void> _viewMenu() => showAppSheet<void>(
    context,
    title: context.l10n.r3SftpSort,
    builder: (sheetContext) => StatefulBuilder(
      builder: (sheetContext, setSheet) {
        final l10n = sheetContext.l10n;
        final p = sheetContext.palette;
        void pick(SftpSort value) {
          _setSort(value);
          setSheet(() {});
        }

        Widget option(SftpSort value, String label) => AppRow(
          key: ValueKey('sftp-sort-${value.name}'),
          title: label,
          trailing: _sort == value
              ? Icon(Icons.check_rounded, size: 22, color: p.primary)
              : null,
          onTap: () => pick(value),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSection(
              topSpacing: 4,
              children: [
                option(SftpSort.name, l10n.r3SftpSortName),
                option(SftpSort.size, l10n.r3SftpSortSize),
                option(SftpSort.time, l10n.r3SftpSortTime),
              ],
            ),
            AppSection(
              topSpacing: 16,
              children: [
                AppSwitchRow(
                  key: const ValueKey('sftp-hidden'),
                  title: l10n.r3SftpShowHidden,
                  value: _showHidden,
                  onChanged: (value) {
                    _setShowHidden(value);
                    setSheet(() {});
                  },
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Future<bool> _confirmBatchDelete(List<SftpEntry> targets) {
    final l10n = context.l10n;
    final summary = [
      l10n.v2SftpBatchDeleteConfirm(targets.length),
      for (final entry in targets.take(5))
        '• ${escapedCommandPreview(entry.name)}',
      if (targets.length > 5) '…',
    ].join('\n');
    return showAppConfirm(
      context,
      title: l10n.v2SftpBatchDelete,
      message: sftpOperation(widget.identity, _path, summary),
      action: l10n.r3SftpDelete,
      dangerous: true,
    );
  }

  Future<bool> _confirmRecursiveDelete(SftpEntry entry) {
    final l10n = context.l10n;
    return showAppConfirm(
      context,
      title: l10n.r3SftpDeleteRecursiveTitle,
      message: sftpOperation(
        widget.identity,
        entry.path,
        l10n.r3SftpDeleteRecursiveMessage(
          escapedCommandPreview(entry.name),
          sftpDefaultRecursiveLimit,
        ),
      ),
      action: l10n.r3SftpDeleteRecursiveAction,
      dangerous: true,
    );
  }
}

class _SftpSelectionBar extends StatelessWidget {
  const _SftpSelectionBar({required this.count, required this.onDelete});
  final int count;
  final VoidCallback? onDelete;
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.v2SftpSelectedCount(count),
              style: context.cardTitleStyle,
            ),
          ),
          AppButton(
            key: const ValueKey('sftp-batch-delete'),
            label: l10n.v2SftpBatchDelete,
            destructive: true,
            compact: true,
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _SftpEntryDetails extends StatelessWidget {
  const _SftpEntryDetails(this.entry, {required this.selecting});
  final SftpEntry entry;
  final bool selecting;
  @override
  Widget build(BuildContext context) {
    final detail = [
      if (!entry.isDir && entry.size != null) formatBytes(entry.size!),
      if (entry.mtime != null) formatModified(entry.mtime!),
    ].join(' · ');
    // Permissions as a second, quieter line: a side column would squeeze the
    // name at large text sizes.
    final subtitle = [
      if (detail.isNotEmpty) detail,
      if (entry.mode.length > 1) entry.mode.substring(1),
    ].join('\n');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            escapedCommandPreview(entry.name),
            maxLines: selecting ? 2 : 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              height: selecting ? null : 1.3,
              color: context.palette.text,
            ),
          ),
          if (subtitle.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: selecting ? 0 : 2),
              child: Text(
                subtitle,
                style: TextStyle(
                  fontSize: selecting ? 12.5 : 13,
                  height: selecting ? null : 1.35,
                  color: context.palette.text2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

extension _SftpBrowserWidgets on _SftpBrowserPageState {
  IconData _icon(SftpEntry e) => e.isDir
      ? (e.isLink ? Icons.folder_shared_outlined : Icons.folder_outlined)
      : e.isLink
      ? Icons.link_rounded
      : Icons.insert_drive_file_outlined;

  Widget _row(SftpEntry e) {
    final l10n = context.l10n;
    final enabled = isLive && !_loading && _working == 0;
    final checked = _selectedPaths.contains(e.path);
    if (_selecting) {
      return AppRow.custom(
        key: ValueKey('sftp-select-${e.name}'),
        leading: Icon(
          checked
              ? Icons.check_circle_rounded
              : Icons.radio_button_unchecked_rounded,
          color: checked ? context.palette.primary : context.palette.text3,
          size: 22,
        ),
        onTap: enabled ? () => _toggleSelected(e.path) : null,
        child: _SftpEntryDetails(e, selecting: true),
      );
    }
    return AppSwipeRow(
      key: ValueKey('sftp-entry-${e.name}'),
      separatorInset: 52,
      leading: [
        AppSwipeAction(
          key: ValueKey('sftp-swipe-copy-${e.name}'),
          color: context.palette.primary,
          icon: Icons.copy_outlined,
          label: l10n.r3SftpCopyPath,
          onTap: enabled ? () => _copyPath(e) : null,
        ),
      ],
      trailing: [
        AppSwipeAction(
          key: ValueKey('sftp-swipe-rename-${e.name}'),
          color: context.palette.primary,
          icon: Icons.edit_outlined,
          label: l10n.rename,
          onTap: enabled ? () => _rename(e) : null,
        ),
        AppSwipeAction(
          key: ValueKey('sftp-swipe-delete-${e.name}'),
          color: context.palette.red,
          icon: Icons.delete_outline_rounded,
          label: l10n.r3SftpDelete,
          onTap: enabled ? () => _delete(e) : null,
        ),
      ],
      // Long names stop at three lines; the action sheet shows the full one.
      child: AppRow.custom(
        leading: AppRowIcon(icon: _icon(e)),
        chevron: e.isDir,
        onTap: enabled ? () => _tap(e) : null,
        onLongPress: enabled ? () => _showActions(e) : null,
        child: _SftpEntryDetails(e, selecting: false),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final l10n = context.l10n;
    if (_ended) {
      return AppEmptyState(
        kind: AppEmptyKind.failed,
        icon: Icons.link_off_rounded,
        title: l10n.r3SftpErrConnectionLost,
        actions: [
          AppButton(
            key: const ValueKey('sftp-ended-close'),
            label: l10n.r3SftpClose,
            kind: AppButtonKind.tonal,
            onPressed: _exit,
          ),
        ],
      );
    }
    if (!_loaded) {
      if (_loadError != null) {
        return AppEmptyState(
          kind: AppEmptyKind.failed,
          icon: Icons.folder_off_outlined,
          title: l10n.r3SftpLoadFailed,
          message: sftpErrorText(l10n, _loadError!),
          actions: [
            AppButton(
              key: const ValueKey('sftp-retry'),
              label: l10n.r3SftpRetry,
              kind: AppButtonKind.tonal,
              onPressed: () => _open(_requested),
            ),
          ],
        );
      }
      return const Padding(
        padding: EdgeInsets.only(top: 80),
        child: Center(child: CupertinoActivityIndicator()),
      );
    }
    final visible = _visible();
    final shown = visible.take(_limit).toList();
    final rows = <Widget>[
      if (!_isRoot)
        AppRow(
          key: const ValueKey('sftp-up'),
          icon: Icons.drive_folder_upload_outlined,
          title: l10n.r3SftpUp,
          onTap: () => _open(SftpPath.parent(_path)),
        ),
      for (final entry in shown) _row(entry),
      if (visible.length > shown.length)
        AppRow(
          key: const ValueKey('sftp-more-rows'),
          title: l10n.r3SftpShowMore(visible.length - shown.length),
          center: true,
          onTap: _showMore,
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Center(child: CupertinoActivityIndicator()),
          ),
        // A same-named entry in another folder must not inherit open actions.
        if (rows.isNotEmpty)
          AppSection(key: ValueKey(_path), topSpacing: 12, children: rows),
        if (visible.isEmpty)
          AppEmptyState(
            compact: true,
            kind: _search.text.trim().isEmpty
                ? AppEmptyKind.nothing
                : AppEmptyKind.noResults,
            icon: _search.text.trim().isEmpty
                ? Icons.folder_open_rounded
                : null,
            title: _search.text.trim().isEmpty
                ? l10n.r3SftpEmpty
                : l10n.r3SftpNoMatch,
          ),
      ],
    );
  }

  List<Widget> _navigationActions(BuildContext context) {
    final l10n = context.l10n;
    return [
      if (_loaded && !_loading && _entries.isNotEmpty)
        AppNavButton.icon(
          _selecting ? Icons.close_rounded : Icons.checklist_rounded,
          key: const ValueKey('sftp-multi-select'),
          tooltip: l10n.v2SftpMultiSelect,
          color: _selecting ? context.palette.primary : null,
          onPressed: _toggleSelectionMode,
        ),
      AppNavButton.icon(
        Icons.add_rounded,
        key: const ValueKey('sftp-add'),
        tooltip: l10n.r3SftpAdd,
        onPressed: _canAdd ? _addMenu : null,
      ),
      AppNavButton.icon(
        Icons.more_horiz_rounded,
        key: const ValueKey('sftp-more'),
        tooltip: l10n.r3SftpMore,
        onPressed: _viewMenu,
      ),
    ];
  }

  List<Widget> _directoryControls(BuildContext context) {
    final l10n = context.l10n;
    final bookmarks = _bookmarks;
    final bookmarked = bookmarks.contains(_path);
    return [
      Row(
        children: [
          Expanded(
            child: SftpBreadcrumb(path: _path, onOpen: _open),
          ),
          if (_canBookmark)
            IconButton(
              key: const ValueKey('sftp-bookmark-toggle'),
              tooltip: bookmarked
                  ? l10n.v2SftpBookmarkRemove
                  : l10n.v2SftpBookmarkAdd,
              icon: Icon(
                bookmarked
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                size: 20,
                color: bookmarked
                    ? context.palette.amberSolid
                    : context.palette.text2,
              ),
              onPressed: _bookmarkBusy || !_loaded || _loading
                  ? null
                  : _toggleBookmark,
            ),
        ],
      ),
      if (bookmarks.isNotEmpty) ...[
        AppFilterBar(
          children: [
            for (final bm in bookmarks)
              AppFilterPill(
                label: bm,
                icon: Icons.folder_special_outlined,
                selected: bm == _path,
                onTap: () => _open(bm),
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      AppSearchField(
        controller: _search,
        placeholder: l10n.r3SftpSearch,
        onChanged: (_) => _resetLimit(),
      ),
    ];
  }
}
