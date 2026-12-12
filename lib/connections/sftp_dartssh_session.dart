import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import 'error_details.dart';
import 'sftp_session.dart';

void _throwIfCancelled(SftpCancelToken? cancel) {
  if (cancel?.isCancelled ?? false) {
    throw const SftpException(SftpErrorKind.cancelled);
  }
}

const _posixRename = 'posix-rename@openssh.com';

class DartSshSftpSession implements SftpSession {
  DartSshSftpSession._(
    this._sftp,
    this._client, {
    required this.ownsClient,
    required this.operationTimeout,
    required this.stallTimeout,
    this.onClose,
  });

  /// Opens the SFTP subsystem as a new channel on [client]. Nothing is written
  /// to other channels of the connection. If [ownsClient] the client is closed
  /// together with the session. [onClose] runs once, after the channel closed.
  static Future<DartSshSftpSession> open(
    SSHClient client, {
    bool ownsClient = false,
    Duration openTimeout = const Duration(seconds: 15),
    Duration operationTimeout = const Duration(seconds: 30),
    Duration stallTimeout = const Duration(seconds: 30),
    FutureOr<void> Function()? onClose,
  }) async {
    Future<SftpClient>? opening;
    try {
      final pending = opening = client.sftp();
      final sftp = await pending.timeout(openTimeout);
      try {
        await sftp.handshake.timeout(openTimeout);
      } catch (problem) {
        unawaited(sftp.close().catchError((Object _) {}));
        if (client.isClosed) rethrow;
        // dartssh2 ignores a refused subsystem request, so a server that
        // disabled SFTP is only visible as a handshake that never answers.
        throw SftpException(
          SftpErrorKind.unavailable,
          null,
          'SFTP handshake: ${describeError(problem)}',
        );
      }
      return DartSshSftpSession._(
        sftp,
        client,
        ownsClient: ownsClient,
        operationTimeout: operationTimeout,
        stallTimeout: stallTimeout,
        onClose: onClose,
      );
    } on TimeoutException catch (problem) {
      // A late channel must not leak.
      unawaited(
        opening?.then((late) => late.close()).catchError((Object _) {}),
      );
      throw SftpException(SftpErrorKind.timeout, null, describeError(problem));
    } catch (problem) {
      if (client.isClosed) {
        throw SftpException(
          SftpErrorKind.connectionLost,
          null,
          describeError(problem),
        );
      }
      // Refusal of the subsystem surfaces as a channel error or abort.
      throw problem is SftpException
          ? problem
          : SftpException(
              SftpErrorKind.unavailable,
              null,
              describeError(problem),
            );
    }
  }

  final SftpClient _sftp;
  final SSHClient _client;
  final bool ownsClient;
  final Duration operationTimeout, stallTimeout;
  final FutureOr<void> Function()? onClose;
  Future<void>? _closing;
  final _random = Random.secure();

  @override
  bool get isAlive => _closing == null && !_client.isClosed;

  // ---------------------------------------------------------------- plumbing

  void _ready(String? path) {
    if (!isAlive) throw const SftpException(SftpErrorKind.connectionLost);
    if (path != null &&
        (path.isEmpty || path.contains('\u0000') || path.length > 4096)) {
      throw SftpException(SftpErrorKind.invalidPath, path);
    }
  }

  SftpException _map(Object problem, [String? path]) {
    if (problem is SftpException) return problem;
    if (problem is TimeoutException) {
      return SftpException(SftpErrorKind.timeout, path);
    }
    if (problem is FileSystemException) {
      return SftpException(SftpErrorKind.localFile, problem.path ?? path);
    }
    if (problem is SftpStatusError) {
      return SftpException(switch (problem.code) {
        2 => SftpErrorKind.notFound,
        3 => SftpErrorKind.permissionDenied,
        6 || 7 => SftpErrorKind.connectionLost,
        _ => SftpErrorKind.failed,
      }, path);
    }
    if (!isAlive ||
        problem is SftpAbortError ||
        problem is SSHError ||
        problem is SocketException) {
      return SftpException(SftpErrorKind.connectionLost, path);
    }
    return SftpException(SftpErrorKind.failed, path);
  }

  Future<T> _call<T>(
    String? path,
    Future<T> Function() body, {
    Duration? limit,
  }) async {
    _ready(path);
    try {
      return await body().timeout(limit ?? operationTimeout);
    } catch (problem) {
      throw _map(problem, path);
    }
  }

  Future<SftpFileAttrs?> _lstatOrNull(String path) async {
    try {
      return await _sftp.stat(path, followLink: false);
    } on SftpStatusError catch (problem) {
      if (problem.code == 2) return null;
      rethrow;
    }
  }

  Future<bool> _exists(String path) async {
    try {
      return await _lstatOrNull(path) != null;
    } catch (_) {
      return false;
    }
  }

  /// Server "failure" (code 4) is all SFTP v3 says about EEXIST, ENOTEMPTY,
  /// EISDIR..., so refine it by looking.
  Future<void> _refine(String path, SftpStatusError problem, int mode) async {
    // rmdir on a file is reported as "no such file" by some servers.
    if (problem.code != 4 && !(mode == 2 && problem.code == 2)) return;
    switch (mode) {
      case 0: // create: something already there?
        if (await _exists(path)) {
          throw SftpException(SftpErrorKind.exists, path);
        }
      case 1: // remove file: is it a directory?
        if ((await _lstatOrNull(path))?.isDirectory ?? false) {
          throw SftpException(SftpErrorKind.wrongType, path);
        }
      case 2: // remove directory: not a directory, or not empty?
        final attrs = await _lstatOrNull(path);
        if (attrs == null) return;
        if (!attrs.isDirectory) {
          throw SftpException(SftpErrorKind.wrongType, path);
        }
        final names = await _sftp.listdir(path);
        if (names.any((n) => n.filename != '.' && n.filename != '..')) {
          throw SftpException(SftpErrorKind.notEmpty, path);
        }
    }
  }

  static String _modeString(SftpFileAttrs attrs) {
    final value = attrs.mode?.value;
    if (value == null) return '';
    final type = switch (attrs.mode!.type) {
      SftpFileType.directory => 'd',
      SftpFileType.symbolicLink => 'l',
      SftpFileType.regularFile => '-',
      SftpFileType.blockDevice => 'b',
      SftpFileType.characterDevice => 'c',
      SftpFileType.pipe => 'p',
      SftpFileType.socket => 's',
      _ => '?',
    };
    String triple(int shift, int special, String x, String xs) {
      final bits = (value >> shift) & 7;
      final exec = bits & 1 != 0;
      final hasSpecial = value & special != 0;
      return '${bits & 4 != 0 ? 'r' : '-'}${bits & 2 != 0 ? 'w' : '-'}'
          '${hasSpecial ? (exec ? xs : xs.toUpperCase()) : (exec ? 'x' : '-')}';
    }

    return type +
        triple(6, 0x800, 'x', 's') +
        triple(3, 0x400, 'x', 's') +
        triple(0, 0x200, 'x', 't');
  }

  SftpEntry _entry(
    String path,
    String name,
    SftpFileAttrs attrs, {
    SftpFileAttrs? target,
  }) {
    final link = attrs.isSymbolicLink;
    final effective = link && target != null ? target : attrs;
    final seconds = effective.modifyTime;
    return SftpEntry(
      name: name,
      path: path,
      isDir: effective.isDirectory,
      isFile: effective.isFile,
      isLink: link,
      size: effective.size,
      mtime: seconds == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
      mode: _modeString(attrs),
    );
  }

  Future<SftpFileAttrs?> _followOrNull(String path) async {
    try {
      return await _sftp.stat(path);
    } catch (_) {
      return null; // Broken link: shown as a plain link.
    }
  }

  // ------------------------------------------------------------- navigation

  @override
  Future<String> home() => _call('.', () => _sftp.absolute('.'));

  @override
  Future<List<SftpEntry>> list(String path) => _call(path, () async {
    final names = await _sftp.listdir(path);
    final entries = <SftpEntry>[];
    final links = <(int, String, SftpName)>[];
    for (final item in names) {
      final name = item.filename;
      if (name == '.' || name == '..' || !SftpPath.isValidName(name)) continue;
      final full = SftpPath.join(path, name);
      if (item.attr.isSymbolicLink) links.add((entries.length, full, item));
      entries.add(_entry(full, name, item.attr));
    }
    for (var start = 0; start < links.length; start += 16) {
      final batch = links.skip(start).take(16).toList();
      final targets = await Future.wait(batch.map((l) => _followOrNull(l.$2)));
      for (var i = 0; i < batch.length; i++) {
        final (index, full, item) = batch[i];
        entries[index] = _entry(
          full,
          item.filename,
          item.attr,
          target: targets[i],
        );
      }
    }
    entries.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.name.compareTo(b.name);
    });
    return entries;
  }, limit: operationTimeout * 2);

  @override
  Future<SftpEntry> stat(String path) => _call(path, () async {
    final attrs = await _sftp.stat(path, followLink: false);
    return _entry(
      path,
      SftpPath.basename(path),
      attrs,
      target: attrs.isSymbolicLink ? await _followOrNull(path) : null,
    );
  });

  // -------------------------------------------------------------- mutations

  @override
  Future<void> mkdir(String path) => _call(path, () async {
    try {
      await _sftp.mkdir(path);
    } on SftpStatusError catch (problem) {
      await _refine(path, problem, 0);
      rethrow;
    }
  });

  Future<SftpFile> _openExclusive(String path) async {
    try {
      return await _sftp.open(
        path,
        mode:
            SftpFileOpenMode.write |
            SftpFileOpenMode.create |
            SftpFileOpenMode.exclusive,
      );
    } on SftpStatusError catch (problem) {
      if (problem.code == 11) throw SftpException(SftpErrorKind.exists, path);
      await _refine(path, problem, 0);
      rethrow;
    }
  }

  @override
  Future<void> createEmptyFile(String path) =>
      _call(path, () async => (await _openExclusive(path)).close());

  @override
  Future<void> rename(String from, String to) async {
    _ready(from);
    return await _call(to, () async {
      if (from == to || await _exists(to)) {
        throw SftpException(SftpErrorKind.exists, to);
      }
      await _sftp.rename(from, to);
    });
  }

  @override
  Future<void> deleteFile(String path) => _call(path, () async {
    try {
      await _sftp.remove(path);
    } on SftpStatusError catch (problem) {
      await _refine(path, problem, 1);
      rethrow;
    }
  });

  @override
  Future<void> deleteEmptyDirectory(String path) => _call(path, () async {
    try {
      await _sftp.rmdir(path);
    } on SftpStatusError catch (problem) {
      await _refine(path, problem, 2);
      rethrow;
    }
  });

  @override
  Future<int> deleteRecursive(
    String path, {
    int maxEntries = sftpDefaultRecursiveLimit,
    SftpCancelToken? cancel,
  }) async {
    _ready(path);
    final segments = path.split('/').where((s) => s.isNotEmpty);
    if (segments.isEmpty || segments.any((s) => s == '.' || s == '..')) {
      // Never delete the root, the cwd or anything relative to a parent.
      throw SftpException(SftpErrorKind.invalidPath, path);
    }
    try {
      // Phase 1: enumerate without following links; delete nothing.
      final order = <(String, bool)>[]; // parents before children
      final pending = <String>[path];
      while (pending.isNotEmpty) {
        _throwIfCancelled(cancel);
        final current = pending.removeLast();
        final attrs = await _call(
          current,
          () => _sftp.stat(current, followLink: false),
        );
        final isDir = attrs.isDirectory;
        order.add((current, isDir));
        if (order.length > maxEntries) {
          throw SftpException(SftpErrorKind.tooManyEntries, path);
        }
        if (isDir) {
          final names = await _call(current, () => _sftp.listdir(current));
          for (final item in names) {
            if (item.filename == '.' ||
                item.filename == '..' ||
                !SftpPath.isValidName(item.filename)) {
              continue;
            }
            pending.add(SftpPath.join(current, item.filename));
            if (order.length + pending.length > maxEntries) {
              throw SftpException(SftpErrorKind.tooManyEntries, path);
            }
          }
        }
      }
      // Phase 2: children come after their parents in [order].
      var removed = 0;
      for (final (item, isDir) in order.reversed) {
        _throwIfCancelled(cancel);
        if (isDir) {
          await deleteEmptyDirectory(item);
        } else {
          await deleteFile(item);
        }
        removed++;
      }
      return removed;
    } catch (problem) {
      throw _map(problem, path);
    }
  }

  // ------------------------------------------------------------------- text

  @override
  Future<SftpTextFile> readText(
    String path, {
    int maxBytes = sftpDefaultTextLimit,
  }) => _call(path, () async {
    final attrs = await _sftp.stat(path);
    if (attrs.isDirectory) {
      throw SftpException(SftpErrorKind.wrongType, path);
    }
    if ((attrs.size ?? 0) > maxBytes) {
      throw SftpException(SftpErrorKind.tooLarge, path);
    }
    final file = await _sftp.open(path);
    final builder = BytesBuilder(copy: false);
    try {
      // One byte more than allowed proves "too large" even if stat lied.
      await for (final chunk in file.read(length: maxBytes + 1)) {
        builder.add(chunk);
        if (builder.length > maxBytes) {
          throw SftpException(SftpErrorKind.tooLarge, path);
        }
      }
    } finally {
      unawaited(file.close().catchError((Object _) {}));
    }
    final bytes = builder.takeBytes();
    if (bytes.contains(0)) {
      throw SftpException(SftpErrorKind.notText, path);
    }
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw SftpException(SftpErrorKind.notText, path);
    }
    final seconds = attrs.modifyTime;
    return SftpTextFile(
      text: text,
      size: bytes.length,
      mtime: seconds == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
    );
  });

  @override
  Future<void> writeText(
    String path,
    String content, {
    required bool overwrite,
    bool requireExisting = false,
    int maxBytes = sftpDefaultTextLimit,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    if (bytes.length > maxBytes) {
      throw SftpException(SftpErrorKind.tooLarge, path);
    }
    if (!overwrite && await _usesPosixRename()) {
      // Never rename over a restored name. Even if this path is unlinked and
      // reused during the write, only our exclusive handle is affected.
      final file = await _call(path, () => _openExclusive(path));
      try {
        try {
          if (bytes.isNotEmpty) await _call(path, () => file.writeBytes(bytes));
        } finally {
          await _call(path, file.close);
        }
      } on SftpException {
        // Opening succeeded. Never unlink a path another client may now own.
        throw SftpException(SftpErrorKind.incompleteCreate, path);
      }
      return;
    }
    return await _put(
      Stream.value(bytes),
      bytes.length,
      path,
      overwrite: overwrite,
      requireExisting: requireExisting,
      onProgress: null,
      cancel: null,
    );
  }

  // -------------------------------------------------------------- transfers

  Future<bool> _usesPosixRename() async =>
      (await _sftp.handshake).extensions[_posixRename] == '1';

  Future<void> _preservePermissions(
    SftpFile file,
    SftpFileAttrs existing,
    String path,
  ) async {
    final original = existing.mode?.value;
    if (original == null) {
      throw SftpException(SftpErrorKind.unsafeReplace, path);
    }
    try {
      await file
          .setStat(SftpFileAttrs(mode: SftpFileMode.value(original & 0xfff)))
          .timeout(operationTimeout);
    } on SftpStatusError {
      // chmod may be disabled even when the default mode is already safe.
    }
    final actual = (await _call(path, file.stat)).mode?.value;
    if (actual == null || (actual & ~original & 0xfff) != 0) {
      throw SftpException(SftpErrorKind.unsafeReplace, path);
    }
  }

  String _suffix() =>
      List.generate(8, (_) => _random.nextInt(16).toRadixString(16)).join();

  @override
  Future<void> upload(
    File localFile,
    String remotePath, {
    bool overwrite = false,
    SftpProgress? onProgress,
    SftpCancelToken? cancel,
  }) async {
    final int total;
    try {
      total = await localFile.length();
    } catch (problem) {
      throw _map(problem, localFile.path);
    }
    return _put(
      localFile.openRead().map(
        (chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk),
      ),
      total,
      remotePath,
      overwrite: overwrite,
      onProgress: onProgress,
      cancel: cancel,
    );
  }

  Future<void> _put(
    Stream<Uint8List> source,
    int total,
    String remotePath, {
    required bool overwrite,
    bool requireExisting = false,
    required SftpProgress? onProgress,
    required SftpCancelToken? cancel,
  }) async {
    _ready(remotePath);
    _throwIfCancelled(cancel);
    final stall = _Stall(stallTimeout, cancel);
    String? temp;
    SftpFile? handle;
    try {
      var finalPath = remotePath;
      var existing = await _call(remotePath, () => _lstatOrNull(remotePath));
      if (existing == null && requireExisting) {
        throw SftpException(SftpErrorKind.notFound, remotePath);
      }
      if (existing != null && !overwrite) {
        throw SftpException(SftpErrorKind.exists, remotePath);
      }
      if (existing?.isSymbolicLink ?? false) {
        finalPath = await _call(remotePath, () => _sftp.absolute(remotePath));
        existing = await _call(
          finalPath,
          () => _sftp.stat(finalPath, followLink: false),
        );
      }
      if (existing != null &&
          (existing.isDirectory || existing.isSymbolicLink)) {
        throw SftpException(SftpErrorKind.wrongType, remotePath);
      }
      final partial =
          '${SftpPath.parent(finalPath) == '/' ? '' : SftpPath.parent(finalPath)}'
          '/.${SftpPath.basename(finalPath)}.${_suffix()}.part';
      final opened = await _call(partial, () => _openExclusive(partial));
      temp = partial;
      handle = opened;
      if (existing != null) {
        await _preservePermissions(opened, existing, remotePath);
      }
      stall.arm();
      final writer = opened.write(
        source.where((chunk) => chunk.isNotEmpty),
        onProgress: (done) {
          stall.arm();
          onProgress?.call(done, total);
        },
      );
      final stopped = await Future.any<Object?>([
        writer.done.then<Object?>((_) => null),
        stall.stopped,
      ]);
      if (stopped != null) {
        unawaited(writer.abort().catchError((Object _) {}));
        throw stopped;
      }
      if (writer.progress != total) {
        throw SftpException(SftpErrorKind.failed, remotePath);
      }
      onProgress?.call(total, total);
      await _call(partial, opened.close);
      handle = null;
      _throwIfCancelled(cancel);
      final staged = await _call(
        partial,
        () => _sftp.stat(partial, followLink: false),
      );
      if (staged.isSymbolicLink ||
          staged.isDirectory ||
          (staged.size != null && staged.size != total)) {
        // The name no longer identifies the file we wrote. Don't publish it
        // or remove whatever took its place.
        temp = null;
        throw SftpException(SftpErrorKind.failed, remotePath);
      }
      _throwIfCancelled(cancel);
      final posix = await _usesPosixRename();
      if (existing != null) {
        final current = await _call(
          finalPath,
          () => _sftp.stat(finalPath, followLink: false),
        );
        if (current.isDirectory ||
            current.isSymbolicLink ||
            current.mode?.value != existing.mode?.value ||
            current.size != existing.size ||
            current.modifyTime != existing.modifyTime) {
          throw SftpException(SftpErrorKind.exists, remotePath);
        }
      } else if (!posix &&
          await _call(finalPath, () => _lstatOrNull(finalPath)) != null) {
        throw SftpException(SftpErrorKind.exists, remotePath);
      }
      _throwIfCancelled(cancel);
      // Reservation starts the commit. A late cancel must not strand an empty
      // destination or mask the result of the rename.
      if (existing == null && posix) await createEmptyFile(finalPath);
      await _call(finalPath, () async {
        try {
          await _sftp.rename(partial, finalPath);
        } on SftpStatusError catch (problem) {
          if (!posix &&
              existing != null &&
              (problem.code == 4 || problem.code == 8)) {
            throw SftpException(SftpErrorKind.unsafeReplace, remotePath);
          }
          if (existing == null && !posix) await _refine(finalPath, problem, 0);
          rethrow;
        }
      });
      temp = null;
    } catch (problem) {
      throw _map(problem, remotePath);
    } finally {
      stall.dispose();
      if (temp != null) await _cleanupRemote(handle, temp, total);
    }
  }

  Future<void> _cleanupRemote(SftpFile? handle, String temp, int total) async {
    if (!isAlive) return;
    const limit = Duration(seconds: 5);
    Future<void> quietly(Future<void> Function() action) async {
      try {
        await action().timeout(limit);
      } catch (_) {}
    }

    int? size = total;
    if (handle != null) {
      size = null;
      await quietly(() async {
        size = (await handle.stat()).size;
      });
      await quietly(handle.close);
    }
    if (size == null) return;
    await quietly(() async {
      final current = await _sftp.stat(temp, followLink: false);
      if (!current.isSymbolicLink && current.size == size) {
        await _sftp.remove(temp);
      }
    });
  }

  @override
  Future<void> download(
    String remotePath,
    File localFile, {
    bool overwrite = false,
    SftpProgress? onProgress,
    SftpCancelToken? cancel,
  }) async {
    _ready(remotePath);
    _throwIfCancelled(cancel);
    final stall = _Stall(stallTimeout, cancel);
    File? partial;
    RandomAccessFile? output;
    SftpFile? handle;
    StreamIterator<Uint8List>? iterator;
    var readStopped = false;
    void stopReading() {
      final reader = iterator;
      if (reader == null || readStopped) return;
      readStopped = true;
      // The iterator stops synchronously. Its async* source may still await a
      // remote READ reply, which must not delay local partial-file cleanup.
      unawaited(reader.cancel().catchError((Object _) {}));
    }

    var committed = false;
    try {
      if (!overwrite && await localFile.exists()) {
        throw SftpException(SftpErrorKind.exists, localFile.path);
      }
      final attrs = await _call(remotePath, () => _sftp.stat(remotePath));
      if (attrs.isDirectory) {
        throw SftpException(SftpErrorKind.wrongType, remotePath);
      }
      final total = attrs.size;
      final opened = await _call(remotePath, () => _sftp.open(remotePath));
      handle = opened;
      await localFile.parent.create(recursive: true);
      final scratch = partial = File('${localFile.path}.${_suffix()}.part');
      final sink = output = await scratch.open(mode: FileMode.writeOnly);
      final chunks = iterator = StreamIterator(
        opened.read(maxPendingRequests: 32),
      );
      // One stop listener per transfer. Cancelling the iterator wakes a pending
      // moveNext; the copy loop still awaits an in-flight disk write before its
      // finally block can close or remove the partial file.
      unawaited(stall.stopped.then((_) => stopReading()));
      var received = 0;
      stall.arm();
      while (await chunks.moveNext()) {
        final reason = stall.reason;
        if (reason != null) throw reason;
        final chunk = chunks.current;
        await sink.writeFrom(chunk);
        final stopped = stall.reason;
        if (stopped != null) throw stopped;
        received += chunk.length;
        stall.arm();
        onProgress?.call(received, total);
      }
      final stopped = stall.reason;
      if (stopped != null) throw stopped;
      iterator = null;
      if (total != null && received < total) {
        // The file shrank or the stream ended early.
        throw SftpException(SftpErrorKind.failed, remotePath);
      }
      await sink.flush();
      await sink.close();
      output = null;
      _throwIfCancelled(cancel);
      await scratch.rename(localFile.path);
      committed = true;
    } catch (problem) {
      throw _map(problem, remotePath);
    } finally {
      stall.dispose();
      if (!committed) {
        stopReading();
        try {
          await output?.close();
        } catch (_) {}
        try {
          if (partial != null && await partial.exists()) await partial.delete();
        } catch (_) {}
      }
      if (handle != null && isAlive) {
        unawaited(
          handle.close().timeout(operationTimeout).catchError((Object _) {}),
        );
      }
    }
  }

  // ------------------------------------------------------------------ close

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await _sftp.close().timeout(const Duration(seconds: 3));
    } catch (_) {}
    try {
      await onClose?.call();
    } catch (_) {}
    if (ownsClient) {
      try {
        await _client.close().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
  }
}

/// Inactivity watchdog plus cancel token as one "stop" signal that completes
/// with the [SftpException] to throw.
class _Stall {
  _Stall(this.limit, SftpCancelToken? cancel) {
    cancel?.whenCancelled.then((_) {
      _stop(const SftpException(SftpErrorKind.cancelled));
    });
  }
  final Duration limit;
  final _stopped = Completer<Object?>();
  Timer? _timer;
  bool _disposed = false;

  Future<Object?> get stopped => _stopped.future;
  SftpException? reason;

  void arm() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = Timer(
      limit,
      () => _stop(const SftpException(SftpErrorKind.timeout)),
    );
  }

  void _stop(SftpException reason) {
    if (!_disposed && !_stopped.isCompleted) {
      this.reason = reason;
      _stopped.complete(reason);
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
