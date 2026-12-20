import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../api/client.dart';
import '../app_version.dart';
import '../db/local_store.dart';
import '../net/offline.dart';

class SyncReport {
  SyncReport({
    required this.pushedMutations,
    required this.pushedPhotos,
    required this.modelesCached,
    required this.villesCached,
    required this.frigosCached,
    required this.carteCached,
    required this.inventory,
    required this.fullPull,
    this.warnings = const [],
  });

  final int pushedMutations;
  final int pushedPhotos;
  final int modelesCached;
  final int villesCached;
  final int frigosCached;
  final int carteCached;
  final Map<String, int> inventory;
  final bool fullPull;
  final List<String> warnings;

  String get summary {
    final parts = <String>[
      '↑ $pushedMutations mutation(s), $pushedPhotos photo(s)',
      '↓ SQLite : ${inventory['refrigerateurs'] ?? 0} conservateurs, '
          '${inventory['points_vente'] ?? 0} PdV, '
          '${inventory['modeles'] ?? 0} modèles, '
          '${inventory['villes'] ?? 0} villes',
    ];
    if (warnings.isNotEmpty) {
      parts.add('Attention : ${warnings.join(', ')}');
    }
    return parts.join('\n');
  }
}

class SyncEngine {
  SyncEngine({required this.api, required this.store, required this.prefs});

  final ApiClient api;
  final LocalStore store;
  final SharedPreferences prefs;
  final _uuid = const Uuid();

  String? get appareilId => prefs.getString('appareil_id');
  String? get lastCursor => prefs.getString('sync_cursor');

  Future<String> ensureAppareil({
    required String plateforme,
    bool force = false,
  }) async {
    await prefs.setString('appareil_plateforme', plateforme);
    if (!force) {
      final existing = appareilId;
      if (existing != null && existing.isNotEmpty) return existing;
    }
    final stored = prefs.getString('appareil_code');
    try {
      return await _rememberAppareil(
        await api.registerAppareil(
          code: stored ?? _newAppareilCode(),
          plateforme: plateforme,
        ),
        fallbackCode: stored,
      );
    } on ApiStatusException catch (e) {
      if (stored == null || (e.statusCode != 400 && e.statusCode != 409)) {
        rethrow;
      }
      final code = _newAppareilCode();
      return _rememberAppareil(
        await api.registerAppareil(code: code, plateforme: plateforme),
        fallbackCode: code,
      );
    }
  }

  String _newAppareilCode() =>
      'M${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

  Future<String> _rememberAppareil(
    Map<String, dynamic> data, {
    String? fallbackCode,
  }) async {
    final id = data['id'] as String;
    await prefs.setString('appareil_id', id);
    await prefs.setString(
      'appareil_code',
      data['code'] as String? ?? fallbackCode ?? id,
    );
    return id;
  }

  Future<void> _forgetAppareil() async {
    await prefs.remove('appareil_id');
    await prefs.remove('sync_cursor');
    await prefs.remove('pull_generation');
  }

  Future<void> pull({void Function(String step)? onStep}) async {
    try {
      await _pullOnce(onStep: onStep);
    } on ApiStatusException catch (e) {
      // L'UUID local ne correspond plus à une ligne (base recréée, ou autre compte).
      if (!e.appareilIntrouvable || appareilId == null) rethrow;
      final plateforme = prefs.getString('appareil_plateforme') ?? 'ANDROID';
      await _forgetAppareil();
      await ensureAppareil(plateforme: plateforme, force: true);
      await _pullOnce(onStep: onStep);
    }
  }

  Future<void> _pullOnce({void Function(String step)? onStep}) async {
    // Une fois : pull complet, pour récupérer lat/lon et les lignes déjà en cache.
    final full = (prefs.getInt('pull_generation') ?? 0) < 2;
    onStep?.call('Téléchargement du parc…');
    final data = await api.syncPull(
      since: full ? null : lastCursor,
      appareilId: appareilId,
    );
    final tables = data['tables'] as Map<String, dynamic>? ?? {};

    Future<void> apply(
      String key,
      Future<void> Function(Map<String, dynamic>) upsert, {
      String? label,
    }) async {
      final list = tables[key] as List<dynamic>? ?? [];
      if (list.isEmpty) return;
      if (label != null) onStep?.call(label);
      var i = 0;
      for (final row in list) {
        await upsert(Map<String, dynamic>.from(row as Map));
        i++;
        // Laisse le thread UI peindre (évite l’impression de freeze).
        if (i % 25 == 0) {
          await Future<void>.delayed(Duration.zero);
        }
      }
    }

    // Référentiels d’abord : combos utilisables même si le reste est interrompu.
    final modelesPull = tables['modele_refrigerateur'] as List<dynamic>? ?? [];
    if (modelesPull.isNotEmpty) {
      onStep?.call('Modèles frigo (${modelesPull.length})…');
      await store.replaceModelesRefrigerateur([
        for (final row in modelesPull) Map<String, dynamic>.from(row as Map),
      ]);
    }
    final villesPull = tables['ville'] as List<dynamic>? ?? [];
    if (villesPull.isNotEmpty) {
      onStep?.call('Villes (${villesPull.length})…');
      await store.replaceVilles([
        for (final row in villesPull) Map<String, dynamic>.from(row as Map),
      ]);
    }

    await apply('point_vente', store.upsertPointVente,
        label: 'Points de vente…');
    await apply('refrigerateur', store.upsertRefrigerateur,
        label: 'Conservateurs…');
    await apply('affectation_equipement', store.upsertAffectation,
        label: 'Affectations…');
    // Pull complet : le serveur est la photo du périmètre, y compris 0 ligne.
    // Un upsert seul laissait le cache d'un autre compte / ancien gros.
    if (full) {
      await store.cachePointsVente([
        for (final row in (tables['point_vente'] as List<dynamic>? ?? []))
          Map<String, dynamic>.from(row as Map),
      ]);
      await store.cacheRefrigerateurs([
        for (final row in (tables['refrigerateur'] as List<dynamic>? ?? []))
          Map<String, dynamic>.from(row as Map),
      ]);
      await store.cacheAffectations([
        for (final row
            in (tables['affectation_equipement'] as List<dynamic>? ?? []))
          Map<String, dynamic>.from(row as Map),
      ]);
    }
    await apply('reclamation', store.upsertReclamation,
        label: 'Réclamations…');
    await apply('intervention', store.upsertIntervention,
        label: 'Interventions…');
    await apply('audit', store.upsertAudit, label: 'Audits…');
    await apply('resultat_audit', store.upsertResultatAudit);
    await apply('modele_audit', store.upsertModeleAudit);
    await apply('critere_audit', store.upsertCritereAudit);
    await apply('contrat', store.upsertContrat, label: 'Contrats…');
    await apply('piece_jointe', store.upsertPieceJointe);
    try {
      await store.backfillReferentiels(forcePlaceholders: true);
    } catch (_) {}

    final cursor = data['curseur']?.toString();
    if (cursor != null) await prefs.setString('sync_cursor', cursor);
    if (full) await prefs.setInt('pull_generation', 2);
  }

  Future<void> push() async {
    final id = appareilId;
    if (id == null) return;
    final pending = await store.pendingMutations();
    if (pending.isNotEmpty) {
      final mutations = pending
          .map(
            (m) => {
              'cle': m['cle'],
              'type': m['type'],
              'payload': jsonDecode(m['payload_json'] as String),
              'client_cree_le': m['client_cree_le'],
            },
          )
          .toList();
      final result = await api.syncPush({
        'appareil_id': id,
        'mutations': mutations,
        'horloge_appareil': DateTime.now().toUtc().toIso8601String(),
        'version_appli': appVersion,
      });
      for (final r in (result['resultats'] as List<dynamic>? ?? [])) {
        final statut = r['statut'];
        if (statut == 'acceptee' || statut == 'deja_recue') {
          await store.markSent(r['cle'] as String);
        }
      }
    }
    await _pushPhotos();
  }

  Future<void> _pushPhotos() async {
    final photos = await store.pendingPhotos();
    for (final p in photos) {
      final path = p['local_path'] as String;
      final file = File(path);
      if (!await file.exists()) {
        await store.markPhotoSent(p['id'] as String);
        continue;
      }
      try {
        await api.uploadPhoto(
          file: file,
          categorie: p['categorie'] as String,
          linkField: p['link_field'] as String,
          linkId: p['link_id'] as String,
        );
        await store.markPhotoSent(p['id'] as String);
      } catch (_) {
        // reste en file pour le prochain sync
      }
    }
  }

  /// Référentiel modèles (hors sync pull) — indispensable hors ligne.
  Future<int> cacheModelesRefrigerateur() async {
    final rows = await api.listModeles();
    await store.replaceModelesRefrigerateur(rows);
    return rows.length;
  }

  Future<int> cacheVilles() async {
    final rows = await api.listVilles();
    await store.replaceVilles(rows);
    return rows.length;
  }

  /// Enrichit le cache frigos avec marque/modèle (liste API jointe).
  Future<int> cacheFrigosEnrichis() async {
    final rows = await api.listRefrigerateurs();
    await store.cacheRefrigerateurs(rows);
    return rows.length;
  }

  Future<int> cacheCarte() async {
    final rows = await api.cartePointsVente();
    await store.cacheCartePoints(rows);
    return rows.length;
  }

  /// Bidirectionnel : push file locale → serveur, puis pull serveur → SQLite.
  Future<SyncReport> syncAll({
    String plateforme = 'ANDROID',
    bool fullPull = false,
    void Function(String step)? onStep,
  }) async {
    void step(String s) => onStep?.call(s);
    await ensureAppareil(plateforme: plateforme);
    if (fullPull) {
      await prefs.remove('sync_cursor');
      await prefs.setInt('pull_generation', 0);
    }
    var pushedMut = 0;
    var pushedPhotos = 0;
    final warnings = <String>[];
    try {
      step('Envoi des saisies locales…');
      final pendingBefore = await store.countPending();
      final photosBefore = await store.countPendingPhotos();
      await push();
      pushedMut = pendingBefore - await store.countPending();
      pushedPhotos = photosBefore - await store.countPendingPhotos();
      if (pushedMut < 0) pushedMut = 0;
      if (pushedPhotos < 0) pushedPhotos = 0;

      step('Réception depuis le serveur…');
      await pull(onStep: step);

      // Complément API si le pull n’a pas encore les refs (API ancienne).
      var modeles = await store.countRows('modeles_refrigerateur');
      var villes = await store.countRows('villes');
      var frigos = 0;
      var carte = 0;
      if (modeles == 0 || await store.modelesLookPlaceholder()) {
        step('Complément modèles…');
        try {
          modeles = await cacheModelesRefrigerateur();
        } catch (_) {
          warnings.add('Modèles non rechargés');
        }
      }
      if (villes == 0) {
        step('Complément villes…');
        try {
          villes = await cacheVilles();
        } catch (_) {
          warnings.add('Villes non rechargées');
        }
      }
      step('Enrichissement conservateurs…');
      try {
        frigos = await cacheFrigosEnrichis();
        await store.backfillReferentiels(forcePlaceholders: true);
      } catch (_) {
        warnings.add('Conservateurs enrichis non rechargés');
      }
      step('Carte…');
      try {
        carte = await cacheCarte();
      } catch (_) {
        warnings.add('Carte non rechargée');
      }

      await prefs.setString(
        'last_sync_at',
        DateTime.now().toUtc().toIso8601String(),
      );
      final inventory = await store.localInventory();
      return SyncReport(
        pushedMutations: pushedMut,
        pushedPhotos: pushedPhotos,
        modelesCached: modeles,
        villesCached: villes,
        frigosCached: frigos,
        carteCached: carte,
        inventory: inventory,
        fullPull: fullPull || (prefs.getInt('pull_generation') ?? 0) < 2,
        warnings: warnings,
      );
    } on ApiStatusException catch (e) {
      if (!e.appareilIntrouvable) rethrow;
      step('Réenregistrement appareil…');
      await _forgetAppareil();
      await ensureAppareil(plateforme: plateforme, force: true);
      return syncAll(
        plateforme: plateforme,
        fullPull: true,
        onStep: onStep,
      );
    }
  }

  Future<void> queueVisite({
    required String affectationId,
    required double lon,
    required double lat,
    double? precisionGpsM,
    String? commentaire,
  }) async {
    final now = DateTime.now().toUtc();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'visite.create',
      payload: {
        'id': _uuid.v4(),
        'affectation_id': affectationId,
        'lon': lon,
        'lat': lat,
        'precision_gps_m': precisionGpsM ?? 15,
        'date_visite': now.toIso8601String(),
        'commentaire': commentaire,
      },
      clientCreeLe: now,
    );
  }

  Future<String> queuePointVenteCreate({
    required String code,
    required String nom,
    required String typePointVente,
    required String villeId,
    required String clientId,
    String? adresse,
    String? telephone,
    String? contratNumero,
    String? contratDate,
    double? lon,
    double? lat,
    String? villeLabel,
    String? clientLabel,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final payload = <String, dynamic>{
      'id': id,
      'code': code,
      'nom': nom,
      'type_point_vente': typePointVente,
      'ville_id': villeId,
      'revendeur_detaille_id': clientId,
      if (adresse != null) 'adresse': adresse,
      if (telephone != null) 'telephone': telephone,
      if (contratNumero != null) 'contrat_numero': contratNumero,
      if (contratDate != null) 'contrat_date': contratDate,
      if (lon != null) 'lon': lon,
      if (lat != null) 'lat': lat,
      'client_cree_le': now.toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'point_vente.create',
      payload: payload,
      clientCreeLe: now,
    );
    await store.upsertPointVente({
      'id': id,
      'code': code,
      'nom': nom,
      'type_point_vente': typePointVente,
      'ville_id': villeId,
      'ville_nom': villeLabel,
      'revendeur_detaille_id': clientId,
      'revendeur_detaille_nom': clientLabel,
      'adresse': adresse,
      'telephone': telephone,
      'contrat_numero': contratNumero,
      'contrat_date': contratDate,
      if (lon != null) 'lon': lon,
      if (lat != null) 'lat': lat,
      'actif': true,
      'version': 1,
      'updated_at': now.toIso8601String(),
      'nb_frigos': 0,
    });
    return id;
  }

  Future<void> queuePointVenteUpdate({
    required String id,
    required int version,
    String? nom,
    String? adresse,
    String? telephone,
    String? contratNumero,
    String? contratDate,
    bool? actif,
    double? lon,
    double? lat,
  }) async {
    final now = DateTime.now().toUtc();
    final payload = <String, dynamic>{
      'id': id,
      'version': version,
      if (nom != null) 'nom': nom,
      if (adresse != null) 'adresse': adresse,
      if (telephone != null) 'telephone': telephone,
      if (contratNumero != null) 'contrat_numero': contratNumero,
      if (contratDate != null) 'contrat_date': contratDate,
      if (actif != null) 'actif': actif,
      if (lon != null) 'lon': lon,
      if (lat != null) 'lat': lat,
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'point_vente.update',
      payload: payload,
      clientCreeLe: now,
    );
    final local = await store.listPointsVente();
    Map<String, dynamic>? row;
    for (final r in local) {
      if (r['id']?.toString() == id) {
        row = Map<String, dynamic>.from(r);
        break;
      }
    }
    if (row != null) {
      row.addAll(payload);
      row['updated_at'] = now.toIso8601String();
      await store.upsertPointVente(row);
    }
  }

  Future<String> queueClientCreate({
    required String code,
    required String raisonSociale,
    String? responsable,
    String? adresse,
    String? telephone,
    String? email,
    String? revendeurGrosId,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'revendeur_detaille.create',
      payload: {
        'id': id,
        'code': code,
        'raison_sociale': raisonSociale,
        if (responsable != null) 'responsable': responsable,
        if (adresse != null) 'adresse': adresse,
        if (telephone != null) 'telephone': telephone,
        if (email != null) 'email': email,
        if (revendeurGrosId != null) 'revendeur_gros_id': revendeurGrosId,
        'client_cree_le': now.toIso8601String(),
      },
      clientCreeLe: now,
    );
    return id;
  }

  Future<void> queueClientUpdate({
    required String id,
    String? raisonSociale,
    String? responsable,
    String? adresse,
    String? telephone,
    String? email,
    bool? actif,
  }) async {
    final now = DateTime.now().toUtc();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'revendeur_detaille.update',
      payload: {
        'id': id,
        if (raisonSociale != null) 'raison_sociale': raisonSociale,
        if (responsable != null) 'responsable': responsable,
        if (adresse != null) 'adresse': adresse,
        if (telephone != null) 'telephone': telephone,
        if (email != null) 'email': email,
        if (actif != null) 'actif': actif,
      },
      clientCreeLe: now,
    );
  }

  Future<String> queueFrigoCreate({
    required String numeroSerie,
    required String modeleId,
    required String etat,
    int? volumeLitres,
    String? dateAcquisition,
    String? revendeurGrosId,
  }) async {
    final serie = numeroSerie.trim();
    if (await store.hasLocalSerie(serie)) {
      throw StateError(
        'Le n° série « $serie » existe déjà en local. '
        'Ouvrez la fiche existante ou supprimez le doublon '
        '(glisser vers la gauche dans la liste).',
      );
    }
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final payload = <String, dynamic>{
      'id': id,
      'numero_serie': serie,
      'modele_id': modeleId,
      'etat': etat,
      if (volumeLitres != null) 'volume_litres': volumeLitres,
      if (dateAcquisition != null) 'date_acquisition': dateAcquisition,
      if (revendeurGrosId != null) 'revendeur_gros_id': revendeurGrosId,
      'client_cree_le': now.toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'refrigerateur.create',
      payload: payload,
      clientCreeLe: now,
    );
    await store.upsertRefrigerateur({
      ...payload,
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  /// Supprime un conservateur : API si possible, sinon file + SQLite local.
  Future<void> deleteFrigo(String id) async {
    final pending = await store.pendingMutations();
    var onlyLocalCreate = false;
    for (final m in pending) {
      final raw = m['payload_json'];
      if (raw is! String) continue;
      try {
        final p = jsonDecode(raw);
        if (p is Map &&
            m['type'] == 'refrigerateur.create' &&
            p['id']?.toString() == id) {
          onlyLocalCreate = true;
          break;
        }
      } catch (_) {}
    }
    if (onlyLocalCreate) {
      await store.deleteRefrigerateurLocal(id);
      return;
    }
    try {
      await api.deleteRefrigerateur(id);
      await store.deleteRefrigerateurLocal(id);
    } catch (e) {
      if (!isOfflineError(e)) rethrow;
      final now = DateTime.now().toUtc();
      await store.enqueueMutation(
        cle: _uuid.v4(),
        type: 'refrigerateur.delete',
        payload: {'id': id},
        clientCreeLe: now,
      );
      await store.deleteRefrigerateurLocal(id);
    }
  }

  Future<void> queueFrigoUpdate({
    required String id,
    required int version,
    String? etat,
    String? modeleId,
    int? volumeLitres,
    String? dateAcquisition,
  }) async {
    final now = DateTime.now().toUtc();
    final payload = <String, dynamic>{
      'id': id,
      'version': version,
      if (etat != null) 'etat': etat,
      if (modeleId != null) 'modele_id': modeleId,
      if (volumeLitres != null) 'volume_litres': volumeLitres,
      if (dateAcquisition != null) 'date_acquisition': dateAcquisition,
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'refrigerateur.update',
      payload: payload,
      clientCreeLe: now,
    );
    final local = await store.listRefrigerateurs();
    for (final r in local) {
      if (r['id']?.toString() == id) {
        final body = Map<String, dynamic>.from(r)..addAll(payload);
        body['updated_at'] = now.toIso8601String();
        await store.upsertRefrigerateur(body);
        break;
      }
    }
  }

  Future<String> queueAffectationCreate({
    required String refrigerateurId,
    required String pointVenteId,
    required String dateDebut,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'affectation_equipement.create',
      payload: {
        'id': id,
        'refrigerateur_id': refrigerateurId,
        'point_vente_id': pointVenteId,
        'date_debut': dateDebut,
        'client_cree_le': now.toIso8601String(),
      },
      clientCreeLe: now,
    );
    await store.upsertAffectation({
      'id': id,
      'refrigerateur_id': refrigerateurId,
      'point_vente_id': pointVenteId,
      'statut': 'ACTIVE',
      'date_debut': dateDebut,
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  Future<String> queueContratCreate(Map<String, dynamic> body) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final payload = {...body, 'id': id, 'client_cree_le': now.toIso8601String()};
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'contrat.create',
      payload: payload,
      clientCreeLe: now,
    );
    await store.upsertContrat({
      ...payload,
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  Future<String> queueInterventionCreate({
    required String affectationId,
    required String technicienId,
    required String typeIntervention,
    required String datePlanifiee,
    String? reclamationId,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final payload = <String, dynamic>{
      'id': id,
      'affectation_id': affectationId,
      'technicien_id': technicienId,
      'type_intervention': typeIntervention,
      'date_planifiee': datePlanifiee,
      if (reclamationId != null) 'reclamation_id': reclamationId,
      'client_cree_le': now.toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'intervention.create',
      payload: payload,
      clientCreeLe: now,
    );
    await store.upsertIntervention({
      ...payload,
      'statut': 'PLANIFIEE',
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  Future<String> queueAuditCreate({
    required String reference,
    required String modeleId,
    required String pointVenteId,
    required String auditeurId,
    required String datePlanifiee,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final payload = <String, dynamic>{
      'id': id,
      'reference': reference,
      'modele_id': modeleId,
      'point_vente_id': pointVenteId,
      'auditeur_id': auditeurId,
      'date_planifiee': datePlanifiee,
      'client_cree_le': now.toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'audit.create',
      payload: payload,
      clientCreeLe: now,
    );
    await store.upsertAudit({
      ...payload,
      'statut': 'PLANIFIE',
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  Future<String> queueReclamation({
    required String affectationId,
    required String description,
    String priorite = 'NORMALE',
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    final ref =
        'R-MOB-${now.toIso8601String().substring(0, 10).replaceAll('-', '')}-${id.substring(0, 4).toUpperCase()}';
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'reclamation.create',
      payload: {
        'id': id,
        'reference': ref,
        'affectation_id': affectationId,
        'description': description,
        'priorite': priorite,
        'client_cree_le': now.toIso8601String(),
      },
      clientCreeLe: now,
    );
    await store.upsertReclamation({
      'id': id,
      'reference': ref,
      'affectation_id': affectationId,
      'statut': 'OUVERTE',
      'description': description,
      'priorite': priorite,
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
    return id;
  }

  Future<void> queueInterventionUpdate({
    required String id,
    required int version,
    String? statut,
    String? diagnostic,
    String? piecesUtilisees,
    String? rapport,
    String? signeParNom,
    DateTime? signeLe,
    DateTime? dateRealisation,
  }) async {
    final now = DateTime.now().toUtc();
    final payload = <String, dynamic>{
      'id': id,
      'version': version,
      if (statut != null) 'statut': statut,
      if (diagnostic != null) 'diagnostic': diagnostic,
      if (piecesUtilisees != null) 'pieces_utilisees': piecesUtilisees,
      if (rapport != null) 'rapport': rapport,
      if (signeParNom != null) 'signe_par_nom': signeParNom,
      if (signeLe != null) 'signe_le': signeLe.toUtc().toIso8601String(),
      if (dateRealisation != null)
        'date_realisation': dateRealisation.toUtc().toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'intervention.update',
      payload: payload,
      clientCreeLe: now,
    );
    final local = await store.getIntervention(id);
    if (local != null) {
      final body = Map<String, dynamic>.from(
        jsonDecode(local['payload_json'] as String) as Map,
      );
      body.addAll(payload);
      body['version'] = version; // serveur bumpera ; local garde jusqu'au pull
      await store.upsertIntervention(body);
    }
  }

  Future<void> queueAuditUpdate({
    required String id,
    required int version,
    String? statut,
    String? commentaire,
    DateTime? dateRealisation,
  }) async {
    final now = DateTime.now().toUtc();
    final payload = <String, dynamic>{
      'id': id,
      'version': version,
      if (statut != null) 'statut': statut,
      if (commentaire != null) 'commentaire': commentaire,
      if (dateRealisation != null)
        'date_realisation': dateRealisation.toUtc().toIso8601String(),
    };
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'audit.update',
      payload: payload,
      clientCreeLe: now,
    );
    final local = await store.getAudit(id);
    if (local != null) {
      final body = Map<String, dynamic>.from(
        jsonDecode(local['payload_json'] as String) as Map,
      );
      body.addAll(payload);
      await store.upsertAudit(body);
    }
  }

  Future<void> queueResultatAudit({
    required String auditId,
    required String critereId,
    required String resultat,
    String? gravite,
    String? commentaire,
  }) async {
    final now = DateTime.now().toUtc();
    final id = _uuid.v4();
    await store.enqueueMutation(
      cle: _uuid.v4(),
      type: 'resultat_audit.upsert',
      payload: {
        'id': id,
        'audit_id': auditId,
        'critere_id': critereId,
        'resultat': resultat,
        'gravite': gravite,
        'commentaire': commentaire,
        'client_cree_le': now.toIso8601String(),
      },
      clientCreeLe: now,
    );
    await store.upsertResultatAudit({
      'id': id,
      'audit_id': auditId,
      'critere_id': critereId,
      'resultat': resultat,
      'gravite': gravite,
      'commentaire': commentaire,
      'version': 1,
      'updated_at': now.toIso8601String(),
    });
  }

  Future<void> queuePhoto({
    required String localPath,
    required String categorie,
    required String linkField,
    required String linkId,
  }) async {
    await store.enqueuePhoto(
      id: _uuid.v4(),
      localPath: localPath,
      categorie: categorie,
      linkField: linkField,
      linkId: linkId,
    );
  }
}
