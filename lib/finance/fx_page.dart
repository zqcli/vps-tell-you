import 'package:flutter/material.dart';

import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';
import 'fx_rate_service.dart';

class FxPage extends StatefulWidget {
  const FxPage({super.key, required this.controller});
  final LedgerController controller;
  @override
  State<FxPage> createState() => _FxPageState();
}

class _FxPageState extends State<FxPage> with LocaleRevalidatingForm<FxPage> {
  static const _primaryRates = ['USD', 'EUR'];
  static final _otherRates = [
    for (final c in Money.currencies)
      if (c != 'CNY' && !_primaryRates.contains(c)) c,
  ];

  late final Map<String, TextEditingController> rates;
  late final TextEditingController date;
  late String currency;
  late String _initialCurrency;
  late String _initialRatesSnapshot;
  late String _baseControllerRatesSignature;
  bool saving = false;
  bool showManual = false;
  bool showOthers = false;

  String _ratesSnapshot() => [
    date.text,
    for (final c in Money.currencies)
      if (c != 'CNY') '$c=${rates[c]!.text}',
  ].join('|');

  String _controllerRatesSignature(LedgerController c) => [
    (c.fx.rateDate ?? c.today).toString(),
    c.fxOrigin.storageValue,
    for (final code in Money.currencies)
      if (code != 'CNY') '$code=${c.fx.ratesToCny[code] ?? ''}',
  ].join('|');

  bool get _ratesDirty => _ratesSnapshot() != _initialRatesSnapshot;
  bool get _changed => currency != _initialCurrency || _ratesDirty;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    final fx = c.fx;
    final existing = fx.ratesToCny;
    rates = {
      for (final code in Money.currencies)
        if (code != 'CNY')
          code: TextEditingController(text: existing[code] ?? ''),
    };
    showManual = c.fxOrigin != FxRateOrigin.publicAuto;
    showOthers = _otherRates.any((code) => (existing[code] ?? '').isNotEmpty);
    date = TextEditingController(
      text: (fx.rateDate ?? c.today).toString(),
    );
    currency = fx.displayCurrency;
    _initialCurrency = currency;
    _initialRatesSnapshot = _ratesSnapshot();
    _baseControllerRatesSignature = _controllerRatesSignature(c);
    c.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant FxPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    for (final c in rates.values) {
      c.dispose();
    }
    date.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted || saving) return;
    final c = widget.controller;
    final sig = _controllerRatesSignature(c);
    final currencyDirty = currency != _initialCurrency;
    final nextCurrency = c.fx.displayCurrency;
    var needsRebuild = false;
    if (!currencyDirty && nextCurrency != currency) {
      currency = nextCurrency;
      _initialCurrency = nextCurrency;
      needsRebuild = true;
    }
    // Keep a clean form aligned with background auto-updates or reloads. When
    // the user already has unsaved manual edits, preserve the draft AND leave
    // _baseControllerRatesSignature at the draft's origin snapshot so save()
    // detects the conflict instead of silently overwriting newer rates.
    if (sig != _baseControllerRatesSignature && !_ratesDirty) {
      _baseControllerRatesSignature = sig;
      _syncFieldsFromController();
      needsRebuild = true;
    }
    if (needsRebuild) setState(() {});
  }

  void _syncFieldsFromController() {
    final fx = widget.controller.fx;
    final existing = fx.ratesToCny;
    for (final entry in rates.entries) {
      entry.value.text = existing[entry.key] ?? '';
    }
    date.text = (fx.rateDate ?? widget.controller.today).toString();
    showManual = widget.controller.fxOrigin != FxRateOrigin.publicAuto;
    showOthers = _otherRates.any((code) => (existing[code] ?? '').isNotEmpty);
    _initialRatesSnapshot = _ratesSnapshot();
  }

  String _displayModeLabel(
    AppLocalizations l10n,
    CurrencyDisplayMode mode,
  ) => switch (mode) {
    CurrencyDisplayMode.convertedWithOriginal =>
      l10n.v2FxModeConvertedWithOriginal,
    CurrencyDisplayMode.convertedOnly => l10n.v2FxModeConvertedOnly,
    CurrencyDisplayMode.originalOnly => l10n.v2FxModeOriginalOnly,
  };

  Future<void> _pickDisplayCurrency() async {
    final picked = await showAppPicker<String>(
      context,
      title: context.l10n.financeDisplayCurrency,
      selected: currency,
      options: [
        for (final code in Money.currencies)
          AppPickerOption(
            key: ValueKey('fx-currency-$code'),
            value: code,
            title: '$code · ${currencySymbol(code)}',
          ),
      ],
    );
    if (picked != null && !saving && mounted) {
      setState(() => currency = picked);
    }
  }

  Future<void> _pickDisplayMode() async {
    final c = widget.controller;
    final l10n = context.l10n;
    final picked = await showAppPicker<CurrencyDisplayMode>(
      context,
      title: l10n.v2FxDisplayModeTitle,
      selected: c.currencyDisplayMode,
      options: [
        for (final mode in CurrencyDisplayMode.values)
          AppPickerOption(
            key: ValueKey('fx-mode-${mode.storageValue}'),
            value: mode,
            title: _displayModeLabel(l10n, mode),
          ),
      ],
    );
    if (picked == null || picked == c.currencyDisplayMode || !mounted) return;
    try {
      await c.setCurrencyDisplayMode(picked);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _toggleAutoUpdate(bool enabled) async {
    try {
      await widget.controller.setFxAutoUpdate(enabled);
    } catch (error) {
      if (mounted) showFailure(context, error);
    }
  }

  Future<void> _refreshPublicRates() async {
    final c = widget.controller;
    if (saving || c.fxSyncState == FxSyncState.syncing) return;
    if (_ratesDirty) {
      final l10n = context.l10n;
      final confirmed = await showAppActionMenu<bool>(
        context,
        title: l10n.v2FxRefreshNow,
        message: l10n.v2FxDiscardDraftConfirm,
        cancelLabel: l10n.financeCancel,
        actions: [
          AppMenuAction(
            key: const ValueKey('fx-refresh-confirm'),
            label: l10n.v2FxRefreshNow,
            value: true,
            destructive: true,
          ),
        ],
      );
      if (confirmed != true || !mounted) return;
    }
    final ok = await c.refreshFxRates(manual: true);
    if (!mounted) return;
    final l10n = context.l10n;
    if (ok) {
      setState(() {
        _baseControllerRatesSignature = _controllerRatesSignature(c);
        _syncFieldsFromController();
      });
      showAppToast(context, l10n.v2FxUpdated);
    } else if (c.fxFailureKind != FxSyncFailureKind.none) {
      showAppToast(context, fxFailureMessage(l10n, c.fxFailureKind));
    }
  }

  Future<void> save() async {
    if (saving || widget.controller.fxSyncState == FxSyncState.syncing) return;
    if (_ratesDirty && !showManual) {
      final parsedDate = LedgerDate.tryParse(date.text.trim());
      final invalidOther = _otherRates.any((code) {
        final text = rates[code]!.text.trim();
        return text.isNotEmpty && FxSettings.parseRate(text) == null;
      });
      final invalidPrimary = _primaryRates.any((code) {
        final text = rates[code]!.text.trim();
        return text.isNotEmpty && FxSettings.parseRate(text) == null;
      });
      if (parsedDate == null ||
          parsedDate.compareTo(widget.controller.today) > 0 ||
          invalidPrimary ||
          invalidOther) {
        setState(() {
          showManual = true;
          if (invalidOther) showOthers = true;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) validateForm();
        });
        return;
      }
    }
    if (showManual && !validateForm()) return;
    final ratesChanged = _ratesDirty;
    if (ratesChanged &&
        _controllerRatesSignature(widget.controller) !=
            _baseControllerRatesSignature) {
      final l10n = context.l10n;
      final confirmed = await showAppActionMenu<bool>(
        context,
        title: l10n.financeFxTitle,
        message: l10n.v2FxSaveConflictConfirm,
        cancelLabel: l10n.financeCancel,
        actions: [
          AppMenuAction(
            key: const ValueKey('fx-save-conflict-confirm'),
            label: l10n.save,
            value: true,
            destructive: true,
          ),
        ],
      );
      if (confirmed != true ||
          !mounted ||
          saving ||
          widget.controller.fxSyncState == FxSyncState.syncing) {
        return;
      }
    }
    final map = <String, String>{};
    if (ratesChanged) {
      for (final entry in rates.entries) {
        final text = entry.value.text.trim();
        if (text.isNotEmpty) map[entry.key] = text;
      }
    } else {
      map.addAll(widget.controller.fx.ratesToCny);
    }
    final fx = FxSettings(
      displayCurrency: currency,
      ratesToCny: map,
      rateDate: ratesChanged
          ? LedgerDate.tryParse(date.text.trim())
          : widget.controller.fx.rateDate,
    );
    setState(() => saving = true);
    try {
      await widget.controller.saveFx(fx, markManual: ratesChanged);
    } catch (error) {
      if (mounted) {
        setState(() => saving = false);
        showFailure(context, error);
      }
      return;
    }
    if (mounted) completeFinanceRoute(context);
  }

  Widget _rateRow(String code, String label, {required bool syncing}) =>
      FinanceFieldRow(
    key: ValueKey('fx-${code.toLowerCase()}'),
    controller: rates[code]!,
    label: label,
    hint: context.l10n.financeUnknownRateHint,
    enabled: !saving && !syncing,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    check: (value) {
      final text = value.trim();
      if (text.isEmpty) return null;
      if (FxSettings.parseRate(text) == null) {
        return context.l10n.financeRateError;
      }
      return null;
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final l10n = context.l10n;
      final p = context.palette;
      final syncing = c.fxSyncState == FxSyncState.syncing;
      final canSave = !saving && !syncing && c.canMutate;
      final hasRates = c.fx.ratesToCny.isNotEmpty;
      final statusText = hasRates
          ? l10n.v2FxStatusLine(
              fxOriginLabel(l10n, c.fxOrigin),
              c.fx.rateDate?.toString() ?? l10n.financeNotSet,
            )
          : l10n.v2FxNotConfiguredShort;
      final modeLabel = _displayModeLabel(l10n, c.currencyDisplayMode);

      return FinanceDraftFrame(
        saving: saving || syncing,
        changed: () => _changed,
        child: FinanceModalFrame(
          child: Form(
            key: formKey,
            child: AppScaffold.modal(
              title: l10n.financeFxTitle,
              cancelLabel: l10n.financeCancel,
              actionLabel: l10n.save,
              actionBusy: saving,
              onAction: canSave ? save : null,
              children: [
                if (c.refreshFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: RefreshFailureNotice(controller: c),
                  ),
                AppSection(
                  headerAction: AppHelpButton(
                    title: l10n.financeFxTitle,
                    items: [l10n.financeFxScope, l10n.financeFxBasis],
                  ),
                  children: [
                    AppFormRow.pick(
                      key: const ValueKey('fx-currency'),
                      label: l10n.financeDisplayCurrency,
                      value: '$currency (${currencySymbol(currency)})',
                      onTap: saving || syncing ? null : _pickDisplayCurrency,
                    ),
                    AppFormRow.pick(
                      key: const ValueKey('fx-display-mode'),
                      label: l10n.v2FxDisplayModeTitle,
                      value: modeLabel,
                      onTap: saving || syncing ? null : _pickDisplayMode,
                    ),
                  ],
                ),
                AppSection(
                  key: const ValueKey('fx-sync-section'),
                  header: l10n.r20FxRatesSection,
                  children: [
                    AppRow.custom(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  statusText,
                                  key: const ValueKey('fx-sync-status'),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: hasRates ? p.text : p.text2,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                                AppButton(
                                  key: const ValueKey('fx-refresh-now'),
                                  kind: AppButtonKind.tonal,
                                  compact: true,
                                  busy: syncing,
                                  icon: Icons.refresh_rounded,
                                  label: syncing
                                      ? l10n.v2FxRefreshing
                                      : l10n.v2FxRefreshNow,
                                  onPressed:
                                      c.canRefreshFx && !saving && !syncing
                                      ? _refreshPublicRates
                                      : null,
                                ),
                              ],
                            ),
                            if (c.fxSyncState == FxSyncState.failed) ...[
                              const SizedBox(height: 6),
                              Text(
                                fxFailureMessage(l10n, c.fxFailureKind),
                                key: const ValueKey('fx-sync-error'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.amber,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    AppSwitchRow(
                      key: const ValueKey('fx-auto-update'),
                      title: l10n.v2FxAutoUpdate,
                      value: c.fxAutoUpdate,
                      onChanged: !saving && !syncing ? _toggleAutoUpdate : null,
                    ),
                  ],
                ),
                if (hasRates && !showManual)
                  AppSection(
                    key: const ValueKey('fx-rates-preview'),
                    header: l10n.v2FxRatesPreview,
                    children: [
                      for (final code in Money.currencies)
                        if (code != 'CNY' &&
                            (c.fx.ratesToCny[code] ?? '').isNotEmpty)
                          AppKeyValueRow(
                            label: '1 $code',
                            value: '¥${c.fx.ratesToCny[code]}',
                            mono: true,
                          ),
                    ],
                  ),
                AppSection(
                  children: [
                    AppRow(
                      key: const ValueKey('fx-manual-toggle'),
                      title: l10n.v2FxManualOverride,
                      trailing: AppDisclosureIcon(expanded: showManual),
                      onTap: () => setState(() => showManual = !showManual),
                    ),
                    if (showManual) ...[
                      _rateRow('USD', l10n.financeUsdRate, syncing: syncing),
                      _rateRow('EUR', l10n.financeEurRate, syncing: syncing),
                      FinanceDateRow.picker(
                        context: context,
                        key: const ValueKey('fx-date'),
                        controller: date,
                        label: l10n.financeRateDate,
                        today: c.today,
                        enabled: !saving && !syncing,
                        check: (v) {
                          final value = LedgerDate.tryParse(v.trim());
                          return value == null ||
                                  value.compareTo(c.today) > 0
                              ? l10n.financePastDateError
                              : null;
                        },
                      ),
                      AppRow(
                        key: const ValueKey('fx-other-toggle'),
                        title: l10n.v2FxOtherCurrencies,
                        trailing: AppDisclosureIcon(expanded: showOthers),
                        onTap: () => setState(() => showOthers = !showOthers),
                      ),
                      if (showOthers)
                        for (final code in _otherRates)
                          _rateRow(
                            code,
                            l10n.v2FxCurrencyRate(code),
                            syncing: syncing,
                          ),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      );
    },
  );
}
