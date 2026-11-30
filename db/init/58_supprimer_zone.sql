-- =====================================================================
-- Admin : suppression logique zone (ferme affectations, actif=false)
-- Évite FK affectation_ville_zone_zone_id_fkey / affectation_zone_gros /
-- livraison tout en conservant l'historique.
-- =====================================================================
BEGIN;

CREATE OR REPLACE FUNCTION supprimer_zone(p_zone_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM exiger_societe('Suppression zone admin');

  IF NOT EXISTS (SELECT 1 FROM zone WHERE id = p_zone_id) THEN
    RAISE EXCEPTION 'Zone introuvable' USING ERRCODE = 'P0002';
  END IF;

  -- Affectations ouvertes : clôturer sans créer de période vide
  -- (si lower = CURRENT_DATE, daterange(lower, CURRENT_DATE) est invalide)
  DELETE FROM affectation_ville_zone
  WHERE zone_id = p_zone_id
    AND upper_inf(periode)
    AND lower(periode) >= CURRENT_DATE;

  UPDATE affectation_ville_zone
  SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
  WHERE zone_id = p_zone_id
    AND upper_inf(periode);

  DELETE FROM affectation_zone_gros
  WHERE zone_id = p_zone_id
    AND upper_inf(periode)
    AND lower(periode) >= CURRENT_DATE;

  UPDATE affectation_zone_gros
  SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
  WHERE zone_id = p_zone_id
    AND upper_inf(periode);

  -- Soft-delete (conserve les affectations historiques + FK)
  UPDATE zone SET actif = FALSE WHERE id = p_zone_id;
END;
$$;

REVOKE ALL ON FUNCTION supprimer_zone(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION supprimer_zone(UUID) TO app_societe;

COMMIT;
