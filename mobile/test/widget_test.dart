import 'package:flutter_test/flutter_test.dart';
import 'package:glacetrack/carte/carte_points.dart';
import 'package:glacetrack/carte/osrm.dart';
import 'package:glacetrack/models/session_user.dart';
import 'package:glacetrack/navigation/role_nav.dart';
import 'package:glacetrack/pilotage/arbre.dart';
import 'package:glacetrack/pilotage/indicateurs.dart';
import 'package:glacetrack/widgets/pdv_pin.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('SessionUser role helpers', () {
    final tech = SessionUser(
      id: '1',
      identifiant: 'technicien',
      profil: 'TECHNICIEN',
    );
    expect(tech.estTechnicien, isTrue);
    expect(tech.roleLabel, 'Technicien');

    final aud = SessionUser(
      id: '2',
      identifiant: 'auditeur',
      profil: 'AUDITEUR',
    );
    expect(aud.estAuditeur, isTrue);

    final det = SessionUser(
      id: '3',
      identifiant: 'client.rd01',
      profil: 'RESPONSABLE_REVENDEUR_DETAILLE',
    );
    expect(det.estDetaille, isTrue);
    expect(det.roleLabel, 'Revendeur détaillant');

    final gros = SessionUser(
      id: '4',
      identifiant: 'resp.rgtun01',
      profil: 'RESPONSABLE_REVENDEUR_GROS',
      nomComplet: 'Resp Tunis',
    );
    expect(gros.estGros, isTrue);
    expect(gros.canWriteReseau, isTrue);
    expect(gros.canWriteParc, isTrue);
    expect(gros.canWriteContrat, isTrue);
    expect(gros.roleLabel, 'Revendeur gros');
    expect(gros.displayName, 'Resp Tunis');

    final societe = SessionUser(
      id: '5',
      identifiant: 'resp.societe',
      profil: 'RESPONSABLE_SOCIETE',
    );
    expect(societe.canWriteReseau, isFalse);
    expect(societe.canWriteParc, isTrue);
    expect(societe.canWriteSociete, isTrue);
    expect(societe.estAdmin, isFalse);
    expect(societe.estResponsableSociete, isTrue);

    final admin = SessionUser(
      id: '7',
      identifiant: 'admin.societe',
      profil: 'ADMIN_SOCIETE',
    );
    expect(admin.estAdmin, isTrue);
    expect(admin.estSociete, isTrue);
    expect(admin.estResponsableSociete, isFalse);
    expect(admin.roleLabel, 'Admin société');

    final detaille = SessionUser(
      id: '6',
      identifiant: 'client',
      profil: 'RESPONSABLE_REVENDEUR_DETAILLE',
    );
    expect(detaille.canCreateReclamation, isTrue);
    expect(detaille.canWriteReseau, isFalse);
    expect(detaille.canSignContrat, isTrue);
  });

  test('drawer admin aligné web sans conservateurs', () {
    final admin = SessionUser(
      id: 'a',
      identifiant: 'admin',
      profil: 'ADMIN_SOCIETE',
    );
    final labels = drawerNavFor(admin).map((d) => d.label).toList();
    expect(labels, [
      'Dashboard',
      'Utilisateurs',
      'Référentiels',
      'Configuration',
      'Mon profil',
    ]);
    expect(labels.contains('Conservateurs'), isFalse);

    final societe = SessionUser(
      id: 's',
      identifiant: 'resp.societe',
      profil: 'RESPONSABLE_SOCIETE',
    );
    final soc = drawerNavFor(societe).map((d) => d.label).toList();
    expect(soc.contains('Conservateurs'), isTrue);
    expect(soc.contains('Revendeurs gros'), isTrue);
    expect(soc.contains('Techniciens'), isTrue);
    expect(soc.contains('Utilisateurs'), isFalse);
  });

  test('types de point de vente', () {
    expect(pdvTypeSpec('EPICERIE').label, 'Épicerie');
    expect(pdvTypeSpec('SUPERETTE').label, 'Superette');
    expect(pdvTypeSpec('SUPERMARCHE').label, 'Supermarché');
    expect(pdvTypeSpec('GRANDE_SURFACE').label, 'Grande surface');
    expect(pdvTypeSpec('inconnu').code, 'AUTRE');
    expect(pdvTypes, hasLength(5));
  });

  test('filtres, volumes et itinéraire OSRM', () {
    final points = [
      {
        'nom': 'Épicerie Bourguiba',
        'code': 'PV-TUN-001',
        'zone_id': 'z1',
        'zone_nom': 'Nord',
        'ville_id': 'v1',
        'ville_nom': 'Tunis',
        'revendeur_gros_id': 'g1',
        'revendeur_gros_nom': 'Gros Tunis',
        'nb_ok': 1,
        'nb_maint': 0,
        'nb_panne': 2,
        'frigos': [
          {
            'numero_serie': 'SN-AHT-1',
            'etat': 'EN_PANNE',
            'volume_litres': 210
          },
          {
            'numero_serie': 'SN-CAR-2',
            'etat': 'FONCTIONNEL',
            'volume_litres': 185
          },
        ],
      },
      {
        'nom': 'Superette Marsa',
        'code': 'PV-TUN-002',
        'zone_id': 'z1',
        'ville_id': 'v2',
        'ville_nom': 'La Marsa',
        'revendeur_gros_id': 'g1',
        'nb_ok': 2,
        'nb_maint': 1,
        'nb_panne': 0,
        'frigos': [
          {'etat': 'FONCTIONNEL', 'volume_litres': 300},
        ],
      },
    ];
    expect(
      filtrerPoints(points, const CarteFiltres(etat: 'EN_PANNE')),
      hasLength(1),
    );
    expect(
        filtrerPoints(points, const CarteFiltres(q: 'sn-car')), hasLength(1));
    expect(
        filtrerPoints(points, const CarteFiltres(villeId: 'v2')).single['nom'],
        'Superette Marsa');
    expect(
        litresParEtats(carteFrigos(points.first['frigos']), const ['EN_PANNE']),
        210);
    expect(litresTotal(points), 695);

    final route = parseOsrmBody({
      'routes': [
        {
          'distance': 3200,
          'duration': 480,
          'geometry': {
            'coordinates': [
              [10.1, 36.8],
              [10.2, 36.9],
            ],
          },
        },
      ],
    });
    expect(route.points.first, const LatLng(36.8, 10.1));
    expect(formatDistance(route.distanceM), '3.2 km');
    expect(formatDuration(route.durationS), '8 min');
    final msg = messageItineraire(
      OsrmException('NoRoute', 'Impossible route between points', 400),
      37.422,
      -122.084,
    );
    expect(msg, contains('37.4220, -122.0840'));
    expect(msg, contains('36.8065'));
  });

  test('indicateurs du dashboard gros', () {
    final pdvs = [
      {
        'nom': 'Bourguiba',
        'nb_fonctionnel': 1,
        'nb_maintenance': 1,
        'nb_panne': 2,
        'nb_total': 4,
        'revendeur_detaille_id': 'c1',
        'refrigerateurs': [
          {'volume_litres': 300},
          {'volume_litres': 200},
        ],
      },
      {
        'nom': 'Marsa',
        'nb_fonctionnel': 2,
        'nb_maintenance': 0,
        'nb_panne': 0,
        'nb_total': 2,
        'revendeur_detaille_id': 'c2',
        'refrigerateurs': [
          {'volume_litres': 100},
        ],
      },
    ];
    final kpis = parcFromCarte(pdvs);
    expect(kpis.pdv, 2);
    expect(kpis.total, 6);
    expect(kpis.panne, 2);
    expect(kpis.litres, 600);
    final volumes = volumeFromCarte([
      {
        'refrigerateurs': [
          {'etat': 'FONCTIONNEL', 'volume_litres': 300},
          {'etat': 'EN_MAINTENANCE', 'volume_litres': 200},
          {'etat': 'EN_PANNE', 'volume_litres': 100},
          {'etat': 'HORS_SERVICE', 'volume_litres': 50},
        ],
      },
    ]);
    expect(volumes.ok, 300);
    expect(volumes.maintenance, 200);
    expect(volumes.panne, 150);
    expect(volumes.total, 650);
    final complet = parcFromFrigos([
      {'etat': 'FONCTIONNEL', 'volume_litres': 300, 'point_vente_id': 'pv'},
      {'etat': 'EN_MAINTENANCE', 'volume_litres': 200, 'point_vente_id': 'pv'},
      {'etat': 'EN_PANNE', 'volume_litres': 100, 'point_vente_id': 'pv'},
      {'etat': 'HORS_SERVICE', 'volume_litres': 50, 'point_vente_id': 'pv'},
      {'etat': 'FONCTIONNEL', 'volume_litres': 210, 'point_vente_id': null},
      {'etat': 'HORS_SERVICE', 'volume_litres': 210},
    ]);
    expect(complet.total, 6);
    expect(complet.litres, 1070);
    expect(complet.affectes.count, 4);
    expect(complet.panne.count, 2);
    expect(complet.panne.litres, 150);
    expect(complet.nouveau.count, 1);
    expect(complet.nouveau.litres, 210);
    expect(complet.horsService.count, 1);
    expect(complet.nonAffectes.count, 2);
    expect(complet.nonAffectes.litres, 420);
    expect(partsPourcent([7, 4, 4]), [47, 27, 26]);
    expect(partsPourcent([15, 2]), [88, 12]);
    expect(partsPourcent([1, 1]), [50, 50]);
    expect(partsPourcent([0, 0]), [0, 0]);
    final board = grosBoard(
      clients: [
        {'actif': true},
        {'actif': false},
      ],
      pdvs: pdvs,
      contrats: [
        {'statut': 'ACTIF', 'date_fin': '2026-12-31'},
        {'statut': 'ACTIF', 'date_fin': '2020-01-01'},
        {'statut': 'BROUILLON'},
      ],
      kpis: kpis,
      today: '2026-12-01',
    );
    expect(board.actifs, 1);
    expect(board.totalClients, 2);
    expect(board.alertes, 1);
    expect(board.aJour, 1);
    expect(board.contrats, 2);
    expect(board.froid, 50);
    expect(pdvEnPanne(pdvs).single['nom'], 'Bourguiba');
    expect(
      reclamationsATraiter([
        {'statut': 'OUVERTE'},
        {'statut': 'RESOLUE'},
        {'statut': 'EN_COURS'},
      ]),
      2,
    );
  });

  test('filtre de l arbre et groupes de frigos', () {
    final clients = [
      {
        'id': 'c1',
        'code': 'RD-TUN-01',
        'raison_sociale': 'Épiceries du Centre',
        'points_vente': [
          {
            'id': 'p1',
            'code': 'PV-1',
            'nom': 'Bourguiba',
            'frigos': [
              {'id': 'f1', 'numero_serie': 'SN-LIEB-1', 'etat': 'EN_PANNE', 'volume_litres': 300},
              {'id': 'f2', 'numero_serie': 'SN-AHT-2', 'etat': 'FONCTIONNEL', 'volume_litres': 210},
            ],
            'nb_frigos': 2,
            'volume_total_litres': 510,
          },
        ],
      },
      {
        'id': 'c2',
        'code': 'RD-SFX',
        'raison_sociale': 'Sfax',
        'points_vente': [],
      },
    ];
    final found = filterArbre(clients, 'lieb');
    expect(found, hasLength(1));
    final frigos = (found.first['points_vente'] as List).first['frigos'] as List;
    expect(frigos, hasLength(1));
    expect(frigos.first['numero_serie'], 'SN-LIEB-1');
    final groups = frigosParEtat([
      {'etat': 'EN_PANNE', 'volume_litres': 300},
      {'etat': 'FONCTIONNEL', 'volume_litres': 100},
      {'etat': 'FONCTIONNEL', 'volume_litres': 50},
    ]);
    expect(groups.first.etat, 'FONCTIONNEL');
    expect(groups.first.n, 2);
    expect(etatLabel('FONCTIONNEL', 2), 'fonctionnels');
    expect(etatLabel('EN_PANNE', 2), 'en panne');
  });
}
