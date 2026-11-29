-- =====================================================================
-- Pont tn_geo → tables métier GLACETRACK (schéma public v2.1 inchangé)
--
-- Mapping :
--   tn_geo.governorate  → public.gouvernorat  (code INS 2 chiffres)
--   tn_geo.delegation   → public.delegation   (code INS 4 chiffres)
--   tn_geo.imada        → public.ville        (code INS 6 chiffres)
--                         via creer_ville + zone commerciale obligatoire
--
-- Le fichier référentiel ne précharge que les 24 gouvernorats.
-- Après import CSV des délégations/imadas dans tn_geo, appeler :
--   SELECT * FROM sync_tn_geo_gouvernorats();
--   SELECT * FROM sync_tn_geo_delegations();
--   SELECT * FROM sync_tn_geo_imadas_vers_villes('<zone_uuid>');
-- =====================================================================

BEGIN;

-- Droits lecture référentiel pour les rôles applicatifs
GRANT USAGE ON SCHEMA tn_geo TO app_societe, app_gros;
GRANT SELECT ON ALL TABLES IN SCHEMA tn_geo TO app_societe, app_gros;
GRANT SELECT ON ALL SEQUENCES IN SCHEMA tn_geo TO app_societe, app_gros;
ALTER DEFAULT PRIVILEGES IN SCHEMA tn_geo
  GRANT SELECT ON TABLES TO app_societe, app_gros;

-- ---------------------------------------------------------------------
-- Sync gouvernorats (toujours safe : pas de contrainte zone)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION sync_tn_geo_gouvernorats()
RETURNS TABLE(inseres INT, mis_a_jour INT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, tn_geo
AS $$
DECLARE
  v_ins INT := 0;
  v_upd INT := 0;
BEGIN
  WITH upsert AS (
    INSERT INTO public.gouvernorat (code, nom)
    SELECT g.code, g.name_fr
    FROM tn_geo.governorate g
    WHERE g.is_active
    ON CONFLICT (code) DO UPDATE
      SET nom = EXCLUDED.nom
    RETURNING (xmax = 0) AS inserted
  )
  SELECT
    COALESCE(SUM(CASE WHEN inserted THEN 1 ELSE 0 END), 0)::INT,
    COALESCE(SUM(CASE WHEN NOT inserted THEN 1 ELSE 0 END), 0)::INT
  INTO v_ins, v_upd
  FROM upsert;

  inseres := v_ins;
  mis_a_jour := v_upd;
  RETURN NEXT;
END;
$$;

-- ---------------------------------------------------------------------
-- Sync délégations (nécessite gouvernorats déjà synchronisés)
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION sync_tn_geo_delegations()
RETURNS TABLE(inseres INT, mis_a_jour INT, ignores INT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, tn_geo
AS $$
DECLARE
  v_ins INT := 0;
  v_upd INT := 0;
  v_ign INT := 0;
BEGIN
  WITH src AS (
    SELECT d.code, d.name_fr AS nom, gov.id AS gouvernorat_id
    FROM tn_geo.delegation d
    JOIN public.gouvernorat gov ON gov.code = d.governorate_code
    WHERE d.is_active
  ),
  upsert AS (
    INSERT INTO public.delegation (code, nom, gouvernorat_id)
    SELECT code, nom, gouvernorat_id FROM src
    ON CONFLICT (code) DO UPDATE
      SET nom = EXCLUDED.nom,
          gouvernorat_id = EXCLUDED.gouvernorat_id
    RETURNING (xmax = 0) AS inserted
  )
  SELECT
    COALESCE(SUM(CASE WHEN inserted THEN 1 ELSE 0 END), 0)::INT,
    COALESCE(SUM(CASE WHEN NOT inserted THEN 1 ELSE 0 END), 0)::INT
  INTO v_ins, v_upd
  FROM upsert;

  SELECT COUNT(*)::INT INTO v_ign
  FROM tn_geo.delegation d
  WHERE d.is_active
    AND NOT EXISTS (
      SELECT 1 FROM public.gouvernorat g WHERE g.code = d.governorate_code
    );

  inseres := v_ins;
  mis_a_jour := v_upd;
  ignores := v_ign;
  RETURN NEXT;
END;
$$;

-- ---------------------------------------------------------------------
-- Sync imadas → villes (zone commerciale obligatoire, v2.1)
-- Ne crée que les imadas absentes de public.ville (par code).
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION sync_tn_geo_imadas_vers_villes(
  p_zone_id UUID,
  p_date_debut DATE DEFAULT CURRENT_DATE,
  p_motif TEXT DEFAULT 'Import référentiel géographique Tunisie (imada)'
)
RETURNS TABLE(inseres INT, ignores INT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, tn_geo
AS $$
DECLARE
  v_ins INT := 0;
  v_ign INT := 0;
  r RECORD;
  v_ville UUID;
  v_admin UUID;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.zone WHERE id = p_zone_id) THEN
    RAISE EXCEPTION 'Zone % introuvable', p_zone_id USING ERRCODE = '23503';
  END IF;

  -- creer_ville exige app.user_id (contexte société)
  IF nullif(current_setting('app.user_id', true), '') IS NULL THEN
    SELECT id INTO v_admin FROM public.utilisateur
    WHERE profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE')
    ORDER BY profil LIMIT 1;
    IF v_admin IS NOT NULL THEN
      PERFORM set_config('app.user_id', v_admin::text, true);
    END IF;
  END IF;

  FOR r IN
    SELECT i.code, i.name_fr AS nom, del.id AS delegation_id
    FROM tn_geo.imada i
    JOIN public.delegation del ON del.code = i.delegation_code
    WHERE i.is_active
      AND NOT EXISTS (SELECT 1 FROM public.ville v WHERE v.code = i.code)
  LOOP
    v_ville := public.creer_ville(
      r.code, r.nom, r.delegation_id, p_zone_id, p_date_debut, p_motif
    );
    v_ins := v_ins + 1;
  END LOOP;

  SELECT COUNT(*)::INT INTO v_ign
  FROM tn_geo.imada i
  WHERE i.is_active
    AND (
      EXISTS (SELECT 1 FROM public.ville v WHERE v.code = i.code)
      OR NOT EXISTS (
        SELECT 1 FROM public.delegation d WHERE d.code = i.delegation_code
      )
    );

  inseres := v_ins;
  ignores := v_ign;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION sync_tn_geo_gouvernorats() FROM PUBLIC;
REVOKE ALL ON FUNCTION sync_tn_geo_delegations() FROM PUBLIC;
REVOKE ALL ON FUNCTION sync_tn_geo_imadas_vers_villes(UUID, DATE, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION sync_tn_geo_gouvernorats() TO app_societe;
GRANT EXECUTE ON FUNCTION sync_tn_geo_delegations() TO app_societe;
GRANT EXECUTE ON FUNCTION sync_tn_geo_imadas_vers_villes(UUID, DATE, TEXT) TO app_societe;

-- Première synchronisation : 24 gouvernorats INS
SELECT * FROM sync_tn_geo_gouvernorats();

COMMIT;
