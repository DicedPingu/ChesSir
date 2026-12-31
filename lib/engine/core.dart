/// Battle engine: board, rules and move generation. Pure Dart, no Flutter.
///
/// One engine plays every variant. A [Rules] object switches features on, so
/// with everything off except check, castling and double steps it is plain
/// orthodox chess (proven by the perft tests).
library;

import 'dart:math';
import 'dart:typed_data';

const int kPawn = 1, kKnight = 2, kBishop = 3, kRook = 4, kQueen = 5;
const int kKing = 6, kWall = 7;
const int kWhite = 0, kBlack = 1;

/// Values of [Position.winner] besides a side.
const int kNobody = -1, kDraw = 2;

/// Walls are neutral pieces, so they block lines without extra code.
const int kWallCode = kWall | (2 << 3);

int piece(int type, int side) => type | (side << 3);
int typeOf(int code) => code & 7;
int sideOf(int code) => code >> 3;

abstract final class Terrain {
  static const int plain = 0;

  /// Nothing enters or passes.
  static const int mountain = 1;

  /// Entering ends the move; units in it cannot attack.
  static const int water = 2;
  static const int bridge = 3;

  /// Entering ends the move; units in it can only be hit from the next square.
  static const int forest = 4;
  static const int hill = 5;
}

/// Ray directions: N S E W, then NE NW SE SW. North is towards black.
const List<int> _dx = [0, 0, 1, -1, 1, -1, 1, -1];
const List<int> _dy = [1, -1, 0, 0, 1, 1, -1, -1];

class GameMap {
  GameMap(this.w, this.h, [Map<int, int> features = const {}])
    : terrain = Uint8List(w * h),
      stops = Uint8List(w * h) {
    features.forEach((s, t) => terrain[s] = t);
    for (int s = 0; s < size; s++) {
      final t = terrain[s];
      if (t == Terrain.water || t == Terrain.forest) stops[s] = 1;
      if (t == Terrain.hill) hill = s;
    }
    for (int s = 0; s < size; s++) {
      final x = s % w, y = s ~/ w;
      for (int d = 0; d < 8; d++) {
        final ray = <int>[];
        int cx = x + _dx[d], cy = y + _dy[d];
        while (_open(cx, cy)) {
          ray.add(cy * w + cx);
          cx += _dx[d];
          cy += _dy[d];
        }
        rays.add(ray);
      }
      final jumps = <int>[];
      for (final (jx, jy) in const [
        (1, 2),
        (2, 1),
        (2, -1),
        (1, -2),
        (-1, -2),
        (-2, -1),
        (-2, 1),
        (-1, 2),
      ]) {
        if (_open(x + jx, y + jy)) jumps.add((y + jy) * w + x + jx);
      }
      knight.add(jumps);
    }
  }

  final int w, h;
  final Uint8List terrain;

  /// 1 where a sliding unit has to stop.
  final Uint8List stops;

  /// Squares seen from `s` in direction `d` are `rays[s * 8 + d]`, nearest first.
  final List<List<int>> rays = [];
  final List<List<int>> knight = [];
  int hill = -1;

  int get size => w * h;

  bool _open(int x, int y) =>
      x >= 0 &&
      y >= 0 &&
      x < w &&
      y < h &&
      terrain[y * w + x] != Terrain.mountain;

  String name(int s) => '${'abcdefgh'[s % w]}${s ~/ w + 1}';
}

class Rules {
  const Rules({
    this.check = true,
    this.royal = true,
    this.bareKing = true,
    this.stalemateLoses = true,
    this.strongerHolds = true,
    this.castling = false,
    this.doubleStep = false,
    this.promoChoice = false,
    this.breakAt = 0,
    this.hillTurns = 0,
    this.breakthrough = false,
    this.roundLimit = 0,
    this.defenderHolds = false,
    this.quietLimit = 40,
    this.fog = false,
    this.movesPerTurn = 1,
    this.prisoners = false,
    this.checkGoal = 0,
    this.cannons = false,
    this.hitPoints = false,
    this.dice = false,
    this.veterans = false,
    this.territory = false,
    this.landGoal = 0,
  });

  /// Orthodox check, mate and stalemate. When off, kings can simply be taken.
  final bool check;

  /// Losing the king loses the battle.
  final bool royal;

  /// An army with only its king left surrenders, as in medieval chess.
  final bool bareKing;

  /// A trapped army loses instead of drawing. Fewer dead ends that way.
  final bool stalemateLoses;

  /// A battle that stalls goes to the stronger army instead of a draw. The
  /// weaker side has to come out and fight.
  final bool strongerHolds;
  final bool castling;

  /// Pawns may start with two squares, which also enables en passant.
  final bool doubleStep;
  final bool promoChoice;

  /// Army flees after losing this share of its strength (0 = never).
  final double breakAt;

  /// Turns the hill must be held to win (0 = no hill).
  final int hillTurns;

  /// A pawn or knight that survives an enemy turn on the enemy's home rank wins.
  final bool breakthrough;

  /// Battle ends after this many rounds (0 = no limit).
  final int roundLimit;

  /// At the round limit black, the defender, wins.
  final bool defenderHolds;

  /// Moves in a row without a capture or pawn move before the battle stalls.
  final int quietLimit;
  final bool fog;

  /// Units that move each turn. Only the first of them may attack.
  final int movesPerTurn;

  /// Checks that win the battle (0 = only mate counts).
  final int checkGoal;

  /// Rooks move as usual but capture by jumping over exactly one unit.
  final bool cannons;
  final bool prisoners;

  /// Every unit but the pawns has a shield that takes the first hit.
  final bool hitPoints;

  /// Attacks are rolled. A failed one kills the attacker if the target was
  /// guarded; otherwise nothing happens.
  final bool dice;
  final bool veterans;
  final bool territory;

  /// Squares that win at once in a land battle (0 = never).
  final int landGoal;

  /// Whether a battle stalls when the same position comes up three times. A round limit ends those
  /// battles anyway, and failed dice rolls repeat positions by nature.
  bool get repetitionEnds => roundLimit == 0 && !dice;

  // Indexed by piece type.
  static const List<int> maxHp = [0, 1, 2, 2, 2, 2, 2, 0];
  static const List<int> diceStrength = [0, 1, 2, 2, 3, 4, 4];
  static const List<int> strength = [0, 1, 3, 3, 5, 9, 4, 0];
}

enum MoveKind { step, capture, enPassant, castle, doubleStep, drop, pass }

class Move {
  const Move(this.from, this.to, this.kind, {this.promo = 0, this.drop = 0});

  static const Move pass = Move(-1, -1, MoveKind.pass);

  final int from, to;
  final MoveKind kind;

  /// Piece type a pawn turns into, or 0.
  final int promo;

  /// Piece type placed on the board by a drop, or 0.
  final int drop;

  bool get isAttack => kind == MoveKind.capture || kind == MoveKind.enPassant;

  int get code =>
      (from + 1) | (to + 1) << 7 | promo << 14 | drop << 17 | kind.index << 20;

  @override
  bool operator ==(Object other) => other is Move && other.code == code;

  @override
  int get hashCode => code;
}

class Position {
  Position._(
    this.rules,
    this.map,
    this.sq,
    this.stat,
    this.startStrength,
    this.hp,
    this.owner,
    this.reserve,
  );

  factory Position(Rules rules, GameMap map, List<int> squares) {
    final p = Position._(
      rules,
      map,
      Uint8List.fromList(squares),
      Int32List(10),
      Int32List(2),
      rules.hitPoints ? Uint8List(map.size) : null,
      rules.territory ? Uint8List(map.size) : null,
      rules.prisoners ? Uint8List(16) : null,
    );
    p.stat[_king] = p.stat[_king + 1] = -1;
    for (int s = 0; s < map.size; s++) {
      final c = p.sq[s];
      if (c == 0 || c == kWallCode) continue;
      final t = typeOf(c), side = sideOf(c);
      p.startStrength[side] += Rules.strength[t];
      if (t != kKing) p.stat[_units + side]++;
      p.hp?[s] = Rules.maxHp[t];
      if (t == kKing) p.stat[_king + side] = s;
    }
    if (rules.territory) {
      for (int s = 0; s < map.size; s++) {
        final y = s ~/ map.w;
        if (y < 2) p.owner![s] = 1;
        if (y >= map.h - 2) p.owner![s] = 2;
      }
    }
    if (rules.castling && map.w == 8) {
      for (int side = 0; side < 2; side++) {
        final home = side * 56;
        if (p.sq[home + 4] != piece(kKing, side)) continue;
        if (p.sq[home + 7] == piece(kRook, side)) p.castling |= 1 << side * 2;
        if (p.sq[home] == piece(kRook, side)) p.castling |= 2 << side * 2;
      }
    }
    return p;
  }

  /// Orthodox chess from a FEN string (used by the tests).
  factory Position.fromFen(String fen, Rules rules) {
    final parts = fen.split(' ');
    final squares = List<int>.filled(64, 0);
    int x = 0, y = 7;
    for (final ch in parts[0].split('')) {
      if (ch == '/') {
        x = 0;
        y--;
      } else if ('12345678'.contains(ch)) {
        x += int.parse(ch);
      } else {
        final type = ' pnbrqk'.indexOf(ch.toLowerCase());
        final side = ch == ch.toLowerCase() ? kBlack : kWhite;
        squares[y * 8 + x++] = piece(type, side);
      }
    }
    final p = Position(rules, GameMap(8, 8), squares);
    p.side = parts[1] == 'w' ? kWhite : kBlack;
    p.castling = 0;
    for (int i = 0; i < 4; i++) {
      if (parts[2].contains('KQkq'[i])) p.castling |= 1 << i;
    }
    if (parts[3] != '-') {
      p.ep = 'abcdefgh'.indexOf(parts[3][0]) + (int.parse(parts[3][1]) - 1) * 8;
    }
    return p;
  }

  // Offsets into [stat]; each holds a white and a black value.
  static const int _lost = 0, _hold = 2, _checks = 4, _king = 6, _units = 8;

  final Rules rules;
  final GameMap map;
  final Uint8List sq;
  final Int32List stat;
  final Int32List startStrength;

  /// Hit points per square, when the rules use them.
  final Uint8List? hp;

  /// Who claimed each square in a land battle: 0 nobody, 1 white, 2 black.
  final Uint8List? owner;

  /// Prisoners in hand, at `side * 8 + type`.
  final Uint8List? reserve;

  int side = kWhite;
  int movesLeft = 1;

  /// Square of the unit that already moved this turn (Double March).
  int locked = -1;
  int ep = -1;
  int castling = 0;

  /// Moves since the last capture, drop or pawn move.
  int quiet = 0;

  /// Finished turns of either side.
  int turns = 0;
  int winner = kNobody;
  String reason = '';

  bool get over => winner != kNobody;
  int get round => turns ~/ 2 + 1;
  int kingSquare(int side) => stat[_king + side];
  int checksGiven(int side) => stat[_checks + side];
  int hold(int side) => stat[_hold + side];
  int lost(int side) => stat[_lost + side];

  /// Units on the board besides the king.
  int units(int side) => stat[_units + side];
  int inReserve(int side, int type) => reserve?[side * 8 + type] ?? 0;

  /// 1.0 at full strength, 0.0 when the army breaks.
  double morale(int side) =>
      (1 - lost(side) / max(1, startStrength[side] * rules.breakAt)).clamp(
        0,
        1,
      );

  int land(int side) {
    int n = 0;
    for (final o in owner ?? const <int>[]) {
      if (o == side + 1) n++;
    }
    return n;
  }

  /// Strength on the board and in reserve.
  int strength(int side) {
    int n = 0;
    for (final c in sq) {
      if (c != 0 && sideOf(c) == side) n += Rules.strength[typeOf(c)];
    }
    for (int t = kPawn; t <= kQueen; t++) {
      n += inReserve(side, t) * Rules.strength[t];
    }
    return n;
  }

  /// Who gets the field when the battle stalls.
  int get stallWinner {
    if (!rules.strongerHolds) return kDraw;
    final lead = strength(kWhite) - strength(kBlack);
    return lead == 0 ? kDraw : (lead > 0 ? kWhite : kBlack);
  }

  /// Explains [stallWinner] after [cause].
  String stallReason(String cause) => switch (stallWinner) {
    kWhite => '$cause, and White is stronger',
    kBlack => '$cause, and Black is stronger',
    _ => cause,
  };

  /// Full rounds until the battle stalls.
  int get roundsToStall =>
      (rules.quietLimit - quiet + 2 * rules.movesPerTurn - 1) ~/
      (2 * rules.movesPerTurn);

  Position clone() =>
      Position._(
          rules,
          map,
          Uint8List.fromList(sq),
          Int32List.fromList(stat),
          startStrength,
          hp == null ? null : Uint8List.fromList(hp!),
          owner == null ? null : Uint8List.fromList(owner!),
          reserve == null ? null : Uint8List.fromList(reserve!),
        )
        ..side = side
        ..movesLeft = movesLeft
        ..locked = locked
        ..ep = ep
        ..castling = castling
        ..quiet = quiet
        ..turns = turns
        ..winner = winner
        ..reason = reason;

  /// Hash of everything that matters for repetition and the AI's memory.
  int get key {
    int k = 0x2545F491 + side + movesLeft * 2 + castling * 8;
    k = (k ^ (ep + 1)) * 0x100000001b3;
    k = (k ^ (locked + 1)) * 0x100000001b3;
    for (int s = 0; s < sq.length; s++) {
      int v = sq[s];
      if (hp != null) v |= hp![s] << 5;
      if (owner != null) v |= owner![s] << 8;
      k = (k ^ v) * 0x100000001b3;
    }
    if (reserve != null) {
      for (final r in reserve!) {
        k = (k ^ r) * 0x100000001b3;
      }
    }
    k = (k ^ (stat[_hold] | stat[_hold + 1] << 4)) * 0x100000001b3;
    k = (k ^ (stat[_checks] | stat[_checks + 1] << 8)) * 0x100000001b3;
    // The distance to the round limit changes what a position is worth.
    if (rules.roundLimit > 0) k = (k ^ turns) * 0x100000001b3;
    return k ^ (k >>> 29);
  }

  // ---------------------------------------------------------------- attacks

  /// How many units of [by] could hit square [t]. Stops counting at [limit].
  int attackers(int t, int by, [int limit = 99]) {
    int n = 0;
    final terrain = map.terrain, stops = map.stops;
    final cover = terrain[t] == Terrain.forest;
    for (int d = 0; d < 8; d++) {
      final ray = map.rays[t * 8 + d];
      for (int i = 0; i < ray.length; i++) {
        final s = ray[i];
        final c = sq[s];
        if (c == 0) {
          if (cover || stops[s] != 0) break;
          continue;
        }
        if (c >> 3 == by && terrain[s] != Terrain.water) {
          final hit = switch (c & 7) {
            kQueen => true,
            kRook => d < 4 && !rules.cannons,
            kBishop => d >= 4,
            kKing => i == 0,
            // The pawn stands on the far side of its own forward diagonal.
            kPawn => i == 0 && (by == kWhite ? d >= 6 : d == 4 || d == 5),
            _ => false,
          };
          if (hit && ++n >= limit) return n;
        }
        if (rules.cannons && d < 4) {
          final behind = _nextUnit(ray, i + 1);
          if (behind >= 0 && sq[behind] == piece(kRook, by) && ++n >= limit) {
            return n;
          }
        }
        break;
      }
    }
    if (!cover) {
      final code = piece(kKnight, by);
      for (final s in map.knight[t]) {
        if (sq[s] == code && terrain[s] != Terrain.water && ++n >= limit) {
          return n;
        }
      }
    }
    return n;
  }

  /// First occupied square on [ray] from index [i], or -1.
  int _nextUnit(List<int> ray, int i) {
    for (; i < ray.length; i++) {
      if (sq[ray[i]] != 0) return ray[i];
    }
    return -1;
  }

  bool inCheck(int who) {
    final k = kingSquare(who);
    return k >= 0 && attackers(k, 1 - who, 1) > 0;
  }

  /// Dice bonuses (attacker, defender) for an attack.
  (int, int) diceBonus(Move m) {
    final me = side;
    final support = min(2, max(0, attackers(m.to, me) - 1));
    final guards = min(2, attackers(m.to, 1 - me));
    return (
      Rules.diceStrength[typeOf(sq[m.from])] + 1 + support,
      Rules.diceStrength[typeOf(sq[m.to])] + guards,
    );
  }

  /// Chance that an attack succeeds. Both sides roll two dice and keep the
  /// better one; the attacker's die + bonus must be higher. Two dice leave less
  /// to luck than one.
  double winChance(Move m) {
    if (!rules.dice || !m.isAttack) return 1;
    final (a, d) = diceBonus(m);
    int wins = 0;
    for (int i = 1; i <= 6; i++) {
      for (int j = 1; j <= 6; j++) {
        // A best die of i comes up in 2i - 1 of 36 rolls.
        if (i + a > j + d) wins += (2 * i - 1) * (2 * j - 1);
      }
    }
    return wins / (36 * 36);
  }

  // -------------------------------------------------------- move generation

  /// Moves that follow the way units move. May leave the own king in check.
  void generate(List<Move> out, {bool attacksOnly = false}) {
    final me = side;
    final mid = rules.movesPerTurn > 1 && locked >= 0;
    if (mid && attacksOnly) return;
    for (int s = 0; s < sq.length; s++) {
      final c = sq[s];
      if (c == 0 || c >> 3 != me || (mid && s == locked)) continue;
      switch (c & 7) {
        case kPawn:
          _pawn(out, s, attacksOnly);
        case kKnight:
          for (final t in map.knight[s]) {
            _hop(out, s, t, 2, attacksOnly);
          }
        case kKing:
          for (int d = 0; d < 8; d++) {
            final ray = map.rays[s * 8 + d];
            if (ray.isNotEmpty) _hop(out, s, ray[0], 1, attacksOnly);
          }
          if (castling != 0 && !attacksOnly) _castle(out, s);
        case final type:
          final first = type == kBishop ? 4 : 0;
          final last = type == kRook ? 4 : 8;
          for (int d = first; d < last; d++) {
            _slide(out, s, d, type, attacksOnly);
          }
      }
    }
    if (!attacksOnly && reserve != null) _drops(out);
    if (mid) out.removeWhere((m) => m.isAttack);
  }

  bool _canHit(int s, int t, int distance) =>
      sideOf(sq[t]) == 1 - side &&
      map.terrain[s] != Terrain.water &&
      (distance == 1 || map.terrain[t] != Terrain.forest);

  void _hop(List<Move> out, int s, int t, int distance, bool attacksOnly) {
    if (sq[t] == 0) {
      if (!attacksOnly) out.add(Move(s, t, MoveKind.step));
    } else if (_canHit(s, t, distance)) {
      out.add(Move(s, t, MoveKind.capture));
    }
  }

  void _slide(List<Move> out, int s, int d, int type, bool attacksOnly) {
    final ray = map.rays[s * 8 + d];
    for (int i = 0; i < ray.length; i++) {
      final t = ray[i];
      if (sq[t] == 0) {
        if (!attacksOnly) out.add(Move(s, t, MoveKind.step));
        if (map.stops[t] != 0) return;
        continue;
      }
      if (sq[t] == kWallCode) {
        // Only the attacker's rooks breach; the fort keeps its own walls.
        if (type == kRook && side == kWhite) {
          out.add(Move(s, t, MoveKind.capture));
        }
      } else if (rules.cannons && type == kRook) {
        final behind = _nextUnit(ray, i + 1);
        if (behind >= 0 && _canHit(s, behind, 2)) {
          out.add(Move(s, behind, MoveKind.capture));
        }
      } else if (_canHit(s, t, i + 1)) {
        out.add(Move(s, t, MoveKind.capture));
      }
      return;
    }
  }

  void _pawn(List<Move> out, int s, bool attacksOnly) {
    final north = side == kWhite;
    final ahead = map.rays[s * 8 + (north ? 0 : 1)];
    if (ahead.isNotEmpty && sq[ahead[0]] == 0) {
      final last = _lastRank(ahead[0]);
      if (!attacksOnly || last) _pawnMove(out, s, ahead[0], MoveKind.step);
      if (!attacksOnly &&
          rules.doubleStep &&
          s ~/ map.w == (north ? 1 : map.h - 2) &&
          ahead.length > 1 &&
          sq[ahead[1]] == 0) {
        out.add(Move(s, ahead[1], MoveKind.doubleStep));
      }
    }
    for (int d = north ? 4 : 6, end = d + 2; d < end; d++) {
      final ray = map.rays[s * 8 + d];
      if (ray.isEmpty) continue;
      final t = ray[0];
      if (t == ep) {
        out.add(Move(s, t, MoveKind.enPassant));
      } else if (sq[t] != 0 && _canHit(s, t, 1)) {
        _pawnMove(out, s, t, MoveKind.capture);
      }
    }
  }

  bool _lastRank(int t) => t ~/ map.w == (side == kWhite ? map.h - 1 : 0);

  void _pawnMove(List<Move> out, int s, int t, MoveKind kind) {
    if (!_lastRank(t)) {
      out.add(Move(s, t, kind));
      return;
    }
    out.add(Move(s, t, kind, promo: kQueen));
    if (rules.promoChoice) {
      out.add(Move(s, t, kind, promo: kKnight));
      out.add(Move(s, t, kind, promo: kRook));
      out.add(Move(s, t, kind, promo: kBishop));
    }
  }

  void _castle(List<Move> out, int s) {
    final rights = castling >> side * 2;
    if (rights & 3 == 0 || attackers(s, 1 - side, 1) > 0) return;
    if (rights & 1 != 0 &&
        sq[s + 1] == 0 &&
        sq[s + 2] == 0 &&
        attackers(s + 1, 1 - side, 1) == 0) {
      out.add(Move(s, s + 2, MoveKind.castle));
    }
    if (rights & 2 != 0 &&
        sq[s - 1] == 0 &&
        sq[s - 2] == 0 &&
        sq[s - 3] == 0 &&
        attackers(s - 1, 1 - side, 1) == 0) {
      out.add(Move(s, s - 2, MoveKind.castle));
    }
  }

  /// Whether [side] may place prisoners on square [s]: anywhere but the enemy's
  /// first two ranks.
  bool inDropZone(int s) {
    final y = side == kWhite ? s ~/ map.w : map.h - 1 - s ~/ map.w;
    return y < map.h - 2;
  }

  void _drops(List<Move> out) {
    for (int type = kPawn; type <= kQueen; type++) {
      if (inReserve(side, type) == 0) continue;
      for (int s = 0; s < sq.length; s++) {
        if (sq[s] == 0 && map.terrain[s] != Terrain.mountain && inDropZone(s)) {
          out.add(Move(-1, s, MoveKind.drop, drop: type));
        }
      }
    }
  }

  /// All moves the player may choose from. Empty only when the battle is over
  /// by mate or stalemate; otherwise a stuck side gets [Move.pass].
  List<Move> legalMoves() {
    if (over) return [];
    final out = <Move>[];
    generate(out);
    if (rules.check) {
      final me = side;
      out.removeWhere((m) => play(m).inCheck(me));
    } else if (out.isEmpty) {
      out.add(Move.pass);
    }
    return out;
  }

  // ------------------------------------------------------------ playing moves

  /// The position after [m]. With dice rules [attackWins] is the roll's result.
  Position play(Move m, {bool attackWins = true}) =>
      clone().._apply(m, attackWins);

  void _apply(Move m, bool attackWins) {
    final me = side, from = m.from, to = m.to;
    ep = -1;
    quiet++;
    switch (m.kind) {
      case MoveKind.pass:
        break;
      case MoveKind.drop:
        sq[to] = piece(m.drop, me);
        hp?[to] = Rules.maxHp[m.drop];
        stat[_units + me]++;
        reserve![me * 8 + m.drop]--;
        quiet = 0;
      case MoveKind.castle:
        _walk(from, to);
        final right = to > from;
        _walk(right ? to + 1 : to - 2, right ? to - 1 : to + 1);
      case MoveKind.enPassant:
        _kill(to + (me == kWhite ? -map.w : map.w));
        _walk(from, to);
      case MoveKind.doubleStep:
        ep = (from + to) ~/ 2;
        quiet = 0;
        _walk(from, to);
      case MoveKind.step:
        if (typeOf(sq[from]) == kPawn) quiet = 0;
        _walk(from, to, promo: m.promo);
      case MoveKind.capture:
        if (rules.dice && !attackWins) {
          if (attackers(to, 1 - me, 1) > 0) _kill(from);
        } else if (rules.hitPoints && hp![to] > 1) {
          hp![to]--;
          quiet = 0;
        } else {
          _kill(to);
          _walk(from, to, promo: m.promo);
          final t = typeOf(sq[to]);
          if (rules.veterans && t < kQueen) sq[to] = piece(t + 1, me);
        }
    }
    if (castling != 0) {
      _dropCastling(from);
      _dropCastling(to);
    }
    if (rules.breakAt > 0 && !over) {
      for (int s = 0; s < 2; s++) {
        if (stat[_lost + s] >= startStrength[s] * rules.breakAt) {
          _finish(
            1 - s,
            '${s == kWhite ? 'White' : 'Black'} army broke and fled',
          );
        }
      }
    }
    if (--movesLeft <= 0) {
      _endTurn(me);
    } else {
      locked = to;
    }
    if (!over && quiet >= rules.quietLimit) {
      _finish(stallWinner, stallReason('Neither army made progress'));
    }
  }

  void _endTurn(int me) {
    if (rules.hillTurns > 0) {
      final c = sq[map.hill];
      stat[_hold + me] = c != 0 && sideOf(c) == me ? stat[_hold + me] + 1 : 0;
      if (!over && stat[_hold + me] >= rules.hillTurns) {
        _finish(me, 'Held the hill for ${rules.hillTurns} turns');
      }
    }
    if (rules.checkGoal > 0 && inCheck(1 - me)) {
      if (++stat[_checks + me] >= rules.checkGoal && !over) {
        _finish(me, 'Gave check ${rules.checkGoal} times');
      }
    }
    if (rules.landGoal > 0 && !over && land(me) >= rules.landGoal) {
      _finish(me, 'Rules ${land(me)} squares');
    }
    side = 1 - me;
    movesLeft = rules.movesPerTurn;
    locked = -1;
    turns++;
    if (rules.breakthrough && !over) {
      final home = side == kWhite ? (map.h - 1) * map.w : 0;
      for (int s = home; s < home + map.w; s++) {
        final c = sq[s];
        // A pawn that got here is a queen by now, and nobody starts with one.
        if (c == piece(kKnight, side) || c == piece(kQueen, side)) {
          _finish(side, '${side == kWhite ? 'White' : 'Black'} broke through');
          break;
        }
      }
    }
    if (!over && rules.roundLimit > 0 && turns >= rules.roundLimit * 2) {
      if (rules.defenderHolds) {
        _finish(kBlack, 'The fort held out');
      } else {
        final w = land(kWhite), b = land(kBlack);
        final score = '${max(w, b)} squares to ${min(w, b)}';
        _finish(
          w == b ? kDraw : (w > b ? kWhite : kBlack),
          w == b ? 'Land split evenly' : 'More land, $score',
        );
      }
    }
  }

  void _finish(int who, String why) {
    winner = who;
    reason = why;
  }

  void _dropCastling(int s) {
    castling &= switch (s) {
      4 => ~3,
      7 => ~1,
      0 => ~2,
      60 => ~12,
      63 => ~4,
      56 => ~8,
      _ => 15,
    };
  }

  /// Removes the unit on [s] and hands out whatever the rules give for it.
  void _kill(int s) {
    final c = sq[s];
    sq[s] = 0;
    quiet = 0;
    if (c == kWallCode || c == 0) return;
    final type = typeOf(c), victim = sideOf(c);
    hp?[s] = 0;
    stat[_lost + victim] += Rules.strength[type];
    if (s == map.hill) stat[_hold + victim] = 0;
    if (type == kKing) {
      stat[_king + victim] = -1;
      if (rules.royal) {
        _finish(
          1 - victim,
          '${victim == kWhite ? 'White' : 'Black'} king fell',
        );
      }
      return;
    }
    if (reserve != null) reserve![(1 - victim) * 8 + type]++;
    if (--stat[_units + victim] == 0 &&
        rules.bareKing &&
        rules.royal &&
        !over &&
        !_canRefill(victim)) {
      _finish(
        1 - victim,
        '${victim == kWhite ? 'White' : 'Black'} has only a king left',
      );
    }
  }

  /// Whether [side] can still bring in a unit from its reserve.
  bool _canRefill(int side) {
    for (int t = kPawn; t <= kQueen; t++) {
      if (inReserve(side, t) > 0) return true;
    }
    return false;
  }

  void _walk(int from, int to, {int promo = 0}) {
    final c = sq[from], me = sideOf(c);
    sq[from] = 0;
    sq[to] = promo == 0 ? c : piece(promo, me);
    if (hp != null) {
      hp![to] = promo == 0 ? hp![from] : Rules.maxHp[promo];
      hp![from] = 0;
    }
    if (typeOf(c) == kKing) stat[_king + me] = to;
    if (promo != 0 && rules.breakAt > 0) {
      // A promotion lifts morale, so losing the new unit is not a double blow.
      stat[_lost + me] -= Rules.strength[promo] - Rules.strength[kPawn];
    }
    if (rules.territory) {
      for (final s in path(from, to)) {
        owner![s] = me + 1;
      }
    }
  }

  /// Squares crossed from [from] to [to], ending on [to]. Knights only land.
  List<int> path(int from, int to) {
    final w = map.w;
    final dx = to % w - from % w, dy = to ~/ w - from ~/ w;
    final n = max(dx.abs(), dy.abs());
    if (dx != 0 && dy != 0 && dx.abs() != dy.abs()) return [to];
    return [for (int i = 1; i <= n; i++) from + dx.sign * i + dy.sign * i * w];
  }

  /// True when no side can ever mate.
  bool get deadPosition {
    if (!rules.check ||
        rules.prisoners ||
        rules.hillTurns > 0 ||
        rules.checkGoal > 0 ||
        rules.roundLimit > 0) {
      return false;
    }
    int minors = 0;
    for (final c in sq) {
      if (c == 0 || typeOf(c) == kKing) continue;
      final t = typeOf(c);
      if (t != kKnight && t != kBishop) return false;
      if (++minors > 1) return false;
    }
    return true;
  }

  // --------------------------------------------------------------------- fog

  /// Squares [who] can see: next to, or in reach of, its units.
  Uint8List visibleTo(int who) {
    final seen = Uint8List(sq.length);
    for (int s = 0; s < sq.length; s++) {
      final c = sq[s];
      if (c == 0 || sideOf(c) != who) continue;
      final x = s % map.w, y = s ~/ map.w;
      for (int d = 0; d < 9; d++) {
        final nx = x + (d < 8 ? _dx[d] : 0), ny = y + (d < 8 ? _dy[d] : 0);
        if (nx >= 0 && ny >= 0 && nx < map.w && ny < map.h) {
          seen[ny * map.w + nx] = 1;
        }
      }
      final type = typeOf(c);
      if (type == kKnight) {
        for (final t in map.knight[s]) {
          seen[t] = 1;
        }
      } else if (type >= kBishop && type <= kQueen) {
        final first = type == kBishop ? 4 : 0, last = type == kRook ? 4 : 8;
        for (int d = first; d < last; d++) {
          for (final t in map.rays[s * 8 + d]) {
            seen[t] = 1;
            if (sq[t] != 0 || map.stops[t] != 0) break;
          }
        }
      }
    }
    return seen;
  }
}

/// What one side knows in the fog: the units it sees now, plus enemy units
/// where it last saw them.
class FogMemory {
  FogMemory(this.who, int size) : _last = Uint8List(size);

  final int who;
  final Uint8List _last;

  /// Positions this side already played for, so it does not shuffle forever.
  final Set<int> aims = {};

  /// Remembered enemy units on squares [who] cannot see in [p], by square.
  Map<int, int> ghosts(Position p) {
    final seen = p.visibleTo(who), known = view(p);
    return {
      for (int s = 0; s < seen.length; s++)
        if (seen[s] == 0 && known.sq[s] != 0) s: known.sq[s],
    };
  }

  /// Looks at [p] and returns it the way [who] imagines it.
  Position view(Position p) {
    final seen = p.visibleTo(who), foe = 1 - who;
    final view = p.clone();
    final hidden = List<int>.filled(8, 0);
    for (int s = 0; s < seen.length; s++) {
      final c = p.sq[s];
      final enemy = c != 0 && sideOf(c) == foe;
      if (seen[s] == 1) {
        _last[s] = enemy ? c : 0;
      } else if (enemy) {
        hidden[typeOf(c)]++;
        view.sq[s] = 0;
        if (typeOf(c) == kKing) view.stat[Position._king + foe] = -1;
      }
    }
    for (int s = 0; s < seen.length; s++) {
      if (seen[s] == 1 || _last[s] == 0) continue;
      final type = typeOf(_last[s]);
      if (hidden[type]-- <= 0) {
        // It showed up somewhere else, or it is dead.
        _last[s] = 0;
        continue;
      }
      view.sq[s] = _last[s];
      if (type == kKing) view.stat[Position._king + foe] = s;
    }
    return view;
  }
}

/// Counts leaf positions. Matching the published numbers proves the rules.
int perft(Position p, int depth) {
  if (depth == 0) return 1;
  int n = 0;
  final moves = <Move>[];
  p.generate(moves);
  for (final m in moves) {
    final next = p.play(m);
    if (!next.inCheck(p.side)) n += perft(next, depth - 1);
  }
  return n;
}
