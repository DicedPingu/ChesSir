// Random battles in every variant, checking what must always be true.
import 'dart:math';

import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';
import 'package:flutter_test/flutter_test.dart';

void check(Position p, String at) {
  final units = [0, 0], kings = [-1, -1];
  for (int s = 0; s < p.sq.length; s++) {
    final c = p.sq[s];
    if (p.hp != null) {
      expect(
        p.hp![s] > 0,
        c != 0,
        reason: '$at: hit points on ${p.map.name(s)}',
      );
    }
    if (c == 0 || c == kWallCode) continue;
    expect(p.map.terrain[s], isNot(Terrain.mountain), reason: at);
    if (typeOf(c) == kKing) {
      kings[sideOf(c)] = s;
    } else {
      units[sideOf(c)]++;
    }
  }
  for (int side = 0; side < 2; side++) {
    expect(p.kingSquare(side), kings[side], reason: '$at: king square');
    expect(p.units(side), units[side], reason: '$at: unit count');
  }
  if (p.over) return;

  final before = p.key;
  final moves = p.legalMoves();
  expect(moves.toSet().length, moves.length, reason: '$at: double moves');
  // Two separate pieces of code decide who can hit what. They must agree.
  if (p.movesLeft == p.rules.movesPerTurn) {
    final all = <Move>[];
    p.generate(all);
    final hit = {
      for (final m in all)
        if (m.kind == MoveKind.capture) m.to,
    };
    for (int s = 0; s < p.sq.length; s++) {
      if (p.sq[s] == 0 || sideOf(p.sq[s]) != 1 - p.side) continue;
      expect(
        p.attackers(s, p.side) > 0,
        hit.contains(s),
        reason: '$at: attack on ${p.map.name(s)}',
      );
    }
  }
  for (final m in moves) {
    final next = p.play(m);
    if (p.rules.check) {
      expect(next.inCheck(p.side), isFalse, reason: '$at: walks into check');
    }
  }
  expect(p.key, before, reason: '$at: looking at moves changed the board');
}

void main() {
  for (final v in variants) {
    test('${v.id} ${v.name}: the board stays sound', () {
      for (int seed = 0; seed < 25; seed++) {
        final r = Random(seed);
        Position p = v.start(seed);
        for (int ply = 0; ply < 90 && !p.over; ply++) {
          check(p, '${v.name} seed $seed ply $ply');
          final moves = p.legalMoves();
          if (moves.isEmpty) break;
          // Prefer attacks, or random battles stay quiet.
          final attacks = moves.where((m) => m.isAttack).toList();
          final pool = attacks.isNotEmpty && r.nextBool() ? attacks : moves;
          p = p.play(
            pool[r.nextInt(pool.length)],
            attackWins: !v.rules.dice || r.nextBool(),
          );
        }
        if (p.over) check(p, '${v.name} seed $seed end');
      }
    });
  }
}
