/// The computer opponent: alpha-beta search over [Position], any variant.
library;

import 'dart:math';

import 'core.dart';

enum AiLevel {
  easy('Easy', depth: 1, ms: 200, noise: 90),
  normal('Normal', depth: 3, ms: 500, noise: 12),
  hard('Hard', depth: 14, ms: 1200, noise: 0);

  const AiLevel(
    this.label, {
    required this.depth,
    required this.ms,
    required this.noise,
  });

  final String label;

  /// Search depth in moves, thinking time, and how much it misjudges moves.
  final int depth, ms, noise;
}

/// Picks a move for the side to move. [history] holds the keys of earlier
/// positions, so the AI can avoid repetition. In the fog, pass what the side
/// knows ([FogMemory.view]) instead of the real position.
Move chooseMove(
  Position p, {
  required int depth,
  required int ms,
  int noise = 0,
  Set<int> history = const {},
  int seed = 0,
}) {
  return _Search(p, history, ms, Random(seed)).run(depth, noise) ??
      p.legalMoves().first;
}

class _Entry {
  _Entry(this.key, this.depth, this.score, this.bound, this.move);
  final int key, depth, score;

  /// 0 exact, 1 at least, -1 at most.
  final int bound;
  final Move? move;
}

class _Search {
  _Search(this.root, this.history, this.ms, this.random)
    : win = root.rules.dice ? 5000 : 100000,
      quiesceDepth = root.rules.dice ? 2 : (root.rules.hitPoints ? 4 : 8);

  static const int _tableSize = 1 << 16;
  static const int _infinity = 1 << 30;

  final Position root;
  final Set<int> history;
  final int ms;
  final Random random;

  /// Score of a won battle. Small with dice, or a 5% shot at the king would
  /// outweigh a whole army.
  final int win;
  final int quiesceDepth;

  final List<_Entry?> _table = List.filled(_tableSize, null);
  final Map<int, int> _good = {};
  final List<int> _killer = List.filled(64, 0);
  final Stopwatch _clock = Stopwatch()..start();
  int _nodes = 0;
  bool _stop = false;

  Move? run(int maxDepth, int noise) {
    final moves = root.legalMoves();
    if (moves.isEmpty) return null;
    if (moves.length == 1) return moves.first;
    moves.shuffle(random);
    _sort(root, moves, null, 0);
    Move best = moves.first;
    for (int depth = 1; depth <= maxDepth; depth++) {
      int alpha = -_infinity;
      Move? leader;
      for (final m in moves) {
        // With noise every move needs its true score, so no cut-offs.
        int v = _value(
          root,
          m,
          root.play(m),
          depth - 1,
          noise > 0 ? -_infinity : alpha,
          _infinity,
          1,
        );
        if (_stop) break;
        if (noise > 0 && v.abs() < win - 1000) {
          v += random.nextInt(noise * 2 + 1) - noise;
        }
        if (v > alpha) {
          alpha = v;
          leader = m;
        }
      }
      // The previous favourite is searched first, so a leader found before
      // time ran out is at least as good.
      if (leader != null) {
        best = leader;
        moves
          ..remove(leader)
          ..insert(0, leader);
      }
      if (_stop || alpha.abs() > win - 1000) break;
    }
    return best;
  }

  int _value(
    Position p,
    Move m,
    Position next,
    int depth,
    int alpha,
    int beta,
    int ply,
  ) {
    if (p.rules.dice && m.isAttack) {
      final chance = p.winChance(m);
      final won = _from(p.side, next, depth, -_infinity, _infinity, ply);
      final lost = _from(
        p.side,
        p.play(m, attackWins: false),
        depth,
        -_infinity,
        _infinity,
        ply,
      );
      return (won * chance + lost * (1 - chance)).round();
    }
    return _from(p.side, next, depth, alpha, beta, ply);
  }

  /// Score of [next] seen by [me], who may still be on the move.
  int _from(int me, Position next, int depth, int alpha, int beta, int ply) =>
      next.side == me
      ? _search(next, depth, alpha, beta, ply)
      : -_search(next, depth, -beta, -alpha, ply);

  /// A draw counts as a small loss for whoever is thinking, so the AI keeps
  /// fighting unless it is clearly worse.
  int _draw(Position p) => p.side == root.side ? -40 : 40;

  /// Repeating a position hands the field to the stronger army. In the fog the
  /// AI cannot count the enemy, so there it only avoids going in circles.
  int _stall(Position p) {
    final who = p.rules.fog ? kDraw : p.stallWinner;
    return who == kDraw ? _draw(p) : (who == p.side ? 900 : -900);
  }

  int? _finished(Position p, int ply) => switch (p.winner) {
    kNobody => null,
    kDraw => _draw(p),
    final w => w == p.side ? win - ply : ply - win,
  };

  bool _timeUp() {
    if (++_nodes & 127 == 0 && _clock.elapsedMilliseconds >= ms) _stop = true;
    return _stop;
  }

  int _search(Position p, int depth, int alpha, int beta, int ply) {
    final done = _finished(p, ply);
    if (done != null) return done;
    if (_timeUp()) return 0;
    final rules = p.rules;
    final inCheck = rules.check && p.inCheck(p.side);
    if (inCheck && ply < 20) depth++;
    if (depth <= 0) return _quiesce(p, alpha, beta, ply, quiesceDepth);

    final key = p.key;
    if (rules.repetitionEnds && history.contains(key)) return _stall(p);
    final slot = key & (_tableSize - 1);
    final known = _table[slot];
    Move? first;
    if (known != null && known.key == key) {
      first = known.move;
      if (known.depth >= depth) {
        if (known.bound == 0) return known.score;
        if (known.bound > 0 && known.score >= beta) return known.score;
        if (known.bound < 0 && known.score <= alpha) return known.score;
      }
    }

    final moves = <Move>[];
    p.generate(moves);
    _sort(p, moves, first, ply);
    if (moves.isEmpty && !rules.check) moves.add(Move.pass);
    final start = alpha;
    int best = -_infinity, tried = 0;
    Move? bestMove;
    for (final m in moves) {
      final next = p.play(m);
      if (rules.check && next.inCheck(p.side)) continue;
      final quiet = !m.isAttack && m.promo == 0;
      tried++;
      int v;
      if (tried > 5 && depth >= 3 && quiet && !inCheck) {
        // Late quiet moves get a shallow look first.
        v = _value(p, m, next, depth - 2, alpha, alpha + 1, ply + 1);
        if (v > alpha) v = _value(p, m, next, depth - 1, alpha, beta, ply + 1);
      } else {
        v = _value(p, m, next, depth - 1, alpha, beta, ply + 1);
      }
      if (_stop) return 0;
      if (v > best) {
        best = v;
        bestMove = m;
      }
      if (v > alpha) alpha = v;
      if (alpha >= beta) {
        if (quiet) {
          _killer[min(ply, 63)] = m.code;
          _good.update(m.code, (n) => n + depth * depth, ifAbsent: () => depth);
        }
        break;
      }
    }
    if (tried == 0) {
      return inCheck || rules.stalemateLoses ? ply - win : _draw(p);
    }
    if (best.abs() < win - 1000) {
      final bound = best >= beta ? 1 : (best <= start ? -1 : 0);
      _table[slot] = _Entry(key, depth, best, bound, bestMove);
    }
    return best;
  }

  /// Plays out captures so the search never stops in the middle of a fight.
  int _quiesce(Position p, int alpha, int beta, int ply, int left) {
    final done = _finished(p, ply);
    if (done != null) return done;
    if (_timeUp()) return 0;
    int best = evaluate(p);
    if (best >= beta || left == 0) return best;
    if (best > alpha) alpha = best;
    final moves = <Move>[];
    p.generate(moves, attacksOnly: true);
    _sort(p, moves, null, 63);
    for (final m in moves) {
      final next = p.play(m);
      if (p.rules.check && next.inCheck(p.side)) continue;
      int v;
      if (p.rules.dice && m.isAttack) {
        final chance = p.winChance(m);
        final lost = p.play(m, attackWins: false);
        v =
            (_quiesceFrom(p.side, next, -_infinity, _infinity, ply, left) *
                        chance +
                    _quiesceFrom(
                          p.side,
                          lost,
                          -_infinity,
                          _infinity,
                          ply,
                          left,
                        ) *
                        (1 - chance))
                .round();
      } else {
        v = _quiesceFrom(p.side, next, alpha, beta, ply, left);
      }
      if (_stop) return 0;
      if (v > best) best = v;
      if (v > alpha) alpha = v;
      if (alpha >= beta) break;
    }
    return best;
  }

  int _quiesceFrom(
    int me,
    Position p,
    int alpha,
    int beta,
    int ply,
    int left,
  ) => p.side == me
      ? _quiesce(p, alpha, beta, ply + 1, left - 1)
      : -_quiesce(p, -beta, -alpha, ply + 1, left - 1);

  void _sort(Position p, List<Move> moves, Move? first, int ply) {
    if (moves.length < 2) return;
    final killer = _killer[min(ply, 63)];
    int score(Move m) {
      if (first != null && m == first) return 1 << 30;
      if (m.isAttack) {
        final victim = m.kind == MoveKind.enPassant
            ? kPawn
            : typeOf(p.sq[m.to]);
        return 1000000 +
            (victim == kKing ? 5000 : _value0[victim]) * 10 -
            _value0[typeOf(p.sq[m.from])];
      }
      if (m.promo != 0) return 900000;
      final code = m.code;
      if (code == killer) return 800000;
      return _good[code] ?? 0;
    }

    final scored = [for (final m in moves) (score(m), m)]
      ..sort((a, b) => b.$1.compareTo(a.$1));
    for (int i = 0; i < moves.length; i++) {
      moves[i] = scored[i].$2;
    }
  }
}

const List<int> _value0 = [0, 100, 300, 310, 500, 900, 0, 20];

/// Static score in hundredths of a pawn, seen by the side to move.
int evaluate(Position p) {
  final rules = p.rules, map = p.map, sq = p.sq;
  final w = map.w, h = map.h;
  final midX = (w - 1) / 2, midY = (h - 1) / 2;
  int total = 0;
  for (int s = 0; s < sq.length; s++) {
    final c = sq[s];
    if (c == 0 || c == kWallCode) continue;
    final type = typeOf(c), side = sideOf(c);
    final x = s % w, y = s ~/ w;
    final up = side == kWhite ? y : h - 1 - y;
    final centre = ((midX - (x - midX).abs()) + (midY - (y - midY).abs())) * 4;
    int v = _value0[type];
    // A lone king is just another soldier when kings are not royal.
    if (type == kKing && !rules.royal) v = 350;
    if (rules.hitPoints) v = v * (2 + p.hp![s]) ~/ (2 + Rules.maxHp[type]);
    switch (type) {
      case kPawn:
        v += up * (rules.breakthrough ? 12 : 6) + centre ~/ 2;
      case kKing:
        // Stay home, unless the hill or the endgame calls.
        v -= rules.hillTurns > 0 ? 0 : up * 6;
      default:
        v += centre.toInt();
        final enemy = p.kingSquare(1 - side);
        if (enemy >= 0) {
          final far = max((enemy % w - x).abs(), (enemy ~/ w - y).abs());
          v += (8 - far) * 4;
        }
    }
    if (map.terrain[s] == Terrain.water) v -= 10;
    if (map.terrain[s] == Terrain.forest) v += 12;
    total += side == kWhite ? v : -v;
  }
  if (rules.breakAt > 0) {
    total += ((p.morale(kWhite) - p.morale(kBlack)) * 500).round();
  }
  if (rules.hillTurns > 0) {
    const worth = [0, 60, 160, 420, 900];
    total += worth[min(4, p.hold(kWhite))] - worth[min(4, p.hold(kBlack))];
  }
  if (p.reserve != null) {
    for (int t = kPawn; t <= kQueen; t++) {
      total +=
          (p.inReserve(kWhite, t) - p.inReserve(kBlack, t)) *
          (_value0[t] * 9 ~/ 10);
    }
  }
  if (rules.checkGoal > 0) {
    int pressure(int side) {
      final n = p.checksGiven(side);
      return n * n * 700 ~/ rules.checkGoal;
    }

    total += pressure(kWhite) - pressure(kBlack);
  }
  if (rules.territory) {
    final weight = 14 + 40 * p.turns ~/ (rules.roundLimit * 2);
    total += (p.land(kWhite) - p.land(kBlack)) * weight;
  }
  return p.side == kWhite ? total : -total;
}
