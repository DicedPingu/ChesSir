import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../engine/core.dart';

/// Chess pieces drawn as vector shapes in a 100 x 100 box.
abstract final class PieceArt {
  static const Color _ivory = Color(0xFFFBF8EF);
  static const Color _ink = Color(0xFF1C242B);
  static const Color _inkEdge = Color(0xFF0B0F12);

  static Path _base() => Path()
    ..addRRect(RRect.fromLTRBR(20, 82, 80, 92, const Radius.circular(4)))
    ..addRRect(RRect.fromLTRBR(27, 74, 73, 83, const Radius.circular(3)));

  static final Path _pawn = _join([
    Path()
      ..moveTo(43, 48)
      ..cubicTo(43, 60, 34, 66, 32, 76)
      ..lineTo(68, 76)
      ..cubicTo(66, 66, 57, 60, 57, 48)
      ..close(),
    Path()..addOval(Rect.fromCircle(center: const Offset(50, 33), radius: 14)),
    Path()
      ..addRRect(RRect.fromLTRBR(35, 45, 65, 52, const Radius.circular(3.5))),
    _base(),
  ]);

  static final Path _rook = _join([
    Path()
      ..moveTo(26, 16)
      ..lineTo(37, 16)
      ..lineTo(37, 24)
      ..lineTo(45, 24)
      ..lineTo(45, 16)
      ..lineTo(55, 16)
      ..lineTo(55, 24)
      ..lineTo(63, 24)
      ..lineTo(63, 16)
      ..lineTo(74, 16)
      ..lineTo(74, 33)
      ..lineTo(65, 41)
      ..lineTo(68, 76)
      ..lineTo(32, 76)
      ..lineTo(35, 41)
      ..lineTo(26, 33)
      ..close(),
    _base(),
  ]);

  static final Path _bishop = _join([
    Path()
      ..moveTo(50, 15)
      ..cubicTo(66, 27, 72, 40, 67, 50)
      ..cubicTo(65, 55, 61, 58, 59, 60)
      ..lineTo(41, 60)
      ..cubicTo(39, 58, 35, 55, 33, 50)
      ..cubicTo(28, 40, 34, 27, 50, 15)
      ..close(),
    Path()..addOval(Rect.fromCircle(center: const Offset(50, 13), radius: 6)),
    Path()
      ..moveTo(43, 62)
      ..cubicTo(42, 68, 35, 71, 33, 76)
      ..lineTo(67, 76)
      ..cubicTo(65, 71, 58, 68, 57, 62)
      ..close(),
    Path()..addRRect(RRect.fromLTRBR(35, 57, 65, 64, const Radius.circular(3))),
    _base(),
  ]);

  static final Path _queen = _join([
    Path()
      ..moveTo(30, 62)
      ..lineTo(17, 31)
      ..lineTo(34, 47)
      ..lineTo(34, 21)
      ..lineTo(45, 44)
      ..lineTo(50, 17)
      ..lineTo(55, 44)
      ..lineTo(66, 21)
      ..lineTo(66, 47)
      ..lineTo(83, 31)
      ..lineTo(70, 62)
      ..lineTo(67, 76)
      ..lineTo(33, 76)
      ..close(),
    for (final (x, y) in const [
      (17.0, 29.0),
      (34.0, 19.0),
      (50.0, 14.0),
      (66.0, 19.0),
      (83.0, 29.0),
    ])
      Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: 5.5)),
    _base(),
  ]);

  static final Path _king = _join([
    Path()
      ..moveTo(50, 42)
      ..cubicTo(56, 27, 83, 27, 83, 47)
      ..cubicTo(83, 58, 72, 63, 68, 76)
      ..lineTo(32, 76)
      ..cubicTo(28, 63, 17, 58, 17, 47)
      ..cubicTo(17, 27, 44, 27, 50, 42)
      ..close(),
    Path()..addRRect(RRect.fromLTRBR(46, 6, 54, 40, const Radius.circular(2))),
    Path()..addRRect(RRect.fromLTRBR(38, 13, 62, 21, const Radius.circular(2))),
    _base(),
  ]);

  static final Path _knight = _join([
    Path()
      ..moveTo(33, 76)
      ..cubicTo(32, 62, 50, 58, 51, 46)
      ..cubicTo(45, 51, 39, 50, 33, 55)
      ..cubicTo(28, 60, 24, 63, 19, 59)
      ..cubicTo(14, 55, 16, 49, 20, 43)
      ..cubicTo(25, 35, 27, 29, 34, 23)
      ..lineTo(33, 10)
      ..lineTo(44, 18)
      ..cubicTo(66, 19, 79, 38, 73, 76)
      ..close(),
    _base(),
  ]);

  static Path _join(List<Path> parts) =>
      parts.reduce((a, b) => Path.combine(PathOperation.union, a, b));

  static Path _outline(int type) => switch (type) {
    kPawn => _pawn,
    kKnight => _knight,
    kBishop => _bishop,
    kRook => _rook,
    kQueen => _queen,
    _ => _king,
  };

  /// Lines inside the outline that give each piece its character.
  static void _details(Canvas canvas, int type, Paint line) {
    switch (type) {
      case kKnight:
        canvas
          ..drawPath(
            Path()
              ..moveTo(52, 24)
              ..cubicTo(64, 32, 68, 48, 65, 68),
            line,
          )
          ..drawCircle(const Offset(37, 33), 3.2, Paint()..color = line.color);
      case kBishop:
        canvas
          ..drawLine(const Offset(50, 28), const Offset(50, 48), line)
          ..drawLine(const Offset(41, 37), const Offset(59, 37), line);
      case kRook:
        canvas.drawLine(const Offset(37, 41), const Offset(63, 41), line);
      case kQueen:
        canvas.drawLine(const Offset(34, 64), const Offset(66, 64), line);
      case kKing:
        canvas.drawPath(
          Path()
            ..moveTo(50, 44)
            ..lineTo(50, 62)
            ..moveTo(34, 66)
            ..quadraticBezierTo(50, 60, 66, 66),
          line,
        );
    }
    canvas.drawLine(const Offset(29, 82.5), const Offset(71, 82.5), line);
  }

  /// [onDark] gives black pieces a light edge, for use outside the board.
  static void paint(
    Canvas canvas,
    Rect box,
    int code, {
    double opacity = 1,
    bool onDark = false,
  }) {
    if (opacity <= 0) return;
    final type = typeOf(code), white = sideOf(code) == kWhite;
    canvas.save();
    if (opacity < 1) {
      canvas.saveLayer(
        box.inflate(4),
        Paint()..color = Colors.black.withValues(alpha: opacity),
      );
    }
    canvas
      ..translate(box.left, box.top)
      ..scale(box.width / 100, box.height / 100);
    final path = _outline(type);
    canvas
      ..drawPath(path, Paint()..color = white ? _ivory : _ink)
      ..drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.6
          ..strokeJoin = StrokeJoin.round
          ..color = white
              ? _ink
              : onDark
              ? const Color(0xFFB9C6CD)
              : _inkEdge,
      );
    _details(
      canvas,
      type,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = white ? _ink : const Color(0xFFB9C6CD),
    );
    if (opacity < 1) canvas.restore();
    canvas.restore();
  }
}

/// A piece on its own, for trays and captured units.
class PieceIcon extends StatelessWidget {
  const PieceIcon(this.code, {super.key, this.size = 28, this.opacity = 1});

  final int code;
  final double size, opacity;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _PiecePainter(code, opacity),
  );
}

class _PiecePainter extends CustomPainter {
  const _PiecePainter(this.code, this.opacity);
  final int code;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) => PieceArt.paint(
    canvas,
    Offset.zero & Size.square(min(size.width, size.height)),
    code,
    opacity: opacity,
    onDark: true,
  );

  @override
  bool shouldRepaint(_PiecePainter old) =>
      old.code != code || old.opacity != opacity;
}
