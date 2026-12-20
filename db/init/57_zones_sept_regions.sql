-- =============================================================================
-- 7 zones commerciales = regroupements de gouvernorats INS
-- 1 Nord-Est · 2 Cap Bon · 3 Nord-Ouest · 4 Centre-Est
-- 5 Centre-Ouest · 6 Sud-Est · 7 Sud-Ouest
-- Réaffecte toutes les villes + cascade affectation_zone_gros.
-- =============================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Upsert des 7 zones (UUID stables ; réutilise 001/002 démo)
-- ---------------------------------------------------------------------
INSERT INTO zone (id, code, nom, description, actif) VALUES
  ('44444444-4444-4444-4444-444444444001', 'Z-NORD-EST',
   'Nord-Est', 'Tunis, Ariana, Ben Arous, Manouba, Bizerte', TRUE),
  ('44444444-4444-4444-4444-444444444002', 'Z-CAP-BON',
   'Cap Bon', 'Nabeul, Zaghouan', TRUE),
  ('44444444-4444-4444-4444-444444444003', 'Z-NORD-OUEST',
   'Nord-Ouest', 'Béja, Jendouba, Le Kef, Siliana, Kasserine', TRUE),
  ('44444444-4444-4444-4444-444444444004', 'Z-CENTRE-EST',
   'Centre-Est', 'Sousse, Monastir, Mahdia, Sfax', TRUE),
  ('44444444-4444-4444-4444-444444444005', 'Z-CENTRE-OUEST',
   'Centre-Ouest', 'Kairouan, Sidi Bouzid', TRUE),
  ('44444444-4444-4444-4444-444444444006', 'Z-SUD-EST',
   'Sud-Est', 'Gabès, Médenine, Tataouine', TRUE),
  ('44444444-4444-4444-4444-444444444007', 'Z-SUD-OUEST',
   'Sud-Ouest', 'Gafsa, Tozeur, Kébili', TRUE)
ON CONFLICT (id) DO UPDATE SET
  code        = EXCLUDED.code,
  nom         = EXCLUDED.nom,
  description = EXCLUDED.description,
  actif       = TRUE;

-- Si d'anciens codes existent sous d'autres UUID (Z-TUNIS / Z-CAPBON / Z-TN-NAT)
UPDATE zone SET
  code = CASE code
    WHEN 'Z-TUNIS'  THEN 'Z-NORD-EST'
    WHEN 'Z-CAPBON' THEN 'Z-CAP-BON'
    ELSE code
  END,
  nom = CASE code
    WHEN 'Z-TUNIS'  THEN 'Nord-Est'
    WHEN 'Z-CAPBON' THEN 'Cap Bon'
    ELSE nom
  END,
  description = CASE code
    WHEN 'Z-TUNIS'  THEN 'Tunis, Ariana, Ben Arous, Manouba, Bizerte'
    WHEN 'Z-CAPBON' THEN 'Nabeul, Zaghouan'
    ELSE description
  END
WHERE code IN ('Z-TUNIS', 'Z-CAPBON')
  AND id NOT IN (
    '44444444-4444-4444-4444-444444444001',
    '44444444-4444-4444-4444-444444444002'
  );

-- Évite conflit UNIQUE(code) si 001/002 déjà renommés et qu'il reste Z-TUNIS ailleurs
UPDATE zone SET actif = FALSE, code = code || '-OLD-' || substr(id::text, 1, 8)
WHERE code IN ('Z-TUNIS', 'Z-CAPBON', 'Z-TN-NAT')
  AND id NOT IN (
    '44444444-4444-4444-4444-444444444001',
    '44444444-4444-4444-4444-444444444002',
    '44444444-4444-4444-4444-444444444003',
    '44444444-4444-4444-4444-444444444004',
    '44444444-4444-4444-4444-444444444005',
    '44444444-4444-4444-4444-444444444006',
    '44444444-4444-4444-4444-444444444007'
  );

UPDATE zone SET actif = FALSE
WHERE id = '44444444-4444-4444-4444-444444444099'
   OR code LIKE 'Z-TN-NAT%';

-- ---------------------------------------------------------------------
-- 2. Mapping gouvernorat INS → zone
-- ---------------------------------------------------------------------
CREATE TEMP TABLE _gov_zone (
  gouvernorat_code VARCHAR(30) PRIMARY KEY,
  zone_code        VARCHAR(30) NOT NULL
) ON COMMIT DROP;

INSERT INTO _gov_zone (gouvernorat_code, zone_code) VALUES
  -- 1 Nord-Est
  ('11', 'Z-NORD-EST'), ('12', 'Z-NORD-EST'), ('13', 'Z-NORD-EST'),
  ('14', 'Z-NORD-EST'), ('17', 'Z-NORD-EST'),
  -- 2 Cap Bon
  ('15', 'Z-CAP-BON'), ('16', 'Z-CAP-BON'),
  -- 3 Nord-Ouest (inclut Kasserine — périmètre SECGG / RG-NC-01)
  ('21', 'Z-NORD-OUEST'), ('22', 'Z-NORD-OUEST'),
  ('23', 'Z-NORD-OUEST'), ('24', 'Z-NORD-OUEST'),
  ('42', 'Z-NORD-OUEST'),
  -- 4 Centre-Est
  ('31', 'Z-CENTRE-EST'), ('32', 'Z-CENTRE-EST'),
  ('33', 'Z-CENTRE-EST'), ('34', 'Z-CENTRE-EST'),
  -- 5 Centre-Ouest
  ('41', 'Z-CENTRE-OUEST'), ('43', 'Z-CENTRE-OUEST'),
  -- 6 Sud-Est
  ('51', 'Z-SUD-EST'), ('52', 'Z-SUD-EST'), ('53', 'Z-SUD-EST'),
  -- 7 Sud-Ouest
  ('61', 'Z-SUD-OUEST'), ('62', 'Z-SUD-OUEST'), ('63', 'Z-SUD-OUEST');

-- ---------------------------------------------------------------------
-- 3. Réaffectation villes → zones (ferme l’ancien, ouvre le bon)
-- ---------------------------------------------------------------------
UPDATE affectation_ville_zone avz
SET periode = daterange(lower(avz.periode), CURRENT_DATE, '[)')
FROM ville v
JOIN delegation d ON d.id = v.delegation_id
JOIN gouvernorat g ON g.id = d.gouvernorat_id
JOIN _gov_zone m ON m.gouvernorat_code = g.code
JOIN zone z_ok ON z_ok.code = m.zone_code
WHERE avz.ville_id = v.id
  AND upper_inf(avz.periode)
  AND avz.zone_id <> z_ok.id;

-- Fermer aussi les affectations ouvertes sur zones obsolètes sans mapping
UPDATE affectation_ville_zone avz
SET periode = daterange(lower(avz.periode), CURRENT_DATE, '[)')
WHERE upper_inf(avz.periode)
  AND NOT EXISTS (
    SELECT 1
    FROM ville v
    JOIN delegation d ON d.id = v.delegation_id
    JOIN gouvernorat g ON g.id = d.gouvernorat_id
    JOIN _gov_zone m ON m.gouvernorat_code = g.code
    JOIN zone z_ok ON z_ok.code = m.zone_code AND z_ok.id = avz.zone_id
    WHERE v.id = avz.ville_id
  );

INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
SELECT
  v.id,
  z.id,
  daterange(CURRENT_DATE, NULL, '[)'),
  COALESCE(
    (SELECT id FROM utilisateur WHERE profil = 'ADMIN_SOCIETE' AND actif
     ORDER BY identifiant LIMIT 1),
    (SELECT id FROM utilisateur
     WHERE profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE')
     ORDER BY 1 LIMIT 1)
  ),
  'Affectation zone régionale (7 régions)'
FROM ville v
JOIN delegation d ON d.id = v.delegation_id
JOIN gouvernorat g ON g.id = d.gouvernorat_id
JOIN _gov_zone m ON m.gouvernorat_code = g.code
JOIN zone z ON z.code = m.zone_code
WHERE NOT EXISTS (
  SELECT 1 FROM affectation_ville_zone avz
  WHERE avz.ville_id = v.id
    AND avz.zone_id = z.id
    AND upper_inf(avz.periode)
);

-- ---------------------------------------------------------------------
-- 4. Cascade gros : Nord-Est → RG-TUN-01, Cap Bon → RG-NAB-01
-- ---------------------------------------------------------------------
UPDATE affectation_zone_gros azg
SET periode = daterange(lower(azg.periode), CURRENT_DATE, '[)')
WHERE upper_inf(azg.periode)
  AND zone_id NOT IN (
    SELECT id FROM zone WHERE code IN ('Z-NORD-EST', 'Z-CAP-BON')
  );

-- Fermer si mauvais couple zone/gros
UPDATE affectation_zone_gros azg
SET periode = daterange(lower(azg.periode), CURRENT_DATE, '[)')
FROM zone z
WHERE azg.zone_id = z.id
  AND upper_inf(azg.periode)
  AND (
    (z.code = 'Z-NORD-EST' AND azg.revendeur_gros_id <> '11111111-1111-1111-1111-111111111001')
    OR (z.code = 'Z-CAP-BON' AND azg.revendeur_gros_id <> '11111111-1111-1111-1111-111111111002')
  );

INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
SELECT z.id, g.id, daterange(CURRENT_DATE, NULL, '[)'),
       COALESCE(
         (SELECT id FROM utilisateur WHERE profil = 'ADMIN_SOCIETE' AND actif
          ORDER BY identifiant LIMIT 1),
         (SELECT id FROM utilisateur ORDER BY 1 LIMIT 1)
       ),
       'Affectation zone régionale (7 régions)'
FROM (VALUES
  ('Z-NORD-EST', '11111111-1111-1111-1111-111111111001'::uuid),
  ('Z-CAP-BON',  '11111111-1111-1111-1111-111111111002'::uuid)
) AS m(zone_code, gros_id)
JOIN zone z ON z.code = m.zone_code
JOIN revendeur_gros g ON g.id = m.gros_id
WHERE NOT EXISTS (
  SELECT 1 FROM affectation_zone_gros azg
  WHERE azg.zone_id = z.id
    AND azg.revendeur_gros_id = g.id
    AND upper_inf(azg.periode)
);

-- ---------------------------------------------------------------------
-- 5. Livraisons éventuelles sur anciennes zones → zone cible Nord-Est
-- ---------------------------------------------------------------------
UPDATE livraison l
SET zone_id = (SELECT id FROM zone WHERE code = 'Z-NORD-EST')
WHERE zone_id IN (
  SELECT id FROM zone
  WHERE NOT actif OR code LIKE '%-OLD-%' OR code LIKE 'Z-TN-NAT%'
);

COMMIT;

DO $$
DECLARE
  v_zones INT;
  v_orphelines INT;
  v_counts TEXT;
BEGIN
  SELECT count(*) INTO v_zones FROM zone WHERE actif AND code LIKE 'Z-%'
    AND code IN (
      'Z-NORD-EST','Z-CAP-BON','Z-NORD-OUEST','Z-CENTRE-EST',
      'Z-CENTRE-OUEST','Z-SUD-EST','Z-SUD-OUEST'
    );
  SELECT count(*) INTO v_orphelines
  FROM ville v
  WHERE NOT EXISTS (
    SELECT 1 FROM affectation_ville_zone avz
    JOIN zone z ON z.id = avz.zone_id AND z.actif
    WHERE avz.ville_id = v.id AND upper_inf(avz.periode)
  );
  SELECT string_agg(z.code || '=' || c::text, ', ' ORDER BY z.code)
  INTO v_counts
  FROM (
    SELECT z.code, count(*)::int AS c
    FROM affectation_ville_zone avz
    JOIN zone z ON z.id = avz.zone_id
    WHERE upper_inf(avz.periode) AND z.actif
    GROUP BY z.code
  ) x
  JOIN zone z ON z.code = x.code;

  RAISE NOTICE 'zones_actives_7=% | villes_sans_zone=% | %', v_zones, v_orphelines, v_counts;
  IF v_zones <> 7 OR v_orphelines <> 0 THEN
    RAISE EXCEPTION 'Réaffectation 7 zones incomplète (zones=% orphelines=%)',
      v_zones, v_orphelines;
  END IF;
END $$;
