import 'dart:async';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/app_theme.dart' show showFailure;
import '../core/background_grace.dart';
import '../core/ui/ui.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import 'sftp_editor_page.dart';
import 'sftp_identity.dart';
import 'sftp_row_widgets.dart';
import 'sftp_session.dart';
import 'sftp_support.dart';
import 'sftp_transfer_widgets.dart';
import 'snippet.dart' show escapedCommandPreview;

enum SftpSort { name, size, time }

const _pageSize = 200;

/// File manager for one [SftpSession].
///
/// Used full-screen after a standalone SFTP connection, and as a page sheet on
/// top of a running terminal ([sheet]), where closing only ends the SFTP
/// channel. The session is closed when the page goes away.
class SftpBrowserPage extends StatefulWidget {
  const SftpBrowserPage({
    super.key,
    required this.session,
    this.sheet = false,
    this.localFiles = const SystemSftpLocalFiles(),
    this.onClosed,
    this.label,
    this.identity,
    this.ledger,
    this.serverId,
  });
  final SftpIdentity? identity;
  final SftpSession session;
  final bool sheet;
  final SftpLocalFiles localFiles;
  final LedgerController? ledger;
  final String? serverId;

  /// `user@host:port`, named in the message when the app stayed too long in
  /// the background.
  final String? label;

  /// Runs once after the session was closed because this page went away.
  final FutureOr<void> Function()? onClosed;

  @override
  State<SftpBrowserPage> createState() => _SftpBrowserPageState();
}

class _SftpBrowserPageState extends State<SftpBrowserPage>
    implements BackgroundSession {
  late final SftpTransferQueue _queue;
  (bool, bool) _queueState = (false, true);
  final _search = TextEditingController();
  String _path = '/';
  List<SftpEntry> _entries = const [];
  bool _loaded = false, _loading = true, _ended = false, _closing = false;
  SftpException? _loadError;
  SftpSort _sort = SftpSort.name;
  bool _showHidden = false;
  int _limit = _pageSize, _working = 0;
  bool _selecting = false;
  bool _bookmarkBusy = false;
  int _directoryVersion = 0;
  final Set<String> _selectedPaths = <String>{};
  String _requested = '/';
  _DirectoryLoad? _directoryLoad;
  bool _displayedDirectoryDirty = false;
  // A system picker or share sheet backgrounds the app on Android; that must
  // not look like the app being left.
  bool _externalUi = false;

  SftpSession get _session => widget.session;
  bool get _isRoot => _path == '/';

  @override
  void initState() {
    super.initState();
    // A sheet over a terminal shares the terminal's connection, which the
    // terminal page keeps or closes itself.
    if (!widget.sheet) {
      BackgroundGrace.instance.register(this);
    }
    _queue = SftpTransferQueue(
      session: _session,
      local: widget.localFiles,
      resolveConflict: _resolveConflict,
      onFinished: _transferFinished,
    )..addListener(_queueChanged);
    _start();
  }

  Future<void> _start() async {
    String start;
    try {
      start = await _session.home();
    } on SftpException catch (problem) {
      if (_isLost(problem)) return _markEnded();
      start = '/';
    }
    if (mounted) await _open(start);
  }

  @override
  void dispose() {
    BackgroundGrace.instance.unregister(this);
    _queue.removeListener(_queueChanged);
    final onClosed = widget.onClosed;
    final session = _session;
    final queue = _queue;
    // Let a running transfer clean up its partial files before the channel
    // goes away.
    unawaited(
      queue.shutdown().whenComplete(() async {
        await session.close();
        await onClosed?.call();
        queue.dispose();
      }),
    );
    _search.dispose();
    super.dispose();
  }

  // Kept for the short background grace period (running transfers continue);
  // when it ends the page closes, which cancels transfers and removes their
  // partial files. A picker or share sheet that backgrounds the app on Android
  // is not "leaving the app".
  @override
  bool get isLive => !_closing && !_ended && _session.isAlive;

  @override
  void endInBackground({required bool graceExpired}) {
    if (_externalUi || !mounted || (!graceExpired && !isLive)) return;
    final l10n = context.l10n;
    final label = widget.label;
    _exit(
      label == null
          ? l10n.r3SftpBackgroundClosed
          : l10n.r13BackgroundSftpEnded(label),
    );
  }

  // Progress ticks only repaint the transfer bar (it listens itself); the
  // page changes when the queue starts or stops being busy or empty.
  void _queueChanged() {
    final state = (_queue.busy, _queue.items.isEmpty);
    if (mounted && state != _queueState) setState(() => _queueState = state);
  }

  bool _isLost(SftpException problem) =>
      problem.kind == SftpErrorKind.connectionLost || !_session.isAlive;

  void _markEnded() {
    if (mounted && !_ended) {
      setState(() => _ended = true);
      _queue.cancelAll();
      BackgroundGrace.instance.refresh();
    }
  }

  /// Leaves the page, handing [reason] to whoever pushed it.
  void _exit([String? reason]) {
    if (_closing || !mounted) return;
    _closing = true;
    Navigator.of(context).pop(reason);
  }

  // ------------------------------------------------------------- loading

  Future<void> _open(String path) {
    final current = _directoryLoad;
    if (current != null && current.path == path) {
      current.dirty = true;
      return current.done;
    }
    final request = _DirectoryLoad(path);
    _directoryVersion++;
    _directoryLoad = request;
    _requested = path;
    return request.done = _loadDirectory(request);
  }

  Future<void> _loadDirectory(_DirectoryLoad request) async {
    final path = request.path;
    try {
      do {
        request.dirty = false;
        setState(() {
          _loading = true;
          if (path != _path) {
            _selectedPaths.clear();
            _selecting = false;
          }
        });
        try {
          final list = await _session.list(path);
          if (!mounted || !identical(_directoryLoad, request)) return;
          final scroll = PrimaryScrollController.maybeOf(context);
          final changed = path != _path;
          setState(() {
            _path = path;
            _entries = list;
            _loaded = true;
            _loadError = null;
            _loading = false;
            _displayedDirectoryDirty = false;
            _limit = _pageSize;
            if (changed) _search.clear();
            _selectedPaths.retainAll(list.map((entry) => entry.path));
          });
          if (changed && scroll != null && scroll.hasClients) scroll.jumpTo(0);
        } on SftpException catch (problem) {
          if (!mounted || !identical(_directoryLoad, request)) return;
          if (_isLost(problem)) return _markEnded();
          setState(() {
            _loading = false;
            if (!_loaded) _loadError = problem;
          });
          if (_loaded) _toastError(problem);
          if (_displayedDirectoryDirty && path != _path) {
            _displayedDirectoryDirty = false;
            await _open(_path);
            return;
          }
        }
        // Changes during this listing need one follow-up, not another listing
        // per completed upload. Navigation still supersedes the old request.
      } while (mounted &&
          identical(_directoryLoad, request) &&
          request.dirty &&
          !_closing &&
          !_ended);
    } finally {
      if (identical(_directoryLoad, request)) _directoryLoad = null;
    }
  }

  Future<void> _refresh() => _open(_path);

  void _toast(String message, {String? action, VoidCallback? onAction}) {
    if (mounted) {
      showAppToast(context, message, actionLabel: action, onAction: onAction);
    }
  }

  void _toastError(Object problem, {int? maxEntries}) {
    if (!mounted) return;
    if (problem is SftpException && _isLost(problem)) {
      return _markEnded();
    }
    _toast(sftpErrorText(context.l10n, problem, maxEntries: maxEntries));
  }

  /// Runs a mutation with a busy overlay; reports typed errors as toasts.
  Future<bool> _work(
    Future<void> Function() action, {
    int? maxEntries,
    bool reload = true,
  }) async {
    setState(() => _working++);
    try {
      await action();
      if (mounted && reload) unawaited(_open(_path));
      return true;
    } on SftpException catch (problem) {
      _toastError(problem, maxEntries: maxEntries);
      return false;
    } finally {
      if (mounted) setState(() => _working--);
    }
  }

  // Filtering and sorting thousands of entries is not repeated for rebuilds
  // that change neither the entries nor the filter.
  List<SftpEntry>? _shown;
  Object? _shownKey;

  List<SftpEntry> _visible() {
    final needle = _search.text.trim().toLowerCase();
    final key = (_entries, needle, _sort, _showHidden);
    if (_shownKey == key && _shown != null) return _shown!;
    _shownKey = key;
    return _shown = _filtered(needle);
  }

  List<SftpEntry> _filtered(String needle) {
    final list = [
      for (final entry in _entries)
        if ((_showHidden || !entry.name.startsWith('.')) &&
            (needle.isEmpty || entry.name.toLowerCase().contains(needle)))
          entry,
    ];
    int byName(SftpEntry a, SftpEntry b) {
      final c = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return c != 0 ? c : a.name.compareTo(b.name);
    }

    list.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final order = switch (_sort) {
        SftpSort.name => 0,
        SftpSort.size => (b.size ?? -1).compareTo(a.size ?? -1),
        SftpSort.time => (b.mtime?.millisecondsSinceEpoch ?? 0).compareTo(
          a.mtime?.millisecondsSinceEpoch ?? 0,
        ),
      };
      return order != 0 ? order : byName(a, b);
    });
    return list;
  }

  // ------------------------------------------------------------- actions

  void _tap(SftpEntry entry) {
    if (_working > 0) return;
    if (entry.isDir) {
      unawaited(_open(entry.path));
    } else {
      unawaited(_showActions(entry));
    }
  }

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

  Future<void> _copyPath(SftpEntry entry) async {
    final message = context.l10n.r3SftpPathCopied;
    await Clipboard.setData(ClipboardData(text: entry.path));
    _toast(message);
  }

  Future<void> _edit(SftpEntry entry) async {
    SftpTextFile? file;
    final ok = await _work(() async {
      file = await _session.readText(entry.path);
    }, reload: false);
    if (!ok || file == null || !mounted) return;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SftpTextEditorPage(
          session: _session,
          identity: widget.identity,
          path: entry.path,
          name: entry.name,
          file: file!,
        ),
      ),
    );
    if (changed == true && mounted) unawaited(_open(_path));
  }

  Future<bool> _confirmLarge(String remotePath, int? size) async {
    if (size == null || size < sftpLargeFileBytes) return true;
    final l10n = context.l10n;
    return showAppConfirm(
      context,
      title: l10n.r3SftpLargeTitle,
      message: sftpOperation(
        widget.identity,
        remotePath,
        l10n.r3SftpLargeMessage(
          escapedCommandPreview(SftpPath.basename(remotePath)),
          formatBytes(size),
        ),
      ),
      action: l10n.r3SftpContinue,
    );
  }

  Future<void> _download(SftpEntry entry) async {
    if (!await _confirmLarge(entry.path, entry.size) || !mounted) return;
    _queue.enqueueDownload(entry);
  }

  // Completed uploads can refresh the same directory during a batch.
  bool get _canAdd =>
      isLive &&
      identical(_session, _queue.session) &&
      _loaded &&
      (!_loading || _requested == _path) &&
      _working == 0;

  bool _checkConnection() {
    if (!mounted || _closing || _ended) return false;
    if (!_session.isAlive || !identical(_session, _queue.session)) {
      _markEnded();
      return false;
    }
    return true;
  }

  bool _checkTarget(String directory) {
    if (!_checkConnection()) return false;
    if (!_canAdd || directory != _path) {
      _toast(context.l10n.r3SftpErrCancelled);
      return false;
    }
    return true;
  }

  Future<void> _upload(String directory) async {
    if (!_checkTarget(directory) || _externalUi) return;
    final local = widget.localFiles;
    List<File> picked;
    _externalUi = true;
    try {
      picked = await local.pickUploads();
    } catch (_) {
      picked = const [];
    } finally {
      _externalUi = false;
    }
    var queued = 0;
    var next = 0;
    try {
      if (!_checkTarget(directory)) return;
      for (; next < picked.length; next++) {
        final file = picked[next];
        int? size;
        try {
          size = await file.length();
        } catch (_) {}
        if (!_checkTarget(directory)) return;
        final remotePath = SftpPath.join(directory, p.basename(file.path));
        final confirmed = await _confirmLarge(remotePath, size);
        if (!_checkTarget(directory)) return;
        if (!confirmed) {
          unawaited(local.discardPicked(file));
          continue;
        }
        _queue.enqueueUpload(file, directory);
        queued++;
      }
    } finally {
      // The queue owns accepted files; release the untouched remainder even
      // when the page went away while the system picker was open.
      for (final file in picked.skip(next)) {
        unawaited(local.discardPicked(file));
      }
    }
    if (mounted && queued > 1) {
      _toast(context.l10n.r3SftpUploadsQueued(queued));
    }
  }

  Future<bool> _resolveConflict(String remotePath) async {
    if (!_checkConnection()) return false;
    final l10n = context.l10n;
    final overwrite = await showAppConfirm(
      context,
      title: l10n.r3SftpExistsTitle(
        escapedCommandPreview(SftpPath.basename(remotePath)),
      ),
      message: sftpOperation(
        widget.identity,
        remotePath,
        l10n.r3SftpExistsMessage,
      ),
      action: l10n.r3SftpOverwrite,
      dangerous: true,
    );
    return _checkConnection() && overwrite;
  }

  void _transferFinished(SftpTransferItem item) {
    if (!mounted) return;
    final l10n = context.l10n;
    final shownPath = _loading ? _requested : _path;
    if (item.kind == SftpTransferKind.upload &&
        item.state == SftpTransferState.done) {
      final directory = p.posix.dirname(item.remotePath);
      if (directory == shownPath) {
        unawaited(_open(shownPath));
      } else if (directory == _path) {
        // Keep navigation in charge; refresh this directory only if the
        // requested directory fails and the previous listing stays visible.
        _displayedDirectoryDirty = true;
      }
    }
    if (item.state == SftpTransferState.done &&
        item.kind == SftpTransferKind.download &&
        item.savedPath != null) {
      final saved = File(item.savedPath!);
      _toast(
        l10n.r3SftpSavedTo('$sftpDownloadsFolder/${p.basename(saved.path)}'),
        action: l10n.r3SftpShare,
        onAction: () => _share(saved),
      );
    } else if (item.state == SftpTransferState.failed && item.error != null) {
      if (_isLost(item.error!)) return _markEnded();
      _toast('${item.name}: ${sftpErrorText(l10n, item.error!)}');
    }
  }

  Future<void> _share(File file) async {
    _externalUi = true;
    try {
      final box = context.findRenderObject();
      await widget.localFiles.share(
        file,
        origin: box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null,
      );
    } finally {
      _externalUi = false;
    }
  }

  Future<void> _create(String directory, {required bool folder}) async {
    if (!_checkTarget(directory)) return;
    final l10n = context.l10n;
    final path = await promptSftpName(
      context,
      identity: widget.identity,
      directory: directory,
      title: folder ? l10n.r3SftpNewFolder : l10n.r3SftpNewFile,
      action: l10n.r3SftpCreate,
    );
    if (path == null || !_checkTarget(directory)) return;
    await _work(
      () => folder ? _session.mkdir(path) : _session.createEmptyFile(path),
    );
  }

  Future<void> _rename(SftpEntry entry) async {
    final l10n = context.l10n;
    final target = await promptSftpName(
      context,
      identity: widget.identity,
      directory: SftpPath.parent(entry.path),
      source: entry,
      title: l10n.r3SftpRenameTitle,
      action: l10n.save,
      hint: l10n.r3SftpRenameHint,
    );
    if (target == null || !mounted || target == entry.path) return;
    await _work(() => _session.rename(entry.path, target));
  }

  Future<void> _delete(SftpEntry entry) async {
    final l10n = context.l10n;
    // Links are removed, never followed, whatever they point to.
    final plain = !entry.isDir || entry.isLink;
    final first = await showAppConfirm(
      context,
      title: l10n.r3SftpDeleteTitle(escapedCommandPreview(entry.name)),
      message: sftpOperation(
        widget.identity,
        entry.path,
        plain ? l10n.r3SftpDeleteFileMessage : l10n.r3SftpDeleteFolderMessage,
      ),
      action: l10n.r3SftpDelete,
      dangerous: true,
    );
    if (!first || !mounted) return;
    if (plain) {
      if (await _work(() => _session.deleteFile(entry.path)) && mounted) {
        _toast(l10n.r3SftpDeleted);
      }
      return;
    }
    var notEmpty = false;
    final done = await _work(() async {
      try {
        await _session.deleteEmptyDirectory(entry.path);
      } on SftpException catch (problem) {
        if (problem.kind != SftpErrorKind.notEmpty) rethrow;
        notEmpty = true;
      }
    }, reload: false);
    if (!mounted) return;
    if (done && !notEmpty) {
      unawaited(_open(_path));
      return _toast(l10n.r3SftpDeleted);
    }
    if (!notEmpty) return;
    final second = await showAppConfirm(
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
    if (!second || !mounted) return;
    var removed = 0;
    final ok = await _work(() async {
      removed = await _session.deleteRecursive(entry.path);
    }, maxEntries: sftpDefaultRecursiveLimit);
    if (ok && mounted) _toast(l10n.r3SftpDeletedCount(removed));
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
          setState(() => _sort = value);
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
                    setState(() {
                      _showHidden = value;
                      _limit = _pageSize;
                    });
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

  Future<void> _requestClose() async {
    if (_closing) return;
    if (_queue.busy) {
      final l10n = context.l10n;
      final confirmed = await showAppConfirm(
        context,
        title: l10n.r3SftpCloseBusyTitle,
        message: [
          if (widget.identity case final identity?) identity.details,
          for (final item in _queue.items)
            if (!item.finished) escapedCommandPreview(item.remotePath),
          l10n.r3SftpCloseBusyMessage,
        ].join('\n'),
        action: l10n.r3SftpCloseBusyAction,
        dangerous: true,
      );
      if (!confirmed || !mounted) return;
    }
    _exit();
  }

  // --------------------------------------------------------------- build

  IconData _icon(SftpEntry e) => e.isDir
      ? (e.isLink ? Icons.folder_shared_outlined : Icons.folder_outlined)
      : e.isLink
      ? Icons.link_rounded
      : Icons.insert_drive_file_outlined;

  bool get _canBookmark => widget.ledger != null && widget.serverId != null;

  List<String> get _bookmarks =>
      _canBookmark ? widget.ledger!.sftpBookmarks(widget.serverId!) : const [];

  Future<void> _toggleBookmark() async {
    if (!_canBookmark || _bookmarkBusy || !isLive || !_loaded || _loading) {
      return;
    }
    setState(() => _bookmarkBusy = true);
    try {
      if (_bookmarks.contains(_path)) {
        await widget.ledger!.removeSftpBookmark(widget.serverId!, _path);
      } else {
        await widget.ledger!.addSftpBookmark(widget.serverId!, _path);
      }
    } catch (error) {
      if (mounted) showFailure(context, error);
    } finally {
      if (mounted) setState(() => _bookmarkBusy = false);
    }
  }

  bool get _canBatchDelete =>
      isLive &&
      _selecting &&
      !_loading &&
      _working == 0 &&
      _selectedPaths.isNotEmpty;

  Future<void> _batchDelete() async {
    if (!_canBatchDelete) return;
    final version = _directoryVersion;
    bool current() =>
        mounted && isLive && !_loading && version == _directoryVersion;
    final l10n = context.l10n;
    final targets = _entries
        .where((e) => _selectedPaths.contains(e.path))
        .toList();
    if (targets.length != _selectedPaths.length) return;
    final summary = [
      l10n.v2SftpBatchDeleteConfirm(targets.length),
      for (final entry in targets.take(5))
        '• ${escapedCommandPreview(entry.name)}',
      if (targets.length > 5) '…',
    ].join('\n');
    final ok = await showAppConfirm(
      context,
      title: l10n.v2SftpBatchDelete,
      message: sftpOperation(widget.identity, _path, summary),
      action: l10n.r3SftpDelete,
      dangerous: true,
    );
    if (!ok ||
        !current() ||
        !_canBatchDelete ||
        targets.length != _selectedPaths.length ||
        targets.any((entry) => !_selectedPaths.contains(entry.path))) {
      return;
    }
    var anyDeleted = false;
    final nonEmptyDirs = <SftpEntry>[];
    setState(() => _working++);
    try {
      for (final entry in targets) {
        if (!current()) break;
        if (entry.isDir && !entry.isLink) {
          try {
            await _session.deleteEmptyDirectory(entry.path);
            anyDeleted = true;
            _selectedPaths.remove(entry.path);
          } on SftpException catch (problem) {
            if (problem.kind == SftpErrorKind.notEmpty) {
              nonEmptyDirs.add(entry);
            } else {
              rethrow;
            }
          }
        } else {
          await _session.deleteFile(entry.path);
          anyDeleted = true;
          _selectedPaths.remove(entry.path);
        }
      }
    } on SftpException catch (problem) {
      if (mounted) {
        if (_isLost(problem)) {
          _markEnded();
        } else {
          showAppToast(context, sftpErrorText(l10n, problem));
          if (anyDeleted) unawaited(_open(_path));
        }
      }
      return;
    } finally {
      if (mounted) setState(() => _working--);
    }
    for (final dir in nonEmptyDirs) {
      if (!mounted || !current()) break;
      final confirmRecursive = await showAppConfirm(
        context,
        title: l10n.r3SftpDeleteRecursiveTitle,
        message: sftpOperation(
          widget.identity,
          dir.path,
          l10n.r3SftpDeleteRecursiveMessage(
            escapedCommandPreview(dir.name),
            sftpDefaultRecursiveLimit,
          ),
        ),
        action: l10n.r3SftpDeleteRecursiveAction,
        dangerous: true,
      );
      if (!confirmRecursive ||
          !current() ||
          !_selectedPaths.contains(dir.path)) {
        continue;
      }
      setState(() => _working++);
      try {
        await _session.deleteRecursive(dir.path);
        anyDeleted = true;
        _selectedPaths.remove(dir.path);
      } on SftpException catch (problem) {
        if (mounted) {
          if (_isLost(problem)) {
            _markEnded();
          } else {
            showAppToast(
              context,
              sftpErrorText(
                l10n,
                problem,
                maxEntries: sftpDefaultRecursiveLimit,
              ),
            );
          }
        }
        break;
      } finally {
        if (mounted) setState(() => _working--);
      }
    }
    if (!current()) return;
    if (_selectedPaths.isEmpty) {
      setState(() => _selecting = false);
    }
    if (anyDeleted) {
      await _open(_path);
    }
  }

  Widget _row(SftpEntry e) {
    final l10n = context.l10n;
    final enabled = isLive && !_loading && _working == 0;
    final detail = [
      if (!e.isDir && e.size != null) formatBytes(e.size!),
      if (e.mtime != null) formatModified(e.mtime!),
    ].join(' · ');
    // Permissions as a second, quieter line: a side column would squeeze the
    // name at large text sizes.
    final subtitle = [
      if (detail.isNotEmpty) detail,
      if (e.mode.length > 1) e.mode.substring(1),
    ].join('\n');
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
        onTap: enabled
            ? () => setState(() {
                if (!checked) {
                  _selectedPaths.add(e.path);
                } else {
                  _selectedPaths.remove(e.path);
                }
              })
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                escapedCommandPreview(e.name),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, color: context.palette.text),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: context.palette.text2,
                  ),
                ),
            ],
          ),
        ),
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
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                escapedCommandPreview(e.name),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.3,
                  color: context.palette.text,
                ),
              ),
              if (subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: context.palette.text2,
                    ),
                  ),
                ),
            ],
          ),
        ),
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
          onTap: () => setState(() => _limit += _pageSize),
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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final title = widget.identity?.title ?? l10n.r3SftpTitle;
    return PopScope(
      canPop: !_queue.busy && !_closing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _closing = true;
        if (!_closing) unawaited(_requestClose());
      },
      child: Stack(
        children: [
          AppScaffold(
            title: title,
            largeTitle: false,
            leading: widget.sheet
                ? AppNavButton.text(
                    l10n.r3SftpClose,
                    key: const ValueKey('sftp-close'),
                    onPressed: _requestClose,
                  )
                : null,
            actions: _ended
                ? const []
                : [
                    if (_loaded && !_loading && _entries.isNotEmpty)
                      AppNavButton.icon(
                        _selecting
                            ? Icons.close_rounded
                            : Icons.checklist_rounded,
                        key: const ValueKey('sftp-multi-select'),
                        tooltip: l10n.v2SftpMultiSelect,
                        color: _selecting ? context.palette.primary : null,
                        onPressed: () => setState(() {
                          _selecting = !_selecting;
                          _selectedPaths.clear();
                        }),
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
                  ],
            onRefresh: _ended ? null : _refresh,
            bottomBar: _selecting
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.v2SftpSelectedCount(_selectedPaths.length),
                            style: context.cardTitleStyle,
                          ),
                        ),
                        AppButton(
                          key: const ValueKey('sftp-batch-delete'),
                          label: l10n.v2SftpBatchDelete,
                          destructive: true,
                          compact: true,
                          onPressed: _canBatchDelete ? _batchDelete : null,
                        ),
                      ],
                    ),
                  )
                : _queue.items.isEmpty
                ? null
                : SftpTransferBar(
                    key: const ValueKey('sftp-transfer-bar'),
                    queue: _queue,
                    onShare: _share,
                  ),
            children: [
              if (widget.identity case final identity?)
                SftpConnectionDetails(identity: identity),
              if (!_ended) ...[
                Row(
                  children: [
                    Expanded(
                      child: SftpBreadcrumb(path: _path, onOpen: _open),
                    ),
                    if (_canBookmark)
                      IconButton(
                        key: const ValueKey('sftp-bookmark-toggle'),
                        tooltip: _bookmarks.contains(_path)
                            ? l10n.v2SftpBookmarkRemove
                            : l10n.v2SftpBookmarkAdd,
                        icon: Icon(
                          _bookmarks.contains(_path)
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          size: 20,
                          color: _bookmarks.contains(_path)
                              ? context.palette.amberSolid
                              : context.palette.text2,
                        ),
                        onPressed: _bookmarkBusy || !_loaded || _loading
                            ? null
                            : _toggleBookmark,
                      ),
                  ],
                ),
                if (_bookmarks.isNotEmpty) ...[
                  AppFilterBar(
                    children: [
                      for (final bm in _bookmarks)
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
                  onChanged: (_) => setState(() => _limit = _pageSize),
                ),
              ],
              _body(context),
            ],
          ),
          if (_working > 0)
            const Positioned.fill(
              child: ModalBarrier(dismissible: false, color: Color(0x14000000)),
            ),
          if (_working > 0)
            const Center(
              child: CupertinoActivityIndicator(
                key: ValueKey('sftp-working'),
                radius: 14,
              ),
            ),
        ],
      ),
    );
  }
}

class _DirectoryLoad {
  _DirectoryLoad(this.path);
  final String path;
  late final Future<void> done;
  bool dirty = false;
}
