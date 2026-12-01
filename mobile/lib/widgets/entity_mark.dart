import 'package:flutter/material.dart';

/// Tuile d’entité partagée avec le web : fond bleu clair, glyphe bleu,
/// version pleine quand l’entrée est active.
class EntityMark extends StatelessWidget {
  const EntityMark({
    super.key,
    required this.icon,
    this.selected = false,
    this.size = 36,
  });

  final IconData icon;
  final bool selected;
  final double size;

  static const blue = Color(0xFF1565C0);
  static const tile = Color(0xFFE7F2FC);
  static const add = Color(0xFF1F9D55);
  static const edit = Color(0xFF1D6FE8);
  static const delete = Color(0xFFD92D20);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? blue : tile,
        borderRadius: BorderRadius.circular(size * 0.32),
        border: selected ? null : Border.all(color: blue.withValues(alpha: 0.14)),
      ),
      child: Icon(
        icon,
        size: size * 0.52,
        color: selected ? Colors.white : blue,
      ),
    );
  }
}
