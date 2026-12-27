import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:vps_tell_you/core/app_theme.dart';
import 'package:vps_tell_you/core/ui/ui.dart';
import 'package:vps_tell_you/data/ledger_store.dart';
import 'package:vps_tell_you/l10n/generated/app_localizations.dart';
import 'package:vps_tell_you/security/host_trust_pages.dart';
import 'package:vps_tell_you/security/proxy_models.dart';
import 'package:vps_tell_you/security/security_controller.dart';
import 'package:vps_tell_you/security/security_models.dart';
import 'package:vps_tell_you/security/ssh_configuration_page.dart';
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

import 'security_store_test.dart' show FakeDeviceAuth, FakeSecretStore, hostKey;

enum _State { unconfigured, firstUse, trusted, archived }

void main() {
  final now = DateTime.utc(2026, 10, 6);
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('connection-layout-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    ledger = LedgerController(
      store,
      clock: () => now,
      security: SecurityController(
        store: store,
        secrets: FakeSecretStore(),
        authenticator: FakeDeviceAuth(),
      ),
    );
    await ledger.security.initialize();
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  for (final locale in ['en', 'zh']) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 1.3), (390.0, 1.0)]) {
      for (final state in _State.values) {
        testWidgets('$locale connection ${state.name} at $width / ${scale}x', (
          tester,
        ) async {
          await store.saveServer(
            ServerRecord(
              id: 'server',
              name: 'Test Server',
              host: '203.0.113.18',
              vendor: '',
              createdAt: now,
              updatedAt: now,
              archivedAt: state == _State.archived ? now : null,
            ),
            isNew: true,
          );
          await ledger.refresh();
          if (state == _State.firstUse || state == _State.trusted) {
            final proxyId = await ledger.security.saveProxy(
              name: 'Office',
              kind: ProxyKind.socks5,
              host: 'proxy.example.test',
              port: 1080,
            );
            expect(proxyId, isNotNull);
            expect(
              await ledger.security.saveSshConfiguration(
                SshConfiguration(
                  serverId: 'server',
                  host: '192.0.2.5',
                  port: 2222,
                  username: 'deploy',
                  proxyId: proxyId,
                ),
              ),
              isTrue,
            );
            if (state == _State.trusted) {
              expect(
                await ledger.security.verifyHost(
                  hostKey(host: '192.0.2.5', port: 2222),
                ),
                isTrue,
              );
            }
          }
          final fontPath =
              Platform.environment['VPS_I18N_FONT'] ??
              (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                  ? '/Library/Fonts/Arial Unicode.ttf'
                  : 'assets/fonts/DejaVuSansMono.ttf');
          await tester.runAsync(() async {
            final bytes = File(fontPath).readAsBytes();
            for (final family in [
              'Connection layout font',
              'CupertinoSystemText',
              'CupertinoSystemDisplay',
            ]) {
              final loader = FontLoader(family)
                ..addFont(bytes.then(ByteData.sublistView));
              await loader.load();
            }
            if (Platform.environment.containsKey('VPS_CONNECTION_CAPTURE')) {
              final icons = FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
              await icons.load();
            }
          });
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final theme = appTheme();
          final semantics = tester.ensureSemantics();
          try {
            await tester.pumpWidget(
              MaterialApp(
                locale: Locale(locale),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: theme.copyWith(
                  textTheme: theme.textTheme.apply(
                    fontFamily: 'Connection layout font',
                  ),
                ),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: RepaintBoundary(
                    key: const ValueKey('connection-capture'),
                    child: child!,
                  ),
                ),
                home: ServerDetail(controller: ledger, id: 'server'),
              ),
            );
            await tester.pumpAndSettle();
            final l10n = AppLocalizations.of(
              tester.element(find.byType(ServerDetail)),
            );
            final ssh = find.byKey(
              ValueKey(
                state == _State.unconfigured
                    ? 'server-ssh-settings'
                    : 'server-ssh-configure-mini',
              ),
            );
            final endpoint = find.byKey(const ValueKey('server-ssh-endpoint'));
            final host = find.byKey(const ValueKey('server-host-key'));

            Future<void> show(Finder target) async {
              await tester.scrollUntilVisible(
                target,
                250,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.pumpAndSettle();
            }

            Future<void> capture(String suffix) async {
              final out = Platform.environment['VPS_CONNECTION_CAPTURE'];
              if (out == null || width != 320 || scale != 2) return;
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('connection-capture')),
              );
              await tester.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                final file = File('$out/$locale-${state.name}-$suffix.png');
                await file.parent.create(recursive: true);
                await file.writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }

            void whole(Finder row, String text, {bool words = false}) {
              final finder = find.descendant(
                of: row,
                matching: find.text(text),
              );
              expect(finder, findsOneWidget);
              final paragraph = tester.renderObject<RenderParagraph>(finder);
              expect(paragraph.didExceedMaxLines, isFalse, reason: text);
              expect(
                paragraph.size.height + 0.1,
                greaterThanOrEqualTo(paragraph.textSize.height),
                reason: text,
              );
              final rect = tester.getRect(finder);
              final bounds = tester.getRect(row);
              expect(
                rect.left,
                greaterThanOrEqualTo(bounds.left),
                reason: text,
              );
              expect(rect.right, lessThanOrEqualTo(bounds.right), reason: text);
              expect(rect.top, greaterThanOrEqualTo(bounds.top), reason: text);
              expect(
                rect.bottom,
                lessThanOrEqualTo(bounds.bottom),
                reason: text,
              );
              if (words && locale == 'en') {
                for (final word in RegExp(r'\S+').allMatches(text)) {
                  final boxes = paragraph.getBoxesForSelection(
                    TextSelection(
                      baseOffset: word.start,
                      extentOffset: word.end,
                    ),
                  );
                  expect(
                    boxes,
                    hasLength(1),
                    reason: 'A word in "$text" must not split',
                  );
                }
              }
            }

            if (state == _State.archived) {
              expect(ssh, findsNothing);
              expect(
                find.text(l10n.uiDetailArchivedUnavailable),
                findsOneWidget,
              );
            } else {
              await show(ssh);
              final spoken = tester.getSemantics(ssh).getSemanticsData();
              expect(spoken.hasAction(ui.SemanticsAction.tap), isTrue);
              if (state == _State.unconfigured) {
                whole(ssh, l10n.r22DetailSetup, words: true);
                expect(spoken.label, contains(l10n.r22DetailSetup));
              } else {
                final target =
                    'deploy@192.0.2.5:2222 · ${l10n.r13ProxyVia('Office')}';
                whole(endpoint, target);
                whole(ssh, l10n.r22DetailConfigure, words: true);
                expect(spoken.label, contains(l10n.r22DetailConfigure));
                final quick = find.byKey(const ValueKey('server-quick-ssh'));
                expect(
                  tester.getBottomLeft(find.text('203.0.113.18')).dy,
                  lessThan(tester.getTopLeft(endpoint).dy),
                );
                expect(
                  tester.getBottomLeft(endpoint).dy,
                  lessThan(tester.getTopLeft(quick).dy),
                );
                expect(
                  tester.getBottomLeft(quick).dy,
                  lessThan(tester.getTopLeft(ssh).dy),
                );
                await tester.ensureVisible(endpoint);
                await tester.pumpAndSettle();
                final endpointNode = tester
                    .getSemantics(find.text(target))
                    .getSemanticsData();
                expect(endpointNode.label, contains(target));
                expect(endpointNode.hasAction(ui.SemanticsAction.tap), isTrue);
              }
            }
            await capture('ssh');

            await show(host);
            whole(host, l10n.uiDetailHostKey, words: true);
            whole(
              host,
              state == _State.trusted
                  ? l10n.uiDetailHostKeyTrusted
                  : l10n.uiDetailHostKeyFirstUse,
              words: true,
            );
            final hostInkFinder = find
                .descendant(of: host, matching: find.byType(InkWell))
                .first;
            expect(tester.widget<InkWell>(hostInkFinder).onTap, isNotNull);
            final hostNode = tester.getSemantics(hostInkFinder);
            final hostSpoken = hostNode.getSemanticsData();
            expect(hostSpoken.hasAction(ui.SemanticsAction.tap), isTrue);
            expect(hostSpoken.label, contains(l10n.uiDetailHostKey));
            expect(
              hostSpoken.label,
              contains(
                state == _State.trusted
                    ? l10n.uiDetailHostKeyTrusted
                    : l10n.uiDetailHostKeyFirstUse,
              ),
            );
            if (width == 390 && scale == 1) {
              expect(tester.widget<AppRow>(host).child, isNull);
            }
            final help = find.byWidgetPredicate(
              (w) => w is AppHelpButton && w.title == l10n.r22DetailSecurity,
            );
            await tester.ensureVisible(help);
            await tester.tap(help);
            await tester.pumpAndSettle();
            expect(find.text(l10n.serverConnectionSafety), findsOneWidget);
            Navigator.of(tester.element(find.text(l10n.serverConnectionSafety)))
                .pop();
            await tester.pumpAndSettle();
            await show(host);
            await capture('host');
            final restoredNode = tester.getSemantics(hostInkFinder);
            restoredNode.owner!.performAction(
              restoredNode.id,
              ui.SemanticsAction.tap,
            );
            await tester.pumpAndSettle();
            expect(find.byType(HostTrustPage), findsOneWidget);
            Navigator.of(tester.element(find.byType(HostTrustPage))).pop();
            await tester.pumpAndSettle();
            await show(host);
            await tester.tap(host);
            await tester.pumpAndSettle();
            final page = tester.widget<HostTrustPage>(
              find.byType(HostTrustPage),
            );
            final configured =
                state == _State.firstUse || state == _State.trusted;
            expect(page.filterHost, configured ? '192.0.2.5' : null);
            expect(page.filterPort, configured ? 2222 : null);
            Navigator.of(tester.element(find.byType(HostTrustPage))).pop();
            await tester.pumpAndSettle();
            if (state != _State.archived) {
              await tester.scrollUntilVisible(
                ssh,
                -250,
                scrollable: find.byType(Scrollable).first,
              );
              await tester.pumpAndSettle();
              await tester.tap(ssh);
              await tester.pumpAndSettle();
              expect(find.byType(SshConfigurationPage), findsOneWidget);
            }
            expect(tester.takeException(), isNull);
          } finally {
            semantics.dispose();
          }
        });
      }
    }
  }
}
