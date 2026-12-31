import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../engine/ai.dart';
import '../engine/core.dart';
import '../engine/variants.dart';
import '../game/test_log.dart';
import 'battle_screen.dart';
import 'board_view.dart';
import 'theme.dart';

/// Shows the armies and rules of a variant and sets up the battle.
class BriefingScreen extends StatefulWidget {
  const BriefingScreen({super.key, required this.variant, required this.log});

  final Variant variant;
  final TestLog log;

  @override
  State<BriefingScreen> createState() => _BriefingScreenState();
}

class _BriefingScreenState extends State<BriefingScreen> {
  late final int _seed = widget.variant.id;
  ArmyMode _mode = ArmyMode.scenario;
  late Position _pos = widget.variant.start(_seed, _mode);

  /// In the fog the briefing shows no more than the battle will.
  Uint8List? get _scouted =>
      !widget.variant.rules.fog || widget.log.players == 0
      ? null
      : widget.log.players == 1
      ? _pos.visibleTo(widget.log.side)
      : Uint8List(_pos.sq.length);

  void _fight() => Navigator.of(context).pushReplacement(
    MaterialPageRoute<void>(
      builder: (_) => BattleScreen(
        variant: widget.variant,
        log: widget.log,
        seed: _seed,
        mode: _mode,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final v = widget.variant, log = widget.log;
    final size = MediaQuery.sizeOf(context);
    final boardWidth = min(
      min(size.width, 620.0) - 32,
      size.height * .42 * v.w / v.h,
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Palette.ground,
        title: Text(
          '${v.id}. ${v.name}',
          style: headingStyle.copyWith(fontSize: 22),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                    children: [
                      Center(
                        child: SizedBox(
                          width: boardWidth,
                          child: BoardView(
                            variant: v,
                            pos: _pos,
                            flipped: log.players == 1 && log.side == kBlack,
                            marks: BoardMarks(seen: _scouted),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(v.goal, style: headingStyle.copyWith(fontSize: 18)),
                      const SizedBox(height: 10),
                      if (_mode == ArmyMode.scenario) RuleLine(v.scenarioTip),
                      for (final line in ruleLines(v)) RuleLine(line),
                    ],
                  ),
                ),
                _footer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Who fights, in one line that is always on screen, and the start button.
  Widget _footer() => Material(
    color: Palette.surface,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        children: [
          Row(
            children: [
              Icon(switch (widget.log.players) {
                0 => Icons.visibility_outlined,
                1 => Icons.person_outline,
                _ => Icons.people_outline,
              }, color: Palette.muted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _setup,
                  style: const TextStyle(fontSize: 15, height: 1.3),
                ),
              ),
              TextButton(onPressed: _change, child: const Text('Change')),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _fight,
              child: const Text('Start battle'),
            ),
          ),
        ],
      ),
    ),
  );

  String get _setup {
    final log = widget.log, level = log.level.label.toLowerCase();
    final armies = _mode == ArmyMode.scenario
        ? ''
        : ', ${_mode.label.toLowerCase()} armies';
    return switch (log.players) {
          0 => 'Watch two computers, $level',
          1 =>
            'You play ${log.side == kWhite ? 'White' : 'Black'}, '
                'computer on $level',
          _ => 'Two players, one phone',
        } +
        armies;
  }

  Future<void> _change() => showModalBottomSheet<void>(
    context: context,
    backgroundColor: Palette.surface,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: StatefulBuilder(
        builder: (context, redraw) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: _choices((change) {
              setState(change);
              redraw(() {});
            }),
          ),
        ),
      ),
    ),
  );

  List<Widget> _choices(void Function(VoidCallback) set) {
    final v = widget.variant, log = widget.log;
    final siege = v.rules.defenderHolds;
    return [
      _choice<int>(
        'Players',
        const [0, 1, 2],
        (n) => const ['0: watch', '1: vs AI', '2: share'][n],
        log.players,
        (n) => set(() => log.setPlayers(n)),
      ),
      if (log.players < 2)
        _choice<AiLevel>(
          'Computer',
          AiLevel.values,
          (l) => l.label,
          log.level,
          (l) => set(() => log.setLevel(l)),
        ),
      if (log.players == 1)
        _choice<int>(
          'You play',
          const [kWhite, kBlack],
          (s) => s == kWhite
              ? (siege ? 'White, attack' : 'White, first')
              : (siege ? 'Black, defend' : 'Black'),
          log.side,
          (s) => set(() => log.setSide(s)),
        ),
      if (v.armyModes.length > 1)
        _choice<ArmyMode>('Battle format', v.armyModes, (m) => m.label, _mode, (
          m,
        ) {
          set(() {
            _mode = m;
            _pos = v.start(_seed, _mode);
          });
        }),
    ];
  }

  Widget _choice<T extends Object>(
    String title,
    List<T> values,
    String Function(T) label,
    T current,
    void Function(T) onChanged,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(color: Palette.muted)),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<T>(
            showSelectedIcon: false,
            segments: [
              for (final v in values)
                ButtonSegment(value: v, label: Text(label(v))),
            ],
            selected: {current},
            onSelectionChanged: (s) => onChanged(s.first),
          ),
        ),
      ],
    ),
  );
}

/// The variant's own rules, plus the house rules it shares with the others.
List<String> ruleLines(Variant v) => [
  ...v.details,
  if (v.rules.bareKing && v.rules.royal)
    v.rules.prisoners
        ? 'An army with only its king left, and no reserve, surrenders.'
        : 'An army with only its king left surrenders.',
  if (v.rules.check && v.rules.stalemateLoses)
    'An army that cannot move has lost.',
  if (v.rules.strongerHolds && v.rules.roundLimit == 0)
    'If nothing is captured and no pawn moves for '
        '${v.rules.quietLimit ~/ (2 * v.rules.movesPerTurn)} rounds'
        '${v.rules.repetitionEnds ? ', or a position repeats three times' : ''}'
        ', the stronger army wins.',
];

class RuleLine extends StatelessWidget {
  const RuleLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 8, right: 10),
          child: SizedBox.square(
            dimension: 6,
            child: ColoredBox(color: Palette.accent),
          ),
        ),
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 15, height: 1.4)),
        ),
      ],
    ),
  );
}
