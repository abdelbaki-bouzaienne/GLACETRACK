import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Épingle compacte d'un point de vente : couleur et pictogramme selon le type,
/// sans libellé (le texte reste dans la légende et la fiche).
class PdvPin extends StatelessWidget {
  const PdvPin({
    super.key,
    required this.type,
    this.panne = false,
    this.maintenance = false,
  });

  final String? type;
  final bool panne;
  final bool maintenance;

  @override
  Widget build(BuildContext context) {
    final spec = pdvTypeSpec(type);
    final alert = panne
        ? const Color(0xFFB42318)
        : maintenance
            ? const Color(0xFFB54708)
            : null;
    return Semantics(
      label: spec.label,
      child: CustomPaint(
        size: const Size(36, 44),
        painter: _PinPainter(color: spec.color, glyph: spec.glyph, alert: alert),
      ),
    );
  }
}

enum PdvGlyph { epicerie, superette, supermarche, grandeSurface, autre }

class PdvTypeSpec {
  const PdvTypeSpec(this.code, this.label, this.color, this.glyph);
  final String code;
  final String label;
  final Color color;
  final PdvGlyph glyph;
}

const pdvTypes = <PdvTypeSpec>[
  PdvTypeSpec('EPICERIE', 'Épicerie', Color(0xFF1D6FE8), PdvGlyph.epicerie),
  PdvTypeSpec('SUPERETTE', 'Superette', Color(0xFF1F9D4A), PdvGlyph.superette),
  PdvTypeSpec('SUPERMARCHE', 'Supermarché', Color(0xFFE86A12), PdvGlyph.supermarche),
  PdvTypeSpec('GRANDE_SURFACE', 'Grande surface', Color(0xFF7A3FF2), PdvGlyph.grandeSurface),
  PdvTypeSpec('AUTRE', 'Autre', Color(0xFF667085), PdvGlyph.autre),
];

PdvTypeSpec pdvTypeSpec(String? type) {
  final code = (type ?? '').toUpperCase();
  for (final spec in pdvTypes) {
    if (spec.code == code) return spec;
  }
  return pdvTypes.last;
}

class _PinPainter extends CustomPainter {
  _PinPainter({required this.color, required this.glyph, this.alert});

  final Color color;
  final PdvGlyph glyph;
  final Color? alert;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = w * 0.38;
    final head = Offset(w / 2, r + 2);

    final circle = Path()..addOval(Rect.fromCircle(center: head, radius: r));
    final tip = Path()
      ..moveTo(head.dx - r * 0.46, head.dy + r * 0.42)
      ..lineTo(head.dx, h - 1)
      ..lineTo(head.dx + r * 0.46, head.dy + r * 0.42)
      ..close();
    final pin = Path.combine(PathOperation.union, circle, tip);

    canvas.drawPath(
      pin.shift(const Offset(0, 1.2)),
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
    );
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawCircle(head, r * 0.68, Paint()..color = Colors.white);

    canvas.save();
    canvas.translate(head.dx, head.dy);
    _glyph(canvas, color, glyph, r * 0.95);
    canvas.restore();

    final alertColor = alert;
    if (alertColor != null) {
      final c = Offset(head.dx + r * 0.72, head.dy - r * 0.72);
      canvas.drawCircle(c, 4.2, Paint()..color = Colors.white);
      canvas.drawCircle(c, 3.1, Paint()..color = alertColor);
    }
  }

  void _glyph(Canvas canvas, Color color, PdvGlyph glyph, double s) {
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.45
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;
    final white = Paint()
      ..color = Colors.white
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    switch (glyph) {
      case PdvGlyph.epicerie:
        canvas.drawArc(
          Rect.fromCenter(center: Offset(0, -s * 0.22), width: s * 0.78, height: s * 0.62),
          math.pi * 1.12,
          math.pi * 0.76,
          false,
          ink..strokeWidth = 1.6,
        );
        final basket = Path()
          ..moveTo(-s * 0.42, s * 0.02)
          ..lineTo(-s * 0.28, s * 0.42)
          ..lineTo(s * 0.28, s * 0.42)
          ..lineTo(s * 0.42, s * 0.02)
          ..close();
        canvas.drawPath(basket, fill);
        canvas.drawLine(Offset(-s * 0.34, s * 0.16), Offset(s * 0.34, s * 0.16), white);
      case PdvGlyph.superette:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.4, -s * 0.05, s * 0.8, s * 0.46),
            const Radius.circular(1.2),
          ),
          Paint()..color = color.withValues(alpha: 0.2),
        );
        for (var i = 0; i < 3; i++) {
          canvas.drawArc(
            Rect.fromCenter(
              center: Offset(-s * 0.28 + i * s * 0.28, -s * 0.16),
              width: s * 0.3,
              height: s * 0.36,
            ),
            math.pi,
            math.pi,
            true,
            fill,
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset(0, s * 0.2), width: s * 0.22, height: s * 0.24),
            const Radius.circular(1),
          ),
          fill,
        );
      case PdvGlyph.supermarche:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.48, -s * 0.42, s * 0.96, s * 0.34),
            const Radius.circular(1.5),
          ),
          fill,
        );
        canvas.drawLine(Offset(-s * 0.36, s * 0.16), Offset(s * 0.22, s * 0.16), ink);
        canvas.drawLine(Offset(-s * 0.22, s * 0.16), Offset(-s * 0.36, -s * 0.04), ink);
        canvas.drawLine(Offset(s * 0.22, s * 0.16), Offset(s * 0.34, -s * 0.02), ink);
        canvas.drawCircle(Offset(-s * 0.18, s * 0.32), 1.7, fill);
        canvas.drawCircle(Offset(s * 0.14, s * 0.32), 1.7, fill);
      case PdvGlyph.grandeSurface:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.5, -s * 0.22, s, s * 0.34),
            const Radius.circular(1.5),
          ),
          fill,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(-s * 0.16, -s * 0.42, s * 0.28, s * 0.22),
            const Radius.circular(1),
          ),
          fill,
        );
        canvas.drawLine(Offset(-s * 0.34, s * 0.28), Offset(s * 0.34, s * 0.28), ink);
        canvas.drawLine(Offset(-s * 0.34, s * 0.4), Offset(s * 0.34, s * 0.4), ink);
      case PdvGlyph.autre:
        canvas.drawCircle(Offset.zero, s * 0.4, ink);
        canvas.drawLine(Offset(-s * 0.18, 0), Offset(s * 0.18, 0), ink);
        canvas.drawLine(Offset(0, -s * 0.18), Offset(0, s * 0.18), ink);
    }
  }

  @override
  bool shouldRepaint(covariant _PinPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.glyph != glyph ||
        oldDelegate.alert != alert;
  }
}
