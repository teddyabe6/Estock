import 'dart:math';

import 'package:flutter/material.dart';

/// A scan code, drawn from the rows of ones and zeros the server sends, for
/// the camera of another phone.
///
/// Dark on white with a white edge, in the dark theme too: many cameras read
/// nothing else.
class ScanCode extends StatelessWidget {
  const ScanCode(this.rows, {super.key, required this.label, this.size = 200});

  final List<String> rows;

  /// What it is, for somebody who has the screen read to them.
  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      image: true,
      child: CustomPaint(size: Size.square(size), painter: _Squares(rows)),
    );
  }
}

class _Squares extends CustomPainter {
  const _Squares(this.rows);

  final List<String> rows;

  /// The white edge a camera needs around it, in squares.
  static const _edge = 4;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
      Paint()..color = Colors.white,
    );
    if (rows.isEmpty) return;
    final side = size.shortestSide / (max(rows.length, rows.first.length) + 2 * _edge);
    final dark = Paint()
      ..color = Colors.black
      // Squares that touch: smoothed, each would have a pale line around it.
      ..isAntiAlias = false;
    for (final (y, row) in rows.indexed) {
      for (final run in RegExp('1+').allMatches(row)) {
        canvas.drawRect(
          Rect.fromLTWH(
            (run.start + _edge) * side,
            (y + _edge) * side,
            (run.end - run.start) * side,
            side,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_Squares old) => old.rows != rows;
}
