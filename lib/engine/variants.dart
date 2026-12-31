/// The 17 chessboard battlefields, their rules, and optional test formations.
library;

import 'dart:math';

import 'core.dart';

enum ArmyMode {
  scenario('Scenario'),
  random('Random armies (test only)'),
  mirror('Mirrored armies (test only)'),
  standard('Standard');

  const ArmyMode(this.label);
  final String label;
}

/// How strong an army is. Strength is shared between pawns and officers, so
/// two armies with the same [points] differ in make-up but not in worth.
class Army {
  const Army(
    this.points,
    this.minPawns,
    this.maxPawns, {
    this.maxQueens = 1,
    this.bishops = 0,
    this.rooks = 0,
  });

  final int points, minPawns, maxPawns, maxQueens;

  /// Fewest bishops and rooks, for variants built around them.
  final int bishops, rooks;

  /// Every mix of units that is worth exactly [points].
  List<List<int>> mixes(int width) {
    final out = <List<int>>[];
    for (int pawns = minPawns; pawns <= maxPawns; pawns++) {
      for (int n = 0; n <= 3; n++) {
        for (int b = bishops; b <= 2; b++) {
          for (int r = rooks; r <= 2; r++) {
            for (int q = 0; q <= maxQueens; q++) {
              if (pawns + 3 * n + 3 * b + 5 * r + 9 * q != points) continue;
              if (n + b + r + q + 1 + pawns > width * 2) continue;
              if (pawns > width) continue;
              out.add([0, pawns, n, b, r, q]);
            }
          }
        }
      }
    }
    return out;
  }
}

class Variant {
  const Variant({
    required this.id,
    required this.name,
    required this.twist,
    required this.goal,
    required this.details,
    required this.w,
    required this.h,
    required this.scenario,
    required this.scenarioTip,
    required this.rules,
    required this.army,
    this.defenders,
    this.features,
  });

  final int id;
  final String name;

  /// One line for the menu.
  final String twist;

  /// How the battle is won.
  final String goal;

  /// Rules beyond plain chess.
  final List<String> details;
  final int w, h;

  /// The fixed battlefield, written from Black's back rank to White's.
  /// Uppercase pieces are White and lowercase pieces are Black.
  /// An empty square is '.', mountain '^', water '~', bridge '=',
  /// forest '*', hill '+', and wall '#'.
  final List<String> scenario;
  final String scenarioTip;
  final Rules rules;
  final Army army;

  /// Black's army when it differs from white's.
  final Army? defenders;

  /// Terrain (or walls) for generated test and campaign battles.
  final Map<int, int> Function(Random r)? features;

  List<ArmyMode> get armyModes => [
    ArmyMode.scenario,
    if (w == 8 && h == 8) ArmyMode.standard,
  ];

  String unitName(int type) => rules.cannons && type == kRook
      ? 'Cannon'
      : const ['', 'Pawn', 'Knight', 'Bishop', 'Rook', 'Queen', 'King'][type];

  /// Builds the battle for [seed]. The default scenario uses a fixed formation.
  Position start(int seed, [ArmyMode mode = ArmyMode.scenario]) {
    if (mode == ArmyMode.scenario) return _startScenario();

    final r = Random(seed);
    final mapSeed = mode == ArmyMode.random || mode == ArmyMode.mirror
        ? seed
        : id;
    final cells = features?.call(Random(mapSeed)) ?? const <int, int>{};
    final map = GameMap(w, h, {
      for (final e in cells.entries)
        if (e.value != kWallCode) e.key: e.value,
    });
    final walls = [
      for (final e in cells.entries)
        if (e.value == kWallCode) e.key,
    ];
    Position? best;
    int bestThreats = 1 << 30;
    // Redeal until nobody can take anything on the first move, and both sides
    // have room to move.
    for (int i = 0; i < 300 && bestThreats > 0; i++) {
      final squares = List<int>.filled(w * h, 0);
      for (final s in walls) {
        squares[s] = kWallCode;
      }
      if (mode == ArmyMode.standard) {
        const back = [
          kRook,
          kKnight,
          kBishop,
          kQueen,
          kKing,
          kBishop,
          kKnight,
          kRook,
        ];
        for (int x = 0; x < 8; x++) {
          squares[x] = piece(back[x], kWhite);
          squares[8 + x] = piece(kPawn, kWhite);
          squares[48 + x] = piece(kPawn, kBlack);
          squares[56 + x] = piece(back[x], kBlack);
        }
      } else {
        final white = _deploy(army, r);
        final black = mode == ArmyMode.mirror
            ? white
            : _deploy(defenders ?? army, r);
        white.forEach((s, t) => squares[s] = piece(t, kWhite));
        black.forEach(
          (s, t) => squares[(h - 1 - s ~/ w) * w + s % w] = piece(t, kBlack),
        );
      }
      final p = Position(rules, map, squares);
      final threats = _threats(p);
      if (threats < bestThreats) {
        bestThreats = threats;
        best = p;
      }
      if (mode == ArmyMode.standard) break;
    }
    return best!;
  }

  Position _startScenario() {
    if (scenario.length != h || scenario.any((rank) => rank.length != w)) {
      throw FormatException('$name: expected a $w×$h scenario');
    }

    final squares = List<int>.filled(w * h, 0);
    final terrain = <int, int>{};
    for (int row = 0; row < h; row++) {
      for (int x = 0; x < w; x++) {
        final square = (h - 1 - row) * w + x;
        final symbol = scenario[row][x];
        switch (symbol) {
          case '.':
            break;
          case '#':
            squares[square] = kWallCode;
          case '^':
            terrain[square] = Terrain.mountain;
          case '~':
            terrain[square] = Terrain.water;
          case '=':
            terrain[square] = Terrain.bridge;
          case '*':
            terrain[square] = Terrain.forest;
          case '+':
            terrain[square] = Terrain.hill;
          default:
            final lower = symbol.toLowerCase();
            final type = '.pnbrqk'.indexOf(lower);
            if (type < 1) {
              throw FormatException('$name: unknown scenario symbol $symbol');
            }
            squares[square] = piece(type, symbol == lower ? kBlack : kWhite);
        }
      }
    }
    return Position(rules, GameMap(w, h, terrain), squares);
  }

  /// Builds a repeatable battle from campaign armies instead of dealing units.
  Position startWithArmies(List<int> white, List<int> black) {
    final cells = features?.call(Random(id)) ?? const <int, int>{};
    final map = GameMap(w, h, {
      for (final e in cells.entries)
        if (e.value != kWallCode) e.key: e.value,
    });
    final squares = List<int>.filled(w * h, 0);
    for (final e in cells.entries) {
      if (e.value == kWallCode) squares[e.key] = kWallCode;
    }

    void deploy(List<int> army, int side) {
      if (army.where((type) => type == kKing).length != 1 ||
          army.any((type) => type < kPawn || type > kKing)) {
        throw ArgumentError(
          'Each campaign army must contain one king and valid units.',
        );
      }
      final pawns = army.where((type) => type == kPawn).toList();
      final officers = army
          .where((type) => type != kPawn && type != kKing)
          .toList();
      if (pawns.length > w || officers.length + 1 > w) {
        throw ArgumentError('Campaign army does not fit on this battle board.');
      }
      final home = side == kWhite ? 0 : h - 1;
      final front = side == kWhite ? 1 : h - 2;
      final kingX = w ~/ 2;
      squares[home * w + kingX] = piece(kKing, side);
      final freeFiles = [
        for (int x = 0; x < w; x++)
          if (x != kingX) x,
      ];
      for (int i = 0; i < officers.length; i++) {
        squares[home * w + freeFiles[i]] = piece(officers[i], side);
      }
      for (int i = 0; i < pawns.length; i++) {
        squares[front * w + i] = piece(kPawn, side);
      }
    }

    deploy(white, kWhite);
    deploy(black, kBlack);
    return Position(rules, map, squares);
  }

  /// How unfair a start is: units that can be taken at once, and sides that
  /// can hardly move.
  int _threats(Position p) {
    int n = 0;
    for (int side = 0; side < 2; side++) {
      final moves = <Move>[];
      final view = p.clone()..side = side;
      view.generate(moves);
      if (view.legalMoves().length < 6) n += 10;
      for (final m in moves) {
        if (!m.isAttack || p.sq[m.to] == kWallCode) continue;
        n += typeOf(p.sq[m.to]) == kKing ? 100 : 1;
      }
    }
    return n;
  }

  /// Places a random army on the first two ranks: square -> piece type.
  Map<int, int> _deploy(Army army, Random r) {
    final options = army.mixes(w);
    final mix = options[r.nextInt(options.length)];
    final officers = [
      for (int t = kKnight; t <= kQueen; t++)
        for (int i = 0; i < mix[t]; i++) t,
    ]..shuffle(r);
    final out = <int, int>{};
    // The king starts near the middle; on 8 files on e1, so it can castle.
    final kingX = w == 8 ? 4 : 1 + r.nextInt(w - 2);
    out[kingX] = kKing;
    final back = [
      for (int x = 0; x < w; x++)
        if (x != kingX) x,
    ]..shuffle(r);
    if (rules.castling) {
      // Rooks like the corners.
      officers.sort((a, b) => (b == kRook ? 1 : 0) - (a == kRook ? 1 : 0));
      final corners = [0, w - 1]..shuffle(r);
      back
        ..removeWhere(corners.contains)
        ..insertAll(0, corners);
    }
    final front = [
      for (int x = 0; x < w; x++)
        if (x != kingX) x,
    ]..shuffle(r);
    front.insert(0, kingX);
    // Pawns screen the king first, then the officers.
    front.sort((a, b) {
      int rank(int x) => x == kingX
          ? 0
          : back.indexOf(x) < officers.length
          ? 1
          : 2;
      return rank(a) - rank(b);
    });
    for (int i = 0; i < mix[kPawn]; i++) {
      out[w + front[i]] = kPawn;
    }
    final free = [...back, for (final x in front.skip(mix[kPawn])) w + x];
    for (int i = 0; i < officers.length; i++) {
      out[free[i]] = officers[i];
    }
    return out;
  }
}

/// [pairs] squares on ranks [low]..[high] plus their mirror through the centre,
/// so terrain never favours a side.
Map<int, int> _scatter(
  Random r,
  int w,
  int h,
  int terrain, {
  required int pairs,
  required int low,
  required int high,
}) {
  final out = <int, int>{};
  final options = [for (int s = low * w; s < (high + 1) * w; s++) s]
    ..shuffle(r);
  for (final s in options) {
    if (out.length >= pairs * 2) break;
    final twin = w * h - 1 - s;
    if (s == twin || out.containsKey(s)) continue;
    out[s] = terrain;
    out[twin] = terrain;
  }
  return out;
}

Map<int, int> _river(Random r) {
  final bridge = 1 + r.nextInt(2);
  return {
    for (int x = 0; x < 7; x++)
      21 + x: x == bridge || x == 6 - bridge ? Terrain.bridge : Terrain.water,
  };
}

Map<int, int> _mountains(Random r) =>
    _scatter(r, 6, 7, Terrain.mountain, pairs: 1, low: 2, high: 4);

Map<int, int> _forest(Random r) =>
    _scatter(r, 7, 7, Terrain.forest, pairs: 2 + r.nextInt(2), low: 2, high: 4);

Map<int, int> _hill(Random r) => {24: Terrain.hill};

Map<int, int> _fort(Random r) {
  final gates = ([for (int x = 0; x < 7; x++) x]..shuffle(r)).take(2);
  return {
    for (int x = 0; x < 7; x++)
      if (!gates.contains(x)) 28 + x: kWallCode,
  };
}

const List<Variant> variants = [
  Variant(
    id: 1,
    scenarioTip: 'The c- and g-pawns have advanced one square. The king’s bishop has room to develop.',
    name: 'Classic Field',
    twist: 'Full chess rules on an eight-file board',
    goal: 'Checkmate the king.',
    details: [
      'Everything from normal chess: castling, en passant, promotion, stalemate.',
      'Choose Standard to start from the usual chess position.',
    ],
    w: 8,
    h: 8,
    scenario: [
      'rnbqkbnr',
      'pp.ppp.p',
      '..p...p.',
      '........',
      '........',
      '..P...P.',
      'PP.PPP.P',
      'RNBQKBNR',
    ],
    rules: Rules(
      castling: true,
      doubleStep: true,
      promoChoice: true,
      bareKing: false,
      stalemateLoses: false,
      strongerHolds: false,
      quietLimit: 100,
    ),
    army: Army(35, 6, 8),
  ),
  Variant(
    id: 2,
    scenarioTip:
        'The front-line bishop can support either flank on the narrow board.',
    name: 'Skirmish',
    twist: 'A five-file sprint to promotion',
    goal: 'Checkmate the king.',
    details: [
      'Pawns move one square at a time and become queens on the last rank.',
    ],
    w: 5,
    h: 6,
    scenario: ['r.k.n', 'ppbp.', '.....', '.....', 'PPBP.', 'R.K.N'],
    rules: Rules(),
    army: Army(14, 2, 4, maxQueens: 0),
  ),
  Variant(
    id: 3,
    scenarioTip:
        'Pawns on the edges can tie up enemy officers while the centre opens.',
    name: 'Breaking Point',
    twist: 'Trade troops until one army breaks',
    goal: 'Destroy half of the enemy army\'s strength.',
    details: [
      'No check or mate. The king is an ordinary unit worth 4.',
      'Pawn 1, knight 3, bishop 3, rook 5, queen 9.',
      'An army that loses half its strength flees.',
    ],
    w: 6,
    h: 6,
    scenario: ['n.bknr', '.pppp.', 'p....p', 'P....P', '.PPPP.', 'N.BKNR'],
    rules: Rules(check: false, royal: false, breakAt: 0.5),
    army: Army(20, 4, 6),
  ),
  Variant(
    id: 4,
    scenarioTip: 'The bridges are on the b- and f-files. Fording the centre opens a third route.',
    name: 'River Crossing',
    twist: 'Wade slowly, or fight for a bridge',
    goal: 'Checkmate the king.',
    details: [
      'Moving into water ends the move.',
      'A unit standing in water cannot capture or give check.',
      'Bridges are normal ground.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'r.nkb.r',
      '.pp.pp.',
      '.......',
      '~=~~~=~',
      '.......',
      '.PP.PP.',
      'R.NKB.R',
    ],
    rules: Rules(),
    army: Army(20, 3, 5),
    features: _river,
  ),
  Variant(
    id: 5,
    scenarioTip: 'The ridge leaves two broad passes. On each flank, opposing pawns have room to race past one another.',
    name: 'Mountain Pass',
    twist: 'Sneak a pawn or knight through',
    goal:
        'Get a pawn or knight to the enemy home rank and keep it there '
        'for one enemy turn, or checkmate.',
    details: [
      'Mountains block every unit. Only knights can jump over them.',
      'A pawn that gets there becomes a queen, but it still has to '
          'survive the enemy turn.',
      'Bishops, rooks and kings cannot break through.',
    ],
    w: 6,
    h: 7,
    scenario: [
      'nrk.nr',
      '.pp.pp',
      '...^..',
      '..^^..',
      '..^...',
      'PP.PP.',
      'RN.KRN',
    ],
    rules: Rules(breakthrough: true),
    army: Army(20, 4, 5, maxQueens: 0),
    features: _mountains,
  ),
  Variant(
    id: 6,
    scenarioTip: 'Use the clear lanes on either side of the central grove for long attacks.',
    name: 'Deep Forest',
    twist: 'Trees stop charges and give cover',
    goal: 'Checkmate the king.',
    details: [
      'Moving into a forest ends the move.',
      'A unit in a forest can only be captured from the next square.',
      'Knights cannot capture into a forest.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'r.bkbnn',
      'p.pppp.',
      '..*.*..',
      '**.*.**',
      '..*.*..',
      'P.PPPP.',
      'R.BKBNN',
    ],
    rules: Rules(),
    army: Army(22, 4, 6),
    features: _forest,
  ),
  Variant(
    id: 7,
    scenarioTip: 'The knights can reach the hill early. Line up a defender before sending one in.',
    name: 'Hold the Hill',
    twist: 'Take the centre and keep it',
    goal: 'Hold the hill for 4 turns in a row, or checkmate.',
    details: [
      'The count goes up at the end of each of your turns with a unit on the hill.',
      'Losing or leaving the hill sets your count back to zero.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'bn.knrb',
      '.ppp.pp',
      '.......',
      '^..+..^',
      '.......',
      '.PPP.PP',
      'BN.KNRB',
    ],
    rules: Rules(hillTurns: 4),
    army: Army(22, 4, 6),
    features: _hill,
  ),
  Variant(
    id: 8,
    scenarioTip: 'White can press the c- and f-file gates or have a rook open a new breach.',
    name: 'Siege',
    twist: 'A big army against a walled fort',
    goal: 'White must checkmate within 25 rounds. Black must hold out.',
    details: [
      'White attacks with more troops. Black defends the fort.',
      'Walls block everyone. Knights jump them, White rooks can smash them.',
    ],
    w: 7,
    h: 7,
    scenario: [
      '..nkb.n',
      '#pp.pp#',
      '##.##.#',
      '.......',
      '.......',
      '.PPPPP.',
      'RNQKBNR',
    ],
    rules: Rules(
      roundLimit: 25,
      defenderHolds: true,
      bareKing: false,
      quietLimit: 1000,
    ),
    army: Army(33, 5, 7, rooks: 1),
    defenders: Army(13, 3, 5, maxQueens: 0),
    features: _fort,
  ),
  Variant(
    id: 9,
    scenarioTip: 'Both armies start without rooks or queens. An early capture can change who controls a file.',
    name: 'Veterans',
    twist: 'Earn promotions with every capture',
    goal: 'Checkmate the king.',
    details: [
      'A unit that captures moves up one rank: '
          'pawn, knight, bishop, rook, queen.',
      'Kings do not change.',
    ],
    w: 6,
    h: 7,
    scenario: [
      'n.bkbn',
      'pp..pp',
      '..p...',
      '......',
      '..P...',
      'PP..PP',
      'N.BKBN',
    ],
    rules: Rules(veterans: true),
    army: Army(17, 5, 6, maxQueens: 0),
  ),
  Variant(
    id: 10,
    scenarioTip: 'Two rocky outcrops break sightlines. Send a scout through a gap before committing your queen.',
    name: 'Fog of War',
    twist: 'You only see what your army sees',
    goal: 'Capture the king.',
    details: [
      'You see squares next to your units and squares they can reach.',
      'There is no check warning. Watch your king.',
      'Faded units are where you last saw them.',
      'The computer sees and remembers no more than you do.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'r..kq.n',
      'ppp.pp.',
      '.*...*.',
      '..^.^..',
      '.*...*.',
      'PPP.PP.',
      'R..KQ.N',
    ],
    rules: Rules(check: false, fog: true),
    army: Army(22, 5, 7),
  ),
  Variant(
    id: 11,
    scenarioTip: 'Two pawns are already up the a- and b-files. Use the second move to bring a supporting unit forward.',
    name: 'Double March',
    twist: 'Two units move every turn',
    goal: 'Capture the king.',
    details: [
      'Move two different units each turn. White starts with only one.',
      'Only the first unit may attack. The second one can only move.',
      'There is no check, so look after your king.',
    ],
    w: 6,
    h: 7,
    scenario: [
      'r.nkbn',
      '..pppp',
      'pp....',
      '......',
      'PP....',
      '..PPPP',
      'R.NKBN',
    ],
    rules: Rules(check: false, movesPerTurn: 2, quietLimit: 80),
    army: Army(20, 5, 6),
  ),
  Variant(
    id: 12,
    scenarioTip: 'The central rock spine breaks up long attacks. Drop reserves onto a flank to get around it.',
    name: 'Prisoners',
    twist: 'Captured units fight for you',
    goal: 'Checkmate the king.',
    details: [
      'Every unit you capture joins your reserve.',
      'Instead of moving, place a reserve unit on an empty square '
          'outside the enemy\'s first two ranks.',
    ],
    w: 6,
    h: 6,
    scenario: ['r.bk.n', 'p.pppp', '..^...', '..^...', 'P.PPPP', 'R.BK.N'],
    rules: Rules(prisoners: true, quietLimit: 80),
    army: Army(16, 4, 6, maxQueens: 0),
  ),
  Variant(
    id: 13,
    scenarioTip:
        'The open g-file gives the queen room to swing around the pawn line.',
    name: 'Three Checks',
    twist: 'Harass the king until he gives in',
    goal: 'Give check three times, or checkmate.',
    details: [
      'Every turn that ends with the enemy king in check counts as one.',
      'You can give up units for checks. Three are enough.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'n.bk.q.',
      'pp.ppp.',
      '.......',
      '.......',
      '.......',
      'PP.PPP.',
      'N.BK.Q.',
    ],
    rules: Rules(checkGoal: 3),
    army: Army(20, 5, 7),
  ),
  Variant(
    id: 14,
    scenarioTip: 'The forward bishop can land the first hit. Keep a second unit ready to finish the target.',
    name: 'Shield Wall',
    twist: 'Officers need two hits',
    goal: 'Kill the king.',
    details: [
      'Every unit but the pawns carries a shield. '
          'The first hit only breaks the shield.',
      'After breaking a shield, the attacker stays where it was.',
      'A broken shield is gone for good. There is no check, '
          'but the king has a shield too.',
    ],
    w: 6,
    h: 7,
    scenario: [
      'rn.k.n',
      'ppb.pp',
      '......',
      '......',
      '......',
      'PPB.PP',
      'RN.K.N',
    ],
    rules: Rules(check: false, hitPoints: true),
    army: Army(18, 4, 6),
  ),
  Variant(
    id: 15,
    scenarioTip: 'The two rooks can support attacks along the outer files once the pawns advance.',
    name: 'Dice of War',
    twist: 'Every attack is a dice roll',
    goal: 'Kill the king.',
    details: [
      'Both sides roll two dice, keep the better one and add their strength. '
          'The attacker needs the higher total.',
      'Strength: pawn 1, knight 2, bishop 2, rook 3, queen 4, king 4.',
      'Attackers get +1. Each friend aimed at the same square adds +1, '
          'up to +2, for both sides.',
      'A failed attack kills the attacker if the target was guarded. '
          'Against a lone unit it just fails.',
      'Your odds show on the target.',
      'Black starts one pawn stronger, because White moves first.',
    ],
    w: 6,
    h: 7,
    scenario: [
      'rnbk.r',
      'p.pppp',
      '......',
      '......',
      '......',
      'P..PPP',
      'RNBK.R',
    ],
    rules: Rules(check: false, dice: true),
    army: Army(20, 4, 6),
    // Makes up for White's first move.
    defenders: Army(21, 5, 6),
  ),
  Variant(
    id: 16,
    scenarioTip: 'The outer files start empty. Move a knight into one to give a cannon a screen.',
    name: 'Cannons',
    twist: 'Set up shots over a single unit',
    goal: 'Checkmate the king.',
    details: [
      'Rooks are cannons. They move like normal rooks.',
      'To capture, a cannon must jump over exactly one unit, '
          'friend or enemy, and lands on its target.',
      'Block a check by moving the unit in the middle away.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'rn.kbnr',
      '.pppp..',
      '.......',
      '.......',
      '.......',
      '.PPPP..',
      'RN.KBNR',
    ],
    rules: Rules(cannons: true),
    army: Army(23, 4, 6, rooks: 1),
  ),
  Variant(
    id: 17,
    scenarioTip: 'The flanking woods stop a rook mid-march. The open middle lets pieces claim longer routes.',
    name: 'Land Grab',
    twist: 'Every step claims land',
    goal: 'Own 30 squares, or the most after 15 rounds, or capture the king.',
    details: [
      'A unit claims every square it crosses. Knights claim where they land.',
      'Land stays yours until an enemy crosses it.',
      'There is no check.',
    ],
    w: 7,
    h: 7,
    scenario: [
      'r.nkn.r',
      '.pp.pp.',
      '.......',
      '*.....*',
      '.......',
      '.PP.PP.',
      'R.NKN.R',
    ],
    rules: Rules(
      check: false,
      territory: true,
      landGoal: 30,
      roundLimit: 15,
      quietLimit: 1000,
    ),
    army: Army(20, 4, 6),
  ),
];
