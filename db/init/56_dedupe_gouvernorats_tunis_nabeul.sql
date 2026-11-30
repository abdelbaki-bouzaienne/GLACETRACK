-- =============================================================================
-- Supprime les doublons démo TN-11 (Tunis) / TN-21 (Nabeul).
-- Remplace par les codes INS : 11 = Tunis, 15 = Nabeul.
-- Réaffecte villes démo (UUID 5555…) → délégations INS, fusionne les jumeaux
-- créés par sync tn_geo, conserve les FKs point_vente / affectation_ville_zone.
-- =============================================================================

BEGIN;

-- Cartographie démo → INS (délégation + imada/ville)
-- TN-11-01 Bab Bhar   → 1153 / 115351 Bab El Bhar
-- TN-11-02 La Marsa   → 1171 / 117151 La Marsa Plage
-- TN-21-01 Nabeul     → 1551 / 155151 El Asouak
-- TN-21-02 Hammamet   → 1566 / 156651 Sidi Djedidi

CREATE TEMP TABLE _map_ville_demo (
  demo_ville_id UUID PRIMARY KEY,
  target_code   VARCHAR(30) NOT NULL,
  target_nom    VARCHAR(150) NOT NULL,
  target_del    VARCHAR(30) NOT NULL,
  target_zone   VARCHAR(30) NOT NULL
) ON COMMIT DROP;

INSERT INTO _map_ville_demo (demo_ville_id, target_code, target_nom, target_del, target_zone) VALUES
  ('55555555-5555-5555-5555-555555555001', '115351', 'Bab El Bhar',    '1153', 'Z-NORD-EST'),
  ('55555555-5555-5555-5555-555555555002', '117151', 'La Marsa Plage', '1171', 'Z-NORD-EST'),
  ('55555555-5555-5555-5555-555555555003', '155151', 'El Asouak',      '1551', 'Z-CAP-BON'),
  ('55555555-5555-5555-5555-555555555004', '156651', 'Sidi Djedidi',   '1566', 'Z-CAP-BON');

-- 1) Supprimer les villes jumeaux (même code INS, autre UUID) + leurs affectations
DELETE FROM affectation_ville_zone avz
USING ville v, _map_ville_demo m
WHERE avz.ville_id = v.id
  AND v.code = m.target_code
  AND v.id <> m.demo_ville_id;

DELETE FROM ville v
USING _map_ville_demo m
WHERE v.code = m.target_code
  AND v.id <> m.demo_ville_id;

-- 2) Réattacher les villes démo aux délégations INS + codes/noms INS
UPDATE ville v
SET
  code           = m.target_code,
  nom            = m.target_nom,
  delegation_id  = d.id
FROM _map_ville_demo m
JOIN delegation d ON d.code = m.target_del
WHERE v.id = m.demo_ville_id;

-- 3) Garantir l’affectation zone commerciale (Z-NORD-EST / Z-CAP-BON)
--    Ferme toute période ouverte hors zone cible, puis (ré)ouvre la bonne.
UPDATE affectation_ville_zone avz
SET periode = daterange(lower(avz.periode), CURRENT_DATE, '[)')
FROM _map_ville_demo m
JOIN zone z_ok ON z_ok.code = m.target_zone
WHERE avz.ville_id = m.demo_ville_id
  AND avz.zone_id <> z_ok.id
  AND upper_inf(avz.periode);

INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
SELECT
  m.demo_ville_id,
  z.id,
  daterange(CURRENT_DATE - 365, NULL, '[)'),
  COALESCE(
    (SELECT id FROM utilisateur WHERE profil = 'ADMIN_SOCIETE' AND actif ORDER BY identifiant LIMIT 1),
    (SELECT id FROM utilisateur WHERE profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE') ORDER BY 1 LIMIT 1)
  ),
  'Déduplication TN-11/TN-21 → codes INS'
FROM _map_ville_demo m
JOIN zone z ON z.code = m.target_zone
WHERE NOT EXISTS (
  SELECT 1 FROM affectation_ville_zone avz
  WHERE avz.ville_id = m.demo_ville_id
    AND avz.zone_id = z.id
    AND upper_inf(avz.periode)
)
AND EXISTS (SELECT 1 FROM ville v WHERE v.id = m.demo_ville_id);

-- 4) Toute ville encore sous délégation TN-* → délégation INS homonyme si possible,
--    sinon première délégation du gouvernorat INS cible.
UPDATE ville v
SET delegation_id = COALESCE(
  (SELECT d_ins.id
   FROM delegation d_old
   JOIN gouvernorat g_old ON g_old.id = d_old.gouvernorat_id
   JOIN gouvernorat g_ins ON g_ins.code = CASE g_old.code
     WHEN 'TN-11' THEN '11'
     WHEN 'TN-21' THEN '15'
   END
   JOIN delegation d_ins ON d_ins.gouvernorat_id = g_ins.id
     AND (
       d_ins.code = CASE d_old.code
         WHEN 'TN-11-01' THEN '1153'
         WHEN 'TN-11-02' THEN '1171'
         WHEN 'TN-21-01' THEN '1551'
         WHEN 'TN-21-02' THEN '1566'
       END
       OR lower(d_ins.nom) = lower(d_old.nom)
     )
   WHERE d_old.id = v.delegation_id
   ORDER BY d_ins.code
   LIMIT 1),
  v.delegation_id
)
WHERE v.delegation_id IN (SELECT id FROM delegation WHERE code LIKE 'TN-%');

-- 5) Remonter les délégations TN-* orphelines vers INS (si encore référencées ailleurs) — N/A
--    Puis supprimer délégations et gouvernorats TN-*.
DELETE FROM delegation WHERE code LIKE 'TN-%';
DELETE FROM gouvernorat WHERE code IN ('TN-11', 'TN-21');

COMMIT;

DO $$
DECLARE
  v_gov INT;
  v_tn  INT;
  v_ok  INT;
BEGIN
  SELECT count(*) INTO v_gov FROM gouvernorat;
  SELECT count(*) INTO v_tn FROM gouvernorat WHERE code IN ('TN-11', 'TN-21');
  SELECT count(*) INTO v_ok
  FROM ville v
  JOIN delegation d ON d.id = v.delegation_id
  JOIN gouvernorat g ON g.id = d.gouvernorat_id
  WHERE v.id IN (
    '55555555-5555-5555-5555-555555555001',
    '55555555-5555-5555-5555-555555555002',
    '55555555-5555-5555-5555-555555555003',
    '55555555-5555-5555-5555-555555555004'
  )
  AND g.code IN ('11', '15')
  AND v.code IN ('115351', '117151', '155151', '156651');
  RAISE NOTICE 'gouvernorats=% | TN restants=% | villes démo INS OK=%', v_gov, v_tn, v_ok;
  IF v_tn <> 0 OR v_ok <> 4 THEN
    RAISE EXCEPTION 'Déduplication Tunis/Nabeul incomplète (TN=% villes_ok=%)', v_tn, v_ok;
  END IF;
END $$;
