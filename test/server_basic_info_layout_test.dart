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
import 'package:vps_tell_you/servers/ledger_controller.dart';
import 'package:vps_tell_you/servers/server_detail.dart';
import 'package:vps_tell_you/servers/server_record.dart';

void main() {
  final now = DateTime.utc(2026, 10, 6);
  late Directory directory;
  late LedgerStore store;
  late LedgerController ledger;

  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('basic-detail-');
    store = await LedgerStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}/ledger.sqlite3',
      clock: () => now,
    );
    ledger = LedgerController(store, clock: () => now);
  });

  tearDown(() async {
    ledger.dispose();
    await store.close();
    await directory.delete(recursive: true);
  });

  for (final locale in ['en', 'zh']) {
    for (final (width, scale) in [(320.0, 2.0), (390.0, 1.3), (390.0, 1.0)]) {
      for (final filled in [false, true]) {
        testWidgets(
          '$locale basic details at $width / ${scale}x, filled=$filled',
          (tester) async {
            String? groupId;
            if (filled) {
              await store.saveGroup('Production Fleet');
              groupId = (await store.groups())
                  .singleWhere((group) => group.name == 'Production Fleet')
                  .id;
            }
            await store.saveServer(
              ServerRecord(
                id: 'server',
                name: 'Test Server',
                vendor: '',
                createdAt: now,
                updatedAt: now,
                os: filled ? 'Ubuntu 24.04 LTS' : '',
                groupId: groupId,
                purpose: filled ? 'Web Hosting' : '',
                region: filled ? 'Tokyo, Japan' : '',
              ),
              isNew: true,
            );
            await ledger.refresh();
            final fontPath =
                Platform.environment['VPS_I18N_FONT'] ??
                (File('/Library/Fonts/Arial Unicode.ttf').existsSync()
                    ? '/Library/Fonts/Arial Unicode.ttf'
                    : 'assets/fonts/DejaVuSansMono.ttf');
            await tester.runAsync(() async {
              final bytes = File(fontPath).readAsBytes();
              for (final family in [
                'Basic detail font',
                'CupertinoSystemText',
                'CupertinoSystemDisplay',
              ]) {
                final loader = FontLoader(family)
                  ..addFont(bytes.then(ByteData.sublistView));
                await loader.load();
              }
              if (Platform.environment.containsKey(
                'VPS_BASIC_DETAIL_CAPTURE',
              )) {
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
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: theme.copyWith(
                    textTheme: theme.textTheme.apply(
                      fontFamily: 'Basic detail font',
                    ),
                  ),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: RepaintBoundary(
                      key: const ValueKey('basic-detail-capture'),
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
              final expand = find.byKey(
                const ValueKey('server-hardware-expand'),
              );
              final hero = find.byType(AppHeroCard);
              final subtitle = find.descendant(
                of: hero,
                matching: find.text(
                  filled
                      ? 'Production Fleet · Tokyo, Japan · Web Hosting'
                      : ledger.groupName(null, l10n: l10n),
                ),
              );
              expect(subtitle, findsOneWidget);
              expect(find.text(l10n.serverOperatingSystem), findsNothing);
              expect(expand, filled ? findsOneWidget : findsNothing);
              for (var index = 0; index < (filled ? 2 : 1); index++) {
                if (index == 1) {
                  await tester.ensureVisible(expand);
                  await tester.pumpAndSettle();
                  await tester.tap(expand);
                  await tester.pumpAndSettle();
                }
                final label = index == 0
                    ? find.descendant(
                        of: hero,
                        matching: find.text('Test Server'),
                      )
                    : find.text(l10n.serverOperatingSystem);
                final row = index == 0
                    ? hero
                    : find.ancestor(
                        of: label,
                        matching: find.byType(AppKeyValueRow),
                      );
                final value = index == 0
                    ? subtitle
                    : find.descendant(
                        of: row,
                        matching: find.text('Ubuntu 24.04 LTS'),
                      );
                expect(value, findsOneWidget);
                await tester.ensureVisible(row);
                await tester.pumpAndSettle();
                for (final finder in [label, value]) {
                  final paragraph = tester.renderObject<RenderParagraph>(
                    finder,
                  );
                  expect(paragraph.didExceedMaxLines, isFalse);
                  expect(
                    paragraph.size.height + 0.1,
                    greaterThanOrEqualTo(paragraph.textSize.height),
                  );
                  final rect = tester.getRect(finder);
                  final bounds = tester.getRect(row);
                  expect(rect.left, greaterThanOrEqualTo(bounds.left));
                  expect(rect.right, lessThanOrEqualTo(bounds.right));
                  expect(rect.top, greaterThanOrEqualTo(bounds.top));
                  expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
                  final spoken = tester
                      .getSemantics(finder)
                      .getSemanticsData()
                      .label;
                  expect(spoken, contains(tester.widget<Text>(finder).data));
                }
                if (locale == 'en') {
                  for (final finder in [label, value]) {
                    final text = tester.widget<Text>(finder).data!;
                    final paragraph = tester.renderObject<RenderParagraph>(
                      finder,
                    );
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
                final out = Platform.environment['VPS_BASIC_DETAIL_CAPTURE'];
                if (out != null && width == 320 && scale == 2) {
                  final boundary = tester.renderObject<RenderRepaintBoundary>(
                    find.byKey(const ValueKey('basic-detail-capture')),
                  );
                  await tester.runAsync(() async {
                    final image = await boundary.toImage(pixelRatio: 2);
                    final bytes = await image.toByteData(
                      format: ui.ImageByteFormat.png,
                    );
                    final file = File(
                      '$out/$locale-${filled ? 'filled' : 'empty'}-$index.png',
                    );
                    await file.parent.create(recursive: true);
                    await file.writeAsBytes(bytes!.buffer.asUint8List());
                    image.dispose();
                  });
                }
              }
              expect(tester.takeException(), isNull);
            } finally {
              semantics.dispose();
            }
          },
        );
      }
    }
  }
}
