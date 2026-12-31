import 'dart:math';

import 'package:flutter/foundation.dart';

import '../engine/ai.dart';
import '../engine/core.dart';
import '../engine/variants.dart';

/// The dice of one attack.
class Roll {
  const Roll({
    required this.attacker,
    required this.defender,
    required this.attackDice,
    required this.attackBonus,
    required this.defendDice,
    required this.defendBonus,
  });

  /// Piece types.
  final int attacker, defender;
  final int attackBonus, defendBonus;

  /// Two dice each, the better one first. Only that one counts.
  final (int, int) attackDice, defendDice;

  int get attack => attackDice.$1 + attackBonus;
  int get defence => defendDice.$1 + defendBonus;
  bool get won => attack > defence;
}

/// One move and what came of it, for the board to animate.
class Beat {
  const Beat(this.before, this.move, {required this.attackWon});

  final Position before;
  final Move move;
  final bool attackWon;
}

class _Snapshot {
  _Snapshot(this.pos, this.trail, this.taken, this.rolls);
  final Position pos;
  final List<Move> trail;
  final List<List<int>> taken;
  final List<Roll?> rolls;
}

/// What the AI needs to think, sent to another isolate.
class _Question {
  const _Question(this.pos, this.level, this.history, this.seed);
  final Position pos;
  final AiLevel level;
  final Set<int> history;
  final int seed;
}

Move _think(_Question q) => chooseMove(
  q.pos,
  depth: q.level.depth,
  ms: q.level.ms,
  noise: q.level.noise,
  history: q.history,
  seed: q.seed,
);

typedef Thinker = Future<Move> Function(
  Position pos,
  AiLevel level,
  Set<int> history,
);

/// Runs one battle: a person against the computer, two people on one device,
/// or the computer against itself.
class BattleController extends ChangeNotifier {
  BattleController({
    required this.variant,
    required this.level,
    this.players = 1,
    this.player = kWhite,
    required this.mode,
    required this.seed,
    this.onFinished,
    this.initialPosition,
    Duration? pause,
    Thinker? thinker,
    Random? dice,
  }) : pause = pause ?? Duration(milliseconds: players == 0 ? 1100 : 800),
       _dice = dice ?? Random(),
       _thinker = thinker ?? _computeMove {
    _begin();
  }

  final Variant variant;
  final AiLevel level;

  /// How many people play: 0, 1 or 2.
  final int players;

  /// The person's side in a one-player battle.
  final int player;
  final ArmyMode mode;
  int seed;

  /// Called once with the winner when a battle ends.
  final void Function(int winner)? onFinished;
  final Position? initialPosition;

  /// Shortest time before the computer moves: long enough to see the last move
  /// land, short enough not to wait. Watching two computers needs a bit more.
  final Duration pause;
  final Random _dice;
  final Thinker _thinker;

  late Position pos;
  Beat? beat;

  /// Every move of the latest turn, to mark on the board. Two in Double March.
  List<Move> trail = const [];

  /// Units each side has captured, by piece type.
  List<List<int>> taken = [[], []];

  /// Last attack roll of each side.
  List<Roll?> rolls = [null, null];

  /// Legal moves of the player, empty while the computer is thinking.
  List<Move> moves = [];

  /// Selected square, or -1. [dropType] is the unit being placed, or 0.
  int selected = -1;
  int dropType = 0;
  bool thinking = false;

  /// Two players in the fog: hide the board until the phone changes hands.
  bool handover = false;

  /// Watching only: the battle can be paused and sped up.
  bool paused = false;
  double speed = 1;

  /// Short news about the last turn, such as a unit lost in the fog.
  String news = '';
  int winner = kNobody;
  String reason = '';

  final List<_Snapshot> _past = [];
  final Map<int, int> _seen = {};

  /// What each side knows in the fog; only the computer needs it.
  List<FogMemory> _memory = [];
  int _battle = 0;
  bool _gone = false;

  bool get over => winner != kNobody;
  bool isHuman(int side) => players == 2 || (players == 1 && side == player);

  /// Whether a person may move now.
  bool get myTurn => !over && !thinking && !handover && isHuman(pos.side);

  /// Taking back would re-roll dice or reveal the fog.
  bool get canUndo =>
      !variant.rules.dice &&
      !variant.rules.fog &&
      !over &&
      !thinking &&
      _past.any((s) => isHuman(s.pos.side));

  bool get inCheck => variant.rules.check && !over && pos.inCheck(pos.side);

  /// Whether leaving now would throw away a person's battle.
  bool get underway => !over && _past.any((s) => isHuman(s.pos.side));

  /// Enemy units in the fog, where [side] last saw them. The computer keeps
  /// the same notes.
  Map<int, int> ghosts(int side) =>
      variant.rules.fog && !over ? _memory[side].ghosts(pos) : const {};

  /// Why the selected unit has no targets, or empty when it has some.
  String get hint {
    if (!myTurn || selected < 0 || targets.isNotEmpty) return '';
    if (selected == pos.locked) return 'This unit already moved this turn';
    if (!variant.rules.check) return 'This unit has no moves';
    final all = <Move>[];
    pos.generate(all);
    if (!all.any((m) => m.from == selected)) return 'This unit has no moves';
    return typeOf(pos.sq[selected]) == kKing
        ? 'The king has no safe square'
        : inCheck
        ? 'This unit cannot stop the check'
        : 'Moving this unit would expose the king';
  }

  static Future<Move> _computeMove(
    Position pos,
    AiLevel level,
    Set<int> history,
  ) => compute(
    _think,
    _Question(pos, level, history, Random().nextInt(1 << 30)),
  );

  void _begin() {
    _battle++;
    pos = initialPosition?.clone() ?? variant.start(seed, mode);
    beat = null;
    trail = const [];
    taken = [[], []];
    rolls = [null, null];
    selected = -1;
    dropType = 0;
    thinking = false;
    handover = false;
    news = '';
    winner = kNobody;
    reason = '';
    _past.clear();
    _seen.clear();
    _memory = [
      for (int side = 0; side < 2; side++) FogMemory(side, pos.sq.length),
    ];
    _remember();
    _nextTurn();
  }

  /// Fights again, with the same armies or new ones.
  void restart({bool newArmies = false}) {
    if (newArmies) seed = Random().nextInt(1 << 30);
    _begin();
    notifyListeners();
  }

  void giveUp() {
    if (over) return;
    _battle++;
    thinking = false;
    final loser = players == 1 ? player : pos.side;
    handover = false;
    _finish(
      1 - loser,
      players == 1
          ? 'You left the field'
          : '${loser == kWhite ? 'White' : 'Black'} left the field',
    );
    notifyListeners();
  }

  /// The next player has the phone and may look.
  void takeOver() {
    handover = false;
    notifyListeners();
  }

  void togglePause() {
    paused = !paused;
    if (!paused && !over && !thinking) _computerTurn(pos.legalMoves());
    notifyListeners();
  }

  void cycleSpeed() {
    speed = speed >= 4 ? .5 : speed * 2;
    notifyListeners();
  }

  // ----------------------------------------------------------------- player

  /// Moves of the selected unit (or the unit being placed), by target square.
  Map<int, List<Move>> get targets {
    final out = <int, List<Move>>{};
    if (!myTurn || (selected < 0 && dropType == 0)) return out;
    for (final m in moves) {
      final match = dropType != 0
          ? m.drop == dropType
          : m.drop == 0 && m.from == selected;
      if (match) out.putIfAbsent(m.to, () => []).add(m);
    }
    return out;
  }

  /// Handles a tap. Returns several moves when the player must choose what a
  /// pawn becomes.
  List<Move> tap(int s) {
    if (!myTurn) return const [];
    final options = targets[s];
    if (options != null) {
      if (options.length > 1) return options;
      playerMove(options.first);
      return const [];
    }
    dropType = 0;
    final c = pos.sq[s];
    final mine = c != 0 && sideOf(c) == pos.side;
    selected = mine && selected != s ? s : -1;
    notifyListeners();
    return const [];
  }

  void chooseDrop(int type) {
    if (!myTurn) return;
    selected = -1;
    final has = moves.any((m) => m.drop == type);
    dropType = dropType == type || !has ? 0 : type;
    notifyListeners();
  }

  void playerMove(Move m) {
    if (!myTurn) return;
    news = '';
    _play(m);
    notifyListeners();
  }

  void undo() {
    if (!canUndo) return;
    _Snapshot s;
    do {
      _forget();
      s = _past.removeLast();
      pos = s.pos;
    } while (!isHuman(pos.side));
    beat = null;
    trail = s.trail;
    taken = s.taken;
    rolls = s.rolls;
    news = '';
    _nextTurn();
    notifyListeners();
  }

  // ------------------------------------------------------------------ rules

  void _play(Move m) {
    final before = pos, me = pos.side;
    bool won = true;
    _past.add(_Snapshot(before, trail, taken, rolls));
    trail = [if (before.locked >= 0) ...trail, m];
    if (variant.rules.dice && m.isAttack) {
      final (a, d) = before.diceBonus(m);
      final roll = Roll(
        attacker: typeOf(before.sq[m.from]),
        defender: typeOf(before.sq[m.to]),
        attackDice: _throw(),
        attackBonus: a,
        defendDice: _throw(),
        defendBonus: d,
      );
      won = roll.won;
      rolls = [...rolls]..[me] = roll;
    }
    pos = before.play(m, attackWins: won);
    beat = Beat(before, m, attackWon: won);
    _count(before, me);
    selected = -1;
    dropType = 0;
    _remember();
    _nextTurn();
  }

  (int, int) _throw() {
    final a = 1 + _dice.nextInt(6), b = 1 + _dice.nextInt(6);
    return (max(a, b), min(a, b));
  }

  /// Works out which unit fell by comparing the losses.
  void _count(Position before, int me) {
    for (int victim = 0; victim < 2; victim++) {
      final worth = pos.lost(victim) - before.lost(victim);
      // Below zero means a promotion, not a loss.
      if (worth <= 0) continue;
      final m = beat!.move;
      final s = victim == me
          ? m.from
          : m.kind == MoveKind.enPassant
          ? m.to + (me == kWhite ? -pos.map.w : pos.map.w)
          : m.to;
      final type = typeOf(before.sq[s]);
      taken = [
        for (int i = 0; i < 2; i++) [...taken[i], if (i == 1 - victim) type],
      ];
      if (variant.rules.fog && victim != me && isHuman(victim)) {
        news =
            'You lost a ${variant.unitName(type).toLowerCase()} '
            'on ${pos.map.name(s)}';
      }
    }
  }

  void _remember() {
    _seen.update(pos.key, (n) => n + 1, ifAbsent: () => 1);
    // Everybody watches every move, as far as they can see it.
    if (variant.rules.fog) {
      for (final m in _memory) {
        m.view(pos);
      }
    }
  }

  void _forget() {
    final n = _seen[pos.key];
    if (n != null) n > 1 ? _seen[pos.key] = n - 1 : _seen.remove(pos.key);
  }

  void _nextTurn() {
    moves = const [];
    if (pos.over) return _finish(pos.winner, pos.reason);
    if (pos.deadPosition) return _finish(kDraw, 'Too few units left to win');
    if (_seen[pos.key]! >= 3 && variant.rules.repetitionEnds) {
      return _finish(
        pos.stallWinner,
        pos.stallReason('The same position came up three times'),
      );
    }
    final legal = pos.legalMoves();
    if (legal.isEmpty) {
      if (pos.inCheck(pos.side)) return _finish(1 - pos.side, 'Checkmate');
      return variant.rules.stalemateLoses
          ? _finish(1 - pos.side, 'The army is trapped and cannot move')
          : _finish(kDraw, 'Stalemate: no legal moves');
    }
    if (!isHuman(pos.side)) {
      _computerTurn(legal);
    } else if (legal.length == 1 && legal.first == Move.pass) {
      news = players == 1
          ? 'You had no moves, so your turn was passed'
          : '${pos.side == kWhite ? 'White' : 'Black'} had no moves and passed';
      _play(Move.pass);
    } else {
      moves = legal;
      handover =
          players == 2 &&
          variant.rules.fog &&
          (_past.isEmpty || _past.last.pos.side != pos.side);
    }
  }

  Future<void> _computerTurn(List<Move> legal) async {
    final battle = _battle, me = pos.side;
    thinking = true;
    // Dice take a moment to read.
    final extra = beat != null && variant.rules.dice && beat!.move.isAttack;
    final wait = Future<void>.delayed(
      (pause + (extra ? pause * .6 : Duration.zero)) * (1 / speed),
    );
    Move m;
    final fog = variant.rules.fog;
    final known = fog ? _memory[me].view(pos) : pos;
    try {
      m = await _thinker(
        known,
        level,
        fog ? _memory[me].aims : {for (final s in _past) s.pos.key},
      );
    } on Exception catch (e) {
      debugPrint('The computer failed to find a move: $e');
      m = legal.first;
    }
    await wait;
    if (_gone || battle != _battle) return;
    thinking = false;
    if (paused) return notifyListeners();
    // In the fog a planned move can turn out to be impossible.
    if (!legal.contains(m)) m = legal[_dice.nextInt(legal.length)];
    if (fog) _memory[me].aims.add(known.play(m).key);
    _play(m);
    notifyListeners();
  }

  void _finish(int who, String why) {
    winner = who;
    reason = why;
    moves = const [];
    selected = -1;
    dropType = 0;
    handover = false;
    onFinished?.call(who);
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}
