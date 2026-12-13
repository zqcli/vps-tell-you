import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/value_types.dart';
import '../l10n/generated/app_localizations.dart';
import '../servers/ledger_controller.dart';
import '../servers/server_record.dart';
import 'finance_math.dart';
import 'finance_models.dart';
import 'finance_snapshot.dart';

/// Only civil dates, counts and prices enter the local WidgetKit cache. Never
/// serialize ServerRecord, addresses, names, record identifiers or notes.
String renewalWidgetSnapshot(LedgerController c, String language) {
  final today = c.today;
  final days = <Map<String, Object?>>[];
  final active = c.active;
  if (!c.refreshFailed && active.isNotEmpty) {
    final l10n = lookupAppLocalizations(Locale(language));
    final unknown = FinanceScope.of(c, null).renewalEligibilityUnknown;
    final dueDates = [
      for (final s in active)
        if (s.billing == BillingKind.prepaid && s.dueDate != null)
          today.daysUntil(s.dueDate!),
    ];
    // Generate and sort just once. A projected occurrence ceases to be a
    // forecast once its original, unrecorded renewal has become overdue.
    final events = renewalEvents(active, today, today.addDays(36));
    for (var offset = 0; offset < 7; offset++) {
      final date = today.addDays(offset);
      final end = date.addDays(30);
      final window = events
          .takeWhile((e) => e.date.compareTo(end) < 0)
          .where((e) => e.server.dueDate!.compareTo(date) >= 0)
          .toList();
      final total = aggregateAmounts(window.map((e) => e.amount), c.fx);
      final converted = total.originals.keys.any((k) => k != total.currency);
      final prefix = converted ? '${l10n.r25CostApprox} ' : '';
      days.add({
        'date': '$date',
        'due': dueDates.where((d) => d >= offset && d < offset + 7).length,
        'review': dueDates.where((d) => d < offset).length,
        if (!unknown && total.complete) 'amount': '$prefix${total.formatted}',
        'items': [
          for (final e in window.take(3))
            {
              'date': '${e.date}',
              if (e.date != e.server.dueDate) 'projected': true,
              if (e.amount.known) 'amount': e.amount.formatted,
            },
        ],
      });
    }
  }
  return jsonEncode({'locale': language, 'days': days});
}

/// One bridge per loaded ledger. The native channel serializes file writes;
/// tab selections and reminder notifications don't require a new timeline.
class RenewalWidgetBridge with WidgetsBindingObserver {
  RenewalWidgetBridge(this.controller, this.onOpen) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'open') _open(call.arguments);
    });
    controller.addListener(_publish);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_takePending());
    _publish();
  }

  static const channel = MethodChannel('com.zqcli.vpstellyou/renewals');
  final LedgerController controller;
  final ValueChanged<String> onOpen;
  (List<ServerRecord>, FxSettings, LedgerDate, String, bool)? _inputs;
  String? _last;
  bool _disposed = false;

  void _open(Object? target) {
    if (!_disposed &&
        target is String &&
        (target == 'due' || target == 'costs')) {
      onOpen(target);
    }
  }

  Future<void> _takePending() async {
    try {
      _open(await channel.invokeMethod<String>('takePending'));
    } on PlatformException {
      // A widget must never block the ledger from opening.
    } on MissingPluginException {
      // The channel is absent in widget tests and non-Runner hosts.
    }
  }

  Future<void> _publish() async {
    final c = controller;
    if (_disposed || c.busy) return;
    final language = c.languagePreference
        .resolve(WidgetsBinding.instance.platformDispatcher.locales)
        .languageCode;
    final inputs = (c.records, c.fx, c.today, language, c.refreshFailed);
    if (_inputs == inputs) return;
    _inputs = inputs;
    final json = renewalWidgetSnapshot(c, language);
    if (json == _last) return;
    _last = json;
    try {
      if (await channel.invokeMethod<bool>('update', json) == true) return;
    } on PlatformException {
      // Shared cache unavailable; retry on resume or a ledger notification.
    } on MissingPluginException {
      return;
    }
    if (_last == json) {
      _last = null;
      _inputs = null;
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _publish();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _publish();
  }

  void dispose() {
    _disposed = true;
    controller.removeListener(_publish);
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
  }
}
