-- =============================================================================
-- Z-NORD-OUEST = Béja, Jendouba, Le Kef, Siliana, Kasserine
-- + affectation de la zone à RG-NC-01 (SECGG)
-- Idempotent.
-- =============================================================================

BEGIN;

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

-- gros_courant doit être SECURITY DEFINER (sinon RLS masque azg hors périmètre)
CREATE OR REPLACE FUNCTION gros_courant(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT azg.revendeur_gros_id
    FROM affectation_ville_zone avz
    JOIN affectation_zone_gros azg
      ON azg.zone_id = avz.zone_id AND azg.periode @> p_date
    WHERE avz.ville_id = p_ville_id AND avz.periode @> p_date
    ORDER BY lower(avz.periode) DESC
    LIMIT 1
$$;

CREATE OR REPLACE FUNCTION zone_de_ville(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT zone_id FROM affectation_ville_zone
    WHERE ville_id = p_ville_id AND periode @> p_date
    ORDER BY lower(periode) DESC
    LIMIT 1
$$;

UPDATE zone
SET description = 'Béja, Jendouba, Le Kef, Siliana, Kasserine',
    nom = 'Nord-Ouest',
    actif = TRUE
WHERE code = 'Z-NORD-OUEST';

UPDATE zone
SET description = 'Kairouan, Sidi Bouzid'
WHERE code = 'Z-CENTRE-OUEST' AND actif;

-- Ancienne zone SECGG éventuelle → désactiver après transfert
UPDATE zone
SET actif = FALSE,
    description = coalesce(description, '') || ' (migrée vers Z-NORD-OUEST)'
WHERE code = 'Z-SECGG' AND actif;

DO $$
DECLARE
  v_zone UUID;
  v_admin UUID;
  v_ville UUID;
  v_courant affectation_ville_zone%ROWTYPE;
  v_gros UUID;
  v_azg affectation_zone_gros%ROWTYPE;
  v_n INT := 0;
BEGIN
  SELECT id INTO v_zone FROM zone WHERE code = 'Z-NORD-OUEST' AND actif LIMIT 1;
  IF v_zone IS NULL THEN
    RAISE NOTICE '67: Z-NORD-OUEST absente';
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
    RAISE NOTICE '67: aucun utilisateur autorise_par';
    RETURN;
  END IF;

  -- Toutes les villes des 5 gouvernorats (+ préfixe INS 21/22/23/24/42)
  FOR v_ville IN
    SELECT DISTINCT v.id
    FROM ville v
    JOIN delegation d ON d.id = v.delegation_id
    JOIN gouvernorat g ON g.id = d.gouvernorat_id
    WHERE g.code IN ('21', '22', '23', '24', '42')
       OR lower(g.nom) IN ('beja', 'béja', 'jendouba', 'le kef', 'siliana', 'kasserine')
       OR v.code ~ '^(21|22|23|24|42)'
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
      'Remapping Nord-Ouest (Béja/Jendouba/Le Kef/Siliana/Kasserine)'
    );
    v_n := v_n + 1;
  END LOOP;

  RAISE NOTICE '67: % ville(s) → Z-NORD-OUEST', v_n;

  SELECT id INTO v_gros
  FROM revendeur_gros
  WHERE actif AND (
    code = 'RG-NC-01'
    OR upper(raison_sociale) LIKE '%SECGG%'
  )
  ORDER BY CASE WHEN code = 'RG-NC-01' THEN 0 ELSE 1 END
  LIMIT 1;

  IF v_gros IS NULL THEN
    RAISE NOTICE '67: RG-NC-01 / SECGG introuvable';
    RETURN;
  END IF;

  SELECT * INTO v_azg
  FROM affectation_zone_gros
  WHERE zone_id = v_zone AND upper_inf(periode)
  FOR UPDATE;

  IF FOUND THEN
    IF v_azg.revendeur_gros_id = v_gros THEN
      RAISE NOTICE '67: Z-NORD-OUEST déjà → RG-NC-01';
      RETURN;
    END IF;
    IF lower(v_azg.periode) >= CURRENT_DATE THEN
      DELETE FROM affectation_zone_gros WHERE id = v_azg.id;
    ELSE
      UPDATE affectation_zone_gros
      SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
      WHERE id = v_azg.id;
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
