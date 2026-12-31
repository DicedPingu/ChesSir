import 'dart:math';

import 'package:chessir/engine/ai.dart';
import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';
import 'package:chessir/game/controller.dart';
import 'package:flutter_test/flutter_test.dart';

const chess = Rules(
  stalemateLoses: false,
  castling: true,
  doubleStep: true,
  promoChoice: true,
  bareKing: false,
);

/// Builds a board from rows, black's side first. Upper case is white.
Position board(Rules rules, List<String> rows, {Map<int, int> map = const {}}) {
  final h = rows.length, w = rows.first.length;
  final squares = List<int>.filled(w * h, 0);
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      final ch = rows[h - 1 - y][x];
      if (ch == '.') continue;
      squares[y * w + x] = ch == '#'
          ? kWallCode
          : piece(
              ' pnbrqk'.indexOf(ch.toLowerCase()),
              ch == ch.toLowerCase() ? kBlack : kWhite,
            );
    }
  }
  return Position(rules, GameMap(w, h, map), squares);
}

Move find(Position p, String from, String to) => p.legalMoves().firstWhere(
  (m) => m.from >= 0 && p.map.name(m.from) == from && p.map.name(m.to) == to,
);

Set<String> targets(Position p, String from) => {
  for (final m in p.legalMoves())
    if (m.from >= 0 && p.map.name(m.from) == from) p.map.name(m.to),
};

void main() {
  group('orthodox chess matches published perft counts', () {
    const start = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';
    const kiwipete =
        'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1';
    const endgame = '8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1';
    const promotions =
        'r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1';
    for (final (name, fen, depth, nodes) in [
      ('start', start, 4, 197281),
      ('kiwipete', kiwipete, 3, 97862),
      ('endgame', endgame, 5, 674624),
      ('promotions', promotions, 4, 422333),
    ]) {
      test(name, () {
        expect(perft(Position.fromFen(fen, chess), depth), nodes);
      });
    }

    test('standard army is the normal starting position', () {
      final p = variants[0].start(1, ArmyMode.standard);
      expect(perft(p, 3), 8902);
      expect(p.castling, 15);
    });
  });

  group('variant rules', () {
    test('a stalled battle goes to the stronger army', () {
      int shuffle(Rules rules, List<String> rows) {
        Position p = board(rules, rows);
        for (int i = 0; !p.over && i < 20; i++) {
          final king = p.kingSquare(p.side);
          p = p.play(
            p.legalMoves().firstWhere((m) => m.from == king && !m.isAttack),
          );
        }
        return p.winner;
      }

      const rules = Rules(quietLimit: 6);
      const stronger = ['k...n', '.....', '.....', '.....', 'R...K'];
      expect(shuffle(rules, stronger), kWhite);
      const equal = ['k...n', '.....', '.....', '.....', 'N...K'];
      expect(shuffle(rules, equal), kDraw);
      const chess = Rules(quietLimit: 6, strongerHolds: false);
      expect(shuffle(chess, stronger), kDraw);
      expect(variants[0].rules.strongerHolds, isFalse);
      expect(variants[0].rules.quietLimit, 100);
    });

    test('prisoners in reserve count as strength', () {
      final p = board(const Rules(prisoners: true), ['k..n', '....', 'N..K']);
      expect(p.stallWinner, kDraw);
      p.reserve![kPawn] = 1;
      expect(p.strength(kWhite), p.strength(kBlack) + 1);
      expect(p.stallWinner, kWhite);
    });

    test('breaking point: promotion lifts morale', () {
      const rules = Rules(check: false, royal: false, breakAt: 0.5);
      final p = board(rules, ['..k..', 'P....', '.....', '..RQK']);
      expect(p.play(find(p, 'a3', 'a4')).lost(kWhite), -8);
    });

    test('land grab: enough land wins at once', () {
      const rules = Rules(check: false, territory: true, landGoal: 12);
      final p = board(rules, [
        '....k',
        '.....',
        '.....',
        '.....',
        '.....',
        'R...K',
      ]);
      expect(p.play(find(p, 'a1', 'a4')).winner, kWhite);
    });

    test('breaking point: army flees at half strength', () {
      const rules = Rules(check: false, royal: false, breakAt: 0.5);
      final p = board(rules, ['k.q...', '......', '......', '..R..K']);
      final next = p.play(find(p, 'c1', 'c4'));
      expect(next.winner, kWhite);
    });

    test('river: stops sliders and disarms', () {
      final map = {for (int x = 0; x < 5; x++) 10 + x: Terrain.water};
      final p = board(const Rules(check: false), [
        'k.p..',
        '.....',
        '.....',
        '.....',
        '..R.K',
      ], map: map);
      expect(targets(p, 'c1'), {'a1', 'b1', 'd1', 'c2', 'c3'});
      final wading = p.play(find(p, 'c1', 'c3'))..side = kWhite;
      expect(wading.legalMoves().where((m) => m.isAttack), isEmpty);
      expect(wading.attackers(22, kWhite), 0);
    });

    test('mountains block, knights jump and break through', () {
      final p = board(
        const Rules(breakthrough: true),
        ['k....', 'P....', '.....', '..N..', '..R.K'],
        map: {11: Terrain.mountain, 12: Terrain.mountain, 13: Terrain.mountain},
      );
      expect(targets(p, 'c2'), containsAll(['b4', 'd4']));
      expect(targets(p, 'a4'), isEmpty, reason: 'king blocks the pawn');
      Position far(String unit) => board(const Rules(breakthrough: true), [
        'k....',
        'p....',
        '...$unit.',
        '.....',
        '....K',
      ]);
      // Reaching the home rank is not enough; it must survive black's turn.
      final knight = far('N');
      final in1 = knight.play(find(knight, 'd3', 'e5'));
      expect(in1.over, isFalse);
      expect(in1.play(find(in1, 'a4', 'a3')).winner, kWhite);
      final rook = far('R');
      final in2 = rook.play(find(rook, 'd3', 'd4'));
      expect(in2.play(find(in2, 'a4', 'a3')).over, isFalse);
    });

    test('forest: only neighbours can capture', () {
      final p = board(
        const Rules(check: false),
        ['p..k', '....', '.N..', 'RK..'],
        map: {12: Terrain.forest},
      );
      expect(targets(p, 'a1'), isNot(contains('a4')));
      expect(targets(p, 'b2'), isNot(contains('a4')));
      final near = board(
        const Rules(check: false),
        ['p..k', 'R...', '....', '.K..'],
        map: {12: Terrain.forest},
      );
      expect(targets(near, 'a3'), contains('a4'));
    });

    test('hill: held for four turns wins, losing it resets', () {
      Position p = board(
        const Rules(hillTurns: 4),
        ['..k..', '.....', '..N..', '.....', 'K....'],
        map: {12: Terrain.hill},
      );
      for (int i = 0; i < 4; i++) {
        expect(p.over, isFalse);
        p = p.play(find(p, i.isEven ? 'a1' : 'b1', i.isEven ? 'b1' : 'a1'));
        if (!p.over) {
          final m = p.legalMoves().first;
          p = p.play(m);
        }
      }
      expect(p.winner, kWhite);
    });

    test('siege: rooks smash walls, others do not, defender wins on time', () {
      const rules = Rules(roundLimit: 1, defenderHolds: true);
      final p = board(rules, ['..k..', '##.##', '.....', 'RQ..K']);
      expect(targets(p, 'a1'), contains('a3'));
      expect(targets(p, 'b1'), isNot(contains('b3')));
      final sortie = board(rules, ['r.k..', '##.##', '.....', 'RQ..K'])
        ..side = kBlack;
      expect(targets(sortie, 'a4'), isNot(contains('a3')));
      final breached = p.play(find(p, 'a1', 'a3'));
      expect(typeOf(breached.sq[10]), kRook);
      final held = breached.play(breached.legalMoves().first);
      expect(held.winner, kBlack);
    });

    test('bare king surrenders, except in orthodox chess', () {
      const rows = ['k..r', '....', '....', 'K..R'];
      final p = board(const Rules(), rows);
      expect(p.play(find(p, 'd1', 'd4')).winner, kWhite);
      final o = board(chess, rows);
      expect(o.play(find(o, 'd1', 'd4')).over, isFalse);
    });

    test('veterans: a capture promotes one rank', () {
      final p = board(const Rules(veterans: true), [
        'k...',
        '.p..',
        'P...',
        '...K',
      ]);
      final next = p.play(find(p, 'a2', 'b3'));
      expect(next.sq[9], piece(kKnight, kWhite));
    });

    test('fog: units are remembered where they were last seen', () {
      const rules = Rules(check: false, fog: true);
      final p = board(rules, ['k...n', '.....', '.....', '.....', 'R...K']);
      expect(p.visibleTo(kWhite)[20], 1, reason: 'the rook looks up the file');
      expect(p.visibleTo(kWhite)[24], 0);
      final memory = FogMemory(kWhite, 25);
      final now = memory.view(p);
      expect(now.kingSquare(kBlack), 20);
      expect(now.sq[24], 0, reason: 'the knight was never seen');
      final away = p.play(find(p, 'a1', 'b1'));
      expect(away.visibleTo(kWhite)[20], 0);
      expect(memory.view(away).kingSquare(kBlack), 20);
      expect(memory.ghosts(away), {20: piece(kKing, kBlack)});
      expect(memory.ghosts(p), isEmpty, reason: 'it is in plain sight there');
      expect(FogMemory(kWhite, 25).view(away).kingSquare(kBlack), -1);
    });

    test('double march: two units per turn, only the first attacks', () {
      final p = board(const Rules(check: false, movesPerTurn: 2), [
        'k..r',
        '....',
        '....',
        'R..K',
      ]);
      // White opens with a single move, then black gets two.
      final black = p.play(find(p, 'a1', 'b1'));
      expect(black.side, kBlack);
      expect(black.movesLeft, 2);
      expect(targets(black, 'd4'), contains('d1'));
      final half = black.play(find(black, 'a4', 'a3'));
      expect(half.side, kBlack);
      expect(targets(half, 'a3'), isEmpty, reason: 'it already moved');
      expect(targets(half, 'd4'), contains('d2'));
      expect(targets(half, 'd4'), isNot(contains('d1')));
    });

    test(
      'prisoners: captured units can be dropped, but not deep behind the enemy',
      () {
        final p = board(const Rules(prisoners: true), [
          '..pk',
          'n...',
          '....',
          'R..K',
        ]);
        final next = p.play(find(p, 'a1', 'a3'))..side = kWhite;
        final drops = next.legalMoves().where((m) => m.kind == MoveKind.drop);
        expect(drops.map((m) => m.drop).toSet(), {kKnight});
        expect(drops.every((m) => m.to < 8), isTrue, reason: 'ranks 1 and 2');
        final placed = next.play(drops.first);
        expect(placed.inReserve(kWhite, kKnight), 0);
      },
    );

    test('three checks: every check counts', () {
      const rules = Rules(checkGoal: 2);
      Position p = board(rules, ['k..p', '....', '....', '.R.K']);
      p = p.play(find(p, 'b1', 'a1'));
      expect(p.checksGiven(kWhite), 1);
      expect(p.over, isFalse);
      p = p.play(find(p, 'a4', 'b4'));
      expect(p.checksGiven(kWhite), 1);
      p = p.play(find(p, 'a1', 'b1'));
      expect(p.winner, kWhite);
    });

    test('shield wall: the first hit breaks the shield', () {
      const rules = Rules(check: false, hitPoints: true);
      Position p = board(rules, ['r.pk', '....', '....', 'R.RK']);
      p = p.play(find(p, 'a1', 'a4'));
      expect(p.sq[0], piece(kRook, kWhite));
      expect(p.hp![12], 1);
      p.side = kWhite;
      expect(p.play(find(p, 'a1', 'a4')).sq[12], piece(kRook, kWhite));
      // Pawns have none.
      expect(p.play(find(p, 'c1', 'c4')).sq[14], piece(kRook, kWhite));
    });

    test('dice: odds follow strength, support and guards', () {
      const rules = Rules(check: false, dice: true);
      final p = board(rules, ['p..k', '....', '....', 'R..K']);
      final m = find(p, 'a1', 'a4');
      expect(p.diceBonus(m), (4, 1));
      expect(p.winChance(m), closeTo(1154 / 1296, 1e-9));
      final failed = p.play(m, attackWins: false);
      expect(failed.sq[0], piece(kRook, kWhite), reason: 'nobody hits back');
      expect(failed.sq[12], piece(kPawn, kBlack));
      final guarded = board(rules, ['pk..', '....', '....', 'R..K']);
      expect(guarded.diceBonus(m), (4, 2));
      final died = guarded.play(m, attackWins: false);
      expect(died.sq[0], 0);
      expect(died.sq[12], piece(kPawn, kBlack));
    });

    test('dice: the odds shown match every possible roll', () {
      const rules = Rules(check: false, dice: true);
      for (final rows in const [
        ['p..k', '....', '....', 'R..K'],
        ['qk..', '....', '....', 'R..K'],
        ['kr..', '....', '....', 'R..K'],
      ]) {
        final p = board(rules, rows), m = find(p, 'a1', 'a4');
        final (a, d) = p.diceBonus(m);
        int wins = 0;
        for (int i = 0; i < 6 * 6 * 6 * 6; i++) {
          final roll = Roll(
            attacker: kRook,
            defender: kPawn,
            attackDice: (max(i % 6, i ~/ 6 % 6) + 1, 0),
            attackBonus: a,
            defendDice: (max(i ~/ 36 % 6, i ~/ 216) + 1, 0),
            defendBonus: d,
          );
          if (roll.won) wins++;
        }
        expect(p.winChance(m), closeTo(wins / 1296, 1e-9));
      }
    });

    test('cannons capture and check over exactly one unit', () {
      const rules = Rules(cannons: true);
      final open = board(rules, ['n..k', '....', '....', 'R..K']);
      expect(targets(open, 'a1'), {'a2', 'a3', 'b1', 'c1'});
      final screen = board(rules, ['n..k', '....', 'P...', 'R..K']);
      expect(targets(screen, 'a1'), {'a4', 'b1', 'c1'});
      final check = board(rules, ['k...', '....', 'n...', 'R..K'])
        ..side = kBlack;
      expect(check.inCheck(kBlack), isTrue);
      final two = board(rules, ['k...', 'p...', 'n...', 'R..K']);
      expect(two.inCheck(kBlack), isFalse);
    });

    test('land grab: marching claims the whole path', () {
      const rules = Rules(check: false, territory: true, roundLimit: 1);
      final p = board(rules, [
        '....k',
        '.....',
        '.....',
        '.....',
        '.....',
        'R...K',
      ]);
      final next = p.play(find(p, 'a1', 'a4'));
      expect(next.land(kWhite), 12);
      expect(next.play(next.legalMoves().first).winner, kWhite);
    });
  });

  group('every variant', () {
    test('there are 17, numbered in order', () {
      expect(
        [for (final v in variants) v.id],
        [for (int i = 1; i <= 17; i++) i],
      );
    });

    for (final v in variants) {
      test('${v.id} ${v.name}: designed scenario and test formations', () {
        final looks = <String>{};
        for (int seed = 0; seed < 60; seed++) {
          final testModes = [
            ...v.armyModes,
            ArmyMode.random,
            if (v.defenders == null) ArmyMode.mirror,
          ];
          for (final mode in testModes) {
            final p = v.start(seed, mode);
            final reason = '${v.name} seed $seed ${mode.name}';
            if (v.defenders == null) {
              expect(p.startStrength[0], p.startStrength[1], reason: reason);
            }
            expect(p.kingSquare(0), greaterThanOrEqualTo(0), reason: reason);
            expect(p.kingSquare(1), greaterThanOrEqualTo(0), reason: reason);
            expect(p.attackers(p.kingSquare(0), 1), 0, reason: reason);
            expect(p.attackers(p.kingSquare(1), 0), 0, reason: reason);
            final black = p.clone()..side = kBlack;
            final minMoves = mode == ArmyMode.scenario ? 0 : 5;
            expect(
              p.legalMoves().length,
              greaterThan(minMoves),
              reason: reason,
            );
            expect(
              black.legalMoves().length,
              greaterThan(minMoves),
              reason: reason,
            );
            if (mode == ArmyMode.random) looks.add(p.sq.join());
          }
          expect(v.start(seed).key, v.start(seed).key);
        }
        expect(looks.length, greaterThan(40), reason: 'armies should vary');
      });
    }

    test(
      'default scenario is fixed, random army experiments remain optional',
      () {
        final layouts = <String>{};
        for (final variant in variants) {
          expect(
            variant.armyModes,
            isNot(contains(ArmyMode.random)),
            reason: '${variant.name} should not offer random armies to players',
          );
          expect(
            variant.armyModes,
            isNot(contains(ArmyMode.mirror)),
            reason: '${variant.name} should not offer mirrored armies',
          );
          final opening = variant.start(1);
          final replay = variant.start(55);
          expect(opening.sq, replay.sq, reason: variant.name);
          expect(opening.map.terrain, replay.map.terrain, reason: variant.name);
          expect(
            layouts.add(variant.scenario.join('/')),
            isTrue,
            reason: variant.name,
          );
          for (final side in [kWhite, kBlack]) {
            final view = opening.clone()..side = side;
            final moves = view.legalMoves();
            expect(
              moves.where((m) => m.kind != MoveKind.pass),
              hasLength(greaterThan(5)),
              reason: '${variant.name}, side $side',
            );
            expect(
              moves.where((m) => m.isAttack && view.sq[m.to] != kWallCode),
              isEmpty,
              reason: '${variant.name}, side $side starts with an attack',
            );
          }
        }
        expect(
          variants.first.start(1).sq,
          isNot(variants.first.start(1, ArmyMode.standard).sq),
        );
        expect(
          variants[0].start(1, ArmyMode.random).sq,
          isNot(variants[0].start(55, ArmyMode.random).sq),
        );
      },
    );
  });

  group('ai', () {
    test('finds mate in one', () {
      final p = Position.fromFen('6k1/5ppp/8/8/8/8/8/R5K1 w - - 0 1', chess);
      final m = chooseMove(p, depth: 3, ms: 2000);
      expect(p.map.name(m.to), 'a8');
    });

    test('takes an open king when kings can be captured', () {
      final p = board(const Rules(check: false), [
        'k..q',
        '....',
        '....',
        'R..K',
      ]);
      final m = chooseMove(p, depth: 2, ms: 2000);
      expect(p.map.name(m.to), 'a4');
    });

    test('always answers with a legal move, fog included', () {
      for (final v in variants) {
        Position p = v.start(7);
        final mind = FogMemory(kWhite, p.sq.length);
        for (int i = 0; i < 6 && !p.over; i++) {
          final legal = p.legalMoves();
          if (legal.isEmpty) break;
          final known = v.rules.fog && p.side == kWhite ? mind.view(p) : p;
          final m = chooseMove(known, depth: 2, ms: 300, noise: 20, seed: i);
          expect(legal, contains(m), reason: '${v.name} move $i');
          p = p.play(m);
        }
      }
    });
  });
}
