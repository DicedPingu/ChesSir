import 'package:material_ui/material_ui.dart';

import '../engine/core.dart';
import '../game/campaign.dart';
import '../game/campaign_store.dart';
import '../game/test_log.dart';
import 'battle_screen.dart';
import 'pieces.dart';
import 'theme.dart';

enum _BattleChoice { play, autoResolve }

class CampaignScreen extends StatefulWidget {
  const CampaignScreen({
    super.key,
    required this.game,
    required this.store,
    required this.log,
  });

  final CampaignGame game;
  final CampaignStore store;
  final TestLog log;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late final CampaignGame _game = widget.game;
  int? _sourceId;
  int _selectedId = 0;
  bool _saving = false;

  CampaignProvince get _selected => _game.provinces[_selectedId];

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.store.save(_game);
    } on Exception catch (error) {
      if (mounted) _message('Could not save campaign: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _act(VoidCallback action) async {
    try {
      action();
      await _save();
    } on StateError catch (error) {
      _message(error.message.toString());
    } on Exception catch (error) {
      _message('Campaign action failed: $error');
    }
  }

  Future<void> _tapProvince(int id) async {
    setState(() => _selectedId = id);
    final province = _game.provinces[id];
    if (_sourceId == null) {
      if (province.owner == CampaignOwner.player && province.army.isNotEmpty) {
        setState(() => _sourceId = id);
      }
      return;
    }
    if (id == _sourceId) {
      setState(() => _sourceId = null);
      return;
    }
    final source = _game.provinces[_sourceId!];
    if (!_game.adjacent(source.id, province.id)) {
      if (province.owner == CampaignOwner.player && province.army.isNotEmpty) {
        setState(() => _sourceId = id);
      } else {
        _message('Choose a province next to ${source.name}.');
      }
      return;
    }
    if (province.owner == CampaignOwner.player) {
      await _act(() => _game.march(source.id, province.id));
      if (mounted) setState(() => _sourceId = null);
      return;
    }
    await _attack(source, province);
  }

  Future<void> _attack(CampaignProvince source, CampaignProvince target) async {
    try {
      final battle = _game.attack(source.id, target.id);
      if (target.army.isEmpty) {
        _game.resolveBattle(battle, _game.autoResolve(battle));
        setState(() => _sourceId = null);
        await _save();
        return;
      }
      final choice = await showDialog<_BattleChoice>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Attack ${target.name}?'),
          content: Text(
            '${source.army.length} units will face ${target.army.length} '
            'defenders in ${_game.variant.name}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.pop(context, _BattleChoice.autoResolve),
              child: const Text('Auto-resolve'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _BattleChoice.play),
              child: const Text('Play battle'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == _BattleChoice.autoResolve) {
        _game.resolveBattle(battle, _game.autoResolve(battle));
        setState(() => _sourceId = null);
        await _save();
        return;
      }
      final position = battle.position;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BattleScreen(
            variant: _game.variant,
            log: widget.log,
            seed: battle.seed,
            initialPosition: position,
            players: 1,
            player: kWhite,
            recordResult: false,
            onBattleFinished: (winner, finalPosition) {
              _game.resolveBattle(
                battle,
                AutoResolveResult(
                  winner: winner,
                  attackers: _units(finalPosition, kWhite),
                  defenders: _units(finalPosition, kBlack),
                ),
              );
            },
          ),
        ),
      );
      if (!mounted) return;
      setState(() => _sourceId = null);
      await _save();
    } on StateError catch (error) {
      _message(error.message.toString());
    } on Exception catch (error) {
      _message('Battle could not start: $error');
    }
  }

  List<int> _units(Position position, int side) => [
    for (final code in position.sq)
      if (code != 0 && code != kWallCode && sideOf(code) == side) typeOf(code),
  ];

  Future<void> _endTurn() async {
    setState(() => _sourceId = null);
    await _act(_game.endTurn);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _game,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: Text(_game.variant.name, style: headingStyle),
        backgroundColor: Palette.ground,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
              children: [
                _summary(),
                const SizedBox(height: 8),
                AspectRatio(aspectRatio: 1, child: _campaignBoard()),
                const SizedBox(height: 10),
                _provinceDetails(),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed:
                            _selected.owner == CampaignOwner.player &&
                                _selected.queuedUnit == null &&
                                _selected.army.length < _game.armyCapacity &&
                                _game.playerGold >= _selected.settlement.cost &&
                                _game.winner == kNobody &&
                                !_saving
                            ? () => _act(() => _game.recruit(_selected.id))
                            : null,
                        icon: const Icon(Icons.add_circle_outline),
                        label: Text(
                          'Recruit ${_recruitName(_selected.settlement.recruit)}'
                          ' · ${_selected.settlement.cost}g',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _game.winner == kNobody && !_saving
                          ? _endTurn
                          : null,
                      child: const Text('End turn'),
                    ),
                  ],
                ),
                if (_game.winner != kNobody) _campaignResult(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _summary() => Row(
    children: [
      Expanded(
        child: Text(
          'Turn ${_game.turn}   •   ${_game.playerGold} gold',
          style: headingStyle.copyWith(fontSize: 18),
        ),
      ),
      Text(
        '${_game.playerTerritories} : ${_game.rivalTerritories}',
        style: const TextStyle(
          color: Palette.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (_saving) ...[
        const SizedBox(width: 8),
        const SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ],
    ],
  );

  Widget _campaignBoard() => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth, height = constraints.maxHeight;
      return Stack(
        fit: StackFit.expand,
        children: [
          GridView.builder(
            physics: const NeverScrollableScrollPhysics(),
            itemCount: 64,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 8,
            ),
            itemBuilder: (context, square) => _boardSquare(square),
          ),
          for (final province in _game.provinces)
            _provinceLabel(province, width, height),
        ],
      );
    },
  );

  Widget _provinceLabel(
    CampaignProvince province,
    double width,
    double height,
  ) {
    final (firstRow, lastRow) = _provinceRows(province.id ~/ 4);
    return Positioned(
      left: width * (province.id % 4) / 4,
      top: height * firstRow / 8,
      width: width / 4,
      height: height * (lastRow - firstRow + 1) / 8,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Palette.ground.withValues(alpha: .82),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    province.name,
                    style: const TextStyle(
                      color: Palette.text,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _boardSquare(int square) {
    final province = _game.provinces[_provinceId(square)];
    final x = square % 8, y = square ~/ 8;
    final selected = province.id == _selectedId;
    final source = province.id == _sourceId;
    final base = (x + y).isEven ? Palette.lightSquare : Palette.darkSquare;
    final ownerColor = switch (province.owner) {
      CampaignOwner.player => Palette.whiteLand,
      CampaignOwner.rival => Palette.blackLand,
      CampaignOwner.neutral => base,
    };
    final terrainColor = switch (province.terrain) {
      Terrain.mountain => const Color(0xFF58646C),
      Terrain.water => const Color(0xFF416D91),
      Terrain.bridge => const Color(0xFF9A7741),
      Terrain.forest => const Color(0xFF426A4D),
      Terrain.hill => const Color(0xFF786344),
      _ => ownerColor,
    };
    final color = Color.lerp(
      selected || source ? Palette.accent : base,
      terrainColor,
      province.terrain == Terrain.plain ? .3 : .68,
    )!;
    final (firstRow, lastRow) = _provinceRows(province.id ~/ 4);
    final atMarker = square == _markerSquare(province.id);
    final side = province.owner == CampaignOwner.rival ? kBlack : kWhite;
    return Semantics(
      button: true,
      label:
          '${province.name}, ${province.owner.name}, '
          '${province.settlement.name}, ${province.army.length} units',
      child: InkWell(
        key: atMarker ? ValueKey('province-${province.id}') : null,
        onTap: _game.winner == kNobody && !_saving
            ? () => _tapProvince(province.id)
            : null,
        child: Container(
          decoration: BoxDecoration(
            color: color,
            border: Border(
              left: BorderSide(
                color: selected || source ? Palette.accent : Palette.line,
                width: x.isEven ? 1.3 : .45,
              ),
              right: BorderSide(
                color: selected || source ? Palette.accent : Palette.line,
                width: x.isOdd ? 1.3 : .45,
              ),
              top: BorderSide(
                color: selected || source ? Palette.accent : Palette.line,
                width: y == firstRow ? 1.3 : .45,
              ),
              bottom: BorderSide(
                color: selected || source ? Palette.accent : Palette.line,
                width: y == lastRow ? 1.3 : .45,
              ),
            ),
          ),
          child: atMarker && province.army.isNotEmpty
              ? Stack(
                  alignment: Alignment.center,
                  children: [
                    PieceIcon(piece(province.army.first, side), size: 27),
                    Positioned(
                      right: 1,
                      top: 0,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Palette.ground,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Text(
                            '${province.army.length}',
                            style: const TextStyle(
                              color: Palette.text,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : atMarker
              ? const Icon(Icons.location_on_outlined, size: 24)
              : null,
        ),
      ),
    );
  }

  static int _provinceId(int square) {
    final row = square ~/ 8;
    final provinceRow = row < 3
        ? 0
        : row < 5
        ? 1
        : 2;
    return provinceRow * 4 + square % 8 ~/ 2;
  }

  static (int, int) _provinceRows(int row) => switch (row) {
    0 => (0, 2),
    1 => (3, 4),
    _ => (5, 7),
  };

  static int _markerSquare(int id) {
    final centerRow = switch (id ~/ 4) {
      0 => 1,
      1 => 3,
      _ => 6,
    };
    return centerRow * 8 + id % 4 * 2 + 1;
  }

  Widget _provinceDetails() {
    final province = _selected;
    final owner = switch (province.owner) {
      CampaignOwner.player => 'Your province',
      CampaignOwner.rival => 'Rival province',
      CampaignOwner.neutral => 'Independent',
    };
    final terrain = switch (province.terrain) {
      Terrain.mountain => 'Mountain',
      Terrain.water => 'River',
      Terrain.bridge => 'Bridge',
      Terrain.forest => 'Forest',
      Terrain.hill => 'Hill',
      _ => 'Open land',
    };
    final sourceHint = _sourceId == null
        ? 'Select your army, then select an adjacent province.'
        : 'Choose a destination for ${_game.provinces[_sourceId!].name}.';
    return Card(
      color: Palette.surface,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(province.name, style: headingStyle.copyWith(fontSize: 19)),
            const SizedBox(height: 2),
            Text(
              '$owner · ${province.settlement.name} · $terrain · '
              '${province.income} gold/turn',
              style: const TextStyle(color: Palette.muted),
            ),
            const SizedBox(height: 5),
            Text(
              province.army.isEmpty
                  ? 'No army stationed'
                  : '${province.army.length} chess units stationed',
            ),
            if (province.queuedUnit case final unit?)
              Text('${_recruitName(unit)} arrives next turn'),
            const SizedBox(height: 4),
            Text(sourceHint, style: const TextStyle(color: Palette.muted)),
          ],
        ),
      ),
    );
  }

  Widget _campaignResult() => Card(
    color: Palette.surface,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(
        _game.winner == kWhite
            ? 'Victory. The realm is yours.'
            : 'Defeat. Your capital has fallen.',
        style: headingStyle.copyWith(fontSize: 20),
      ),
    ),
  );

  static String _recruitName(int unit) => const {
    kPawn: 'Pawn',
    kKnight: 'Knight',
    kBishop: 'Bishop',
    kRook: 'Rook',
    kQueen: 'Queen',
  }[unit]!;
}
