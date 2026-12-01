import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Tuile de la planche : fond bleu clair, illustration colorée.
/// L'état actif est un liseré bleu, le dessin ne passe pas au blanc.
class EntityMark extends StatelessWidget {
  const EntityMark({
    super.key,
    required this.name,
    this.selected = false,
    this.size = 42,
  });

  final String name;
  final bool selected;
  final double size;

  static const blue = Color(0xFF1565C0);
  static const tile = Color(0xFFE7F2FC);
  static const add = Color(0xFF1F9D55);
  static const edit = Color(0xFF1D6FE8);
  static const delete = Color(0xFFE23B3B);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? const Color(0xFFD7E9FB) : tile,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: Border.all(
          color: selected ? blue : blue.withValues(alpha: 0.14),
          width: selected ? 2 : 1,
        ),
      ),
      child: SvgPicture.asset(
        'assets/board/$name.svg',
        width: size * 0.72,
        height: size * 0.72,
      ),
    );
  }
}

/// Pastille d'action de la planche : disque coloré, glyphe blanc.
class ActionDisc extends StatelessWidget {
  const ActionDisc({super.key, required this.color, required this.icon, this.size = 28});

  final Color color;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(icon, color: Colors.white, size: size * 0.58),
    );
  }
}
