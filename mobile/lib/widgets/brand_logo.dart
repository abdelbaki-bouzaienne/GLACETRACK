import 'package:flutter/material.dart';

/// Logo horizontal. Sur un thème sombre, « GLACE » reste clair.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.height = 88,
    this.alignment = Alignment.centerLeft,
  });

  final double height;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Image.asset(
      dark
          ? 'assets/brand/logo-glacetrack-dark.png'
          : 'assets/brand/logo-glacetrack.png',
      height: height,
      fit: BoxFit.contain,
      alignment: alignment,
      semanticLabel: 'GLACETRACK, suivre, gérer, optimiser',
    );
  }
}
