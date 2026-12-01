import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/client.dart';
import 'db/local_store.dart';
import 'screens/login_screen.dart';
import 'screens/shell_screen.dart';
import 'sync/sync_engine.dart';
import 'widgets/entity_mark.dart';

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

class GlaceTrackApp extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final token = prefs.getString('access_token');
    return MaterialApp(
      title: 'GLACETRACK',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: EntityMark.blue,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(centerTitle: false, elevation: 0),
        cardTheme: const CardThemeData(elevation: 0),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: EntityMark.tile,
          foregroundColor: EntityMark.add,
          extendedTextStyle: TextStyle(
            color: Color(0xFF142028),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      home: token == null || token.isEmpty
          ? LoginScreen(api: api, prefs: prefs)
          : ShellScreen(api: api, store: store, sync: sync, prefs: prefs),
    );
  }
}
