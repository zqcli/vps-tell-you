import '../l10n/localized_message.dart';
import '../l10n/locale_preference.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../core/app_theme.dart';
import '../core/background_grace.dart';
import '../core/ui/ui.dart';
import '../data/ledger_store.dart';
import '../security/host_trust.dart';
import '../security/proxy_models.dart';
import '../security/security_models.dart';
import '../servers/ledger_controller.dart';
import 'error_details.dart';
import 'error_details_ui.dart';
import 'power_action.dart';
import 'snippet.dart';
import 'sftp_identity.dart';
import 'sftp_pages.dart';
import 'sftp_session.dart';
import 'sftp_support.dart';
import 'snippet_pages.dart';
import 'ssh_prompts.dart';
import 'ssh_service.dart';
import 'terminal_chrome.dart';
import 'terminal_highlighter.dart';
import 'terminal_input.dart';
import 'terminal_widgets.dart';
import 'terminal_font.dart';

/// Why a terminal that never became a session closed again, handed back to the
/// connect page: the localized headline and the original error (if any).
class TerminalFailure {
  const TerminalFailure(this.message, [this.details]);
  final String message;
  final ErrorDetails? details;
}

/// Metadata reviewed before opening a saved SSH target. A later refresh must
/// not substitute another endpoint, credential or proxy for this session.
class SavedSshSnapshot {
  const SavedSshSnapshot._(this.config, this.credential, this.proxy);

  final SshConfiguration config;
  final CredentialMetadata credential;
  final ProxyRecord? proxy;

  static SavedSshSnapshot? capture(LedgerController ledger, String id) {
    final security = ledger.security;
    final config = security.configFor(id);
    if (config == null || config.credentialId == null) return null;
    final credential = security.credentials
        .where((c) => c.id == config.credentialId)
        .firstOrNull;
    final proxy = security.proxyById(config.proxyId);
    if (credential == null || proxy?.id != config.proxyId) return null;
    return SavedSshSnapshot._(config, credential, proxy);
  }

  bool matches(SshTarget target) =>
      config.serverId == target.serverId &&
      normalizedHost(config.host) == normalizedHost(target.host) &&
      config.port == target.port &&
      config.username == target.username &&
      credential.id == target.credentialId &&
      config.proxyId == target.proxyId;

  Future<bool> isCurrent(LedgerController ledger) async {
    final id = config.serverId;
    final store = ledger.store;
    final route = proxy;
    if (!await store.isCredentialCurrent(credential) ||
        (route != null && !await store.isProxyCurrent(route))) {
      return false;
    }
    final saved = (await store.sshConfigurations())
        .where((c) => c.serverId == id)
        .firstOrNull;
    if (!mapEquals(saved?.toMap(), config.toMap()) ||
        !await store.isConnectableServer(id)) {
      return false;
    }
    final server = ledger.byId(id);
    final security = ledger.security;
    final latest = capture(ledger, id);
    return server != null &&
        !server.archived &&
        !server.isDemo &&
        security.loaded &&
        !security.needsReload &&
        latest != null &&
        mapEquals(latest.config.toMap(), config.toMap()) &&
        mapEquals(latest.credential.toMap(), credential.toMap()) &&
        mapEquals(latest.proxy?.toMap(), route?.toMap());
  }
}

class TerminalPage extends StatefulWidget {
  const TerminalPage({
    super.key,
    required this.ledger,
    required this.target,
    this.fromSavedConfig = false,
    this.powerMode = false,
    this.serviceFactory,
  });
  final LedgerController ledger;
  final SshTarget target;

  /// A server association alone does not mean the user saved this endpoint.
  final bool fromSavedConfig;
  final bool powerMode;
  final SshServiceFactory? serviceFactory;
  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage>
    with WidgetsBindingObserver
    implements BackgroundSession {
  late final SshService _service;
  late SftpIdentity _sftpIdentity;
  late final SavedSshSnapshot? _savedTarget;
  bool _checkingTarget = false;
  late Terminal _terminal;
  late TerminalHighlighter _highlighter;
  final _draft = TextEditingController();
  final _terminalFocus = FocusNode();
  var _terminalViewKey = GlobalKey<TerminalViewState>();
  final _terminalController = TerminalController();
  final _terminalScroll = ScrollController();
  bool _commandsOpen = false, _exitPromptOpen = false;
  bool _ctrlArmed = false, _scrolledBack = false, _hasOutput = false;
  int _commandsEpoch = 0;
  bool _pasteBusy = false, _sftpOpening = false;
  ModalRoute<dynamic>? _commandsRoute;
  Size? _lastViewportSize;
  double? _lastViewportTextSize;
  int _viewportEpoch = 0;
  bool _cursorRevealQueued = false;
  late final _taps = TerminalTapTracker(
    hasSelection: () => _terminalController.selection != null,
    onTap: () {
      if (MediaQuery.viewInsetsOf(context).bottom == 0) _requestKeyboard();
    },
  );
  StreamSubscription<String>? _output;
  bool _powerBusy = false,
      _hasConnected = false,
      _closing = false,
      _targetInvalidated = false;
  bool _endQueued = false;
  // While the app is in the background nothing may be sent from the draft.
  bool _backgrounded = false;
  // Why the local side ends the session (background, target change); shown as
  // a toast on the previous page. Remote/network ends use the service error.
  LocalizedMessage? _endReason;
  String? _disconnectedMessage;
  ErrorDetails? _disconnectedDetails;
  Object? _notice;
  int? _powerIssuedGeneration;

  @override
  void initState() {
    super.initState();
    registerTerminalFontLicense();
    terminalSchemeChoice.addListener(_schemeChanged);
    terminalFontSize.addListener(_schemeChanged);
    terminalSmartHighlight.addListener(_highlightToggled);
    WidgetsBinding.instance.addObserver(this);
    BackgroundGrace.instance.register(this);
    _terminalScroll.addListener(_scrollChanged);
    _service =
        widget.serviceFactory?.call(widget.ledger.security) ??
        NativeSshService(security: widget.ledger.security);
    final id = widget.target.serverId;
    _savedTarget = !widget.fromSavedConfig || id == null
        ? null
        : SavedSshSnapshot.capture(widget.ledger, id);
    _createTerminal();
    _service.addListener(_changed);
    _output = _service.output.listen((text) {
      if (!_hasOutput && text.isNotEmpty && mounted) {
        setState(() => _hasOutput = true);
      }
      _terminal.write(text);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _connect();
    });
  }

  TerminalScheme get _scheme => terminalSchemeChoice.value;

  // Colours only: no bytes are sent and the session is not touched.
  void _highlightToggled() {
    _highlighter.enabled = terminalSmartHighlight.value;
  }

  /// Buffer rows currently on screen, for the highlighter.
  ({int first, int last})? _visibleRows() {
    try {
      final height =
          _terminalViewKey.currentState?.renderTerminal.cellSize.height;
      if (height == null || height <= 0 || !_terminalScroll.hasClients) {
        return null;
      }
      final position = _terminalScroll.position;
      return (
        first: ((position.pixels - 8) / height).floor(),
        last: ((position.pixels + position.viewportDimension + 8) / height)
            .floor(),
      );
    } catch (_) {
      return null;
    }
  }

  void _schemeChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  BuildContext get _dialogContext => _terminalViewKey.currentContext ?? context;

  void _createTerminal() {
    _terminal = MobileTerminal(
      maxLines: 3000,
      consumeControl: _consumeControl,
      inputHandler: MobileTerminalKeys(
        controlArmed: () => _ctrlArmed,
        consumeControl: _consumeControl,
      ),
    );
    _terminal.onOutput = (text) {
      // Includes terminal protocol replies (DSR/CPR), which must remain
      // available while local dialogs are open. User-input gates live at
      // the keyboard/key-bar entry points rather than in this mixed stream.
      if (_connected) {
        _service.write(text);
      }
    };
    _terminal.onResize = (columns, rows, pixelWidth, pixelHeight) {
      if (!_closing && !_targetInvalidated) {
        _service.resize(columns, rows);
      }
    };
    _highlighter = TerminalHighlighter(
      _terminal,
      enabled: terminalSmartHighlight.value,
      visibleLines: _visibleRows,
    );
  }

  void _consumeControl() {
    if (_ctrlArmed && mounted) {
      setState(() => _ctrlArmed = false);
    }
  }

  void _changed() {
    if (!mounted) {
      return;
    }
    if (_connected && !_hasConnected) {
      _hasConnected = true;
      _service.resize(_terminal.viewWidth, _terminal.viewHeight);
    }
    if (!_connected) {
      _closeKeyboard();
    }
    setState(() {});
    _queueSessionEnd();
    BackgroundGrace.instance.refresh();
  }

  /// Defer overlay dismissal: a disconnect can arrive during route build.
  void _queueSessionEnd() {
    if (_endQueued || _closing) {
      return;
    }
    final status = _service.status;
    if (status != SshStatus.disconnected && status != SshStatus.failed) {
      return;
    }
    _endQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _endQueued = false;
      if (mounted) {
        _sessionEnded();
      }
    });
  }

  void _sessionEnded() {
    if (_closing || _connected || _service.status.isConnecting) {
      return;
    }
    final l10n = context.l10n;
    final error = _service.errorFor(l10n);
    final details = _service.errorDetails;
    if (_hasConnected) {
      // Preserve the terminal canvas and scrollback so logs/errors remain
      // readable & copyable, offering explicit in-place Reconnect or Close,
      // while clearing any unsent draft and closing overlays stacked above it
      // (command drawer, power confirmation, SFTP modal, passphrase prompts).
      _draft.clear();
      _closeKeyboard();
      final route = ModalRoute.of(context);
      if (route != null && !route.isCurrent) {
        Navigator.of(context).popUntil((candidate) => candidate == route);
      }
      final exit = _service.exitStatus;
      final reason =
          error ??
          localizedText(
            _endReason ??
                (exit == null
                    ? LocalizedText((l) => l.terminalDisconnected)
                    : LocalizedText(
                        (l) => exit == 0
                            ? l.r17SessionExited
                            : l.r17SessionExitedStatus(exit),
                      )),
            l10n,
          );
      setState(() {
        _commandsOpen = false;
        _commandsRoute = null;
        _commandsEpoch++;
        _exitPromptOpen = false;
        _ctrlArmed = false;
        _disconnectedMessage = reason;
        _disconnectedDetails = details;
      });
    } else if (_service.status == SshStatus.failed || error != null) {
      // Never established (auth, host key, timeout): the connect page shows it.
      _leave(failure: TerminalFailure(error ?? l10n.terminalFailed, details));
    } else {
      _leave();
    }
  }

  void _resetTerminalForReconnect() {
    _highlighter.dispose();
    _terminal.onOutput = null;
    _terminal.onResize = null;
    _terminalController.clearSelection();
    _terminalViewKey = GlobalKey<TerminalViewState>();
    _viewportEpoch++;
    _lastViewportSize = null;
    _scrolledBack = false;
    _hasOutput = false;
    _createTerminal();
  }

  Future<bool> _canReconnectTarget() async {
    final target = widget.target;
    final ledger = widget.ledger;
    if (widget.fromSavedConfig) {
      final snapshot = _savedTarget;
      return snapshot != null &&
          snapshot.matches(target) &&
          await snapshot.isCurrent(ledger);
    }
    // A one-off target may differ from the saved configuration. Check only
    // the resources it actually uses, without substituting the saved target.
    final store = ledger.store;
    final serverId = target.serverId;
    final proxyId = target.proxyId;
    return await store.credentialById(target.credentialId) != null &&
        (proxyId == null || await store.proxyById(proxyId) != null) &&
        (serverId == null || await store.isConnectableServer(serverId));
  }

  Future<void> _reconnect() async {
    if (_checkingTarget ||
        _closing ||
        _targetInvalidated ||
        _backgrounded ||
        _connected ||
        _service.status.isConnecting ||
        _disconnectedMessage == null) {
      return;
    }
    final generation = _service.generation;
    setState(() => _checkingTarget = true);
    final bool current;
    try {
      current = await _canReconnectTarget();
    } catch (_) {
      if (mounted && !_closing) {
        showAppToast(context, context.l10n.connectionReadFailed);
      }
      return;
    } finally {
      if (mounted) setState(() => _checkingTarget = false);
    }
    if (!mounted ||
        _closing ||
        _targetInvalidated ||
        _backgrounded ||
        generation != _service.generation ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!current) {
      showAppToast(context, context.l10n.terminalTargetChanged);
      return;
    }
    _resetTerminalForReconnect();
    _draft.clear();
    _ctrlArmed = false;
    setState(() {
      _disconnectedMessage = null;
      _disconnectedDetails = null;
      _endReason = null;
      _hasConnected = false;
    });
    await _connect();
  }

  void _scrollChanged() {
    if (!_terminalScroll.hasClients) {
      return;
    }
    _highlighter.notifyScrolled();
    final back = _terminalScroll.position.extentAfter > 24;
    if (back != _scrolledBack && mounted) {
      setState(() => _scrolledBack = back);
    }
  }

  void _scrollToBottom() {
    if (_terminalScroll.hasClients) {
      _terminalScroll.jumpTo(_terminalScroll.position.maxScrollExtent);
      // xterm may already have corrected pixels during a view remount without
      // emitting a ScrollController change. An explicit latest/input action
      // clears the old history flag even when jumpTo uses the same pixels.
      if (_scrolledBack && mounted) {
        setState(() => _scrolledBack = false);
      }
    }
  }

  void _revealCursor() {
    final view = _terminalViewKey.currentState;
    if (view == null ||
        !_terminalScroll.hasClients ||
        _terminalScroll.positions.length != 1) {
      return;
    }
    final render = view.renderTerminal;
    if (!render.hasSize || render.size.isEmpty) {
      return;
    }
    final viewport = render.localToGlobal(Offset.zero) & render.size;
    final cursor = view.globalCursorRect;
    final delta = cursor.bottom > viewport.bottom
        ? cursor.bottom - viewport.bottom
        : cursor.top < viewport.top
        ? cursor.top - viewport.top
        : 0.0;
    if (delta.abs() < .1) {
      return;
    }
    final position = _terminalScroll.position;
    _terminalScroll.jumpTo(
      (position.pixels + delta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
    );
  }

  void _queueCursorReveal() {
    if (_cursorRevealQueued) {
      return;
    }
    _cursorRevealQueued = true;
    final generation = _service.generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cursorRevealQueued = false;
      if (!mounted ||
          !_connected ||
          generation != _service.generation ||
          !_terminalFocus.hasFocus ||
          _commandsOpen ||
          _scrolledBack ||
          _terminalController.selection != null) {
        return;
      }
      _revealCursor();
    });
  }

  void _viewportChanged(Size size, double textSize) {
    if (size == _lastViewportSize && textSize == _lastViewportTextSize) {
      return;
    }
    _lastViewportSize = size;
    _lastViewportTextSize = textSize;
    final ticket = ++_viewportEpoch;
    final terminal = _terminal;
    final generation = _service.generation;
    final view = _terminalViewKey.currentState;
    CellAnchor? anchor;
    var fraction = 0.0;
    // A passive IME/rotation resize must not pull a reader out of history.
    // Anchors survive xterm reflow, unlike an unqualified pixel offset.
    if (view != null &&
        _terminalScroll.hasClients &&
        _terminalScroll.positions.length == 1 &&
        (_terminalScroll.position.extentAfter > 24 ||
            _terminalController.selection != null)) {
      final lineHeight = view.renderTerminal.lineHeight;
      final pixels = _terminalScroll.offset;
      final row = (pixels / lineHeight).floor().clamp(
        0,
        terminal.buffer.height - 1,
      );
      anchor = terminal.buffer.createAnchor(0, row);
      fraction = pixels / lineHeight - row;
    }
    final followCursor = anchor == null && _terminalFocus.hasFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        if (!mounted ||
            ticket != _viewportEpoch ||
            generation != _service.generation ||
            !_terminalScroll.hasClients ||
            _terminalScroll.positions.length != 1) {
          return;
        }
        final currentView = _terminalViewKey.currentState;
        if (currentView == null) {
          return;
        }
        if (anchor?.attached == true) {
          final position = _terminalScroll.position;
          final pixels =
              (anchor!.y + fraction) * currentView.renderTerminal.lineHeight;
          _terminalScroll.jumpTo(
            pixels.clamp(position.minScrollExtent, position.maxScrollExtent),
          );
        } else if (followCursor && _terminalFocus.hasFocus && !_commandsOpen) {
          // This callback is registered during layout, after xterm's raw
          // keyboard observer. It sees the final usable viewport for this frame.
          _revealCursor();
        }
      } finally {
        anchor?.dispose();
      }
    });
  }

  void _requestKeyboard() {
    if (!_connected ||
        _commandsOpen ||
        _closing ||
        _exitPromptOpen ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _terminalController.clearSelection();
    final view = _terminalViewKey.currentState;
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      view?.requestKeyboard();
      _scrollToBottom();
      _queueCursorReveal();
      return;
    }
    // xterm 4.0.0 keeps both a logical connection and composing state after
    // onConnectionClosed. Rebuild only its input/view state when explicitly
    // reopening a hidden keyboard; retain the terminal buffer and scroll.
    view?.closeKeyboard();
    _terminalFocus.unfocus();
    final key = GlobalKey<TerminalViewState>();
    final generation = _service.generation;
    setState(() => _terminalViewKey = key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_connected ||
          _commandsOpen ||
          _exitPromptOpen ||
          generation != _service.generation ||
          !identical(_terminalViewKey, key) ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      key.currentState?.requestKeyboard();
      _scrollToBottom();
      _queueCursorReveal();
    });
  }

  void _closeKeyboard() {
    _ctrlArmed = false;
    _terminalViewKey.currentState?.closeKeyboard();
    _terminalFocus.unfocus();
  }

  void _toggleKeyboard() {
    if (MediaQuery.viewInsetsOf(context).bottom > 0 &&
        _terminalFocus.hasFocus) {
      setState(_closeKeyboard);
    } else {
      _requestKeyboard();
    }
  }

  void _specialKey(TerminalKey key, {bool ctrl = false}) {
    if (!_connected ||
        _commandsOpen ||
        _exitPromptOpen ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    _terminalController.clearSelection();
    _terminal.keyInput(key, ctrl: ctrl);
    _scrollToBottom();
    // Touch keys must not take focus from the IME or repeatedly close it.
  }

  Future<void> _copySelection() async {
    final selection = _terminalController.selection;
    if (selection == null) {
      return;
    }
    final text = _terminal.buffer.getText(selection);
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Builder(
            builder: (context) => Text(context.l10n.terminalCopyFailed),
          ),
        ),
      );
      return;
    }
    if (!mounted) {
      return;
    }
    if (_terminalController.selection == selection) {
      _terminalController.clearSelection();
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Builder(
          builder: (context) => Text(context.l10n.terminalSelectionCopied),
        ),
        duration: Duration(seconds: 2),
      ),
    );
  }

  KeyEventResult _terminalKeyEvent(FocusNode node, KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if ((keyboard.isControlPressed || keyboard.isMetaPressed) &&
        event.logicalKey == LogicalKeyboardKey.keyV) {
      if (event is KeyDownEvent) {
        unawaited(_pasteToDraft().then((_) {}));
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<Object?> _pasteToDraft() async {
    if (_pasteBusy ||
        !_connected ||
        _closing ||
        _targetInvalidated ||
        _exitPromptOpen) {
      return null;
    }
    final route = _commandsOpen ? _commandsRoute : ModalRoute.of(context);
    if (route?.isCurrent != true) {
      return null;
    }
    _consumeControl();
    final generation = _service.generation;
    final commandsEpoch = _commandsEpoch;
    final before = _draft.value;
    setState(() => _pasteBusy = true);
    Object problem(Object message) {
      if (mounted) {
        setState(() => _notice = message);
      }
      return message;
    }

    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (!mounted ||
          _closing ||
          _targetInvalidated ||
          generation != _service.generation ||
          commandsEpoch != _commandsEpoch ||
          route?.isCurrent != true) {
        return null;
      }
      if (_draft.value != before) {
        return problem(LocalizedText((l10n) => l10n.terminalDraftChangedPaste));
      }
      final pasted = data?.text;
      if (pasted == null || pasted.isEmpty) {
        return problem(LocalizedText((l10n) => l10n.terminalClipboardEmpty));
      }
      final selection = before.selection;
      final start = selection.isValid ? selection.start : before.text.length;
      final end = selection.isValid ? selection.end : before.text.length;
      final next = before.text.replaceRange(start, end, pasted);
      if (next.length > CommandSnippet.maxContentLength) {
        return problem(LocalizedText((l10n) => l10n.terminalPasteTooLong));
      }
      _draft.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + pasted.length),
      );
      if (!_commandsOpen) {
        unawaited(_openCommands());
      }
      return null;
    } catch (_) {
      return problem(LocalizedText((l10n) => l10n.terminalClipboardReadFailed));
    } finally {
      if (mounted) {
        setState(() => _pasteBusy = false);
      }
    }
  }

  Future<bool> _replaceDraft(String content) async {
    final before = _draft.value;
    final generation = _service.generation;
    if (_draft.text.isNotEmpty && _draft.text != content) {
      final replace = await confirmAction(
        _dialogContext,
        title: LocalizedText((l10n) => l10n.terminalReplaceDraftQuestion),
        message: LocalizedText((l10n) => l10n.terminalReplaceDraftHelp),
        action: LocalizedText((l10n) => l10n.terminalReplaceDraft),
      );
      if (!replace) {
        return false;
      }
    }
    if (!mounted ||
        _closing ||
        _targetInvalidated ||
        generation != _service.generation ||
        _draft.value != before) {
      return false;
    }
    _draft.value = TextEditingValue(
      text: content,
      selection: TextSelection.collapsed(offset: content.length),
    );
    return true;
  }

  Future<void> _openCommands() async {
    if (_commandsOpen || !_connected || _closing || _targetInvalidated) {
      return;
    }
    _closeKeyboard();
    setState(() {
      _commandsOpen = true;
      _commandsEpoch++;
    });
    final generation = _service.generation;
    final epoch = _commandsEpoch;
    List<CommandSnippet> savedSnippets = const [];
    var snippetsLoadFailed = false;
    try {
      savedSnippets = await widget.ledger.store.snippets();
    } catch (_) {
      snippetsLoadFailed = true;
    }
    if (!mounted || epoch != _commandsEpoch) return;
    if (_closing ||
        _targetInvalidated ||
        !_connected ||
        generation != _service.generation ||
        ModalRoute.of(context)?.isCurrent != true) {
      setState(() => _commandsOpen = false);
      return;
    }
    final sent = await showModalBottomSheet<bool>(
      context: _dialogContext,
      backgroundColor: _scheme.chrome,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        _commandsRoute = ModalRoute.of(sheetContext);
        return TerminalSchemeScope(
          scheme: _scheme,
          child: Theme(
            data: appTheme(brightness: _scheme.brightness),
            child: TerminalCommandSheet(
              draft: _draft,
              service: _service,
              insertSnippet: _insertSnippet,
              replaceDraft: _replaceDraft,
              sendDraft: _sendDraft,
              pasteDraft: _pasteToDraft,
              target: widget.target.label,
              savedSnippets: savedSnippets,
              snippetsLoadFailed: snippetsLoadFailed,
            ),
          ),
        );
      },
    );
    if (!mounted || epoch != _commandsEpoch) {
      return;
    }
    setState(() {
      _commandsOpen = false;
      _commandsRoute = null;
      _commandsEpoch++;
    });
    if (sent == true) {
      final closedEpoch = _commandsEpoch;
      // Rebuild readOnly=false before asking an already-visible IME to attach.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted &&
          generation == _service.generation &&
          closedEpoch == _commandsEpoch) {
        _requestKeyboard();
      }
    }
  }

  /// File manager as a page sheet on this live connection: a new SFTP channel
  /// next to the shell. No bytes go to the shell, nothing reconnects, the draft
  /// stays. Closing the sheet closes only that channel; if the session ends
  /// meanwhile, [_leave] pops everything stacked above the terminal.
  Future<void> _openSftp() async {
    if (_sftpOpening || !_connected) {
      return;
    }
    _closeKeyboard();
    final generation = _service.generation;
    setState(() => _sftpOpening = true);
    SftpSession? session;
    try {
      session = await _service.openSftpOnClient();
    } on SftpException catch (problem) {
      if (mounted) {
        showAppToast(
          _dialogContext,
          sftpErrorText(_dialogContext.l10n, problem),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _sftpOpening = false);
      }
    }
    if (session == null) {
      return;
    }
    if (!mounted || _closing || generation != _service.generation) {
      await session.close();
      return;
    }
    await showAppModal<void>(
      _dialogContext,
      builder: (_) => SftpBrowserPage(
        session: session!,
        sheet: true,
        identity: _sftpIdentity,
        ledger: widget.ledger,
        serverId: widget.target.serverId,
      ),
    );
    await session.close();
  }

  Future<void> _connectionDetails() async {
    _closeKeyboard();
    await showTerminalSessionDetails(
      _dialogContext,
      target: widget.target,
      dimensions: (l10n) => l10n.terminalDimensions(
        terminalStatusLabel(l10n, _service.status),
        _terminal.viewWidth.toString(),
        _terminal.viewHeight.toString(),
      ),
    );
  }

  /// Close button / system back. Only a live session asks, once, because
  /// leaving ends the remote shell; a draft is simply discarded.
  Future<void> _requestLeave() async {
    if (_closing || _exitPromptOpen) {
      return;
    }
    if (_connected) {
      setState(() => _exitPromptOpen = true);
      _closeKeyboard();
      final accepted = await confirmAction(
        _dialogContext,
        title: LocalizedText((l10n) => l10n.terminalDisconnectQuestion),
        message: LocalizedText(
          (l10n) => l10n.r2ConnDisconnectHelp(
            escapedCommandPreview(widget.target.label),
          ),
        ),
        action: LocalizedText((l10n) => l10n.terminalDisconnectExit),
      );
      if (!mounted) {
        return;
      }
      setState(() => _exitPromptOpen = false);
      if (!accepted || _closing) {
        return;
      }
    }
    _leave();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The session itself is kept or closed by BackgroundGrace (a short system
    // grace period, then endInBackground); here only local input is stopped.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _backgrounded = true;
      _closeKeyboard();
    } else if (state == AppLifecycleState.resumed) {
      _backgrounded = false;
    }
  }

  @override
  bool get isLive => _connected;

  @override
  void endInBackground({required bool graceExpired}) {
    _endReason = graceExpired
        ? LocalizedText(
            (l10n) => l10n.r13BackgroundSshEnded(widget.target.label),
          )
        : LocalizedText((l10n) => l10n.terminalBackgroundDisconnected);
    _service.disconnect();
    _closeKeyboard();
  }

  @override
  void didUpdateWidget(TerminalPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fromSavedConfig != widget.fromSavedConfig ||
        oldWidget.target.label != widget.target.label ||
        oldWidget.target.serverId != widget.target.serverId ||
        oldWidget.target.proxyId != widget.target.proxyId ||
        oldWidget.target.credentialId != widget.target.credentialId) {
      _targetInvalidated = true;
      _closeKeyboard();
      // Updating a route may happen while another route's dialog is mounted.
      // Disconnect notifications must not rebuild that overlay during build.
      // Block local input synchronously, then invalidate the service generation
      // before the next event can interact with the changed target.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _closing) {
          return;
        }
        showAppToast(context, context.l10n.terminalTargetChanged);
        _leave();
      });
    }
  }

  /// Closes the page (and anything stacked above it, e.g. the command panel
  /// or a confirmation) and discards the draft. [failure] is returned to the
  /// connect page when the session was never established.
  void _leave({TerminalFailure? failure}) {
    if (_closing) {
      return;
    }
    _closing = true;
    _service.disconnect();
    _draft.clear();
    _terminalFocus.unfocus();
    setState(() {});
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route != null) {
      navigator.popUntil((candidate) => candidate == route);
    }
    navigator.pop(failure);
  }

  @override
  void dispose() {
    terminalSchemeChoice.removeListener(_schemeChanged);
    terminalFontSize.removeListener(_schemeChanged);
    terminalSmartHighlight.removeListener(_highlightToggled);
    _highlighter.dispose();
    WidgetsBinding.instance.removeObserver(this);
    BackgroundGrace.instance.unregister(this);
    _service.removeListener(_changed);
    _terminal.onOutput = null;
    _terminal.onResize = null;
    _output?.cancel();
    _service.disconnect();
    _service.dispose();
    _draft.dispose();
    _terminalFocus.dispose();
    _terminalController.dispose();
    _terminalScroll.removeListener(_scrollChanged);
    _terminalScroll.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_closing ||
        _targetInvalidated ||
        kIsWeb ||
        _service.status.isConnecting ||
        _connected) {
      return;
    }
    setState(() {
      _notice = widget.powerMode
          ? LocalizedText((l10n) => l10n.terminalPowerMenuHelp)
          : null;
    });
    _sftpIdentity = SftpIdentity.capture(widget.target, widget.ledger);
    final prompts = SshPrompts(
      service: _service,
      dialogContext: () => _dialogContext,
      targetLabel: widget.target.label,
      isOpen: () => mounted && !_closing && !_targetInvalidated,
    );
    await _service.connect(
      widget.target,
      verifyHost: prompts.verifyHost,
      requestKeyPassphrase: prompts.requestKeyPassphrase,
    );
  }

  bool get _showBanner => !_closing && _service.status.isConnecting;

  bool get _connected => !_closing && !_targetInvalidated && _service.connected;

  Future<void> _insertSnippet() async {
    final generation = _service.generation;
    final selected = await Navigator.push<CommandSnippet>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            SnippetListPage(store: widget.ledger.store, selectForDraft: true),
      ),
    );
    if (!mounted ||
        _closing ||
        selected == null ||
        generation != _service.generation) {
      return;
    }
    // This controller has no connection to xterm's onOutput or SSH stdin.
    await _replaceDraft(selected.content);
  }

  Future<bool> _sendDraft(
    String exact,
    int generation,
    bool appendEnter,
  ) async {
    if (_backgrounded ||
        !_connected ||
        !_service.acceptsInput ||
        exact.isEmpty ||
        exact != _draft.text ||
        generation != _service.generation) {
      return false;
    }
    try {
      // The two visible actions define the exact payload. Existing CR/LF or
      // controls in the draft are never removed or disguised as non-executing.
      final payload = appendEnter ? '$exact\r' : exact;
      _service.write(payload);
      if (!_connected || generation != _service.generation) {
        return false;
      }
      _draft.clear();
      FocusManager.instance.primaryFocus?.unfocus();
      _scrollToBottom();
      return true;
    } catch (_) {
      // Do not log the text or retry a potentially accepted write.
      return false;
    }
  }

  Future<void> _power(SshPowerAction action) async {
    if (_powerBusy ||
        !_connected ||
        _powerIssuedGeneration == _service.generation) {
      return;
    }
    setState(() => _powerBusy = true);
    try {
      final generation = _service.generation;
      final result = await confirmSshPower(
        _dialogContext,
        service: _service,
        action: action,
      );
      if (!mounted || result == null) {
        return;
      }
      _powerIssuedGeneration = generation;
      setState(
        () => _notice = result == PowerResult.failed
            ? LocalizedText((l10n) => l10n.terminalPowerFailed)
            : LocalizedText((l10n) => l10n.terminalPowerUnknown),
      );
    } finally {
      if (mounted) {
        setState(() => _powerBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final scale = MediaQuery.textScalerOf(context);
    final usableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom -
        MediaQuery.paddingOf(context).top;
    final compactChrome = keyboardVisible && usableHeight < 260;
    final headerHeight = compactChrome
        ? 48.0
        : (scale.scale(17) + scale.scale(11) + 20).clamp(56.0, 120.0);
    final hideKeyBar =
        keyboardVisible &&
        usableHeight <
            headerHeight + 49 + (scale.scale(14) * 1.3).ceilToDouble() + 8;
    final scheme = _scheme;
    return Theme(
      data: appTheme(brightness: scheme.brightness),
      child: Builder(
        builder: (context) => PopScope(
          canPop: _closing,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop) {
              if (keyboardVisible && _terminalFocus.hasFocus) {
                setState(_closeKeyboard);
              } else {
                unawaited(_requestLeave());
              }
            }
          },
          child: Scaffold(
            key: const ValueKey('terminal-fullscreen'),
            backgroundColor: scheme.theme.background,
            resizeToAvoidBottomInset: true,
            appBar: AppBar(
              toolbarHeight: headerHeight,
              backgroundColor: scheme.chrome,
              systemOverlayStyle: scheme.isDark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
              scrolledUnderElevation: 0,
              shape: Border(bottom: BorderSide(color: scheme.hairline)),
              actionsIconTheme: IconThemeData(color: scheme.link),
              centerTitle: false,
              titleSpacing: 0,
              leading: IconButton(
                tooltip: context.l10n.terminalExit,
                onPressed: _requestLeave,
                color: scheme.link,
                icon: const Icon(Icons.close),
              ),
              title: TerminalTitle(
                scheme: scheme,
                target: widget.target,
                status: _service.status,
                compact: compactChrome,
                onTap: _connectionDetails,
              ),
              actions: [
                if (hideKeyBar)
                  IconButton(
                    key: const ValueKey('terminal-commands'),
                    tooltip: context.l10n.terminalCommandsSnippets,
                    onPressed: _openCommands,
                    icon: const Icon(Icons.code),
                  ),
                IconButton(
                  key: const ValueKey('terminal-keyboard'),
                  tooltip: keyboardVisible && _terminalFocus.hasFocus
                      ? context.l10n.terminalHideKeyboard
                      : context.l10n.terminalOpenKeyboard,
                  onPressed: _connected ? _toggleKeyboard : null,
                  icon: Icon(
                    keyboardVisible && _terminalFocus.hasFocus
                        ? Icons.keyboard_hide_outlined
                        : Icons.keyboard_outlined,
                  ),
                ),
                TerminalMenuButton(
                  scheme: scheme,
                  sftpEnabled: _connected && !_sftpOpening,
                  powerEnabled:
                      _connected &&
                      !_powerBusy &&
                      _powerIssuedGeneration != _service.generation,
                  onOpened: () => setState(_closeKeyboard),
                  onSelected: (action) {
                    switch (action) {
                      case TerminalMenuAction.details:
                        unawaited(_connectionDetails());
                      case TerminalMenuAction.paste:
                        unawaited(_pasteToDraft().then((_) {}));
                      case TerminalMenuAction.sftp:
                        unawaited(_openSftp());
                      case TerminalMenuAction.scheme:
                        unawaited(showTerminalSchemePicker(_dialogContext));
                      case TerminalMenuAction.reboot:
                        unawaited(_power(SshPowerAction.reboot));
                      case TerminalMenuAction.shutdown:
                        unawaited(_power(SshPowerAction.shutdown));
                    }
                  },
                ),
              ],
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, viewport) {
                        final fontSize = terminalFontSize.value.clamp(
                          11.0,
                          20.0,
                        );
                        _viewportChanged(
                          viewport.biggest,
                          scale.scale(fontSize),
                        );
                        return Stack(
                          children: [
                            Positioned.fill(
                              child: Listener(
                                onPointerDown: _taps.down,
                                onPointerMove: _taps.move,
                                onPointerUp: _taps.up,
                                onPointerCancel: (_) => _taps.cancel(),
                                child: TerminalView(
                                  _terminal,
                                  key: _terminalViewKey,
                                  controller: _terminalController,
                                  scrollController: _terminalScroll,
                                  focusNode: _terminalFocus,
                                  autofocus: false,
                                  readOnly:
                                      !_connected ||
                                      _commandsOpen ||
                                      _exitPromptOpen,
                                  deleteDetection: true,
                                  keyboardType: TextInputType.multiline,
                                  keyboardAppearance: scheme.brightness,
                                  onKeyEvent: _terminalKeyEvent,
                                  shortcuts: const {
                                    SingleActivator(
                                      LogicalKeyboardKey.keyC,
                                      control: true,
                                      shift: true,
                                    ): CopySelectionTextIntent.copy,
                                    SingleActivator(
                                      LogicalKeyboardKey.keyC,
                                      meta: true,
                                    ): CopySelectionTextIntent.copy,
                                  },
                                  theme: scheme.theme,
                                  textStyle: CodingTerminalStyle(
                                    fontSize: fontSize,
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: compactChrome ? 4 : 8,
                                  ),
                                ),
                              ),
                            ),
                            if (_connected && !_hasOutput)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Text(
                                        context.l10n.terminalTypeDirectly,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_showBanner ||
                                _notice != null ||
                                _disconnectedMessage != null)
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: viewport.maxHeight * .45,
                                  ),
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (_showBanner)
                                          TerminalConnectionBanner(
                                            scheme: scheme,
                                            onCancel: _service.disconnect,
                                          ),
                                        if (_disconnectedMessage != null)
                                          Material(
                                            key: const ValueKey(
                                              'terminal-disconnected-banner',
                                            ),
                                            color: scheme.chrome,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 8,
                                                  ),
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  bottom: BorderSide(
                                                    color: scheme.hairline,
                                                  ),
                                                ),
                                              ),
                                              child: Wrap(
                                                spacing: 8,
                                                runSpacing: 6,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.link_off_rounded,
                                                    size: 16,
                                                    color: scheme.theme.yellow,
                                                  ),
                                                  Text(
                                                    context.l10n
                                                        .v2TerminalDisconnectedBanner(
                                                          _disconnectedMessage!,
                                                        ),
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: scheme
                                                          .theme
                                                          .foreground,
                                                    ),
                                                  ),
                                                  if (_disconnectedDetails !=
                                                      null)
                                                    TextButton(
                                                      onPressed: () =>
                                                          showErrorDetails(
                                                            context,
                                                            _disconnectedDetails!,
                                                          ),
                                                      child: Text(
                                                        context
                                                            .l10n
                                                            .r14ErrorDetails,
                                                      ),
                                                    ),
                                                  FilledButton.tonal(
                                                    key: const ValueKey(
                                                      'terminal-reconnect',
                                                    ),
                                                    onPressed: _checkingTarget
                                                        ? null
                                                        : _reconnect,
                                                    child: Text(
                                                      context
                                                          .l10n
                                                          .v2TerminalReconnect,
                                                    ),
                                                  ),
                                                  TextButton(
                                                    key: const ValueKey(
                                                      'terminal-disconnect-close',
                                                    ),
                                                    onPressed: _leave,
                                                    child: Text(
                                                      context.l10n.v2Close,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        if (_notice != null)
                                          TerminalNoticeBanner(
                                            scheme: scheme,
                                            text: localizedText(
                                              _notice!,
                                              context.l10n,
                                            ),
                                            onDismiss: () =>
                                                setState(() => _notice = null),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            // Always positioned: a plain child would size the Stack.
                            ListenableBuilder(
                              listenable: _terminalController,
                              builder: (context, _) => Positioned(
                                top: 8,
                                right: 8,
                                child: _terminalController.selection == null
                                    ? const SizedBox.shrink()
                                    : TerminalSelectionBar(
                                        scheme: scheme,
                                        onCopy: _copySelection,
                                        onClear:
                                            _terminalController.clearSelection,
                                      ),
                              ),
                            ),
                            if (_scrolledBack)
                              Positioned(
                                bottom: 12,
                                right: 12,
                                child: FloatingActionButton.small(
                                  heroTag: null,
                                  backgroundColor: scheme.key,
                                  foregroundColor: scheme.theme.foreground,
                                  elevation: 1,
                                  key: const ValueKey('terminal-scroll-bottom'),
                                  tooltip: context.l10n.terminalLatestOutput,
                                  onPressed: _scrollToBottom,
                                  child: const Icon(
                                    Icons.vertical_align_bottom,
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  if (!hideKeyBar)
                    TerminalSchemeScope(
                      scheme: scheme,
                      child: TerminalKeyBar(
                        connected: _connected && !_commandsOpen,
                        controlArmed: _ctrlArmed,
                        onControl: () {
                          setState(() => _ctrlArmed = !_ctrlArmed);
                          _requestKeyboard();
                        },
                        onKey: _specialKey,
                        onCommands: _openCommands,
                        hasDraft: _draft.text.isNotEmpty,
                        onPaste: _pasteBusy
                            ? null
                            : () => unawaited(_pasteToDraft().then((_) {})),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
