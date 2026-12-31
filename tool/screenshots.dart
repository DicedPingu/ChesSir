// Renders the real screens to PNG files in build/screenshots.
// Run: flutter test tool/screenshots.dart
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:chessir/engine/ai.dart';
import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';
import 'package:chessir/game/controller.dart';
import 'package:chessir/game/test_log.dart';
import 'package:chessir/ui/battle_screen.dart';
import 'package:chessir/ui/briefing_screen.dart';
import 'package:chessir/ui/menu_screen.dart';
import 'package:chessir/ui/theme.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const Size phone = Size(393, 852);

Future<void> loadFonts() async {
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  final fonts = '$flutter/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final file = File(p);
      if (file.existsSync()) {
        loader.addFont(file.readAsBytes().then((b) => ByteData.view(b.buffer)));
      }
    }
    await loader.load();
  }

  await load('Roboto', [
    '$fonts/Roboto-Regular.ttf',
    '$fonts/Roboto-Medium.ttf',
    '$fonts/Roboto-Bold.ttf',
  ]);
  await load('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']);
  await load('serif', [
    '/usr/share/fonts/truetype/noto/NotoSerif-Bold.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf',
  ]);
}

void main() {
  final shot = GlobalKey();

  Future<void> show(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: shot,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, String name) =>
      tester.runAsync(() async {
        final box =
            shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await box.toImage(pixelRatio: 1.5);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/screenshots/$name.png');
        await file.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
      });

  setUpAll(() async {
    await loadFonts();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('screens', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = phone;
    addTearDown(tester.view.reset);
    final log = TestLog()
      ..addResult(2, kWhite, kWhite)
      ..judge(2, Verdict.keep);
    await show(tester, MenuScreen(log: log));
    await save(tester, 'menu');
    await show(tester, BriefingScreen(variant: variants[3], log: log));
    await save(tester, 'briefing');

    for (final v in variants) {
      final game = BattleController(
        variant: v,
        level: AiLevel.normal,
        player: kWhite,
        mode: ArmyMode.random,
        seed: 40 + v.id,
        pause: Duration.zero,
        dice: Random(1),
        thinker: (p, _, h) async =>
            chooseMove(p, depth: 2, ms: 200, history: h, seed: 1),
      );
      await show(
        tester,
        BattleScreen(
          key: ValueKey(v.id),
          variant: v,
          log: log,
          seed: 0,
          controller: game,
        ),
      );
      for (int i = 0; i < 9 && !game.over; i++) {
        if (game.myTurn) {
          game.playerMove(chooseMove(game.pos, depth: 2, ms: 200, seed: i));
        }
        await tester.pumpAndSettle();
      }
      // Select the unit with the most targets, attacks first.
      if (game.myTurn) {
        final count = <int, int>{};
        for (final m in game.moves) {
          if (m.from >= 0) {
            count[m.from] = (count[m.from] ?? 0) + (m.isAttack ? 20 : 1);
          }
        }
        if (count.isNotEmpty) {
          game.tap(
            count.entries.reduce((a, b) => a.value >= b.value ? a : b).key,
          );
        }
      }
      await tester.pumpAndSettle();
      await save(tester, 'battle_${'${v.id}'.padLeft(2, '0')}');
      if (v.id == 1) {
        game.giveUp();
        await tester.pumpAndSettle();
        await save(tester, 'result');
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}
