import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'theme';

class ThemeController extends ChangeNotifier {
  ThemeController(this.prefs) {
    _dark = prefs.getString(_key) == 'dark';
  }

  final SharedPreferences prefs;
  bool _dark = false;

  bool get isDark => _dark;
  ThemeMode get mode => _dark ? ThemeMode.dark : ThemeMode.light;

  Future<void> toggle() async {
    _dark = !_dark;
    await prefs.setString(_key, _dark ? 'dark' : 'light');
    notifyListeners();
  }
}

class ThemeScope extends InheritedNotifier<ThemeController> {
  const ThemeScope({super.key, required ThemeController controller, required super.child})
      : super(notifier: controller);

  static ThemeController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ThemeScope>();
    assert(scope != null, 'ThemeScope manquant');
    return scope!.notifier!;
  }
}

ThemeData glacetrackTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0D6B6E),
    brightness: brightness,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      elevation: 0,
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      iconTheme: IconThemeData(color: scheme.primary),
    ),
    cardTheme: const CardThemeData(elevation: 0),
    iconTheme: IconThemeData(color: scheme.primary),
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: scheme.primaryContainer,
    ),
  );
}

/// Icône soleil ou lune, selon le thème actif.
class ThemeModeButton extends StatelessWidget {
  const ThemeModeButton({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = ThemeScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tip = dark ? 'Thème clair' : 'Thème sombre';
    return IconButton(
      tooltip: tip,
      onPressed: controller.toggle,
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    );
  }
}
