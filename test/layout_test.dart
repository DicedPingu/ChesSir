import 'package:chessir/engine/ai.dart';
import 'package:chessir/engine/variants.dart';
import 'package:chessir/game/controller.dart';
import 'package:chessir/game/test_log.dart';
import 'package:chessir/ui/battle_screen.dart';
import 'package:chessir/ui/briefing_screen.dart';
import 'package:chessir/ui/menu_screen.dart';
import 'package:chessir/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

Widget app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  // An overflow anywhere fails these.
  for (final (name, size, text, players) in const [
    ('small phone, 1 player', Size(320, 568), 1.0, 1),
    ('large text, 1 player', Size(360, 640), 1.5, 1),
    ('large text, 2 players', Size(360, 640), 1.5, 2),
    ('tall phone, watching', Size(412, 915), 1.0, 0),
    ('large Android landscape', Size(1366, 768), 1.0, 1),
  ]) {
    testWidgets('all screens fit: $name', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final log = TestLog()
        ..setPlayers(players)
        ..judge(1, Verdict.keep);
      await tester.pumpWidget(app(MenuScreen(log: log)));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'menu');
      for (final v in variants) {
        await tester.pumpWidget(
          app(BriefingScreen(key: ValueKey(v.id), variant: v, log: log)),
        );
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '${v.name} briefing');
        await tester.tap(find.text('Change'));
        await tester.pumpAndSettle();
        expect(find.text('0: watch'), findsOneWidget);
        expect(tester.takeException(), isNull, reason: '${v.name} setup');
        Navigator.of(tester.element(find.text('0: watch'))).pop();
        await tester.pumpAndSettle();
        final game = BattleController(
          variant: v,
          level: AiLevel.easy,
          players: players,
          mode: ArmyMode.random,
          seed: 5,
          pause: const Duration(milliseconds: 10),
          thinker: (p, _, _) async => chooseMove(p, depth: 1, ms: 50),
        );
        await tester.pumpWidget(
          app(
            BattleScreen(
              key: ValueKey(v.id),
              variant: v,
              log: log,
              seed: 5,
              controller: game,
            ),
          ),
        );
        for (int i = 0; i < 4 && !game.over; i++) {
          if (game.handover) game.takeOver();
          if (game.myTurn) {
            game.playerMove(chooseMove(game.pos, depth: 1, ms: 50, seed: i));
          }
          // A watched battle never settles, so step through time instead.
          await tester.pump(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: '${v.name} battle');
        }
        game.giveUp();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${v.name} result');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
