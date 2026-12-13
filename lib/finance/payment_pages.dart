import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../l10n/locale_preference.dart';
import '../l10n/localized_message.dart';
import '../core/form_feedback.dart';
import '../core/app_theme.dart' show showFailure;
import '../core/ui/ui.dart';
import '../core/value_types.dart';
import '../data/ledger_store.dart';
import '../servers/ledger_controller.dart';
import '../servers/refresh_failure_notice.dart';
import '../servers/server_picker.dart';
import '../servers/server_record.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_widgets.dart';
import 'payment_detail_page.dart';

class PaymentForm extends StatefulWidget {
  const PaymentForm({
    super.key,
    required this.controller,
    this.server,
    this._groupId,
  });
  final LedgerController controller;

  // Server detail also opens this form, without a list filter. Pin that
  // route to the selected server's group, including '' for ungrouped.
  final String? _groupId;
  String? get groupId =>
      _groupId ?? (server == null ? null : server!.groupId ?? '');

  /// null records an independent account bill, never copied to instances.
  final ServerRecord? server;
  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm>
    with LocaleRevalidatingForm<PaymentForm> {
  final requestId = newLocalId();
  late final Map<String, TextEditingController> fields;
  late String currency;
  int count = 1;
  bool confirmed = false, saving = false;
  bool amountEdited = false;
  late final String initialCurrency;
  late final Map<String, String> initialFields;
  bool get account => widget.server == null;

  bool get inScope {
    final group = widget.groupId;
    if (group == null) return true;
    final server = widget.server;
    if (server == null || (server.groupId ?? '') != group) return false;
    final current = widget.controller.byId(server.id);
    return current != null &&
        !current.archived &&
        (current.groupId ?? '') == group &&
        (saving ||
            (current.revision == server.revision &&
                current.dueDate == server.dueDate));
  }

  @override
  void initState() {
    super.initState();
    final s = widget.server;
    currency = s?.currency ?? widget.controller.fx.displayCurrency;
    initialCurrency = currency;
    fields = {
      'amount': TextEditingController(text: s?.money?.decimal),
      'date': TextEditingController(text: widget.controller.today.toString()),
      'until': TextEditingController(
        text: s == null || !canRenew(s) ? '' : renewalDate(s, 1).toString(),
      ),
      'from': TextEditingController(),
      'account': TextEditingController(),
      'note': TextEditingController(),
    };
    initialFields = fields.map((key, field) => MapEntry(key, field.text));
    for (final entry in fields.entries) {
      final controller = entry.value;
      var previous = controller.text;
      controller.addListener(() {
        if (previous == controller.text) return;
        previous = controller.text;
        if (entry.key == 'amount') amountEdited = true;
        setState(() => confirmed = false);
      });
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget field(String id, String label, {String? hint, int lines = 1}) =>
      FinanceFieldRow(
        key: ValueKey('pay-$id'),
        controller: fields[id]!,
        label: label,
        hint: hint,
        enabled: !saving,
        stacked: id == 'note' && account,
        maxLines: lines,
        maxLength: id == 'note'
            ? 1000
            : id == 'account'
            ? 80
            : null,
        keyboardType: id == 'amount'
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        check: (raw) {
          final value = raw.trim();
          if (id == 'note') return null;
          if (id == 'account') {
            return value.isEmpty ? context.l10n.financeAccountNameError : null;
          }
          if (id == 'amount') {
            return Money.parseMinor(value) == null
                ? context.l10n.financePaidAmountError
                : null;
          }
          return null;
        },
      );

  Future<void> chooseCurrency() async {
    final picked = await showAppPicker<String>(
      context,
      title: context.l10n.financePaidCurrency,
      selected: currency,
      options: [
        for (final code in Money.currencies)
          AppPickerOption(value: code, title: code),
      ],
    );
    if (!mounted || saving || picked == null || picked == currency) return;
    // The suggested price is denominated in the server's original currency.
    if (!amountEdited) fields['amount']!.clear();
    setState(() {
      currency = picked;
      confirmed = false;
    });
  }

  Widget totalField(AppLocalizations l10n) => FormField<String>(
    key: const ValueKey('pay-amount'),
    validator: (_) => Money.parseMinor(fields['amount']!.text) == null
        ? l10n.financePaidAmountError
        : null,
    builder: (state) => AppFormRow(
      stacked: true,
      label: l10n.r22PayTotal,
      errorText: state.errorText,
      child: LayoutBuilder(
        builder: (context, box) {
          final stack =
              box.maxWidth < MediaQuery.textScalerOf(context).scale(30) * 8;
          final input = AppTextField(
            label: l10n.r22PayTotal,
            controller: fields['amount'],
            enabled: !saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textAlign: TextAlign.start,
            style: const TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w700,
              fontFeatures: kTabularFigures,
            ),
            onChanged: (text) {
              state.didChange(text);
              if (state.hasError) state.validate();
            },
          );
          return Flex(
            direction: stack ? Axis.vertical : Axis.horizontal,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: stack
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.center,
            children: [
              if (stack) input else Expanded(child: input),
              Semantics(
                label: l10n.financePaidCurrency,
                child: TextButton(
                  key: const ValueKey('pay-currency'),
                  onPressed: saving ? null : chooseCurrency,
                  style: TextButton.styleFrom(
                    foregroundColor: context.palette.primary,
                    minimumSize: const Size(44, 48),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [Text(currency), const AppChevron()],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Future<void> chooseCount() async {
    final server = widget.server!;
    final n = await showAppPicker<int>(
      context,
      title: context.l10n.financeRenewalCount,
      selected: count,
      options: [
        for (final n in [1, 2, 3].where((n) => canRenew(server, cycles: n)))
          AppPickerOption(
            key: ValueKey('pay-count-$n'),
            value: n,
            title: context.l10n.financeCycleCountOption(n, server.cycleMonths),
          ),
      ],
    );
    if (n == null || n == count || !mounted || saving) return;
    // A list price is a one-cycle suggestion, never a multi-cycle payment.
    if (!amountEdited && n > 1) fields['amount']!.clear();
    setState(() {
      count = n;
      fields['until']!.text = renewalDate(server, count).toString();
      confirmed = false;
    });
  }

  Future<void> save() async {
    if (saving ||
        !widget.controller.canMutate ||
        !inScope ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    validationAttempted = true;
    final invalid = formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      revealFirstInvalidField(invalid);
      return;
    }
    final from = LedgerDate.tryParse(fields['from']!.text.trim());
    final until = LedgerDate.tryParse(fields['until']!.text.trim());
    if (account &&
        ((from == null) != (until == null) ||
            (from != null && from.compareTo(until!) >= 0))) {
      showFailure(
        context,
        LocalizedArgumentError((l10n) => l10n.financeBillPeriodError),
      );
      return;
    }
    setState(() => saving = true);
    final controller = widget.controller;
    final groupId = widget.groupId;
    final PaymentRecord payment;
    try {
      final amount = Money(currency, Money.parseMinor(fields['amount']!.text)!);
      final paidDate = LedgerDate.tryParse(fields['date']!.text.trim())!;
      payment = await controller.mutate(
        () => account
            ? controller.store.recordAccountPayment(
                id: requestId,
                accountLabel: fields['account']!.text.trim(),
                amount: amount,
                paidDate: paidDate,
                from: from,
                until: until,
                note: fields['note']!.text.trim(),
              )
            : controller.store.recordPayment(
                id: requestId,
                server: widget.server!,
                expectedGroupId: groupId,
                amount: amount,
                paidDate: paidDate,
                cycleCount: count,
                until: until!,
                confirmed: confirmed,
                note: fields['note']!.text.trim(),
              ),
      );
    } catch (error) {
      if (mounted) {
        setState(() => saving = false);
        if (ModalRoute.isCurrentOf(context) == true) {
          showFailure(context, error);
        }
      }
      return;
    }
    // The write committed. A failed refresh must never enable another submit.
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    if (!route.isCurrent) {
      // A different route was pushed while reloading. Close only our sheet.
      navigator.removeRoute(route, true);
      return;
    }
    final l10n = context.l10n;
    final failed = controller.refreshFailed;
    final available = !failed && inScope;
    showAppToast(
      context,
      failed
          ? l10n.financePaymentSavedRefresh
          : !available
          ? l10n.financePaymentSaved
          : payment.isAccount
          ? '${payment.targetName} · ${l10n.financeAccountPaymentSaved}'
          : l10n.r25PaySaved(payment.targetName, payment.until.toString()),
      actionLabel: available ? l10n.r25PayView : null,
      onAction: () {
        if (!navigator.mounted) return;
        navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => PaymentDetailPage(
              controller: controller,
              id: payment.id,
              groupId: groupId,
            ),
          ),
        );
      },
    );
    navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final server = widget.server;
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final l10n = context.l10n;
        if (!inScope || (server != null && !canRenew(server))) {
          return FinanceModalFrame(
            child: AppScaffold.modal(
              title: l10n.financeRecordPayment,
              actionLabel: l10n.gotIt,
              onAction: () => Navigator.maybePop(context),
              children: [
                FinanceNote(
                  !inScope
                      ? l10n.financePaymentUnavailable
                      : l10n.financeNoRenewalDate,
                ),
              ],
            ),
          );
        }
        final canSave = !saving && widget.controller.canMutate;
        final minor = Money.parseMinor(fields['amount']!.text);
        final total = minor == null
            ? '${l10n.financeUnknown} $currency'
            : '${Money(currency, minor).formatted} $currency';
        final price = server?.money;
        final paid = fields['date']!.text.trim();
        Widget dateRow(String id, String label) => FinanceDateRow.picker(
          context: context,
          key: ValueKey('pay-$id'),
          label: label,
          controller: fields[id]!,
          today: widget.controller.today,
          enabled: !saving,
          optional: id != 'date',
          check: (value) {
            if (id != 'date' && value.isEmpty) return null;
            final date = LedgerDate.tryParse(value);
            if (date == null) return l10n.financeDateError;
            if (id == 'date' && date.compareTo(widget.controller.today) > 0) {
              return l10n.financePaymentFutureError;
            }
            return null;
          },
        );
        return FinanceDraftFrame(
          saving: saving,
          changed: () =>
              confirmed ||
              count != 1 ||
              currency != initialCurrency ||
              fields.entries.any((e) => e.value.text != initialFields[e.key]),
          child: FinanceModalFrame(
            child: Form(
              key: formKey,
              child: AppScaffold(
                largeTitle: false,
                title: account
                    ? l10n.financeRecordAccountBill
                    : l10n.financeRecordPayment,
                leading: AppNavButton.text(
                  l10n.financeCancel,
                  bare: true,
                  onPressed: saving ? null : () => Navigator.maybePop(context),
                ),
                // Keep every validator mounted even when the keyboard or large
                // text pushes the first fields outside the scroll viewport.
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (widget.controller.refreshFailed)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: RefreshFailureNotice(
                            controller: widget.controller,
                          ),
                        ),
                      if (server != null) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                          child: Text(
                            server.name,
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              color: context.palette.text,
                            ),
                          ),
                        ),
                        FinanceNote(
                          '${widget.controller.groupName(server.groupId, l10n: l10n)} · ${server.billingLabelFor(l10n)}',
                        ),
                        AppSection(
                          footer:
                              count > 1 &&
                                  price != null &&
                                  price.currency == currency
                              ? l10n.r22PayReference(
                                  '${Money(currency, price.minor * count).formatted} $currency',
                                )
                              : null,
                          children: [
                            AppFormRow.pick(
                              key: const ValueKey('pay-count'),
                              label: l10n.financeRenewalCount,
                              value: l10n.financeCycleCountOption(
                                count,
                                server.cycleMonths,
                              ),
                              onTap: saving ? null : chooseCount,
                            ),
                            _DueChange(
                              key: const ValueKey('pay-until'),
                              previous: server.dueDate.toString(),
                              next: fields['until']!.text,
                            ),
                          ],
                        ),
                      ] else
                        FinanceNote(
                          l10n.financeAccountBillNote,
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                        ),
                      AppSection(
                        footer: account ? null : l10n.financePaymentRenewalNote,
                        children: [
                          if (account) ...[
                            field(
                              'account',
                              l10n.financeAccountName,
                              hint: l10n.financeAccountNameHint,
                            ),
                            field('amount', l10n.financePaidAmount),
                            AppFormRow(
                              label: l10n.financePaidCurrency,
                              child: AppSegmented<String>(
                                key: const ValueKey('pay-currency'),
                                compact: true,
                                options: {
                                  for (final c in Money.currencies) c: c,
                                },
                                value: currency,
                                onChanged: (c) {
                                  if (saving || currency == c) return;
                                  setState(() {
                                    currency = c;
                                    confirmed = false;
                                  });
                                },
                              ),
                            ),
                          ] else
                            totalField(l10n),
                          dateRow('date', l10n.financePaidDate),
                          if (!account) field('note', l10n.financeOptionalNote),
                        ],
                      ),
                      if (account) ...[
                        AppSection(
                          children: [
                            dateRow('from', l10n.financeBillStart),
                            dateRow('until', l10n.financeBillEnd),
                          ],
                        ),
                        AppSection(
                          children: [
                            field('note', l10n.financeOptionalNote, lines: 3),
                          ],
                        ),
                      ],
                      FormField<bool>(
                        validator: (_) =>
                            confirmed ? null : l10n.financePaymentConfirmError,
                        builder: (state) => AppSection(
                          footerWidget: state.hasError
                              ? Text(
                                  state.errorText!,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    height: 1.4,
                                    color: context.palette.red,
                                  ),
                                )
                              : null,
                          children: [
                            MergeSemantics(
                              child: Semantics(
                                key: const ValueKey('pay-confirm'),
                                checked: confirmed,
                                enabled: !saving,
                                child: AppRow(
                                  enabled: !saving,
                                  leading: Icon(
                                    confirmed
                                        ? Icons.check_box_rounded
                                        : Icons.check_box_outline_blank_rounded,
                                    color: confirmed
                                        ? context.palette.primary
                                        : context.palette.text2,
                                  ),
                                  title: account
                                      ? l10n.financeConfirmAccountPaid
                                      : l10n.financeConfirmServerPaid,
                                  subtitle: account
                                      ? null
                                      : l10n.r22PaySummary(
                                          total,
                                          count,
                                          fields['until']!.text,
                                          paid,
                                        ),
                                  onTap: saving
                                      ? null
                                      : () => setState(() {
                                          confirmed = !confirmed;
                                          if (state.hasError) state.validate();
                                        }),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
                        child: AppButton(
                          key: const ValueKey('save-payment'),
                          label: saving
                              ? l10n.financeSaving
                              : l10n.financeSavePayment,
                          expand: true,
                          onPressed: canSave ? save : null,
                        ),
                      ),
                      FinanceNote(l10n.financeNotReceipt),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DueChange extends StatelessWidget {
  const _DueChange({super.key, required this.previous, required this.next});

  final String previous, next;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = context.palette;
    final style = TextStyle(
      fontSize: 14,
      height: 1.35,
      fontFeatures: kTabularFigures,
      color: p.text2,
    );
    final oldDate = Text(previous, style: style);
    final newDate = Text(
      next,
      style: style.copyWith(color: p.text, fontWeight: FontWeight.w600),
    );
    Widget line(String label, Widget value) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(label, style: style.copyWith(color: p.text)),
        value,
      ],
    );
    return AppRow.custom(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = MediaQuery.textScalerOf(context).scale(14);
            if (box.maxWidth < 308 || size > 16 || box.maxWidth < size * 22) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line(l10n.r25PayOldDue, oldDate),
                  const SizedBox(height: 6),
                  line(l10n.financeNewDue, newDate),
                ],
              );
            }
            return Semantics(
              label:
                  '${l10n.r25PayOldDue} $previous, ${l10n.financeNewDue} $next',
              excludeSemantics: true,
              child: line(
                l10n.r25PayDue,
                Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    oldDate,
                    Icon(Icons.arrow_forward, size: 16, color: p.text),
                    newDate,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Look-back window of the payment list, counted in days including today
/// (a "month" is the same 30-day window as the Costs entry).
enum PaymentPeriod {
  week(7),
  month(30),
  quarter(90),
  halfYear(180),
  year(365),
  all(null);

  const PaymentPeriod(this.days);
  final int? days;

  String label(AppLocalizations l10n) => switch (this) {
    week => l10n.r3FinancePeriodWeek,
    month => l10n.r3FinancePeriodMonth,
    quarter => l10n.r3FinancePeriodQuarter,
    halfYear => l10n.r3FinancePeriodHalfYear,
    year => l10n.r3FinancePeriodYear,
    all => l10n.r3FinancePeriodAll,
  };
}

class PaymentListPage extends StatefulWidget {
  /// [period] is the window the user came from (the Costs entry passes
  /// [PaymentPeriod.month]); the default shows everything.
  const PaymentListPage({
    super.key,
    required this.controller,
    this.serverId,
    this.groupId,
    this.period,
  });
  final LedgerController controller;
  final String? serverId, groupId;
  final PaymentPeriod? period;
  @override
  State<PaymentListPage> createState() => _PaymentListPageState();
}

class _PaymentListPageState extends State<PaymentListPage> {
  late PaymentPeriod period = widget.period ?? PaymentPeriod.all;
  bool showVoided = false;
  late String? serverId = widget.serverId;

  (Object, Object, Object, LedgerDate, String?, String?, int?, bool)?
  _projectionKey;
  late ({
    List<PaymentRecord> rows,
    int validCount,
    Set<String> archivedIds,
    FinanceTotal total,
  })
  _projection;

  bool _inScope(ServerRecord s) =>
      widget.groupId == null || (s.groupId ?? '') == widget.groupId;

  ServerRecord? _target(String? id) {
    final s = id == null ? null : widget.controller.byId(id);
    return s != null && _inScope(s) ? s : null;
  }

  void _project(LedgerController c) {
    final today = c.today;
    final key = (
      c.payments,
      c.records,
      c.fx,
      today,
      serverId,
      widget.groupId,
      period.days,
      showVoided,
    );
    if (key == _projectionKey) return;
    final rows = c.payments.where((p) {
      if (!showVoided && p.voided) return false;
      if (serverId != null && p.serverId != serverId) return false;
      if (widget.groupId != null && _target(p.serverId) == null) return false;
      final days = period.days;
      if (days == null) return true;
      final age = p.paidDate.daysUntil(today);
      return age >= 0 && age < days;
    }).toList()..sort((a, b) => b.paidDate.compareTo(a.paidDate));
    final counted = rows.where((p) => !p.voided).toList();
    _projection = (
      rows: rows,
      validCount: counted.length,
      archivedIds: {
        for (final s in c.records)
          if (s.archived) s.id,
      },
      total: aggregateAmounts(
        counted.map((p) => FinanceAmount.money(p.amount)),
        c.fx,
      ),
    );
    _projectionKey = key;
  }

  Future<void> chooseTarget() async {
    final c = widget.controller;
    final l10n = context.l10n;
    final picked = await showServerPicker(
      context,
      title: l10n.financePaymentTarget,
      selected: serverId ?? '',
      servers: c.records.where(_inScope).toList(),
      first: AppPickerOption(
        key: const ValueKey('payment-target-all'),
        value: '',
        title: l10n.financeAllPayments,
      ),
      serverTitle: (s) =>
          l10n.financeArchivedName(s.name, s.archived ? 'yes' : 'no'),
      serverSubtitle: (s) => c.groupName(s.groupId, l10n: l10n),
      serverKey: (s) => ValueKey('payment-target-${s.id}'),
    );
    if (picked != null && mounted) {
      setState(() => serverId = _target(picked)?.id);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) {
      final c = widget.controller;
      final l10n = context.l10n;
      final p = context.palette;
      final target = _target(serverId);
      // A refresh can move the selected machine out of this list's group.
      serverId = target?.id;
      _project(c);
      final rows = _projection.rows;
      final archivedIds = _projection.archivedIds;
      final total = _projection.total;
      final secondary = TextStyle(fontSize: 13, height: 1.4, color: p.text2);
      return AppScaffold(
        largeTitle: false,
        title: l10n.financePayments,
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (c.refreshFailed)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: RefreshFailureNotice(controller: c),
                  ),
                AppSection(
                  topSpacing: 4,
                  header: l10n.financePaymentTarget,
                  headerAction: Semantics(
                    label: l10n.financePaidDate,
                    child: AppChoiceMenu<PaymentPeriod>(
                      key: const ValueKey('payment-period'),
                      label: period.label(l10n),
                      value: period,
                      options: {
                        for (final option in PaymentPeriod.values)
                          option: option.label(l10n),
                      },
                      itemKey: (option) =>
                          ValueKey('payment-period-${option.name}'),
                      onChanged: (value) => setState(() => period = value),
                    ),
                  ),
                  footer: [
                    if (period.days != null)
                      l10n.financePaymentPeriodRange(
                        c.today.addDays(1 - period.days!).toString(),
                        c.today.toString(),
                      ),
                    if (rows.isNotEmpty)
                      l10n.financeValidPaymentsNote(_projection.validCount),
                    if (widget.groupId != null)
                      l10n.financePaymentGroupNote(
                        c.groupName(widget.groupId, l10n: l10n),
                      ),
                  ].join('\n'),
                  children: [
                    AppRow(
                      key: const ValueKey('payment-target'),
                      title: target == null
                          ? l10n.financeAllPayments
                          : l10n.financeArchivedName(
                              target.name,
                              target.archived ? 'yes' : 'no',
                            ),
                      chevron: true,
                      onTap: chooseTarget,
                    ),
                    Semantics(
                      toggled: showVoided,
                      child: AppSwitchRow(
                        key: const ValueKey('payment-voided'),
                        title: l10n.financeShowVoided,
                        value: showVoided,
                        onChanged: (value) =>
                            setState(() => showVoided = value),
                      ),
                    ),
                    if (_projection.validCount > 0)
                      AppRow.custom(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l10n.financeRecordedPaidTotal,
                                style: secondary,
                              ),
                              FinanceTotalView(
                                total: total,
                                fx: c.fx,
                                compact: true,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                if (target != null)
                  OrphanTermBanner(
                    key: ValueKey((target.id, widget.groupId)),
                    controller: c,
                    server: target,
                  ),
              ],
            ),
          ),
          AppLazySections(
            sections: [
              AppListSection(
                topSpacing: 16,
                count: rows.isEmpty ? 1 : rows.length,
                itemKey: (i) => rows.isEmpty
                    ? const ValueKey('payment-empty')
                    : ValueKey('payment-row-${rows[i].id}'),
                itemBuilder: (context, i) {
                  if (rows.isEmpty) {
                    return AppRow.custom(
                      child: AppEmptyState(
                        compact: true,
                        icon: Icons.receipt_long_outlined,
                        message: l10n.financeNoPaymentsInRange,
                      ),
                    );
                  }
                  final pay = rows[i];
                  return AppRow.custom(
                    key: ValueKey('payment-${pay.id}'),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => PaymentDetailPage(
                          controller: c,
                          id: pay.id,
                          groupId: widget.groupId,
                        ),
                      ),
                    ),
                    chevron: true,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 12,
                            runSpacing: 3,
                            children: [
                              Text(
                                pay.targetName,
                                style: TextStyle(fontSize: 16, color: p.text),
                              ),
                              Text(
                                '${pay.amount.formatted} ${pay.amount.currency}',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: pay.voided ? p.text2 : p.text,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          if (pay.voided)
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: StatusPill(
                                l10n.uiFinanceVoidedPill,
                                tone: AppTone.red,
                              ),
                            ),
                          Text(
                            l10n.financePaymentSummary(
                              pay.paidDate.toString(),
                              pay.serverId == null ? 'yes' : 'no',
                              pay.until?.toString() ?? l10n.financeUnknown,
                            ),
                            style: secondary,
                          ),
                          if (archivedIds.contains(pay.serverId)) ...[
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: StatusPill(
                                  l10n.uiFinanceArchivedPill,
                                  tone: AppTone.neutral,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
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

/// Amber notice for a server whose latest service periods belong to a deleted
/// payment (the old "delete record, keep periods" choice, or data from before
/// rollbacks followed the term). Tapping offers to roll the due date back to the
/// start of that span; repeatable when several deleted payments are stacked.
class OrphanTermBanner extends StatelessWidget {
  const OrphanTermBanner({
    super.key,
    required this.controller,
    required this.server,
  });
  final LedgerController controller;
  final ServerRecord server;

  Future<void> _repair(BuildContext context, TermTail tail) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final from = tail.start.toString(), until = tail.end.toString();
    final group = controller.groupName(server.groupId, l10n: l10n);
    if (!await showAppConfirm(
      context,
      title: l10n.r4PayOrphanTitle,
      message:
          '${l10n.r22PayTarget(server.name, group)}\n${l10n.r4PayOrphanMsg(from, until)}',
      action: l10n.r4PayOrphanAction,
    )) {
      return;
    }
    if (!context.mounted) return;
    try {
      final current = controller.byId(server.id);
      final latest = current == null ? null : controller.orphanTermFor(current);
      if (current == null ||
          current.revision != server.revision ||
          current.name != server.name ||
          current.groupId != server.groupId ||
          controller.groupName(current.groupId, l10n: l10n) != group ||
          latest == null ||
          latest.paymentId != tail.paymentId ||
          latest.start != tail.start ||
          latest.end != tail.end) {
        throw const LedgerConflict();
      }
      final restored = await controller.rollbackOrphanTerm(server);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.r4PayOrphanDone(restored.toString()))),
      );
    } catch (error) {
      if (context.mounted) showFailure(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tail = controller.orphanTermFor(server);
    if (tail == null || controller.refreshFailed) {
      return const SizedBox.shrink();
    }
    return AppBanner(
      key: const ValueKey('orphan-term-banner'),
      tone: AppTone.amber,
      icon: Icons.history_rounded,
      text: context.l10n.r4PayOrphanBanner(
        tail.start.toString(),
        tail.end.toString(),
      ),
      onTap: () => _repair(context, tail),
    );
  }
}
