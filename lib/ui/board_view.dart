import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../engine/core.dart';
import '../engine/variants.dart';
import '../game/controller.dart';
import 'pieces.dart';
import 'theme.dart';

/// Everything drawn on top of the bare position.
class BoardMarks {
  const BoardMarks({
    this.selected = -1,
    this.targets = const {},
    this.checked = -1,
    this.seen,
    this.ghosts = const {},
  });

  final int selected;

  /// Target square to the chance of success, or null when it is certain.
  final Map<int, double?> targets;

  /// Square of a king in check, or -1.
  final int checked;

  /// Squares the player sees; null without fog.
  final Uint8List? seen;

  /// Units the player remembers on hidden squares.
  final Map<int, int> ghosts;
}

/// The board, with taps, move animation and screen reader labels.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.variant,
    required this.pos,
    required this.flipped,
    this.beat,
    this.trail = const [],
    this.marks = const BoardMarks(),
    this.onTap,
  });

  final Variant variant;
  final Position pos;

  /// True puts black at the bottom.
  final bool flipped;
  final Beat? beat;

  /// Moves of the latest turn, marked on the board.
  final List<Move> trail;
  final BoardMarks marks;
  final void Function(int square)? onTap;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );

  @override
  void didUpdateWidget(BoardView old) {
    super.didUpdateWidget(old);
    if (widget.beat == old.beat) return;
    if (widget.beat == null || MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  String _label(int s) {
    final pos = widget.pos, marks = widget.marks;
    final parts = [pos.map.name(s)];
    if (marks.seen != null && marks.seen![s] == 0) {
      parts.add('hidden');
      if (marks.ghosts[s] case final c?) {
        parts.add(
          '${sideOf(c) == kWhite ? 'white' : 'black'} '
          '${widget.variant.unitName(typeOf(c)).toLowerCase()} last seen here',
        );
      }
    } else {
      final c = pos.sq[s];
      if (c == kWallCode) {
        parts.add('wall');
      } else if (c != 0) {
        parts.add(
          '${sideOf(c) == kWhite ? 'white' : 'black'} '
          '${widget.variant.unitName(typeOf(c)).toLowerCase()}',
        );
        if (pos.hp != null && typeOf(c) != kPawn) {
          parts.add(pos.hp![s] > 1 ? 'shield' : 'broken shield');
        }
      }
      final terrain = const [
        '',
        'mountain',
        'water',
        'bridge',
        'forest',
        'hill',
      ][pos.map.terrain[s]];
      if (terrain.isNotEmpty) parts.add(terrain);
    }
    if (marks.selected == s) parts.add('selected');
    if (marks.targets.containsKey(s)) parts.add('can move here');
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.pos.map;
    return AspectRatio(
      aspectRatio: map.w / map.h,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: CustomPaint(
              painter: BoardPainter(
                pos: widget.pos,
                flipped: widget.flipped,
                marks: widget.marks,
                beat: widget.beat,
                trail: widget.trail,
                motion: _motion,
              ),
            ),
          ),
          if (widget.onTap != null)
            Column(
              children: [
                for (int row = 0; row < map.h; row++)
                  Expanded(
                    child: Row(
                      children: [
                        for (int col = 0; col < map.w; col++)
                          Expanded(child: _cell(row, col)),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _cell(int row, int col) {
    final map = widget.pos.map;
    final s = widget.flipped
        ? row * map.w + (map.w - 1 - col)
        : (map.h - 1 - row) * map.w + col;
    return Semantics(
      button: true,
      label: _label(s),
      child: GestureDetector(
        key: ValueKey('sq-$s'),
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onTap!(s),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class BoardPainter extends CustomPainter {
  BoardPainter({
    required this.pos,
    this.flipped = false,
    this.marks = const BoardMarks(),
    this.beat,
    this.trail = const [],
    this.motion,
    this.coordinates = true,
  }) : super(repaint: motion);

  final Position pos;
  final bool flipped;
  final BoardMarks marks;
  final Beat? beat;
  final List<Move> trail;
  final Animation<double>? motion;
  final bool coordinates;

  late double _u;

  Rect _rect(int s) {
    final w = pos.map.w, h = pos.map.h;
    final x = s % w, y = s ~/ w;
    return Rect.fromLTWH(
      (flipped ? w - 1 - x : x) * _u,
      (flipped ? y : h - 1 - y) * _u,
      _u,
      _u,
    );
  }

  bool _hidden(int s) => marks.seen != null && marks.seen![s] == 0;

  @override
  void paint(Canvas canvas, Size size) {
    _u = size.width / pos.map.w;
    final t = Curves.easeOutCubic.transform(motion?.value ?? 1);
    final moving = beat != null && t < 1;
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(_u * 0.08)),
      );
    for (int s = 0; s < pos.map.size; s++) {
      _square(canvas, s);
    }
    _lastMove(canvas);
    if (marks.selected >= 0) {
      canvas.drawRect(
        _rect(marks.selected),
        Paint()..color = Palette.accent.withValues(alpha: 0.72),
      );
    }
    if (marks.checked >= 0) {
      final r = _rect(marks.checked);
      canvas.drawRect(
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Palette.danger,
              Palette.danger.withValues(alpha: 0.75),
              Palette.danger.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(r),
      );
    }
    if (moving) {
      _animate(canvas, t);
    } else {
      for (int s = 0; s < pos.sq.length; s++) {
        if (pos.sq[s] != 0 && !_hidden(s)) _unit(canvas, pos, s, _rect(s));
      }
    }
    for (int s = 0; s < pos.map.size; s++) {
      if (!_hidden(s)) continue;
      _fog(canvas, _rect(s));
      if (marks.ghosts[s] case final c?) {
        PieceArt.paint(
          canvas,
          _rect(s).deflate(_u * .12),
          c,
          opacity: .5,
          onDark: true,
        );
      }
    }
    _targets(canvas);
    canvas.restore();
  }

  // ---------------------------------------------------------------- squares

  void _square(Canvas canvas, int s) {
    final r = _rect(s).inflate(0.3);
    final x = s % pos.map.w, y = s ~/ pos.map.w;
    final dark = (x + y).isEven;
    canvas.drawRect(
      r,
      Paint()..color = dark ? Palette.darkSquare : Palette.lightSquare,
    );
    if (pos.rules.territory && pos.owner![s] != 0) {
      canvas.drawRect(
        r,
        Paint()
          ..color = (pos.owner![s] == 1 ? Palette.whiteLand : Palette.blackLand)
              .withValues(alpha: 0.5),
      );
    }
    switch (pos.map.terrain[s]) {
      case Terrain.mountain:
        _mountain(canvas, _rect(s));
      case Terrain.water:
        _water(canvas, _rect(s), dark);
      case Terrain.bridge:
        _bridge(canvas, _rect(s));
      case Terrain.forest:
        _forest(canvas, _rect(s), dark);
      case Terrain.hill:
        _hill(canvas, _rect(s));
    }
    if (coordinates) _coordinate(canvas, s, x, y, dark);
  }

  void _coordinate(Canvas canvas, int s, int x, int y, bool dark) {
    final bottom = flipped ? pos.map.h - 1 : 0;
    final left = flipped ? pos.map.w - 1 : 0;
    final r = _rect(s);
    final color = dark ? const Color(0xFF40525D) : const Color(0xFF5B707C);
    if (x == left) {
      _text(canvas, '${y + 1}', r.topLeft + Offset(_u * .05, _u * .03), color);
    }
    if (y == bottom) {
      _text(
        canvas,
        'abcdefgh'[x],
        r.bottomRight - Offset(_u * .17, _u * .24),
        color,
      );
    }
  }

  void _text(Canvas canvas, String text, Offset at, Color color) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: _u * 0.17,
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(canvas, at);
    p.dispose();
  }

  void _mountain(Canvas canvas, Rect r) {
    canvas.drawRect(r.inflate(0.3), Paint()..color = const Color(0xFF5F6469));
    Path peak(double cx, double top, double half) => Path()
      ..moveTo(r.left + _u * (cx - half), r.top + _u * .86)
      ..lineTo(r.left + _u * cx, r.top + _u * top)
      ..lineTo(r.left + _u * (cx + half), r.top + _u * .86)
      ..close();
    canvas
      ..drawPath(peak(.66, .34, .3), Paint()..color = const Color(0xFF83888C))
      ..drawPath(peak(.38, .16, .32), Paint()..color = const Color(0xFFA6ABAE))
      ..drawPath(
        Path()
          ..moveTo(r.left + _u * .38, r.top + _u * .16)
          ..lineTo(r.left + _u * .485, r.top + _u * .39)
          ..lineTo(r.left + _u * .40, r.top + _u * .33)
          ..lineTo(r.left + _u * .33, r.top + _u * .41)
          ..lineTo(r.left + _u * .275, r.top + _u * .39)
          ..close(),
        Paint()..color = const Color(0xFFF1F4F5),
      );
  }

  void _water(Canvas canvas, Rect r, bool dark) {
    canvas.drawRect(
      r.inflate(0.3),
      Paint()..color = dark ? const Color(0xFF4A8FBF) : const Color(0xFF63A5D1),
    );
    final wave = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _u * .035
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: .55);
    for (final (x, y) in const [(.14, .3), (.46, .56), (.14, .82)]) {
      canvas.drawPath(
        Path()
          ..moveTo(r.left + _u * x, r.top + _u * y)
          ..relativeQuadraticBezierTo(_u * .1, -_u * .1, _u * .2, 0)
          ..relativeQuadraticBezierTo(_u * .1, _u * .1, _u * .2, 0),
        wave,
      );
    }
  }

  void _bridge(Canvas canvas, Rect r) {
    canvas.drawRect(r.inflate(0.3), Paint()..color = const Color(0xFF4A8FBF));
    final deck = Rect.fromLTRB(
      r.left + _u * .1,
      r.top - .3,
      r.right - _u * .1,
      r.bottom + .3,
    );
    canvas.drawRect(deck, Paint()..color = const Color(0xFFC9A677));
    final plank = Paint()
      ..color = const Color(0xFF8F6E45)
      ..strokeWidth = _u * .025;
    for (int i = 1; i < 6; i++) {
      final y = r.top + _u * i / 6;
      canvas.drawLine(Offset(deck.left, y), Offset(deck.right, y), plank);
    }
    final rail = Paint()
      ..color = const Color(0xFF6F5330)
      ..strokeWidth = _u * .05;
    canvas
      ..drawLine(deck.topLeft, deck.bottomLeft, rail)
      ..drawLine(deck.topRight, deck.bottomRight, rail);
  }

  void _forest(Canvas canvas, Rect r, bool dark) {
    canvas.drawRect(
      r.inflate(0.3),
      Paint()..color = dark ? const Color(0xFF7DA57B) : const Color(0xFFA3C49C),
    );
    final leaf = Paint()..color = const Color(0xFF3F7148);
    for (final (x, y, k) in const [
      (.18, .3, .15),
      (.82, .26, .16),
      (.14, .86, .14),
      (.86, .84, .15),
      (.5, .18, .12),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(r.left + _u * x, r.top + _u * (y - k * 1.3))
          ..lineTo(r.left + _u * (x + k * .8), r.top + _u * (y + k * .5))
          ..lineTo(r.left + _u * (x - k * .8), r.top + _u * (y + k * .5))
          ..close(),
        leaf,
      );
    }
  }

  void _hill(Canvas canvas, Rect r) {
    canvas.drawRect(r.inflate(0.3), Paint()..color = const Color(0xFFD8B25E));
    for (final (k, color) in const [
      (.46, Color(0xFFC79A3F)),
      (.36, Color(0xFFDDBB6C)),
      (.24, Color(0xFFF0D894)),
    ]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: r.center,
          width: _u * k * 2,
          height: _u * k * 1.7,
        ),
        Paint()..color = color,
      );
    }
  }

  void _wall(Canvas canvas, Rect r) {
    canvas.drawRect(r.inflate(0.3), Paint()..color = const Color(0xFF6D6259));
    final brick = Paint()..color = const Color(0xFFA5978A);
    final gap = _u * .035;
    final height = _u / 4;
    for (int row = 0; row < 4; row++) {
      final y = r.top + row * height + gap / 2;
      final cuts = row.isEven ? [0.0, .5, 1.0] : [0.0, .25, .75, 1.0];
      for (int i = 0; i + 1 < cuts.length; i++) {
        canvas.drawRect(
          Rect.fromLTRB(
            r.left + _u * cuts[i] + gap / 2,
            y,
            r.left + _u * cuts[i + 1] - gap / 2,
            y + height - gap,
          ),
          brick,
        );
      }
    }
  }

  void _fog(Canvas canvas, Rect r) {
    canvas.drawRect(r.inflate(0.3), Paint()..color = const Color(0xD92A353E));
    final haze = Paint()
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = _u * .07
      ..strokeCap = StrokeCap.round;
    for (final (x, y, w) in const [(.2, .35, .4), (.4, .6, .42)]) {
      canvas.drawLine(
        Offset(r.left + _u * x, r.top + _u * y),
        Offset(r.left + _u * (x + w), r.top + _u * y),
        haze,
      );
    }
  }

  // ------------------------------------------------------------------ units

  void _unit(Canvas canvas, Position p, int s, Rect r, {double opacity = 1}) {
    final c = p.sq[s];
    if (c == kWallCode) return _wall(canvas, r);
    PieceArt.paint(canvas, r.deflate(_u * .06), c, opacity: opacity);
    if (p.hp == null) return;
    if (typeOf(c) == kPawn) return;
    _shield(
      canvas,
      Offset(r.right - _u * .19, r.bottom - _u * .2),
      whole: p.hp![s] > 1,
      opacity: opacity,
    );
  }

  /// A green shield while it holds, a cracked grey one afterwards.
  void _shield(
    Canvas canvas,
    Offset at, {
    required bool whole,
    double opacity = 1,
  }) {
    final k = _u * .15;
    final path = Path()
      ..moveTo(at.dx, at.dy - k)
      ..lineTo(at.dx + k * .85, at.dy - k * .65)
      ..quadraticBezierTo(at.dx + k * .8, at.dy + k * .6, at.dx, at.dy + k)
      ..quadraticBezierTo(
        at.dx - k * .8,
        at.dy + k * .6,
        at.dx - k * .85,
        at.dy - k * .65,
      )
      ..close();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _u * .03
      ..color = const Color(0xFF10161A).withValues(alpha: opacity);
    canvas
      ..drawPath(
        path,
        Paint()
          ..color = (whole ? const Color(0xFF4FBF73) : const Color(0xFF8C979E))
              .withValues(alpha: opacity),
      )
      ..drawPath(path, line);
    if (whole) return;
    canvas.drawPath(
      Path()
        ..moveTo(at.dx + k * .3, at.dy - k * .8)
        ..lineTo(at.dx - k * .25, at.dy - k * .1)
        ..lineTo(at.dx + k * .25, at.dy + k * .1)
        ..lineTo(at.dx - k * .15, at.dy + k * .8),
      line,
    );
  }

  void _animate(Canvas canvas, double t) {
    final b = beat!, m = b.move, before = b.before;
    for (int s = 0; s < before.sq.length; s++) {
      if (before.sq[s] == 0 || s == m.from || _hidden(s)) continue;
      _unit(
        canvas,
        before,
        s,
        _rect(s),
        opacity: s == m.to && m.isAttack && b.attackWon && _dies ? 1 - t : 1,
      );
    }
    if (m.kind == MoveKind.pass) return;
    if (m.kind == MoveKind.drop) {
      if (_hidden(m.to)) return;
      final r = _rect(m.to);
      return _unit(
        canvas,
        pos,
        m.to,
        Rect.fromCenter(
          center: r.center.translate(0, -_u * .3 * (1 - t)),
          width: r.width,
          height: r.height,
        ),
        opacity: t,
      );
    }
    // Units the player cannot see give nothing away.
    if (_hidden(m.from) && _hidden(m.to)) return;
    final from = _rect(m.from), to = _rect(m.to);
    final arrives = b.attackWon && (!m.isAttack || _dies);
    // An attack that does not kill is a lunge and a step back.
    final reach = arrives ? t : sin(t * pi) * .55;
    _unit(
      canvas,
      before,
      m.from,
      Rect.lerp(from, to, reach)!,
      opacity: pos.sq[m.from] == 0 && !b.attackWon ? 1 - t : 1,
    );
  }

  /// Whether the attacked unit is gone after the move.
  bool get _dies {
    final m = beat!.move;
    return m.kind != MoveKind.capture || pos.sq[m.from] == 0;
  }

  // ------------------------------------------------------------------ marks

  void _lastMove(Canvas canvas) {
    final paint = Paint()..color = Palette.accent.withValues(alpha: .38);
    for (final s in {
      for (final m in trail) ...[m.from, m.to],
    }) {
      if (s >= 0 && !_hidden(s)) canvas.drawRect(_rect(s), paint);
    }
  }

  void _targets(Canvas canvas) {
    marks.targets.forEach((s, chance) {
      final r = _rect(s);
      if (pos.sq[s] == 0) {
        canvas
          ..drawCircle(
            r.center,
            _u * .17,
            Paint()..color = const Color(0xB3182129),
          )
          ..drawCircle(r.center, _u * .11, Paint()..color = Palette.accent);
        return;
      }
      canvas.drawRect(
        r.deflate(_u * .045),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = _u * .09
          ..color = Palette.danger,
      );
      if (chance != null) _chance(canvas, r, chance);
    });
  }

  void _chance(Canvas canvas, Rect r, double chance) {
    final p = TextPainter(
      text: TextSpan(
        text: '${(chance * 100).round()}%',
        style: TextStyle(
          fontFamily: 'Roboto',
          fontSize: _u * .25,
          color: Colors.white,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final tag = Rect.fromCenter(
      center: Offset(r.center.dx, r.bottom - _u * .2),
      width: p.width + _u * .14,
      height: p.height + _u * .02,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(tag, Radius.circular(_u * .08)),
      Paint()..color = const Color(0xFF9E2A1B),
    );
    p.paint(canvas, tag.center - Offset(p.width / 2, p.height / 2));
    p.dispose();
  }

  @override
  bool shouldRepaint(BoardPainter old) =>
      old.pos != pos ||
      old.marks != marks ||
      old.beat != beat ||
      old.trail != trail ||
      old.flipped != flipped;
}

/// Small still picture of a battle.
class BoardThumb extends StatelessWidget {
  const BoardThumb(this.pos, {super.key, this.size = 84});

  final Position pos;
  final double size;

  @override
  Widget build(BuildContext context) {
    final map = pos.map;
    final cell = size / max(map.w, map.h);
    return SizedBox.square(
      dimension: size,
      child: Center(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(cell * map.w, cell * map.h),
            painter: BoardPainter(pos: pos, coordinates: false),
          ),
        ),
      ),
    );
  }
}
