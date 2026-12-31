import 'dart:math';

import 'package:chessir/engine/ai.dart';
import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';
import 'package:chessir/game/controller.dart';
import 'package:chessir/game/test_log.dart';
import 'package:chessir/main.dart';
import 'package:chessir/ui/battle_screen.dart';
import 'package:chessir/ui/board_view.dart';
import 'package:chessir/ui/briefing_screen.dart';
import 'package:chessir/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

/// A quick, repeatable opponent that runs without an isolate.
Future<Move> quickThinker(Position p, AiLevel level, Set<int> history) async =>
    chooseMove(p, depth: 1, ms: 100, history: history, seed: p.turns);

BattleController battle(
  Variant v, {
  int players = 1,
  int player = kWhite,
  int seed = 5,
  void Function(int)? onFinished,
}) => BattleController(
  variant: v,
  level: AiLevel.easy,
  players: players,
  player: player,
  mode: ArmyMode.random,
  seed: seed,
  onFinished: onFinished,
  pause: Duration.zero,
  thinker: quickThinker,
  dice: Random(3),
);

Widget app(Widget home) => MaterialApp(theme: buildTheme(), home: home);

void phone(WidgetTester tester, Size size, {double text = 1}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('whole battles through the controller', () {
    for (final v in variants) {
      test(
        '${v.id} ${v.name} plays to an end with 0, 1 and 2 players',
        () async {
          for (final (players, player) in [
            (1, kWhite),
            (1, kBlack),
            (2, kWhite),
            (0, kWhite),
          ]) {
            final results = <int>[];
            final game = battle(
              v,
              players: players,
              player: player,
              onFinished: results.add,
            );
            final random = Random(v.id + player);
            int guard = 0;
            while (!game.over && guard++ < 3000) {
              if (game.handover) game.takeOver();
              if (!game.myTurn) {
                await Future<void>.delayed(Duration.zero);
                continue;
              }
              final m = random.nextInt(4) > 0
                  ? chooseMove(game.pos, depth: 1, ms: 50, seed: guard)
                  : game.moves[random.nextInt(game.moves.length)];
              // Go through taps, like a finger would.
              if (m.drop != 0) {
                game.chooseDrop(m.drop);
              } else {
                game.tap(m.from);
              }
              expect(game.targets.keys, contains(m.to));
              final options = game.tap(m.to);
              if (options.isNotEmpty) game.playerMove(options.first);
            }
            expect(game.over, isTrue, reason: 'no end after $guard steps');
            expect(game.reason, isNotEmpty);
            expect(results, [game.winner]);
            game.dispose();
          }
        },
      );
    }

    test('take back returns to the same position', () async {
      final game = battle(variants[0]);
      final start = game.pos.key;
      game.playerMove(game.moves.first);
      while (!game.myTurn) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(game.pos.key, isNot(start));
      expect(game.canUndo, isTrue);
      game.undo();
      expect(game.pos.key, start);
      expect(game.canUndo, isFalse);
      expect(game.moves, isNotEmpty);
    });

    test('take back keeps the mark on the enemy move before it', () async {
      final game = battle(variants[0]);
      Future<void> move() async {
        game.playerMove(game.moves.first);
        while (!game.myTurn) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await move();
      final marked = game.trail;
      expect(marked, hasLength(1));
      await move();
      expect(game.trail, isNot(marked));
      game.undo();
      expect(game.trail, marked);
      expect(game.beat, isNull, reason: 'nothing to animate');
    });

    test('double march marks both enemy moves', () async {
      final game = battle(variants[10]);
      game.playerMove(game.moves.first);
      expect(game.trail, hasLength(1));
      while (!game.myTurn) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(game.trail, hasLength(2));
      expect(game.trail.first.from, isNot(game.trail.last.from));
      game.playerMove(game.moves.first);
      expect(game.trail, hasLength(1), reason: 'a new turn starts afresh');
    });

    test('repeating a position hands the field to the stronger army', () {
      for (final (v, winner) in [(1, kWhite), (0, kDraw)]) {
        final game = battle(variants[v], players: 2);
        final w = variants[v].w, h = variants[v].h;
        final squares = List<int>.filled(w * h, 0);
        squares[0] = kKing;
        squares[1] = kRook;
        squares[w * h - 1] = kKing | kBlack << 3;
        squares[w * h - 2] = kKnight | kBlack << 3;
        game
          ..pos = Position(variants[v].rules, GameMap(w, h), squares)
          ..moves = game.pos.legalMoves();
        void go(int from, int to) => game.playerMove(
          game.moves.firstWhere((m) => m.from == from && m.to == to),
        );
        for (int i = 0; i < 3 && !game.over; i++) {
          go(0, w);
          if (!game.over) go(w * h - 1, w * h - 1 - w);
          if (!game.over) go(w, 0);
          if (!game.over) go(w * h - 1 - w, w * h - 1);
        }
        expect(game.winner, winner, reason: variants[v].name);
        expect(game.reason, startsWith('The same position came up three'));
      }
    });

    test('a unit that cannot move says why', () {
      final game = battle(variants[0]);
      Position set(List<(int, int)> units) {
        final squares = List<int>.filled(64, 0);
        for (final (s, c) in units) {
          squares[s] = c;
        }
        return Position(variants[0].rules, GameMap(8, 8), squares);
      }

      String hintFor(int s, List<(int, int)> units) {
        game
          ..pos = set(units)
          ..moves = game.pos.legalMoves()
          ..selected = -1
          ..tap(s);
        return game.hint;
      }

      const king = (4, kKing), foeKing = (56, kKing | kBlack << 3);
      const rook = kRook | kBlack << 3;
      expect(
        hintFor(12, const [king, foeKing, (12, kBishop), (60, rook)]),
        'Moving this unit would expose the king',
      );
      expect(
        hintFor(8, const [king, foeKing, (8, kPawn), (60, rook)]),
        'This unit cannot stop the check',
      );
      expect(
        hintFor(8, const [king, foeKing, (8, kPawn), (16, kPawn)]),
        'This unit has no moves',
      );
      expect(hintFor(16, const [king, foeKing, (16, kPawn)]), '');
    });

    test('in the fog you keep notes, like the computer', () async {
      int noted = 0;
      for (int seed = 0; seed < 4; seed++) {
        final game = battle(variants[9], seed: seed);
        expect(game.ghosts(kWhite), isEmpty, reason: 'nothing seen yet');
        for (int i = 0; i < 400 && !game.over; i++) {
          if (game.myTurn) {
            final seen = game.pos.visibleTo(kWhite);
            game.ghosts(kWhite).forEach((s, unit) {
              noted++;
              expect(seen[s], 0);
              expect(sideOf(unit), kBlack);
            });
            game.playerMove(
              chooseMove(game.pos, depth: 1, ms: 50, noise: 60, seed: i),
            );
          }
          await Future<void>.delayed(Duration.zero);
        }
      }
      expect(noted, greaterThan(10));
    });

    test('two players share a board, and fog hides it in between', () {
      final game = battle(variants[9], players: 2);
      expect(game.handover, isTrue);
      expect(game.myTurn, isFalse);
      game.takeOver();
      game.playerMove(game.moves.first);
      expect(game.pos.side, kBlack);
      expect(game.thinking, isFalse);
      expect(game.handover, isTrue);
      game.giveUp();
      expect(game.winner, kWhite);
    });

    test('a watched battle can be paused', () async {
      final game = battle(variants[0], players: 0);
      game.togglePause();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final turns = game.pos.turns;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(game.pos.turns, turns);
      game.togglePause();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(game.pos.turns, greaterThan(turns));
      game.dispose();
    });

    test('restarting drops the answer to the old battle', () async {
      final game = battle(variants[1]);
      game.playerMove(game.moves.first);
      expect(game.thinking, isTrue);
      game.restart();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(game.pos.turns, 0);
      expect(game.myTurn, isTrue);
    });

    test('the real AI answers from its isolate', () async {
      final game = BattleController(
        variant: variants[9],
        level: AiLevel.easy,
        player: kBlack,
        mode: ArmyMode.random,
        seed: 1,
        pause: Duration.zero,
      );
      for (int i = 0; i < 400 && !game.myTurn; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(game.pos.turns, 1);
    });
  });

  test('test log survives a restart and prints a report', () async {
    final log = TestLog()
      ..setLevel(AiLevel.hard)
      ..addResult(3, kWhite, kWhite)
      ..addResult(3, kDraw, kWhite)
      ..judge(3, Verdict.keep);
    await Future<void>.delayed(Duration.zero);
    expect(log.judged, 1);
    final again = TestLog();
    await again.load();
    expect(again.level, AiLevel.hard);
    expect(again.of(3).won, 1);
    expect(
      again.report(),
      contains('3. Breaking Point: Keep (won 1, lost 0, drawn 1)'),
    );
  });

  testWidgets('app opens on 17 chessboard battlefields', (tester) async {
    phone(tester, const Size(400, 860));
    await tester.pumpWidget(ChesSirApp(log: TestLog()));
    await tester.pumpAndSettle();
    expect(find.text('ChesSir'), findsOneWidget);
    expect(
      find.text(
        '17 chessboard battlefields. Each has its own style and rules.',
      ),
      findsOneWidget,
    );
    expect(find.text('1. Classic Field'), findsOneWidget);
    expect(find.text('Try experimental campaign map'), findsOneWidget);
    await tester.tap(find.text('Try experimental campaign map'));
    await tester.pumpAndSettle();
    expect(find.text('ChesSir Campaigns'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    for (final variant in variants) {
      await tester.scrollUntilVisible(
        find.text('${variant.id}. ${variant.name}'),
        220,
      );
    }
  });

  testWidgets('each battlefield opens its fixed scenario from the menu', (
    tester,
  ) async {
    phone(tester, const Size(400, 860));
    await tester.pumpWidget(ChesSirApp(log: TestLog()));
    for (final variant in variants) {
      final title = find.text('${variant.id}. ${variant.name}');
      await tester.scrollUntilVisible(title, 220);
      await tester.tap(title);
      await tester.pumpAndSettle();

      final opening = variant.start(1);
      void checkBoard() {
        final board = tester.widget<BoardView>(find.byType(BoardView));
        expect(board.pos.sq, opening.sq, reason: variant.name);
        expect(
          board.pos.map.terrain,
          opening.map.terrain,
          reason: variant.name,
        );
      }

      expect(find.byType(BriefingScreen), findsOneWidget);
      expect(find.text(variant.scenarioTip), findsOneWidget);
      expect(find.text('New armies'), findsNothing);
      checkBoard();
      await tester.tap(find.text('Start battle'));
      await tester.pumpAndSettle();
      expect(find.byType(BattleScreen), findsOneWidget);
      checkBoard();

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
  });

  Future<void> open(WidgetTester tester, BattleController game) async {
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => BattleScreen(
                  variant: game.variant,
                  log: TestLog(),
                  seed: 5,
                  controller: game,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('leaving a battle asks first, but only once it has begun', (
    tester,
  ) async {
    phone(tester, const Size(400, 860));
    await open(tester, battle(variants[0]));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);

    final game = battle(variants[0]);
    await open(tester, game);
    game.playerMove(game.moves.first);
    await tester.pumpAndSettle();
    // The back gesture takes the same way out.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.byType(BattleScreen), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(find.byType(BattleScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('both armies stand next to the board', (tester) async {
    phone(tester, const Size(393, 852));
    for (final v in variants) {
      await open(tester, battle(v));
      final board = tester.getRect(find.byType(BoardView));
      final foe = tester.getRect(find.textContaining('Computer,'));
      final you = tester.getRect(find.text('You'));
      expect(board.top - foe.bottom, lessThan(40), reason: v.name);
      expect(you.top - board.bottom, lessThan(40), reason: v.name);
      expect(board.width, greaterThan(370), reason: v.name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('who plays is always in sight before a battle', (tester) async {
    phone(tester, const Size(360, 640));
    for (final v in variants) {
      await tester.pumpWidget(
        app(BriefingScreen(key: ValueKey(v.id), variant: v, log: TestLog())),
      );
      expect(
        find.text('You play White, computer on normal').hitTestable(),
        findsOneWidget,
        reason: v.name,
      );
    }
  });

  testWidgets('tapping squares moves a unit and the computer replies', (
    tester,
  ) async {
    phone(tester, const Size(400, 860));
    final game = battle(variants[0]);
    await tester.pumpWidget(
      app(
        BattleScreen(
          variant: variants[0],
          log: TestLog(),
          seed: 5,
          controller: game,
        ),
      ),
    );
    final m = game.moves.firstWhere((m) => m.kind == MoveKind.step);
    await tester.tap(find.byKey(ValueKey('sq-${m.from}')));
    await tester.pump();
    expect(game.selected, m.from);
    await tester.tap(find.byKey(ValueKey('sq-${m.to}')));
    await tester.pumpAndSettle();
    expect(game.pos.turns, 2);
    expect(game.myTurn, isTrue);
  });
}
