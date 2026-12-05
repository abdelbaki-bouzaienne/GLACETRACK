-- =============================================================================
-- Z-NORD-OUEST → RG-NC-01 (SECGG) + ajout Kasserine à cette zone
-- Siliana / Le Kef sont déjà en Nord-Ouest (migration 57).
-- Idempotent : safe si RG-NC-01 absent (démo) ou déjà affecté.
-- =============================================================================

BEGIN;

-- Réaffectation immédiate zone → gros (miroir de affecter_ville_zone)
CREATE OR REPLACE FUNCTION affecter_zone_gros(
  p_zone_id UUID,
  p_revendeur_gros_id UUID,
  p_motif TEXT DEFAULT 'Affectation zone gros admin'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user UUID := exiger_societe(p_motif);
  v_courant affectation_zone_gros%ROWTYPE;
  v_id UUID;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM zone WHERE id = p_zone_id AND actif) THEN
    RAISE EXCEPTION 'Zone introuvable ou inactive' USING ERRCODE = 'P0002';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM revendeur_gros WHERE id = p_revendeur_gros_id AND actif) THEN
    RAISE EXCEPTION 'Revendeur gros introuvable ou inactif' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_courant
  FROM affectation_zone_gros
  WHERE zone_id = p_zone_id AND upper_inf(periode)
  FOR UPDATE;

  IF FOUND THEN
    IF v_courant.revendeur_gros_id = p_revendeur_gros_id THEN
      RETURN v_courant.id;
    END IF;
    IF lower(v_courant.periode) >= CURRENT_DATE THEN
      DELETE FROM affectation_zone_gros WHERE id = v_courant.id;
    ELSE
      UPDATE affectation_zone_gros
      SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
      WHERE id = v_courant.id;
    END IF;
  END IF;

  INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
  VALUES (p_zone_id, p_revendeur_gros_id, daterange(CURRENT_DATE, NULL, '[)'), v_user, p_motif)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION affecter_zone_gros(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION affecter_zone_gros(UUID, UUID, TEXT) TO app_societe;

-- Libellés
UPDATE zone
SET description = 'Béja, Jendouba, Le Kef, Siliana, Kasserine'
WHERE code = 'Z-NORD-OUEST' AND actif;

UPDATE zone
SET description = 'Kairouan, Sidi Bouzid'
WHERE code = 'Z-CENTRE-OUEST' AND actif;

-- Villes de Kasserine → Nord-Ouest
DO $$
DECLARE
  v_zone UUID;
  v_admin UUID;
  v_ville UUID;
  v_courant affectation_ville_zone%ROWTYPE;
  v_n INT := 0;
BEGIN
  SELECT id INTO v_zone FROM zone WHERE code = 'Z-NORD-OUEST' AND actif LIMIT 1;
  IF v_zone IS NULL THEN
    RAISE NOTICE '67: Z-NORD-OUEST absente — skip villes Kasserine';
    RETURN;
  END IF;

  SELECT id INTO v_admin
  FROM utilisateur
  WHERE profil = 'ADMIN_SOCIETE' AND actif
  ORDER BY identifiant
  LIMIT 1;
  IF v_admin IS NULL THEN
    SELECT id INTO v_admin FROM utilisateur ORDER BY 1 LIMIT 1;
  END IF;
  IF v_admin IS NULL THEN
    RAISE NOTICE '67: aucun utilisateur pour autorise_par — skip';
    RETURN;
  END IF;

  FOR v_ville IN
    SELECT v.id
    FROM ville v
    JOIN delegation d ON d.id = v.delegation_id
    JOIN gouvernorat g ON g.id = d.gouvernorat_id
    WHERE g.code = '42' OR lower(g.nom) = 'kasserine'
  LOOP
    SELECT * INTO v_courant
    FROM affectation_ville_zone
    WHERE ville_id = v_ville AND upper_inf(periode)
    FOR UPDATE;

    IF FOUND THEN
      IF v_courant.zone_id = v_zone THEN
        CONTINUE;
      END IF;
      IF lower(v_courant.periode) >= CURRENT_DATE THEN
        DELETE FROM affectation_ville_zone WHERE id = v_courant.id;
      ELSE
        UPDATE affectation_ville_zone
        SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
        WHERE id = v_courant.id;
      END IF;
    END IF;

    INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
    VALUES (
      v_ville, v_zone, daterange(CURRENT_DATE, NULL, '[)'), v_admin,
      'Ajout Kasserine → Nord-Ouest (RG-NC-01)'
    );
    v_n := v_n + 1;
  END LOOP;

  RAISE NOTICE '67: % ville(s) Kasserine → Z-NORD-OUEST', v_n;
END $$;

-- Z-NORD-OUEST → RG-NC-01 (SECGG)
DO $$
DECLARE
  v_zone UUID;
  v_gros UUID;
  v_admin UUID;
  v_courant affectation_zone_gros%ROWTYPE;
BEGIN
  SELECT id INTO v_zone FROM zone WHERE code = 'Z-NORD-OUEST' AND actif LIMIT 1;
  SELECT id INTO v_gros
  FROM revendeur_gros
  WHERE actif AND (
    code = 'RG-NC-01'
    OR upper(raison_sociale) LIKE '%SECGG%'
  )
  ORDER BY CASE WHEN code = 'RG-NC-01' THEN 0 ELSE 1 END
  LIMIT 1;

  IF v_zone IS NULL THEN
    RAISE NOTICE '67: Z-NORD-OUEST absente — skip gros';
    RETURN;
  END IF;
  IF v_gros IS NULL THEN
    RAISE NOTICE '67: RG-NC-01 / SECGG introuvable — Kasserine OK, gros non lié';
    RETURN;
  END IF;

  SELECT id INTO v_admin
  FROM utilisateur
  WHERE profil = 'ADMIN_SOCIETE' AND actif
  ORDER BY identifiant
  LIMIT 1;
  IF v_admin IS NULL THEN
    SELECT id INTO v_admin FROM utilisateur ORDER BY 1 LIMIT 1;
  END IF;

  SELECT * INTO v_courant
  FROM affectation_zone_gros
  WHERE zone_id = v_zone AND upper_inf(periode)
  FOR UPDATE;

  IF FOUND THEN
    IF v_courant.revendeur_gros_id = v_gros THEN
      RAISE NOTICE '67: Z-NORD-OUEST déjà affectée à RG-NC-01';
      RETURN;
    END IF;
    IF lower(v_courant.periode) >= CURRENT_DATE THEN
      DELETE FROM affectation_zone_gros WHERE id = v_courant.id;
    ELSE
      UPDATE affectation_zone_gros
      SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
      WHERE id = v_courant.id;
    END IF;
  END IF;

  INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
  VALUES (
    v_zone, v_gros, daterange(CURRENT_DATE, NULL, '[)'), v_admin,
    'Affectation Nord-Ouest → RG-NC-01 (SECGG)'
  );
  RAISE NOTICE '67: Z-NORD-OUEST liée à RG-NC-01';
END $$;

COMMIT;
