import 'dart:convert';
import 'dart:io';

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

  Map<String, String> get _authOnly => {
        if (token != null) 'Authorization': 'Bearer $token',
      };

  Future<Map<String, dynamic>> login(String identifiant, String motDePasse) async {
    final r = await http.post(
      Uri.parse('$baseUrl/api/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'identifiant': identifiant, 'mot_de_passe': motDePasse}),
    );
    if (r.statusCode != 200) {
      throw Exception('Identifiants invalides (${r.statusCode})');
    }
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    await prefs.setString('access_token', data['access_token'] as String);
    await prefs.setString('utilisateur', jsonEncode(data['utilisateur']));
    return data;
  }

  Future<Map<String, dynamic>> registerAppareil({
    required String code,
    required String plateforme,
    String? libelle,
  }) async {
    final r = await http.post(
      Uri.parse('$baseUrl/api/sync/appareils'),
      headers: _headers,
      body: jsonEncode({
        'code': code,
        'plateforme': plateforme,
        'libelle': libelle ?? 'Mobile GLACETRACK',
        'version_appli': '1.0.0',
      }),
    );
    if (r.statusCode != 200 && r.statusCode != 201) {
      // Appareil déjà enregistré : tenter la liste
      final list = await http.get(
        Uri.parse('$baseUrl/api/sync/appareils'),
        headers: _headers,
      );
      if (list.statusCode == 200) {
        final items = jsonDecode(list.body) as List<dynamic>;
        for (final a in items) {
          final m = a as Map<String, dynamic>;
          if ((m['code'] as String?)?.toUpperCase() == code.toUpperCase()) {
            return m;
          }
        }
      }
      throw Exception('Enregistrement appareil échoué (${r.statusCode}): ${r.body}');
    }
    return jsonDecode(r.body) as Map<String, dynamic>;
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

  Future<Map<String, dynamic>> uploadPhoto({
    required File file,
    required String categorie,
    required String linkField,
    required String linkId,
  }) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/documents/upload'),
    );
    req.headers.addAll(_authOnly);
    req.fields['categorie'] = categorie;
    req.fields[linkField] = linkId;
    req.files.add(await http.MultipartFile.fromPath('file', file.path));
    final streamed = await req.send();
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode != 200 && streamed.statusCode != 201) {
      throw Exception('Upload photo échoué (${streamed.statusCode}): $body');
    }
    return jsonDecode(body) as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> _getList(String path) async {
    final r = await http.get(Uri.parse('$baseUrl$path'), headers: _headers);
    if (r.statusCode != 200) {
      throw Exception('$path (${r.statusCode}) ${r.body}');
    }
    final data = jsonDecode(r.body);
    if (data is! List) return [];
    return [
      for (final item in data)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }

  Future<List<Map<String, dynamic>>> cartePointsVente() =>
      _getList('/api/carte/points-vente');

  Future<List<Map<String, dynamic>>> listPointsVente() => _getList('/api/points-vente');

  Future<List<Map<String, dynamic>>> listRefrigerateurs() =>
      _getList('/api/refrigerateurs');

  Future<List<Map<String, dynamic>>> listClients() =>
      _getList('/api/revendeurs-detailles');

  Future<List<Map<String, dynamic>>> listAffectations() =>
      _getList('/api/affectations');

  Future<List<Map<String, dynamic>>> listReclamations() =>
      _getList('/api/reclamations');

  Future<List<Map<String, dynamic>>> listContrats() => _getList('/api/contrats');
}
