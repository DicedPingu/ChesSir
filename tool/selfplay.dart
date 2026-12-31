// ignore_for_file: avoid_print
// AI against itself, to find broken or dull variants before a person does.
//
// Run: dart run tool/selfplay.dart [seconds] [variant ids...]
//
// Stops after [seconds] and reports what it has, so it never hangs. Columns:
//   white/black/draw  even match, depth 2 against depth 2
//   rounds            10th percentile / median / 90th percentile
//   swing             average number of times the lead changed hands
//   back              share of wins by a side that was clearly behind before
//   moves             average number of moves to choose from
//   skill             score of the Normal level against Easy: 50% means playing
//                     better is pointless
//   misses            targets it fails. A good battle meets all of them: each
//                     side wins 40-60% of decided games, at most 20% draws,
//                     skill 70% or more, a median of 12-45 rounds, and 25% or
//                     more wins from behind. Needs 40+ games to mean much.
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:chessir/engine/ai.dart';
import 'package:chessir/engine/core.dart';
import 'package:chessir/engine/variants.dart';

typedef Result = ({
  int winner,
  int rounds,
  String reason,
  int swings,
  bool comeback,
  double moves,
});

/// How deep a player looks, and how much it misjudges moves.
typedef Brain = ({int depth, int noise});

const Brain steady = (depth: 2, noise: 8);
final Brain normal = (depth: AiLevel.normal.depth, noise: AiLevel.normal.noise);
final Brain easy = (depth: AiLevel.easy.depth, noise: AiLevel.easy.noise);

/// Plays one battle between a [white] and a [black] brain.
Result playOne(int variant, int seed, Brain white, Brain black) {
  final v = variants[variant], r = Random(seed);
  Position p = v.start(seed);
  final seen = <int, int>{};
  // Score in pawns from white's side after every turn.
  final scores = <double>[];
  final memory = [for (int i = 0; i < 2; i++) FogMemory(i, p.sq.length)];
  int choices = 0, plies = 0;

  Result end(int winner, String reason) {
    int swings = 0, leader = 0;
    for (final s in scores) {
      final now = s > 1 ? 1 : (s < -1 ? -1 : 0);
      if (now != 0 && now != leader) {
        if (leader != 0) swings++;
        leader = now;
      }
    }
    final worst = switch (winner) {
      kWhite => scores.fold(0.0, min),
      kBlack => -scores.fold(0.0, max),
      _ => 0.0,
    };
    return (
      winner: winner,
      rounds: p.round,
      reason: reason,
      swings: swings,
      comeback: worst < -2,
      moves: choices / max(1, plies),
    );
  }

  while (true) {
    if (p.over) return end(p.winner, p.reason);
    if (p.deadPosition) return end(kDraw, 'Too few units');
    final key = p.key;
    seen[key] = (seen[key] ?? 0) + 1;
    if (seen[key]! >= 3 && p.rules.repetitionEnds) {
      return end(p.stallWinner, 'Repetition');
    }
    final legal = p.legalMoves();
    if (legal.isEmpty) {
      if (p.inCheck(p.side)) return end(1 - p.side, 'Checkmate');
      return p.rules.stalemateLoses
          ? end(1 - p.side, 'Trapped')
          : end(kDraw, 'Stalemate');
    }
    choices += legal.length;
    plies++;
    final fog = p.rules.fog, mind = memory[p.side];
    final known = fog ? mind.view(p) : p;
    Move m = chooseMove(
      known,
      depth: (p.side == kWhite ? white : black).depth,
      ms: 400,
      noise: (p.side == kWhite ? white : black).noise,
      seed: r.nextInt(1 << 30),
      history: fog ? mind.aims : seen.keys.toSet(),
    );
    if (!legal.contains(m)) m = legal[r.nextInt(legal.length)];
    if (fog) mind.aims.add(known.play(m).key);
    p = p.play(m, attackWins: r.nextDouble() < p.winChance(m));
    if (fog) {
      for (final m in memory) {
        m.view(p);
      }
    }
    scores.add(evaluate(p) / (p.side == kWhite ? 100 : -100));
  }
}

Future<void> main(List<String> args) async {
  final seconds = args.isNotEmpty ? int.parse(args[0]) : 60;
  final ids = args.length > 1
      ? [for (final a in args.skip(1)) int.parse(a)]
      : [for (final v in variants) v.id];
  final even = {for (final id in ids) id - 1: <Result>[]};
  final skill = {for (final id in ids) id - 1: <double>[]};
  // New armies on every run, so that two runs are twice the evidence.
  final base = DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000;
  final clock = Stopwatch()..start();
  int next = 0;

  // Round after round over all variants: two even games, one skill game.
  Future<void> work() async {
    while (clock.elapsed.inSeconds < seconds) {
      final job = next++;
      final v = ids[job % ids.length] - 1, round = job ~/ ids.length;
      if (round % 3 < 2) {
        even[v]!.add(
          await Isolate.run(() => playOne(v, base + round, steady, steady)),
        );
      } else {
        final strongIsWhite = round ~/ 3 % 2 == 0;
        final r = await Isolate.run(
          () => strongIsWhite
              ? playOne(v, base + round, normal, easy)
              : playOne(v, base + round, easy, normal),
        );
        skill[v]!.add(
          r.winner == kDraw
              ? .5
              : (r.winner == kWhite) == strongIsWhite
              ? 1
              : 0,
        );
      }
    }
  }

  // Leave some cores for the desktop.
  await Future.wait([
    for (int i = 0; i < max(1, Platform.numberOfProcessors - 2); i++) work(),
  ]);

  double mean(Iterable<num> xs) =>
      xs.isEmpty ? double.nan : xs.fold(0.0, (a, b) => a + b) / xs.length;
  String percent(double x) => x.isNaN ? '-' : '${(x * 100).round()}%';
  print(
    '${clock.elapsed.inSeconds}s\n${'variant'.padRight(23)} '
    'white/black/draw  rounds     swing  back  moves  skill       misses          endings',
  );
  for (final e in even.entries) {
    final v = variants[e.key], games = e.value;
    if (games.isEmpty) continue;
    int count(int w) => games.where((r) => r.winner == w).length;
    final rounds = [for (final r in games) r.rounds]..sort();
    int at(double q) => rounds[((rounds.length - 1) * q).round()];
    final why = <String, int>{};
    for (final r in games) {
      final short = r.reason
          .replaceAll(RegExp(r', .*'), '')
          .replaceAll(RegExp('White |Black '), '');
      why[short] = (why[short] ?? 0) + 1;
    }
    final won = games.where((r) => r.winner != kDraw);
    final s = skill[e.key]!;
    final white = count(0) / max(1, won.length);
    final back = mean(won.map((r) => r.comeback ? 1 : 0));
    final misses = [
      if (white < .4 || white > .6) 'fair',
      if (count(2) / games.length > .2) 'decisive',
      if (mean(s) < .7) 'skill',
      if (at(.5) < 12 || at(.5) > 45) 'length',
      if (back < .25) 'comebacks',
    ];
    print(
      '${'${v.id} ${v.name}'.padRight(23)} '
      '${'${count(0)}/${count(1)}/${count(2)}'.padRight(16)}  '
      '${'${at(.1)}/${at(.5)}/${at(.9)}'.padRight(9)}  '
      '${mean(games.map((r) => r.swings)).toStringAsFixed(1).padLeft(5)}  '
      '${percent(back).padLeft(4)}  '
      '${mean(games.map((r) => r.moves)).round().toString().padLeft(5)}  '
      '${'${percent(mean(s))} of ${s.length}'.padRight(10)}  '
      '${(misses.isEmpty ? '-' : misses.join('+')).padRight(14)}  '
      '${why.entries.map((e) => '${e.key} ${e.value}').join(', ')}',
    );
  }
}
