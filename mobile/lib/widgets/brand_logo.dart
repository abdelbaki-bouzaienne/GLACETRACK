import 'package:flutter/material.dart';

enum BrandLogoVariant { hero, menu, bar }

/// Icône + textes réels. La taille reste lisible, les couleurs suivent le thème.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.variant = BrandLogoVariant.menu});

  final BrandLogoVariant variant;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glace = dark ? const Color(0xFFF4FFFF) : const Color(0xFF08494C);
    final track = dark ? const Color(0xFF5DCEC8) : const Color(0xFF127E78);
    final kicker = dark ? const Color(0xFF7ED4D2) : const Color(0xFF0D6B6E);
    final slogan = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.78);
    final mark = switch (variant) {
      BrandLogoVariant.hero => 86.0,
      BrandLogoVariant.menu => 54.0,
      BrandLogoVariant.bar => 40.0,
    };
    final nameSize = switch (variant) {
      BrandLogoVariant.hero => 34.0,
      BrandLogoVariant.menu => 22.0,
      BrandLogoVariant.bar => 18.0,
    };
    final kickerSize = switch (variant) {
      BrandLogoVariant.hero => 14.0,
      BrandLogoVariant.menu => 12.0,
      BrandLogoVariant.bar => 11.0,
    };
    final sloganSize = switch (variant) {
      BrandLogoVariant.hero => 15.0,
      BrandLogoVariant.menu => 12.5,
      BrandLogoVariant.bar => 11.0,
    };
    final words = Column(
      crossAxisAlignment:
          variant == BrandLogoVariant.hero ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          'RÉSEAU GLACIER',
          style: TextStyle(
            color: kicker,
            fontSize: kickerSize,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.4,
            height: 1.15,
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: 'GLACE', style: TextStyle(color: glace)),
              TextSpan(text: 'TRACK', style: TextStyle(color: track)),
            ],
          ),
          style: TextStyle(
            fontSize: nameSize,
            fontWeight: FontWeight.w800,
            height: 1.05,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Suivre  •  Gérer  •  Optimiser',
          style: TextStyle(
            color: slogan,
            fontSize: sloganSize,
            fontWeight: FontWeight.w600,
            height: 1.2,
          ),
        ),
      ],
    );
    final icon = ClipRRect(
      borderRadius: BorderRadius.circular(mark * 0.22),
      child: Image.asset(
        'assets/brand/logo-mark.png',
        width: mark,
        height: mark,
        fit: BoxFit.cover,
      ),
    );
    if (variant == BrandLogoVariant.hero) {
      return Column(
        children: [
          icon,
          const SizedBox(height: 12),
          words,
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(width: 10),
        Flexible(child: words),
      ],
    );
  }
}
