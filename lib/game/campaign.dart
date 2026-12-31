import 'dart:math';

import 'package:flutter/foundation.dart';

import '../engine/core.dart';
import '../engine/variants.dart';

enum CampaignOwner {
  neutral(-1),
  player(kWhite),
  rival(kBlack);

  const CampaignOwner(this.side);
  final int side;
}

enum Settlement {
  village(kPawn, 1, 1),
  stable(kKnight, 3, 1),
  abbey(kBishop, 3, 2),
  castle(kRook, 5, 2),
  capital(kQueen, 9, 3);

  const Settlement(this.recruit, this.cost, this.income);
  final int recruit, cost, income;
}

class CampaignProvince {
  CampaignProvince({
    required this.id,
    required this.name,
    required this.settlement,
    required this.terrain,
    required this.owner,
    required List<int> army,
    this.queuedUnit,
  }) : army = List.of(army);

  final int id;
  final String name;
  final Settlement settlement;
  final int terrain;
  CampaignOwner owner;
  final List<int> army;
  int? queuedUnit;

  int get income => settlement.income;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'settlement': settlement.name,
    'terrain': terrain,
    'owner': owner.name,
    'army': army,
    'queuedUnit': queuedUnit,
  };

  factory CampaignProvince.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final name = json['name'];
    final terrain = json['terrain'];
    final rawArmy = json['army'];
    final settlementName = json['settlement'];
    final ownerName = json['owner'];
    if (id is! int ||
        id < 0 ||
        id >= 12 ||
        name is! String ||
        name.isEmpty ||
        terrain is! int ||
        terrain < Terrain.plain ||
        terrain > Terrain.hill ||
        rawArmy is! List ||
        settlementName is! String ||
        ownerName is! String) {
      throw const FormatException('Invalid campaign province data.');
    }
    final army = rawArmy.map((unit) {
      if (unit is! int || unit < kPawn || unit > kKing) {
        throw const FormatException('Invalid campaign unit.');
      }
      return unit;
    }).toList();
    final settlement = Settlement.values
        .where((value) => value.name == settlementName)
        .firstOrNull;
    final owner = CampaignOwner.values
        .where((value) => value.name == ownerName)
        .firstOrNull;
    final queuedUnit = json['queuedUnit'];
    if (settlement == null ||
        owner == null ||
        (army.isNotEmpty && army.where((unit) => unit == kKing).length != 1) ||
        (queuedUnit != null &&
            (queuedUnit is! int ||
                queuedUnit < kPawn ||
                queuedUnit > kQueen))) {
      throw const FormatException('Invalid campaign province data.');
    }
    return CampaignProvince(
      id: id,
      name: name,
      settlement: settlement,
      terrain: terrain,
      owner: owner,
      army: army,
      queuedUnit: queuedUnit as int?,
    );
  }
}

class CampaignBattle {
  CampaignBattle({
    required this.variant,
    required this.source,
    required this.target,
    required this.attackerOwner,
    required this.defenderOwner,
    required List<int> attackers,
    required List<int> defenders,
    required this.seed,
  }) : attackers = List.unmodifiable(attackers),
       defenders = List.unmodifiable(defenders);

  final Variant variant;
  final int source, target;
  final CampaignOwner attackerOwner, defenderOwner;
  final List<int> attackers, defenders;
  final int seed;

  Position get position => variant.startWithArmies(attackers, defenders);
}

class AutoResolveResult {
  AutoResolveResult({
    required this.winner,
    required List<int> attackers,
    required List<int> defenders,
  }) : attackers = List.unmodifiable(attackers),
       defenders = List.unmodifiable(defenders);

  final int winner;
  final List<int> attackers, defenders;
}

class CampaignGame extends ChangeNotifier {
  CampaignGame._(this.variant, this.provinces);

  static const _provinceNames = [
    'Northwatch',
    'Westmere',
    'Greyfen',
    'Stonegate',
    'Kingsbridge',
    'Old Abbey',
    'Blackwood',
    'Highwall',
    'Long Meadow',
    'River Ford',
    'Ashen Vale',
    'Eastmarch',
  ];

  static const _owners = [
    CampaignOwner.player,
    CampaignOwner.neutral,
    CampaignOwner.neutral,
    CampaignOwner.rival,
    CampaignOwner.player,
    CampaignOwner.neutral,
    CampaignOwner.neutral,
    CampaignOwner.rival,
    CampaignOwner.player,
    CampaignOwner.neutral,
    CampaignOwner.neutral,
    CampaignOwner.rival,
  ];

  static const _settlements = [
    Settlement.capital,
    Settlement.village,
    Settlement.stable,
    Settlement.village,
    Settlement.castle,
    Settlement.abbey,
    Settlement.abbey,
    Settlement.castle,
    Settlement.village,
    Settlement.stable,
    Settlement.stable,
    Settlement.capital,
  ];

  static const _terrainByVariant = <int, List<int>>{
    1: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    2: [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0],
    3: [0, 4, 0, 0, 4, 4, 0, 0, 0, 4, 0, 0],
    4: [0, 0, 2, 0, 0, 2, 3, 0, 0, 0, 3, 0],
    5: [0, 0, 1, 0, 0, 1, 1, 0, 0, 0, 1, 0],
    6: [0, 4, 0, 0, 4, 4, 0, 0, 0, 4, 4, 0],
    7: [0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0],
    8: [0, 0, 1, 0, 0, 1, 1, 0, 0, 0, 1, 0],
    9: [0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0],
    10: [0, 4, 0, 0, 0, 4, 0, 0, 0, 4, 0, 0],
    11: [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
    12: [0, 0, 0, 0, 0, 4, 4, 0, 0, 0, 0, 0],
    13: [0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0],
    14: [0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0],
    15: [0, 0, 2, 0, 0, 3, 2, 0, 0, 0, 3, 0],
    16: [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0],
    17: [0, 0, 0, 0, 5, 0, 5, 0, 0, 5, 0, 0],
  };

  final Variant variant;
  final List<CampaignProvince> provinces;
  int turn = 1;
  int playerGold = 8;
  int rivalGold = 8;
  bool playerTurn = true;
  bool actedThisTurn = false;
  int winner = kNobody;

  factory CampaignGame.start(Variant variant) {
    final terrain = _terrainByVariant[variant.id];
    if (terrain == null) {
      throw ArgumentError.value(
        variant.id,
        'variant.id',
        'Unknown campaign map',
      );
    }
    return CampaignGame._(
      variant,
      List.generate(12, (id) {
        final settlement = _settlements[id];
        final owner = _owners[id];
        return CampaignProvince(
          id: id,
          name: _provinceNames[id],
          settlement: settlement,
          terrain: terrain[id],
          owner: owner,
          army: owner == CampaignOwner.neutral
              ? [kKing, kPawn]
              : _startingArmy(settlement),
        );
      }),
    );
  }

  factory CampaignGame.fromJson(Map<String, Object?> json) {
    final variantId = json['variantId'];
    final rawProvinces = json['provinces'];
    if (variantId is! int || rawProvinces is! List) {
      throw const FormatException('Invalid campaign save.');
    }
    final variant = variants.where((v) => v.id == variantId).firstOrNull;
    if (variant == null || rawProvinces.length != 12) {
      throw const FormatException('Campaign save does not match a known map.');
    }
    final provinces = rawProvinces.map((value) {
      if (value is! Map) {
        throw const FormatException('Invalid campaign province.');
      }
      return CampaignProvince.fromJson(Map<String, Object?>.from(value));
    }).toList();
    for (int id = 0; id < provinces.length; id++) {
      if (provinces[id].id != id) {
        throw const FormatException('Campaign provinces are out of order.');
      }
    }
    final game = CampaignGame._(variant, provinces);
    final playerTurn = json['playerTurn'];
    final actedThisTurn = json['actedThisTurn'];
    if (playerTurn is! bool || actedThisTurn is! bool) {
      throw const FormatException('Invalid campaign turn state.');
    }
    game.turn = _readInt(json, 'turn');
    game.playerGold = _readInt(json, 'playerGold');
    game.rivalGold = _readInt(json, 'rivalGold');
    game.playerTurn = playerTurn;
    game.actedThisTurn = actedThisTurn;
    game.winner = _readInt(json, 'winner');
    if (game.turn < 1 ||
        game.playerGold < 0 ||
        game.rivalGold < 0 ||
        game.winner < kNobody ||
        game.winner > kDraw) {
      throw const FormatException('Invalid campaign state.');
    }
    return game;
  }

  Map<String, Object?> toJson() => {
    'variantId': variant.id,
    'turn': turn,
    'playerGold': playerGold,
    'rivalGold': rivalGold,
    'playerTurn': playerTurn,
    'actedThisTurn': actedThisTurn,
    'winner': winner,
    'provinces': provinces.map((p) => p.toJson()).toList(),
  };

  static int _readInt(Map<String, Object?> json, String key) {
    final value = json[key];
    if (value is! int) throw FormatException('Invalid campaign $key.');
    return value;
  }

  static List<int> _startingArmy(Settlement settlement) => switch (settlement) {
    Settlement.capital => [kKing, kQueen, kRook, kPawn, kPawn],
    Settlement.castle => [kKing, kRook, kPawn],
    Settlement.stable => [kKing, kKnight, kPawn],
    Settlement.abbey => [kKing, kBishop, kPawn],
    Settlement.village => [kKing, kPawn, kPawn],
  };

  int get playerTerritories =>
      provinces.where((p) => p.owner == CampaignOwner.player).length;
  int get rivalTerritories =>
      provinces.where((p) => p.owner == CampaignOwner.rival).length;
  int get armyCapacity => variant.w * 2;

  bool adjacent(int a, int b) {
    if (a < 0 || a >= provinces.length || b < 0 || b >= provinces.length) {
      return false;
    }
    return (a % 4 - b % 4).abs() + (a ~/ 4 - b ~/ 4).abs() == 1;
  }

  void recruit(int provinceId) {
    _requirePlayerAction();
    final province = provinces[provinceId];
    if (province.owner != CampaignOwner.player) {
      throw StateError('Recruit only in a province you control.');
    }
    if (province.queuedUnit != null) {
      throw StateError('A recruit is already mustering here.');
    }
    if (province.army.length >= armyCapacity) {
      throw StateError('This province has no room for another unit.');
    }
    final cost = province.settlement.cost;
    if (playerGold < cost) throw StateError('Not enough gold to recruit.');
    playerGold -= cost;
    province.queuedUnit = province.settlement.recruit;
    notifyListeners();
  }

  void march(int sourceId, int targetId) {
    _requirePlayerAction();
    _checkAdjacent(sourceId, targetId);
    final source = provinces[sourceId], target = provinces[targetId];
    if (source.owner != CampaignOwner.player || source.army.isEmpty) {
      throw StateError('Choose a province with your army.');
    }
    if (target.owner != CampaignOwner.player) {
      throw StateError('Enemy provinces must be attacked.');
    }
    final duplicateCommander =
        target.army.contains(kKing) && source.army.contains(kKing) ? 1 : 0;
    if (target.army.length + source.army.length - duplicateCommander >
        armyCapacity) {
      throw StateError('The destination cannot hold both armies.');
    }
    target.army.addAll(
      duplicateCommander == 0
          ? source.army
          : source.army.where((unit) => unit != kKing),
    );
    source.army.clear();
    actedThisTurn = true;
    notifyListeners();
  }

  CampaignBattle attack(int sourceId, int targetId) {
    _requirePlayerAction();
    _checkAdjacent(sourceId, targetId);
    final source = provinces[sourceId], target = provinces[targetId];
    if (source.owner != CampaignOwner.player || source.army.isEmpty) {
      throw StateError('Choose a province with your army.');
    }
    if (target.owner == CampaignOwner.player) {
      throw StateError('You already control this province.');
    }
    return _battle(source, target, 0xC0FFEE + turn + sourceId * 19 + targetId);
  }

  CampaignBattle _battle(
    CampaignProvince source,
    CampaignProvince target,
    int seed,
  ) => CampaignBattle(
    variant: variant,
    source: source.id,
    target: target.id,
    attackerOwner: source.owner,
    defenderOwner: target.owner,
    attackers: source.army,
    defenders: target.army,
    seed: seed,
  );

  AutoResolveResult autoResolve(CampaignBattle battle) {
    final attack = _strength(battle.attackers);
    final defence = _strength(battle.defenders) + 1;
    final attackerWins = attack > defence;
    final attackerLosses = min(
      _nonKingCount(battle.attackers),
      max(0, defence ~/ 8),
    );
    final defenderLosses = min(
      _nonKingCount(battle.defenders),
      max(1, attack ~/ 8),
    );
    return AutoResolveResult(
      winner: attackerWins ? kWhite : kBlack,
      attackers: _removeCasualties(battle.attackers, attackerLosses),
      defenders: _removeCasualties(battle.defenders, defenderLosses),
    );
  }

  void resolveBattle(CampaignBattle battle, AutoResolveResult result) {
    if (result.winner != kWhite &&
        result.winner != kBlack &&
        result.winner != kDraw) {
      throw StateError('Battle returned an invalid winner.');
    }
    final source = provinces[battle.source], target = provinces[battle.target];
    if (source.owner != battle.attackerOwner ||
        target.owner != battle.defenderOwner ||
        !listEquals(source.army, battle.attackers) ||
        !listEquals(target.army, battle.defenders)) {
      throw StateError('Campaign changed while the battle was in progress.');
    }
    final attackerSurvivors = _commandedArmy(result.attackers);
    final defenderSurvivors = _commandedArmy(result.defenders);
    if (result.winner == kWhite && attackerSurvivors.isNotEmpty) {
      target.owner = battle.attackerOwner;
      target.army
        ..clear()
        ..addAll(attackerSurvivors);
      target.queuedUnit = null;
      source.army.clear();
    } else {
      source.army
        ..clear()
        ..addAll(attackerSurvivors);
      target.army
        ..clear()
        ..addAll(defenderSurvivors);
    }
    if (battle.attackerOwner == CampaignOwner.player) actedThisTurn = true;
    _checkWinner();
    notifyListeners();
  }

  void endTurn() {
    _requirePlayerAction(allowActed: true);
    playerTurn = false;
    _beginTurn(CampaignOwner.rival);
    _rivalRecruit();
    _rivalMarch();
    turn++;
    _beginTurn(CampaignOwner.player);
    playerTurn = true;
    actedThisTurn = false;
    _checkWinner();
    notifyListeners();
  }

  void _beginTurn(CampaignOwner owner) {
    for (final province in provinces) {
      if (province.owner != owner) continue;
      if (province.queuedUnit case final unit?) {
        province.army.add(unit);
        province.queuedUnit = null;
      }
      if (owner == CampaignOwner.player) {
        playerGold += province.income;
      } else {
        rivalGold += province.income;
      }
    }
  }

  void _rivalRecruit() {
    final options = provinces.where(
      (p) =>
          p.owner == CampaignOwner.rival &&
          p.queuedUnit == null &&
          p.settlement.cost <= rivalGold,
    );
    final province = options.firstOrNull;
    if (province == null) return;
    rivalGold -= province.settlement.cost;
    province.queuedUnit = province.settlement.recruit;
  }

  void _rivalMarch() {
    final choices = <(CampaignProvince, CampaignProvince)>[];
    for (final source in provinces) {
      if (source.owner != CampaignOwner.rival || source.army.isEmpty) continue;
      for (final target in provinces) {
        if (target.owner == CampaignOwner.rival ||
            !adjacent(source.id, target.id)) {
          continue;
        }
        choices.add((source, target));
      }
    }
    if (choices.isEmpty) return;
    choices.sort((a, b) {
      final aPriority = a.$2.owner == CampaignOwner.player ? 0 : 1;
      final bPriority = b.$2.owner == CampaignOwner.player ? 0 : 1;
      final targetPriority = aPriority.compareTo(bPriority);
      if (targetPriority != 0) return targetPriority;
      return _strength(b.$1.army).compareTo(_strength(a.$1.army));
    });
    final (source, target) = choices.first;
    final battle = _battle(source, target, 0xA110 + turn + source.id * 19);
    resolveBattle(battle, autoResolve(battle));
  }

  void _requirePlayerAction({bool allowActed = false}) {
    if (winner != kNobody) throw StateError('This campaign is over.');
    if (!playerTurn) throw StateError('It is not your turn.');
    if (actedThisTurn && !allowActed) {
      throw StateError('Your army has already marched this turn.');
    }
  }

  void _checkAdjacent(int source, int target) {
    if (!adjacent(source, target)) {
      throw StateError('You can only march to an adjacent province.');
    }
  }

  void _checkWinner() {
    if (rivalTerritories == 0) winner = kWhite;
    if (playerTerritories == 0) winner = kBlack;
  }

  static int _strength(List<int> army) =>
      army.fold(0, (total, unit) => total + Rules.strength[unit]);

  static int _nonKingCount(List<int> army) =>
      army.where((unit) => unit != kKing).length;

  static List<int> _commandedArmy(List<int> army) =>
      army.contains(kKing) ? army : const [];

  static List<int> _removeCasualties(List<int> army, int casualties) {
    final survivors = List<int>.of(army);
    for (int i = 0; i < casualties; i++) {
      final target = survivors.indexWhere((unit) => unit == kPawn);
      if (target < 0) {
        final other = survivors.indexWhere((unit) => unit != kKing);
        if (other < 0) break;
        survivors.removeAt(other);
      } else {
        survivors.removeAt(target);
      }
    }
    return survivors;
  }
}
