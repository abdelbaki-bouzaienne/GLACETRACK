import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  ApiClient({required this.baseUrl, required this.prefs});

  final String baseUrl;
  final SharedPreferences prefs;

  String? get token => prefs.getString('access_token');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> login(String identifiant, String motDePasse) async {
    final r = await http.post(
      Uri.parse('$baseUrl/api/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'identifiant': identifiant, 'mot_de_passe': motDePasse}),
    );
    if (r.statusCode != 200) {
      throw Exception('Identifiants invalides');
    }
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    await prefs.setString('access_token', data['access_token'] as String);
    await prefs.setString('utilisateur', jsonEncode(data['utilisateur']));
    return data;
  }

  Future<Map<String, dynamic>> syncPull({String? since, String? appareilId}) async {
    final params = <String, String>{};
    if (since != null) params['since'] = since;
    if (appareilId != null) params['appareil_id'] = appareilId;
    final uri = Uri.parse('$baseUrl/api/sync/pull').replace(queryParameters: params);
    final r = await http.get(uri, headers: _headers);
    if (r.statusCode != 200) throw Exception('Pull échoué (${r.statusCode})');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> syncPush(Map<String, dynamic> body) async {
    final r = await http.post(
      Uri.parse('$baseUrl/api/sync/push'),
      headers: _headers,
      body: jsonEncode(body),
    );
    if (r.statusCode != 200) throw Exception('Push échoué (${r.statusCode}): ${r.body}');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<List<dynamic>> listPointsVente() async {
    final r = await http.get(Uri.parse('$baseUrl/api/points-vente'), headers: _headers);
    if (r.statusCode != 200) throw Exception('Chargement PV échoué');
    return jsonDecode(r.body) as List<dynamic>;
  }

  Future<List<dynamic>> listRefrigerateurs() async {
    final r = await http.get(Uri.parse('$baseUrl/api/refrigerateurs'), headers: _headers);
    if (r.statusCode != 200) throw Exception('Chargement frigos échoué');
    return jsonDecode(r.body) as List<dynamic>;
  }
}
