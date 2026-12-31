import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../engine/core.dart';
import '../engine/variants.dart';
import '../game/controller.dart';
import '../game/test_log.dart';
import 'board_view.dart';
import 'briefing_screen.dart';
import 'pieces.dart';
import 'theme.dart';

class BattleScreen extends StatefulWidget {
  const BattleScreen({
    super.key,
    required this.variant,
    required this.log,
    required this.seed,
    this.mode = ArmyMode.scenario,
    this.controller,
    this.initialPosition,
    this.players,
    this.player,
    this.recordResult = true,
    this.onBattleFinished,
  });

  final Variant variant;
  final TestLog log;
  final int seed;
  final ArmyMode mode;

  /// Replaces the default controller in tests.
  final BattleController? controller;
  final Position? initialPosition;
  final int? players, player;
  final bool recordResult;
  final void Function(int winner, Position position)? onBattleFinished;

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen> {
  late final BattleController _game =
      widget.controller ??
      BattleController(
        variant: widget.variant,
        level: widget.log.level,
        players: widget.players ?? widget.log.players,
        player: widget.player ?? widget.log.side,
        mode: widget.mode,
        seed: widget.seed,
        initialPosition: widget.initialPosition,
        // Wins and losses only mean something against the computer.
        onFinished: (winner) {
          if (widget.recordResult && _game.players == 1) {
            widget.log.addResult(widget.variant.id, winner, _game.player);
          }
          widget.onBattleFinished?.call(winner, _game.pos);
        },
      );

  /// Black at the bottom, when nobody's side decides it.
  bool _turned = false;

  Variant get v => widget.variant;
  Rules get rules => widget.variant.rules;

  /// The side at the bottom of the screen.
  int get _bottom => switch (_game.players) {
    1 => _game.player,
    2 when rules.fog => _game.pos.side,
    _ => _turned ? kBlack : kWhite,
  };

  /// The side whose prisoners are on offer, or null.
  int? get _traySide => !rules.prisoners || _game.over
      ? null
      : switch (_game.players) {
          0 => null,
          1 => _game.player,
          _ => _game.pos.side,
        };

  static String _side(int side) => side == kWhite ? 'White' : 'Black';

  @override
  void dispose() {
    _game.dispose();
    super.dispose();
  }

  Future<void> _tap(int s) async {
    final options = _game.tap(s);
    if (options.isEmpty) return;
    final choice = await showDialog<Move>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Promote the pawn to'),
        children: [
          for (final m in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(m),
              child: Row(
                children: [
                  PieceIcon(piece(m.promo, _game.pos.side), size: 36),
                  const SizedBox(width: 12),
                  Text(v.unitName(m.promo)),
                ],
              ),
            ),
        ],
      ),
    );
    if (choice != null) _game.playerMove(choice);
  }

  Future<bool> _sure(String title, String text, String yes, String no) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title, style: headingStyle.copyWith(fontSize: 20)),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(no),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _giveUp() async {
    final text = _game.players == 1
        ? 'It counts as a defeat.'
        : '${_side(1 - _game.pos.side)} wins the battle.';
    if (await _sure('Give up?', text, 'Give up', 'Keep fighting')) {
      _game.giveUp();
    }
  }

  Future<void> _leave() async {
    const text = 'This battle is not saved and will not count.';
    if (await _sure('Leave the battle?', text, 'Leave', 'Stay') && mounted) {
      Navigator.of(context).pop();
    }
  }

  void _showRules() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: Palette.surface,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(v.goal, style: headingStyle.copyWith(fontSize: 18)),
            const SizedBox(height: 12),
            for (final line in ruleLines(v)) RuleLine(line),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _game,
    builder: (context, _) => PopScope(
      canPop: !_game.underway,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _leave();
      },
      child: _screen(),
    ),
  );

  Widget _screen() => Scaffold(
    appBar: AppBar(
      backgroundColor: Palette.ground,
      title: Text(
        '${v.id}. ${v.name}',
        style: headingStyle.copyWith(fontSize: 20),
      ),
      actions: [
        Text(
          rules.roundLimit > 0
              ? 'Round ${min(_game.pos.round, rules.roundLimit)}'
                    ' of ${rules.roundLimit}'
              : 'Round ${_game.pos.round}',
          style: const TextStyle(color: Palette.muted),
        ),
        IconButton(
          onPressed: _showRules,
          tooltip: 'Rules',
          icon: const Icon(Icons.menu_book_outlined),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                if (box.maxHeight > 560) _goal(),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _strip(1 - _bottom),
                      Flexible(child: _game.handover ? _cover() : _board()),
                      _strip(_bottom),
                      if (_traySide case final side?) _tray(side),
                    ],
                  ),
                ),
                if (_game.over)
                  // Leave room to look at the final position.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: box.maxHeight * .55),
                    child: _result(),
                  )
                else
                  _controls(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  /// What wins here. With 17 sets of rules that is easy to forget.
  Widget _goal() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
    child: SizedBox(
      width: double.infinity,
      child: Text(
        v.goal,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Palette.muted, height: 1.3),
      ),
    ),
  );

  Widget _board() {
    final pos = _game.pos;
    final fog = rules.fog && !_game.over && _game.players > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: BoardView(
        variant: v,
        pos: pos,
        flipped: _bottom == kBlack,
        beat: _game.beat,
        trail: _game.trail,
        onTap: _tap,
        marks: BoardMarks(
          selected: _game.selected,
          targets: {
            for (final e in _game.targets.entries)
              e.key: rules.dice && e.value.first.isAttack
                  ? pos.winChance(e.value.first)
                  : null,
          },
          checked: rules.check && pos.inCheck(pos.side)
              ? pos.kingSquare(pos.side)
              : -1,
          seen: fog ? pos.visibleTo(_bottom) : null,
          ghosts: fog ? _game.ghosts(_bottom) : const {},
        ),
      ),
    );
  }

  /// Two players in the fog: nobody sees the board while it changes hands.
  Widget _cover() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    // As large as the board, so nothing jumps.
    child: AspectRatio(
      aspectRatio: v.w / v.h,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Palette.surface,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  'Pass the phone to ${_side(_game.pos.side)}',
                  textAlign: TextAlign.center,
                  style: headingStyle.copyWith(fontSize: 22),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _game.takeOver,
                  child: Text('I am ${_side(_game.pos.side)}, show the board'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  // ----------------------------------------------------------------- strips

  String _who(int side) {
    final computer = 'Computer, ${_game.level.label.toLowerCase()}';
    return switch (_game.players) {
      0 => '${_side(side)} ($computer)',
      1 => side == _game.player ? 'You' : computer,
      _ => _side(side),
    };
  }

  Widget _strip(int side) {
    final active = !_game.over && _game.pos.side == side;
    final state = _state(side);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 4,
            height: 38,
            decoration: BoxDecoration(
              color: active ? Palette.accent : Palette.line,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _who(side),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                SizedBox(height: 20, child: _taken(side)),
              ],
            ),
          ),
          if (state != null)
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                heightFactor: 1,
                child: FittedBox(fit: BoxFit.scaleDown, child: state),
              ),
            ),
        ],
      ),
    );
  }

  Widget _taken(int side) {
    final list = [..._game.taken[side]]..sort((a, b) => b - a);
    return Semantics(
      label: list.isEmpty
          ? 'No captures'
          : 'Captured: ${list.map(v.unitName).join(', ')}',
      child: Row(
        children: [
          for (final t in list.take(12))
            Flexible(child: PieceIcon(piece(t, 1 - side), size: 20)),
        ],
      ),
    );
  }

  /// The number that matters in this variant, for one side.
  Widget? _state(int side) {
    final pos = _game.pos;
    if (rules.breakAt > 0) {
      final m = pos.morale(side);
      return SizedBox(
        width: 130,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('Morale ${(m * 100).round()}%'),
            const SizedBox(height: 5),
            LinearProgressIndicator(
              value: m,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              backgroundColor: Palette.line,
              color: m > .4 ? Palette.good : Palette.danger,
            ),
          ],
        ),
      );
    }
    if (rules.hillTurns > 0) {
      return _pips('Hill', pos.hold(side), rules.hillTurns);
    }
    if (rules.checkGoal > 0) {
      return _pips('Checks', pos.checksGiven(side), rules.checkGoal);
    }
    if (rules.territory) {
      return Row(
        children: [
          SizedBox.square(
            dimension: 14,
            child: ColoredBox(
              color: side == kWhite ? Palette.whiteLand : Palette.blackLand,
            ),
          ),
          const SizedBox(width: 8),
          Text('${pos.land(side)} of ${rules.landGoal} squares'),
        ],
      );
    }
    if (rules.dice) {
      final r = _game.rolls[side];
      return r == null ? null : RollView(r, variant: v);
    }
    if (rules.defenderHolds) {
      return Text(side == kWhite ? 'Attacker' : 'Defender');
    }
    if (rules.prisoners && side != _traySide) {
      return Row(
        children: [
          for (int t = kPawn; t <= kQueen; t++)
            if (pos.inReserve(side, t) case final n when n > 0) ...[
              PieceIcon(piece(t, side), size: 24),
              Text('$n'),
              const SizedBox(width: 4),
            ],
        ],
      );
    }
    return null;
  }

  /// A count towards a win, as dots that fill up.
  Widget _pips(String label, int n, int goal) => Semantics(
    label: '$label $n of $goal',
    excludeSemantics: true,
    child: Row(
      children: [
        Text(label),
        const SizedBox(width: 4),
        for (int i = 0; i < goal; i++)
          Container(
            width: 14,
            height: 14,
            margin: const EdgeInsets.only(left: 5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < n ? Palette.accent : null,
              border: Border.all(
                color: i < n ? Palette.accent : Palette.muted,
                width: 1.5,
              ),
            ),
          ),
      ],
    ),
  );

  // ------------------------------------------------------------------- tray

  Widget _tray(int side) {
    final pos = _game.pos;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        children: [
          for (int t = kPawn; t <= kQueen; t++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _trayButton(pos, side, t),
              ),
            ),
        ],
      ),
    );
  }

  Widget _trayButton(Position pos, int side, int t) {
    final ready = _game.myTurn && _game.moves.any((m) => m.drop == t);
    final chosen = _game.dropType == t;
    final label = '${pos.inReserve(side, t)}';
    return Semantics(
      button: true,
      enabled: ready,
      selected: chosen,
      label: 'Place ${v.unitName(t)}, $label in reserve',
      excludeSemantics: true,
      child: Material(
        color: chosen ? Palette.accent : Palette.surface,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: ValueKey('drop-$t'),
          borderRadius: BorderRadius.circular(10),
          onTap: ready ? () => _game.chooseDrop(t) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              children: [
                PieceIcon(piece(t, side), size: 30, opacity: ready ? 1 : .35),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: chosen
                        ? const Color(0xFF231A06)
                        : ready
                        ? Palette.text
                        : Palette.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- controls

  String get _message {
    if (_game.players == 0) {
      return _game.paused ? 'Paused' : '${_side(_game.pos.side)} to move';
    }
    if (_game.thinking) {
      return _game.news.isEmpty ? 'The computer is thinking' : _game.news;
    }
    if (_game.handover) return '';
    final shared = _game.players == 2;
    final turn = shared ? '${_side(_game.pos.side)} to move' : 'Your turn';
    if (_game.dropType != 0) {
      return 'Choose a square to place it on';
    }
    if (_game.hint case final hint when hint.isNotEmpty) return hint;
    if (_game.inCheck) {
      return '${shared ? _side(_game.pos.side) : 'Your'} king is in check';
    }
    if (_game.news.isNotEmpty) return _game.news;
    if (rules.movesPerTurn > 1) {
      return _game.pos.movesLeft > 1
          ? '$turn: first of two units'
          : _game.pos.locked >= 0
          ? 'Now move a different unit'
          : '$turn: one unit for the opening';
    }
    if (rules.roundLimit == 0 && _game.pos.roundsToStall <= 5) {
      final n = _game.pos.roundsToStall;
      return '$turn. The battle stalls in $n ${n == 1 ? 'round' : 'rounds'}';
    }
    return turn;
  }

  Widget _controls() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 2, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(
              _message,
              style: TextStyle(
                fontSize: 16,
                color: _game.inCheck && _game.myTurn
                    ? const Color(0xFFFF9A8A)
                    : Palette.text,
              ),
            ),
          ),
        ),
        if (_game.players == 0) ...[
          TextButton(
            onPressed: _game.cycleSpeed,
            child: Text(
              '${_game.speed < 1 ? '½' : _game.speed.toInt()}× speed',
            ),
          ),
          IconButton(
            onPressed: _game.togglePause,
            tooltip: _game.paused ? 'Continue' : 'Pause',
            icon: Icon(_game.paused ? Icons.play_arrow : Icons.pause),
          ),
        ],
        if (_game.players != 1 && !rules.fog)
          IconButton(
            onPressed: () => setState(() => _turned = !_turned),
            tooltip: 'Turn the board',
            icon: const Icon(Icons.swap_vert),
          ),
        if (_game.players > 0 && !rules.dice && !rules.fog)
          IconButton(
            onPressed: _game.canUndo ? _game.undo : null,
            tooltip: 'Take back',
            icon: const Icon(Icons.undo),
          ),
        if (_game.players > 0)
          IconButton(
            onPressed: _giveUp,
            tooltip: 'Give up',
            icon: const Icon(Icons.flag_outlined),
          ),
      ],
    ),
  );

  Widget _result() {
    final solo = _game.players == 1;
    final won = !solo || _game.winner == _game.player;
    final title = _game.winner == kDraw
        ? 'Draw'
        : !solo
        ? '${_side(_game.winner)} wins'
        : won
        ? 'Victory'
        : 'Defeat';
    final verdict = widget.log.of(v.id).verdict;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SingleChildScrollView(child: _resultBody(title, won, verdict)),
    );
  }

  Widget _resultBody(String title, bool won, Verdict? verdict) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        liveRegion: true,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$title  ',
                style: headingStyle.copyWith(
                  fontSize: 24,
                  color: won ? Palette.accent : Palette.text,
                ),
              ),
              TextSpan(
                text: _game.reason,
                style: const TextStyle(color: Palette.muted),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
      const Text('Should this variant stay in the game?'),
      const SizedBox(height: 6),
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<Verdict>(
          emptySelectionAllowed: true,
          showSelectedIcon: false,
          segments: [
            for (final x in Verdict.values)
              ButtonSegment(value: x, label: Text(x.label)),
          ],
          selected: {?verdict},
          onSelectionChanged: (s) => setState(
            () => widget.log.judge(v.id, s.isEmpty ? verdict! : s.first),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: () => _game.restart(newArmies: true),
              child: const Text('New battle'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              onPressed: _game.restart,
              child: const Text('Same armies'),
            ),
          ),
        ],
      ),
    ],
  );
}

/// Shows an attack roll: die plus bonus for both units.
class RollView extends StatelessWidget {
  const RollView(this.roll, {super.key, required this.variant});

  final Roll roll;
  final Variant variant;

  @override
  Widget build(BuildContext context) {
    final a = roll.attack, d = roll.defence;
    return Semantics(
      label:
          '${variant.unitName(roll.attacker)} rolled $a against '
          '${variant.unitName(roll.defender)} $d, '
          '${roll.won ? 'attack won' : 'attack failed'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ..._pair(roll.attackDice),
              Text(' +${roll.attackBonus} = $a   vs   '),
              ..._pair(roll.defendDice),
              Text(' +${roll.defendBonus} = $d'),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '${variant.unitName(roll.attacker)} '
            '${roll.won ? 'beat' : 'lost to'} '
            '${variant.unitName(roll.defender).toLowerCase()}',
            style: TextStyle(
              fontSize: 13,
              color: roll.won ? Palette.good : const Color(0xFFFF9A8A),
            ),
          ),
        ],
      ),
    );
  }

  /// The die that counts, then the one that does not.
  List<Widget> _pair((int, int) dice) => [
    _die(dice.$1),
    const SizedBox(width: 3),
    Opacity(opacity: .35, child: _die(dice.$2)),
  ];

  Widget _die(int n) => Container(
    width: 20,
    height: 20,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: Palette.text,
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      '$n',
      style: const TextStyle(
        color: Palette.ground,
        fontSize: 13,
        height: 1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}
