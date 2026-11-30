-- =============================================================================
-- Pont tn_geo_2012 (INS 2012) → tn_geo → public (gouvernorat / délégation / ville)
-- imada = ville métier. Déduplication des code_ins en double (4 cas PDF 2012).
-- =============================================================================

BEGIN;

-- Trace des doublons écartés (même code_ins, noms différents dans le PDF)
CREATE TABLE IF NOT EXISTS tn_geo.imada_doublon_ecarte (
  code            CHAR(6) NOT NULL,
  delegation_code CHAR(4) NOT NULL,
  name_fr         TEXT NOT NULL,
  name_ar         TEXT,
  source_page     SMALLINT,
  retenu_name_fr  TEXT NOT NULL,
  ecarte_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (code, name_fr)
);

GRANT SELECT ON tn_geo.imada_doublon_ecarte TO app_societe;

-- ---------------------------------------------------------------------
-- 1. Délégations 2012 → tn_geo.delegation
-- ---------------------------------------------------------------------
INSERT INTO tn_geo.delegation (
  code, name_fr, name_ar, governorate_code, source_id, observed_as_of, is_active
)
SELECT
  d.code_ins,
  d.name_fr,
  COALESCE(NULLIF(btrim(d.name_ar), ''), ''),
  d.governorate_code,
  1,
  DATE '2012-12-31',
  TRUE
FROM tn_geo_2012.delegation d
ON CONFLICT (code) DO UPDATE SET
  name_fr         = EXCLUDED.name_fr,
  name_ar         = CASE
                      WHEN EXCLUDED.name_ar <> '' THEN EXCLUDED.name_ar
                      ELSE tn_geo.delegation.name_ar
                    END,
  governorate_code = EXCLUDED.governorate_code,
  source_id       = EXCLUDED.source_id,
  observed_as_of  = EXCLUDED.observed_as_of,
  is_active       = TRUE;

-- ---------------------------------------------------------------------
-- 2. Imadas dédupliquées → tn_geo.imada (1 ligne / code_ins, plus petit id)
-- ---------------------------------------------------------------------
WITH retenues AS (
  SELECT DISTINCT ON (i.code_ins)
    i.code_ins,
    i.delegation_code,
    i.name_fr,
    i.name_ar,
    i.id
  FROM tn_geo_2012.imada i
  ORDER BY i.code_ins, i.id
),
ecartes AS (
  INSERT INTO tn_geo.imada_doublon_ecarte (
    code, delegation_code, name_fr, name_ar, source_page, retenu_name_fr
  )
  SELECT
    i.code_ins,
    i.delegation_code,
    i.name_fr,
    i.name_ar,
    i.source_page,
    r.name_fr
  FROM tn_geo_2012.imada i
  JOIN retenues r ON r.code_ins = i.code_ins
  WHERE i.id <> r.id
  ON CONFLICT (code, name_fr) DO UPDATE SET
    retenu_name_fr = EXCLUDED.retenu_name_fr,
    ecarte_at      = now()
  RETURNING 1
)
INSERT INTO tn_geo.imada (
  code, name_fr, name_ar, delegation_code, source_id, observed_as_of, is_active
)
SELECT
  r.code_ins,
  r.name_fr,
  COALESCE(NULLIF(btrim(r.name_ar), ''), ''),
  r.delegation_code,
  1,
  DATE '2012-12-31',
  TRUE
FROM retenues r
ON CONFLICT (code) DO UPDATE SET
  name_fr         = EXCLUDED.name_fr,
  name_ar         = CASE
                      WHEN EXCLUDED.name_ar <> '' THEN EXCLUDED.name_ar
                      ELSE tn_geo.imada.name_ar
                    END,
  delegation_code = EXCLUDED.delegation_code,
  source_id       = EXCLUDED.source_id,
  observed_as_of  = EXCLUDED.observed_as_of,
  is_active       = TRUE;

-- ---------------------------------------------------------------------
-- 3. Zone nationale pour les nouvelles villes (hors échantillon démo)
-- ---------------------------------------------------------------------
INSERT INTO public.zone (id, code, nom)
VALUES (
  '44444444-4444-4444-4444-444444444099',
  'Z-TN-NAT',
  'Tunisie (réf. INS 2012)'
)
ON CONFLICT (code) DO NOTHING;

-- ---------------------------------------------------------------------
-- 4. Sync vers tables métier
-- ---------------------------------------------------------------------
SELECT * FROM sync_tn_geo_gouvernorats();
SELECT * FROM sync_tn_geo_delegations();
SELECT * FROM sync_tn_geo_imadas_vers_villes(
  (SELECT id FROM public.zone WHERE code = 'Z-TN-NAT'),
  DATE '2012-12-31',
  'Import référentiel INS 2012 (imada → ville, dédupliqué)'
);

COMMIT;

-- Contrôles (hors transaction)
DO $$
DECLARE
  v_imada_tn INT;
  v_ville INT;
  v_dup INT;
BEGIN
  SELECT count(*) INTO v_imada_tn FROM tn_geo.imada WHERE is_active;
  SELECT count(*) INTO v_ville FROM public.ville;
  SELECT count(*) INTO v_dup FROM tn_geo.imada_doublon_ecarte;
  RAISE NOTICE 'tn_geo.imada actives=% | public.ville=% | doublons écartés=%',
    v_imada_tn, v_ville, v_dup;
END $$;
