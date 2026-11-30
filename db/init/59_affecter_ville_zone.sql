-- =====================================================================
-- Admin : réaffectation immédiate ville → zone (affectation_ville_zone)
-- Gère le cas où l'affectation ouverte a commencé aujourd'hui
-- (changer_zone_ville exige date_effet > lower(periode)).
-- =====================================================================
BEGIN;

CREATE OR REPLACE FUNCTION affecter_ville_zone(
  p_ville_id UUID,
  p_zone_id UUID,
  p_motif TEXT DEFAULT 'Réaffectation zone admin'
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user UUID := exiger_societe(p_motif);
  v_courant affectation_ville_zone%ROWTYPE;
  v_id UUID;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM ville WHERE id = p_ville_id) THEN
    RAISE EXCEPTION 'Ville introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM zone WHERE id = p_zone_id AND actif) THEN
    RAISE EXCEPTION 'Zone introuvable ou inactive' USING ERRCODE = 'P0002';
  END IF;

  SELECT * INTO v_courant
  FROM affectation_ville_zone
  WHERE ville_id = p_ville_id AND upper_inf(periode)
  FOR UPDATE;

  IF FOUND THEN
    IF v_courant.zone_id = p_zone_id THEN
      RETURN v_courant.id;
    END IF;
    -- Période démarrée aujourd'hui ou future : remplacer
    IF lower(v_courant.periode) >= CURRENT_DATE THEN
      DELETE FROM affectation_ville_zone WHERE id = v_courant.id;
    ELSE
      UPDATE affectation_ville_zone
      SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
      WHERE id = v_courant.id;
    END IF;
  END IF;

  INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
  VALUES (p_ville_id, p_zone_id, daterange(CURRENT_DATE, NULL, '[)'), v_user, p_motif)
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION affecter_ville_zone(UUID, UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION affecter_ville_zone(UUID, UUID, TEXT) TO app_societe;

COMMIT;
