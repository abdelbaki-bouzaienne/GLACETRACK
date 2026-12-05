import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/client.dart';
import 'db/local_store.dart';
import 'screens/login_screen.dart';
import 'screens/shell_screen.dart';
import 'sync/sync_engine.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'http://10.0.2.2:8000',
  );
  final prefs = await SharedPreferences.getInstance();
  final store = LocalStore();
  final api = ApiClient(baseUrl: apiBase, prefs: prefs);
  final sync = SyncEngine(api: api, store: store, prefs: prefs);
  runApp(GlaceTrackApp(api: api, store: store, sync: sync, prefs: prefs));
}

class GlaceTrackApp extends StatefulWidget {
  const GlaceTrackApp({
    super.key,
    required this.api,
    required this.store,
    required this.sync,
    required this.prefs,
  });

  final ApiClient api;
  final LocalStore store;
  final SyncEngine sync;
  final SharedPreferences prefs;

  @override
  State<GlaceTrackApp> createState() => _GlaceTrackAppState();
}

class _GlaceTrackAppState extends State<GlaceTrackApp> {
  late final ThemeController _theme = ThemeController(widget.prefs);

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final token = widget.prefs.getString('access_token');
    final home = token == null || token.isEmpty
        ? LoginScreen(api: widget.api, prefs: widget.prefs)
        : ShellScreen(
            api: widget.api,
            store: widget.store,
            sync: widget.sync,
            prefs: widget.prefs,
          );
    return ThemeScope(
      controller: _theme,
      child: AnimatedBuilder(
        animation: _theme,
        builder: (context, child) {
          return MaterialApp(
            title: 'GLACETRACK',
            theme: glacetrackTheme(Brightness.light),
            darkTheme: glacetrackTheme(Brightness.dark),
            themeMode: _theme.mode,
            home: child,
          );
        },
        child: home,
      ),
    );
  }
}
