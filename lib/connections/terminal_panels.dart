part of 'terminal_page.dart';

/// Only viewport layout, input controls and rendering live here. Session and
/// reconnect state (including generation changes) belong to the page.
extension _TerminalPanels on _TerminalPageState {
  Widget _buildPanels(BuildContext context) {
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
                _hideKeyboard();
              } else {
                unawaited(_requestLeave());
              }
            }
          },
          child: Scaffold(
            key: const ValueKey('terminal-fullscreen'),
            backgroundColor: scheme.theme.background,
            resizeToAvoidBottomInset: true,
            appBar: _header(
              context,
              headerHeight: headerHeight,
              compactChrome: compactChrome,
              hideKeyBar: hideKeyBar,
              keyboardVisible: keyboardVisible,
            ),
            body: SafeArea(
              top: false,
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, viewport) =>
                          _canvas(context, viewport, scale, compactChrome),
                    ),
                  ),
                  if (!hideKeyBar) _keyBar(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  AppBar _header(
    BuildContext context, {
    required double headerHeight,
    required bool compactChrome,
    required bool hideKeyBar,
    required bool keyboardVisible,
  }) {
    final scheme = _scheme;
    return AppBar(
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
          onOpened: _hideKeyboard,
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
    );
  }

  Widget _canvas(
    BuildContext context,
    BoxConstraints viewport,
    TextScaler scale,
    bool compactChrome,
  ) {
    final scheme = _scheme;
    final fontSize = terminalFontSize.value.clamp(11.0, 20.0);
    _viewportChanged(viewport.biggest, scale.scale(fontSize));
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
              readOnly: !_connected || _commandsOpen || _exitPromptOpen,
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
                SingleActivator(LogicalKeyboardKey.keyC, meta: true):
                    CopySelectionTextIntent.copy,
              },
              theme: scheme.theme,
              textStyle: CodingTerminalStyle(fontSize: fontSize),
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
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            ),
          ),
        if (_showBanner || _notice != null || _disconnectedMessage != null)
          _banners(context, viewport.maxHeight),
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
                    onClear: _terminalController.clearSelection,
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
              child: const Icon(Icons.vertical_align_bottom),
            ),
          ),
      ],
    );
  }

  Widget _banners(BuildContext context, double height) {
    final scheme = _scheme;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * .45),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_showBanner)
                TerminalConnectionBanner(
                  scheme: scheme,
                  onCancel: _service.disconnect,
                ),
              if (_disconnectedMessage != null) _disconnectedBanner(context),
              if (_notice != null)
                TerminalNoticeBanner(
                  scheme: scheme,
                  text: localizedText(_notice!, context.l10n),
                  onDismiss: _dismissNotice,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _disconnectedBanner(BuildContext context) {
    final scheme = _scheme;
    return Material(
      key: const ValueKey('terminal-disconnected-banner'),
      color: scheme.chrome,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: scheme.hairline)),
        ),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(Icons.link_off_rounded, size: 16, color: scheme.theme.yellow),
            Text(
              context.l10n.v2TerminalDisconnectedBanner(_disconnectedMessage!),
              style: TextStyle(fontSize: 13, color: scheme.theme.foreground),
            ),
            if (_disconnectedDetails != null)
              TextButton(
                onPressed: () =>
                    showErrorDetails(context, _disconnectedDetails!),
                child: Text(context.l10n.r14ErrorDetails),
              ),
            FilledButton.tonal(
              key: const ValueKey('terminal-reconnect'),
              onPressed: _checkingTarget ? null : _reconnect,
              child: Text(context.l10n.v2TerminalReconnect),
            ),
            TextButton(
              key: const ValueKey('terminal-disconnect-close'),
              onPressed: _leave,
              child: Text(context.l10n.v2Close),
            ),
          ],
        ),
      ),
    );
  }

  Widget _keyBar() => TerminalSchemeScope(
    scheme: _scheme,
    child: TerminalKeyBar(
      connected: _connected && !_commandsOpen,
      controlArmed: _ctrlArmed,
      onControl: _toggleControl,
      onKey: _specialKey,
      onCommands: _openCommands,
      hasDraft: _draft.text.isNotEmpty,
      onPaste: _pasteBusy
          ? null
          : () => unawaited(_pasteToDraft().then((_) {})),
    ),
  );
}

/// Local scrollback and IME behavior. All deferred callbacks still check the
/// page's current generation, viewport and focus before touching the view.
extension _TerminalViewport on _TerminalPageState {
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

  void _scrollChanged() {
    if (!_terminalScroll.hasClients) {
      return;
    }
    _highlighter.notifyScrolled();
    final back = _terminalScroll.position.extentAfter > 24;
    if (back != _scrolledBack && mounted) {
      _setScrolledBack(back);
    }
  }

  void _scrollToBottom() {
    if (_terminalScroll.hasClients) {
      _terminalScroll.jumpTo(_terminalScroll.position.maxScrollExtent);
      // xterm may already have corrected pixels during a view remount without
      // emitting a ScrollController change. An explicit latest/input action
      // clears the old history flag even when jumpTo uses the same pixels.
      if (_scrolledBack && mounted) {
        _setScrolledBack(false);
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

  void _closeKeyboard() {
    _ctrlArmed = false;
    _terminalViewKey.currentState?.closeKeyboard();
    _terminalFocus.unfocus();
  }

  void _toggleKeyboard() {
    if (MediaQuery.viewInsetsOf(context).bottom > 0 &&
        _terminalFocus.hasFocus) {
      _hideKeyboard();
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
}
