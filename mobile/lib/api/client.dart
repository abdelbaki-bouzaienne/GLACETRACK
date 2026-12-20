import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app_version.dart';
import '../net/offline.dart';

class ApiStatusException implements Exception {
  ApiStatusException(this.action, this.statusCode, [this.body = '']);

  final String action;
  final int statusCode;
  final String body;

  bool get notFound => statusCode == 404;

  /// 404 de /sync/pull ou /sync/push : l'UUID n'est plus en base.
  bool get appareilIntrouvable =>
      notFound && body.contains('Appareil introuvable');

  @override
  String toString() {
    final detail = body.trim();
    final short = detail.length > 160 ? detail.substring(0, 160) : detail;
    if (short.isEmpty) return '$action échoué ($statusCode)';
    return '$action échoué ($statusCode) : $short';
  }
}

class ApiClient {
  ApiClient({required this.baseUrl, required this.prefs});

  final String baseUrl;
  final SharedPreferences prefs;

  static const offlineToken = 'offline-local';

  String? get token => prefs.getString('access_token');

  bool get isOfflineSession => token == offlineToken;

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null && !isOfflineSession)
          'Authorization': 'Bearer $token',
      };

  Map<String, String> get _authOnly => {
        if (token != null && !isOfflineSession)
          'Authorization': 'Bearer $token',
      };

  /// Enveloppe réseau : session offline → erreur locale ; sinon timeout court.
  ///
  /// Attention : ne jamais s’appeler soi-même (Stack Overflow).
  Future<T> _guard<T>(
    Future<T> Function() run, {
    Duration timeout = const Duration(seconds: 8),
  }) {
    if (isOfflineSession) {
      return Future<T>.error(OfflineException('session hors ligne'));
    }
    return guardNetwork(run, timeout: timeout);
  }

  Future<Map<String, dynamic>> fetchHealth() async {
    return guardNetwork(() async {
      final r = await http.get(Uri.parse('$baseUrl/health'));
      if (r.statusCode != 200) {
        throw Exception('health ${r.statusCode}');
      }
      return jsonDecode(r.body) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> login(
      String identifiant, String motDePasse) async {
    return guardNetwork(() async {
      final r = await http.post(
        Uri.parse('$baseUrl/api/auth/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(
            {'identifiant': identifiant, 'mot_de_passe': motDePasse}),
      );
      if (r.statusCode != 200) {
        throw Exception('Identifiants invalides (${r.statusCode})');
      }
      final data = jsonDecode(r.body) as Map<String, dynamic>;
      final next = data['utilisateur'];
      final nextScope = next is Map ? _cacheScopeOf(next) : null;
      // La déconnexion retire `utilisateur` : on compare au dernier périmètre
      // mémorisé, sinon le cache SQLite d'un autre compte resterait affiché.
      final previousScope = prefs.getString('cache_scope') ?? _storedCacheScope();
      if (previousScope != null &&
          nextScope != null &&
          previousScope != nextScope) {
        await prefs.remove('appareil_id');
        await prefs.remove('appareil_code');
        await prefs.remove('sync_cursor');
        await prefs.remove('pull_generation');
        await prefs.setBool('clear_local_cache', true);
      }
      if (nextScope != null) {
        await prefs.setString('cache_scope', nextScope);
      }
      await prefs.setString('access_token', data['access_token'] as String);
      await prefs.setString('utilisateur', jsonEncode(data['utilisateur']));
      return data;
    });
  }

  String? _storedCacheScope() {
    final raw = prefs.getString('utilisateur');
    if (raw == null || raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw);
      if (data is Map) return _cacheScopeOf(data);
    } catch (_) {}
    return null;
  }

  static String _cacheScopeOf(Map<dynamic, dynamic> user) {
    return [
      user['id']?.toString() ?? '',
      user['revendeur_gros_id']?.toString() ?? '',
      user['revendeur_detaille_id']?.toString() ?? '',
    ].join('|');
  }

  Future<Map<String, dynamic>> registerAppareil({
    required String code,
    required String plateforme,
    String? libelle,
  }) async {
    return _guard(() async {
      final r = await http.post(
        Uri.parse('$baseUrl/api/sync/appareils'),
        headers: _headers,
        body: jsonEncode({
          'code': code,
          'plateforme': plateforme,
          'libelle': libelle ?? 'Mobile GLACETRACK',
          'version_appli': appVersion,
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
        throw ApiStatusException(
            'Enregistrement appareil', r.statusCode, r.body);
      }
      return jsonDecode(r.body) as Map<String, dynamic>;
    });
  }

  Future<Map<String, dynamic>> syncPull(
      {String? since, String? appareilId}) async {
    return _guard(() async {
      final params = <String, String>{};
      if (since != null) params['since'] = since;
      if (appareilId != null) params['appareil_id'] = appareilId;
      final uri =
          Uri.parse('$baseUrl/api/sync/pull').replace(queryParameters: params);
      final r = await http.get(uri, headers: _headers);
      if (r.statusCode != 200) {
        throw ApiStatusException('Pull', r.statusCode, r.body);
      }
      return jsonDecode(r.body) as Map<String, dynamic>;
    }, timeout: const Duration(seconds: 120));
  }

  Future<Map<String, dynamic>> syncPush(Map<String, dynamic> body) async {
    return _guard(() async {
      final r = await http.post(
        Uri.parse('$baseUrl/api/sync/push'),
        headers: _headers,
        body: jsonEncode(body),
      );
      if (r.statusCode != 200) {
        throw ApiStatusException('Push', r.statusCode, r.body);
      }
      return jsonDecode(r.body) as Map<String, dynamic>;
    }, timeout: const Duration(seconds: 120));
  }

  Future<Map<String, dynamic>> uploadPhoto({
    required File file,
    required String categorie,
    required String linkField,
    required String linkId,
  }) async {
    if (isOfflineSession) throw OfflineException('session hors ligne');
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

  Future<List<Map<String, dynamic>>> listPiecesJointes({
    required String linkField,
    required String linkId,
  }) =>
      _getList('/api/pieces-jointes?$linkField=$linkId');

  Future<Uint8List> downloadDocument(String documentId) async {
    if (isOfflineSession) throw OfflineException('session hors ligne');
    final r = await http.get(
      Uri.parse('$baseUrl/api/documents/$documentId/download'),
      headers: _authOnly,
    );
    if (r.statusCode != 200) {
      throw Exception('Photo illisible (${r.statusCode})');
    }
    return r.bodyBytes;
  }

  Future<List<Map<String, dynamic>>> _getList(String path) async {
    return _guard(() async {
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
    }, timeout: const Duration(seconds: 20));
  }

  Future<List<Map<String, dynamic>>> cartePointsVente() =>
      _getList('/api/carte/points-vente');

  Future<List<Map<String, dynamic>>> listPointsVente() =>
      _getList('/api/points-vente');

  Future<List<Map<String, dynamic>>> listRefrigerateurs() =>
      _getList('/api/refrigerateurs');

  Future<Map<String, dynamic>> getRefrigerateur(String id) async {
    return _guard(() async {
      final r = await http.get(
        Uri.parse('$baseUrl/api/refrigerateurs/$id'),
        headers: _headers,
      );
      if (r.statusCode != 200) throw Exception(_apiMessage(r));
      final data = jsonDecode(r.body);
      if (data is Map) return Map<String, dynamic>.from(data);
      throw Exception('Réfrigérateur illisible');
    });
  }

  Future<List<Map<String, dynamic>>> listClients() =>
      _getList('/api/revendeurs-detailles');

  Future<List<Map<String, dynamic>>> listClientsArbre() =>
      _getList('/api/revendeurs-detailles/arbre');

  Future<List<Map<String, dynamic>>> listAffectations() =>
      _getList('/api/affectations');

  Future<List<Map<String, dynamic>>> listReclamations() =>
      _getList('/api/reclamations');

  Future<List<Map<String, dynamic>>> listContrats() =>
      _getList('/api/contrats');

  Future<List<Map<String, dynamic>>> listVilles() => _getList('/api/villes');

  Future<List<Map<String, dynamic>>> listModeles() =>
      _getList('/api/modeles-refrigerateur');

  Future<List<Map<String, dynamic>>> listRevendeursGros() =>
      _getList('/api/revendeurs-gros');

  Future<List<Map<String, dynamic>>> listUtilisateurs() =>
      _getList('/api/utilisateurs');

  Future<List<Map<String, dynamic>>> listModelesAudit() =>
      _getList('/api/modeles-audit');

  Future<Map<String, dynamic>> createClient(Map<String, dynamic> body) =>
      _send('POST', '/api/revendeurs-detailles', body);

  Future<Map<String, dynamic>> patchClient(
          String id, Map<String, dynamic> body) =>
      _send('PATCH', '/api/revendeurs-detailles/$id', body);

  Future<void> deleteClient(String id) =>
      _send('DELETE', '/api/revendeurs-detailles/$id');

  Future<Map<String, dynamic>> createPointVente(Map<String, dynamic> body) =>
      _send('POST', '/api/points-vente', body);

  Future<Map<String, dynamic>> patchPointVente(
          String id, Map<String, dynamic> body) =>
      _send('PATCH', '/api/points-vente/$id', body);

  Future<void> deletePointVente(String id) =>
      _send('DELETE', '/api/points-vente/$id');

  Future<Map<String, dynamic>> createRefrigerateur(Map<String, dynamic> body) =>
      _send('POST', '/api/refrigerateurs', body);

  Future<Map<String, dynamic>> patchRefrigerateur(
          String id, Map<String, dynamic> body) =>
      _send('PATCH', '/api/refrigerateurs/$id', body);

  Future<void> deleteRefrigerateur(String id) =>
      _send('DELETE', '/api/refrigerateurs/$id');

  Future<Map<String, dynamic>> createAffectation(Map<String, dynamic> body) =>
      _send('POST', '/api/affectations', body);

  Future<Map<String, dynamic>> confirmerAffectation(String id) =>
      _send('POST', '/api/affectations/$id/confirmer');

  Future<Map<String, dynamic>> executerAffectation(String id) =>
      _send('POST', '/api/affectations/$id/executer');

  Future<Map<String, dynamic>> cloturerAffectation(
          String id, Map<String, dynamic> body) =>
      _send('POST', '/api/affectations/$id/cloturer', body);

  Future<void> deleteAffectation(String id) =>
      _send('DELETE', '/api/affectations/$id');

  Future<Map<String, dynamic>> createReclamation(Map<String, dynamic> body) =>
      _send('POST', '/api/reclamations', body);

  Future<Map<String, dynamic>> validerReclamation(String id, {String? motif}) =>
      _send('POST', '/api/reclamations/$id/valider', {'motif': motif});

  Future<Map<String, dynamic>> cloturerReclamation(String id) =>
      _send('POST', '/api/reclamations/$id/cloturer');

  Future<Map<String, dynamic>> confirmerReparation(String id) =>
      _send('POST', '/api/reclamations/$id/confirmer-reparation');

  Future<Map<String, dynamic>> createContrat(Map<String, dynamic> body) =>
      _send('POST', '/api/contrats', body);

  Future<Map<String, dynamic>> patchContrat(
          String id, Map<String, dynamic> body) =>
      _send('PATCH', '/api/contrats/$id', body);

  Future<void> deleteContrat(String id) => _send('DELETE', '/api/contrats/$id');

  Future<Map<String, dynamic>> signerContrat(
          String id, Map<String, dynamic> body) =>
      _send('POST', '/api/contrats/$id/signatures', body);

  Future<Map<String, dynamic>> createAudit(Map<String, dynamic> body) =>
      _send('POST', '/api/audits', body);

  Future<void> deleteAudit(String id) => _send('DELETE', '/api/audits/$id');

  Future<List<Map<String, dynamic>>> listAudits() => _getList('/api/audits');

  Future<List<Map<String, dynamic>>> listInterventions() =>
      _getList('/api/interventions');

  Future<Map<String, dynamic>> createIntervention(Map<String, dynamic> body) =>
      _send('POST', '/api/interventions', body);

  Future<Map<String, dynamic>> _send(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    return _guard(() async {
      final uri = Uri.parse('$baseUrl$path');
      final encoded = body == null ? null : jsonEncode(body);
      final http.Response r;
      switch (method) {
        case 'POST':
          r = await http.post(uri, headers: _headers, body: encoded);
        case 'PATCH':
          r = await http.patch(uri, headers: _headers, body: encoded);
        case 'DELETE':
          r = await http.delete(uri, headers: _headers);
        default:
          throw Exception('Méthode $method non gérée');
      }
      if (r.statusCode >= 400) {
        throw Exception(_apiMessage(r));
      }
      if (r.body.isEmpty) return {};
      final data = jsonDecode(r.body);
      if (data is Map) return Map<String, dynamic>.from(data);
      return {};
    });
  }

  String _apiMessage(http.Response r) {
    try {
      final data = jsonDecode(r.body);
      if (data is Map && data['detail'] != null) {
        return data['detail'].toString();
      }
    } catch (_) {}
    final text = r.body.trim();
    if (text.isEmpty) return 'Erreur ${r.statusCode}';
    return text.length > 280 ? text.substring(0, 280) : text;
  }
}
