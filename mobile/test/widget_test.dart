import 'package:flutter_test/flutter_test.dart';
import 'package:glacetrack/carte/carte_points.dart';
import 'package:glacetrack/carte/osrm.dart';
import 'package:glacetrack/models/session_user.dart';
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
    expect(det.roleLabel, 'Revendeur détaillé');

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

    final detaille = SessionUser(
      id: '6',
      identifiant: 'client',
      profil: 'RESPONSABLE_REVENDEUR_DETAILLE',
    );
    expect(detaille.canCreateReclamation, isTrue);
    expect(detaille.canWriteReseau, isFalse);
    expect(detaille.canSignContrat, isTrue);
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
}
