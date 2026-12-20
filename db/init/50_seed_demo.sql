-- =====================================================================
-- Jeu de données de démonstration GLACETRACK (Tunisie — Tunis / Nabeul)
-- Mots de passe (demo) — condensats PBKDF2-SHA256 :
--   admin / admin123
--   resp.societe / societe123
--   resp.rgtun01 / gros123
--   resp.rgnab01 / gros123
--   auditeur / audit123
--   technicien / tech123
--   client.rd01 / client123  (détaillant Épiceries du Centre)
-- =====================================================================
BEGIN;

INSERT INTO revendeur_gros (id, code, raison_sociale, matricule_fiscal, adresse, telephone, email) VALUES
  ('11111111-1111-1111-1111-111111111001', 'RG-TUN-01', 'Distribution Glace Tunis SA',
   '1234567/A/M/000', '12 Av. Habib Bourguiba, Tunis', '+21671123456', 'contact@dgtun.tn'),
  ('11111111-1111-1111-1111-111111111002', 'RG-NAB-01', 'Cap Bon Froid SARL',
   '7654321/B/A/000', '8 Rue de la République, Nabeul', '+21672234567', 'info@capbonfroid.tn');

-- Utilisateurs sans détaillant d'abord (FK utilisateur.revendeur_detaille_id).
-- E-mails : renseignés par init/62_utilisateur_email.sql (colonne absente avant 62).
INSERT INTO utilisateur (id, identifiant, nom_complet, profil, revendeur_gros_id, revendeur_detaille_id) VALUES
  ('22222222-2222-2222-2222-222222222001', 'admin',         'Administrateur Société',   'ADMIN_SOCIETE',                   NULL, NULL),
  ('22222222-2222-2222-2222-222222222002', 'resp.societe',  'Responsable Réseau',        'RESPONSABLE_SOCIETE',             NULL, NULL),
  ('22222222-2222-2222-2222-222222222003', 'resp.rgtun01',  'Karim Ben Salah',           'RESPONSABLE_REVENDEUR_GROS',      '11111111-1111-1111-1111-111111111001', NULL),
  ('22222222-2222-2222-2222-222222222004', 'resp.rgnab01',  'Sami Trabelsi',             'RESPONSABLE_REVENDEUR_GROS',      '11111111-1111-1111-1111-111111111002', NULL),
  ('22222222-2222-2222-2222-222222222005', 'auditeur',      'Nadia Jebali',              'AUDITEUR',                        NULL, NULL),
  ('22222222-2222-2222-2222-222222222006', 'technicien',    'Mohamed Khelifi',           'TECHNICIEN',                      NULL, NULL);

INSERT INTO utilisateur_auth (utilisateur_id, mot_de_passe_hash) VALUES
  ('22222222-2222-2222-2222-222222222001', 'pbkdf2_sha256$600000$427ac007a6b3ae778dbbc771bb964a02$86a525cdec1bbcb8a56f0a68a91b9a6e1f9d97f4381a752eab2d94bad77e7ba3'),
  ('22222222-2222-2222-2222-222222222002', 'pbkdf2_sha256$600000$1faf81ad2be5a5f7417e4cf448acc3cd$3703cb194fbc076cc10bf9a51a2d790cb78c885546a12253f1d5ac2c3ddeee96'),
  ('22222222-2222-2222-2222-222222222003', 'pbkdf2_sha256$600000$c0cc5234d33dac0879f86863edf3f59a$2ada7c73fb61a31d1f19deff795ffad5550f23a7dea7bc6962e45eef364ea12e'),
  ('22222222-2222-2222-2222-222222222004', 'pbkdf2_sha256$600000$d822cf37ddca5d6c471ad039460ce0a7$28c4481e0baf0fd24c37b421292da13df75af08e43e8c5c7f0c4cb5164c964fb'),
  ('22222222-2222-2222-2222-222222222005', 'pbkdf2_sha256$600000$572932a3be6817fd177ec79bcc79fa0c$6035a5ae5b309e788462846f7b37a5697f5ad12a9ad86d10b000e80e1ec721c7'),
  ('22222222-2222-2222-2222-222222222006', 'pbkdf2_sha256$600000$fad7b06bb8f34e923ee07aef2c6fec86$24af738d272436437bad5768cbadf1447b36f121cd692c8c42ae57218e60d52f');

-- Gouvernorats / délégations : uniquement codes INS (pas de TN-11 / TN-21).
-- Tunis=11, Nabeul=15 ; délégations 1153/1171/1551/1566 (init/45 + 47 / 55).
-- Imada (= ville métier) : codes INS 6 chiffres ci-dessous.

-- 7 zones régionales (gouvernorats INS)
INSERT INTO zone (id, code, nom, description) VALUES
  ('44444444-4444-4444-4444-444444444001', 'Z-NORD-EST',
   'Nord-Est', 'Tunis, Ariana, Ben Arous, Manouba, Bizerte'),
  ('44444444-4444-4444-4444-444444444002', 'Z-CAP-BON',
   'Cap Bon', 'Nabeul, Zaghouan'),
  ('44444444-4444-4444-4444-444444444003', 'Z-NORD-OUEST',
   'Nord-Ouest', 'Béja, Jendouba, Le Kef, Siliana, Kasserine'),
  ('44444444-4444-4444-4444-444444444004', 'Z-CENTRE-EST',
   'Centre-Est', 'Sousse, Monastir, Mahdia, Sfax'),
  ('44444444-4444-4444-4444-444444444005', 'Z-CENTRE-OUEST',
   'Centre-Ouest', 'Kairouan, Sidi Bouzid'),
  ('44444444-4444-4444-4444-444444444006', 'Z-SUD-EST',
   'Sud-Est', 'Gabès, Médenine, Tataouine'),
  ('44444444-4444-4444-4444-444444444007', 'Z-SUD-OUEST',
   'Sud-Ouest', 'Gafsa, Tozeur, Kébili');

-- Villes = imadas du référentiel (UUID stables pour le jeu démo)
INSERT INTO ville (id, code, nom, delegation_id)
SELECT v.id, v.code, v.nom, d.id
FROM (VALUES
  ('55555555-5555-5555-5555-555555555001'::uuid, '115351', 'Bab El Bhar',    '1153'),
  ('55555555-5555-5555-5555-555555555002'::uuid, '117151', 'La Marsa Plage', '1171'),
  ('55555555-5555-5555-5555-555555555003'::uuid, '155151', 'El Asouak',      '1551'),
  ('55555555-5555-5555-5555-555555555004'::uuid, '156651', 'Sidi Djedidi',   '1566')
) AS v(id, code, nom, del_code)
JOIN delegation d ON d.code = v.del_code;

-- Tunis → Nord-Est ; Nabeul → Cap Bon
INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
SELECT v.id, z.id, daterange(CURRENT_DATE - 365, NULL, '[)'),
       '22222222-2222-2222-2222-222222222001', 'Initialisation démo'
FROM (VALUES
  ('55555555-5555-5555-5555-555555555001'::uuid, '44444444-4444-4444-4444-444444444001'::uuid),
  ('55555555-5555-5555-5555-555555555002'::uuid, '44444444-4444-4444-4444-444444444001'::uuid),
  ('55555555-5555-5555-5555-555555555003'::uuid, '44444444-4444-4444-4444-444444444002'::uuid),
  ('55555555-5555-5555-5555-555555555004'::uuid, '44444444-4444-4444-4444-444444444002'::uuid)
) AS m(vid, zid)
JOIN ville v ON v.id = m.vid
JOIN zone z ON z.id = m.zid;

INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif) VALUES
  ('44444444-4444-4444-4444-444444444001', '11111111-1111-1111-1111-111111111001',
   daterange(CURRENT_DATE - 365, NULL, '[)'), '22222222-2222-2222-2222-222222222001', 'Initialisation démo'),
  ('44444444-4444-4444-4444-444444444002', '11111111-1111-1111-1111-111111111002',
   daterange(CURRENT_DATE - 365, NULL, '[)'), '22222222-2222-2222-2222-222222222001', 'Initialisation démo');

INSERT INTO revendeur_detaille (id, code, raison_sociale, responsable, adresse, telephone, revendeur_gros_id) VALUES
  ('66666666-6666-6666-6666-666666666001', 'RD-TUN-01', 'Épiceries du Centre', 'Ali Mejri',
   '5 Rue de Marseille, Tunis', '+21698111222', '11111111-1111-1111-1111-111111111001'),
  ('66666666-6666-6666-6666-666666666002', 'RD-TUN-02', 'Superette La Marsa', 'Fatma Said',
   'Avenue Taieb Mhiri, La Marsa', '+21698222333', '11111111-1111-1111-1111-111111111001'),
  ('66666666-6666-6666-6666-666666666003', 'RD-NAB-01', 'Commerce Cap Bon', 'Hedi Mansouri',
   'Avenue Habib Thameur, Nabeul', '+21698333444', '11111111-1111-1111-1111-111111111002');

-- Compte détaillant après création de revendeur_detaille (FK + scope check)
INSERT INTO utilisateur (id, identifiant, nom_complet, profil, revendeur_gros_id, revendeur_detaille_id) VALUES
  ('22222222-2222-2222-2222-222222222007', 'client.rd01', 'Ali Mejri (client)',
   'RESPONSABLE_REVENDEUR_DETAILLE', NULL, '66666666-6666-6666-6666-666666666001');
INSERT INTO utilisateur_auth (utilisateur_id, mot_de_passe_hash) VALUES
  ('22222222-2222-2222-2222-222222222007', 'pbkdf2_sha256$600000$c6ded5b714e567b42b1210b0e9a8a8ef$f36652244285949d753ed00edf5821571c8fead088413bdc655aa406ee34f5fb');

INSERT INTO point_vente (id, code, nom, type_point_vente, adresse, ville_id, revendeur_detaille_id, geom, telephone) VALUES
  ('77777777-7777-7777-7777-777777777001', 'PV-TUN-001', 'Épicerie Bourguiba',
   'EPICERIE', '10 Av. Habib Bourguiba, Tunis',
   '55555555-5555-5555-5555-555555555001', '66666666-6666-6666-6666-666666666001',
   ST_SetSRID(ST_MakePoint(10.1815, 36.8065), 4326)::geography, '+21671100001'),
  ('77777777-7777-7777-7777-777777777002', 'PV-TUN-002', 'Superette Marsa Plage',
   'SUPERETTE', 'Corniche, La Marsa',
   '55555555-5555-5555-5555-555555555002', '66666666-6666-6666-6666-666666666002',
   ST_SetSRID(ST_MakePoint(10.3250, 36.8780), 4326)::geography, '+21671100002'),
  ('77777777-7777-7777-7777-777777777003', 'PV-NAB-001', 'Magasin Médina Nabeul',
   'EPICERIE', 'Médina, Nabeul',
   '55555555-5555-5555-5555-555555555003', '66666666-6666-6666-6666-666666666003',
   ST_SetSRID(ST_MakePoint(10.7360, 36.4560), 4326)::geography, '+21672200001'),
  ('77777777-7777-7777-7777-777777777004', 'PV-HAM-001', 'Boutique Hammamet Sud',
   'SUPERETTE', 'Zone touristique, Hammamet',
   '55555555-5555-5555-5555-555555555004', '66666666-6666-6666-6666-666666666003',
   ST_SetSRID(ST_MakePoint(10.6160, 36.4000), 4326)::geography, '+21672200002');

INSERT INTO modele_refrigerateur (id, marque, modele, volume_litres) VALUES
  ('88888888-8888-8888-8888-888888888001', 'Liebherr', 'GT 3032', 300),
  ('88888888-8888-8888-8888-888888888002', 'AHT',      'Paris 210', 210),
  ('88888888-8888-8888-8888-888888888003', 'Carrier',  'VISTA 185', 185);

-- Parc frigos enrichi pour les compteurs carte F / M / P :
--   PV-TUN-001 : 3 fonctionnels + 2 maintenance + 2 panne
--   PV-TUN-002 : 2 fonctionnels + 1 maintenance
--   PV-NAB-001 : 1 fonctionnel + 1 panne
--   PV-HAM-001 : 1 fonctionnel + 1 maintenance + 1 panne
--   + 1 frigo en stock (non affecté)
INSERT INTO refrigerateur (id, numero_serie, modele_id, date_acquisition, etat) VALUES
  -- PV-TUN-001 (Épicerie Bourguiba) — 3 F + 2 M + 2 P
  ('99999999-9999-9999-9999-999999999001', 'SN-LIEB-2024-0001', '88888888-8888-8888-8888-888888888001', '2024-03-15', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999006', 'SN-AHT-2024-0006',  '88888888-8888-8888-8888-888888888002', '2024-04-10', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999007', 'SN-CAR-2024-0007',  '88888888-8888-8888-8888-888888888003', '2024-05-05', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999008', 'SN-LIEB-2024-0008', '88888888-8888-8888-8888-888888888001', '2024-06-20', 'EN_MAINTENANCE'),
  ('99999999-9999-9999-9999-999999999009', 'SN-AHT-2024-0009',  '88888888-8888-8888-8888-888888888002', '2024-07-12', 'EN_MAINTENANCE'),
  ('99999999-9999-9999-9999-999999999010', 'SN-CAR-2024-0010',  '88888888-8888-8888-8888-888888888003', '2024-08-01', 'EN_PANNE'),
  ('99999999-9999-9999-9999-999999999011', 'SN-LIEB-2024-0011', '88888888-8888-8888-8888-888888888001', '2024-09-15', 'EN_PANNE'),
  -- PV-TUN-002 (Superette Marsa) — 2 F + 1 M
  ('99999999-9999-9999-9999-999999999002', 'SN-AHT-2024-0002',  '88888888-8888-8888-8888-888888888002', '2024-05-20', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999012', 'SN-CAR-2024-0012',  '88888888-8888-8888-8888-888888888003', '2024-10-01', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999013', 'SN-LIEB-2024-0013', '88888888-8888-8888-8888-888888888001', '2024-10-20', 'EN_MAINTENANCE'),
  -- PV-NAB-001 (Médina Nabeul) — 1 F + 1 P
  ('99999999-9999-9999-9999-999999999003', 'SN-CAR-2024-0003',  '88888888-8888-8888-8888-888888888003', '2024-06-10', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999014', 'SN-AHT-2024-0014',  '88888888-8888-8888-8888-888888888002', '2024-11-05', 'EN_PANNE'),
  -- PV-HAM-001 (Hammamet Sud) — 1 F + 1 M + 1 P
  ('99999999-9999-9999-9999-999999999015', 'SN-LIEB-2024-0015', '88888888-8888-8888-8888-888888888001', '2024-07-01', 'FONCTIONNEL'),
  ('99999999-9999-9999-9999-999999999016', 'SN-CAR-2024-0016',  '88888888-8888-8888-8888-888888888003', '2024-08-18', 'EN_MAINTENANCE'),
  ('99999999-9999-9999-9999-999999999004', 'SN-LIEB-2024-0004', '88888888-8888-8888-8888-888888888001', '2024-08-01', 'EN_PANNE'),
  -- Stock société (non affecté)
  ('99999999-9999-9999-9999-999999999005', 'SN-AHT-2025-0005',  '88888888-8888-8888-8888-888888888002', '2025-01-12', 'FONCTIONNEL');

INSERT INTO affectation_equipement (id, refrigerateur_id, point_vente_id, periode) VALUES
  -- PV-TUN-001
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001', '99999999-9999-9999-9999-999999999001',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 180, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa006', '99999999-9999-9999-9999-999999999006',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 170, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa007', '99999999-9999-9999-9999-999999999007',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 160, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa008', '99999999-9999-9999-9999-999999999008',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 150, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa009', '99999999-9999-9999-9999-999999999009',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 140, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa010', '99999999-9999-9999-9999-999999999010',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 130, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa011', '99999999-9999-9999-9999-999999999011',
   '77777777-7777-7777-7777-777777777001', daterange(CURRENT_DATE - 120, NULL, '[)')),
  -- PV-TUN-002
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa002', '99999999-9999-9999-9999-999999999002',
   '77777777-7777-7777-7777-777777777002', daterange(CURRENT_DATE - 150, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa012', '99999999-9999-9999-9999-999999999012',
   '77777777-7777-7777-7777-777777777002', daterange(CURRENT_DATE - 100, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa013', '99999999-9999-9999-9999-999999999013',
   '77777777-7777-7777-7777-777777777002', daterange(CURRENT_DATE - 90, NULL, '[)')),
  -- PV-NAB-001
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa003', '99999999-9999-9999-9999-999999999003',
   '77777777-7777-7777-7777-777777777003', daterange(CURRENT_DATE - 120, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa014', '99999999-9999-9999-9999-999999999014',
   '77777777-7777-7777-7777-777777777003', daterange(CURRENT_DATE - 80, NULL, '[)')),
  -- PV-HAM-001
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa015', '99999999-9999-9999-9999-999999999015',
   '77777777-7777-7777-7777-777777777004', daterange(CURRENT_DATE - 110, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa016', '99999999-9999-9999-9999-999999999016',
   '77777777-7777-7777-7777-777777777004', daterange(CURRENT_DATE - 95, NULL, '[)')),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa004', '99999999-9999-9999-9999-999999999004',
   '77777777-7777-7777-7777-777777777004', daterange(CURRENT_DATE - 90, NULL, '[)'));
-- SN-AHT-2025-0005 reste en stock (pas d'affectation)

INSERT INTO visite_equipement (affectation_id, geom, precision_gps_m, date_visite, utilisateur_id, commentaire) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001',
   ST_SetSRID(ST_MakePoint(10.1817, 36.8067), 4326)::geography, 8.5,
   NOW() - INTERVAL '7 days', '22222222-2222-2222-2222-222222222003', 'Visite de routine — OK'),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa003',
   ST_SetSRID(ST_MakePoint(10.7362, 36.4561), 4326)::geography, 12.0,
   NOW() - INTERVAL '3 days', '22222222-2222-2222-2222-222222222004', 'Remplissage correct');

-- Réclamations élaborées côté détaillant (API) ; le gros valide puis notifie la société.
INSERT INTO reclamation (id, reference, affectation_id, declaree_par, description, priorite, statut) VALUES
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbb001', 'R-DET-20261101-0001',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa004', '22222222-2222-2222-2222-222222222004',
   'Compresseur bruyant, température insuffisante (déclaré par le détaillant)', 'HAUTE', 'OUVERTE'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbb002', 'R-DET-20261115-0002',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa010', '22222222-2222-2222-2222-222222222003',
   'Fuite d''eau sous le meuble froid — signalement client détaillant', 'NORMALE', 'EN_COURS');

INSERT INTO modele_audit (id, code, nom, description) VALUES
  ('cccccccc-cccc-cccc-cccc-ccccccccc001', 'AUD-STD', 'Audit standard point de vente',
   'Contrôle conformité contrat et état du matériel');

INSERT INTO critere_audit (id, modele_id, code, libelle, ordre, obligatoire, photo_requise) VALUES
  ('cccccccc-cccc-cccc-cccc-ccccccccc101', 'cccccccc-cccc-cccc-cccc-ccccccccc001',
   'C01', 'Réfrigérateur propre et bien entretenu', 1, TRUE, TRUE),
  ('cccccccc-cccc-cccc-cccc-ccccccccc102', 'cccccccc-cccc-cccc-cccc-ccccccccc001',
   'C02', 'Présence exclusive des produits de la marque', 2, TRUE, FALSE),
  ('cccccccc-cccc-cccc-cccc-ccccccccc103', 'cccccccc-cccc-cccc-cccc-ccccccccc001',
   'C03', 'Remplissage suffisant en saison', 3, TRUE, FALSE),
  ('cccccccc-cccc-cccc-cccc-ccccccccc104', 'cccccccc-cccc-cccc-cccc-ccccccccc001',
   'C04', 'Affichage tarifaire visible', 4, FALSE, FALSE);

INSERT INTO audit (id, reference, modele_id, point_vente_id, auditeur_id, date_planifiee, date_realisation, statut) VALUES
  ('cccccccc-cccc-cccc-cccc-ccccccccc201', 'AUD-20261120-001',
   'cccccccc-cccc-cccc-cccc-ccccccccc001', '77777777-7777-7777-7777-777777777001',
   '22222222-2222-2222-2222-222222222005', CURRENT_DATE + 3, NULL, 'PLANIFIE'),
  ('cccccccc-cccc-cccc-cccc-ccccccccc202', 'AUD-20261110-002',
   'cccccccc-cccc-cccc-cccc-ccccccccc001', '77777777-7777-7777-7777-777777777002',
   '22222222-2222-2222-2222-222222222005', CURRENT_DATE - 5, NOW() - INTERVAL '5 days', 'TERMINE');

-- 0 / 1 / N interventions par réclamation (règle Walid) :
-- R-DET-20261101-0001 → 0 intervention (clôturable)
-- R-DET-20261115-0002 → 2 interventions ouvertes (clôture bloquée)
INSERT INTO intervention (id, reclamation_id, affectation_id, technicien_id, type_intervention, date_planifiee, statut)
VALUES
  ('dddddddd-dddd-dddd-dddd-ddddddddd101', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbb002',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa010', '22222222-2222-2222-2222-222222222006',
   'CORRECTIVE', CURRENT_DATE + 1, 'PLANIFIEE'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd102', NULL,
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa001', '22222222-2222-2222-2222-222222222006',
   'PREVENTIVE', CURRENT_DATE - 2, 'EN_COURS'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd103', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbb002',
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaa010', '22222222-2222-2222-2222-222222222006',
   'CORRECTIVE', CURRENT_DATE, 'EN_COURS');

INSERT INTO contrat (id, reference, type_contrat, revendeur_gros_id, date_signature, date_fin, statut) VALUES
  ('dddddddd-dddd-dddd-dddd-ddddddddd001', 'CTR-RG-TUN-2024', 'REVENDEUR_GROS',
   '11111111-1111-1111-1111-111111111001', '2024-01-15', '2026-12-31', 'ACTIF'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd002', 'CTR-RG-NAB-2024', 'REVENDEUR_GROS',
   '11111111-1111-1111-1111-111111111002', '2024-02-01', '2026-12-31', 'ACTIF');

-- Contrats d'engagement : responsable PdV / détaillant s'engage pour les frigos
INSERT INTO contrat (id, reference, type_contrat, revendeur_detaille_id, date_signature, date_fin, statut) VALUES
  ('dddddddd-dddd-dddd-dddd-ddddddddd011', 'ENG-RD-TUN-01-2024', 'EQUIPEMENT',
   '66666666-6666-6666-6666-666666666001', '2024-03-01', '2026-12-31', 'ACTIF'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd012', 'ENG-RD-TUN-02-2024', 'EQUIPEMENT',
   '66666666-6666-6666-6666-666666666002', '2024-04-10', '2026-12-31', 'ACTIF'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd013', 'ENG-RD-NAB-01-2024', 'EQUIPEMENT',
   '66666666-6666-6666-6666-666666666003', NULL, NULL, 'BROUILLON');

INSERT INTO contrat_signature (id, contrat_id, partie, signataire_nom, fonction, signe_le, mode_signature) VALUES
  ('dddddddd-dddd-dddd-dddd-ddddddddd021', 'dddddddd-dddd-dddd-dddd-ddddddddd011',
   'REVENDEUR', 'Ali Mejri', 'Responsable PdV', '2024-03-01 10:00:00+01', 'PAPIER_SCANNE'),
  ('dddddddd-dddd-dddd-dddd-ddddddddd022', 'dddddddd-dddd-dddd-dddd-ddddddddd011',
   'SOCIETE', 'Administrateur Société', 'Admin', '2024-03-01 11:00:00+01', 'ELECTRONIQUE');

INSERT INTO appareil (id, code, utilisateur_id, libelle, plateforme, version_appli) VALUES
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeee001', 'A001',
   '22222222-2222-2222-2222-222222222003', 'Tablette Karim', 'ANDROID', '1.0.0'),
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeee002', 'A002',
   '22222222-2222-2222-2222-222222222004', 'iPhone Sami', 'IOS', '1.0.0');

COMMIT;
