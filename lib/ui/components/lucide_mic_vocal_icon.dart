import 'package:flutter/material.dart';

class LucideMicVocalIcon extends StatelessWidget {
  final double size;
  final Color color;

  const LucideMicVocalIcon({super.key, this.size = 13, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _LucideMicVocalPainter(color)),
    );
  }
}

class _LucideMicVocalPainter extends CustomPainter {
  final Color color;

  _LucideMicVocalPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = Path()
      ..moveTo(11, 7.601)
      ..lineTo(5.006, 15.791)
      ..arcToPoint(
        const Offset(5.106, 17.089),
        radius: const Radius.circular(1),
        clockwise: false,
      )
      ..lineTo(5.923, 17.907)
      ..arcToPoint(
        const Offset(7.237, 17.994),
        radius: const Radius.circular(1),
        clockwise: false,
      )
      ..lineTo(15.09, 12);

    final cord = Path()
      ..moveTo(16.5, 21.174)
      ..cubicTo(15.5, 20.5, 14.372, 20, 13, 20)
      ..cubicTo(10.942, 20, 9.072, 22.356, 7, 22)
      ..cubicTo(4.928, 21.644, 4.225, 18.631, 5.5, 17.5);

    canvas.drawPath(body, paint);
    canvas.drawPath(cord, paint);
    canvas.drawCircle(const Offset(16, 7), 5, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LucideMicVocalPainter oldDelegate) {
    return oldDelegate.color != color;
  }
}
