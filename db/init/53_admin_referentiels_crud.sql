-- =====================================================================
-- Admin : suppression ville (affectation_ville_zone hors droits directs)
-- =====================================================================
BEGIN;

CREATE OR REPLACE FUNCTION supprimer_ville(p_ville_id UUID)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  PERFORM exiger_societe('Suppression ville admin');
  IF NOT EXISTS (SELECT 1 FROM ville WHERE id = p_ville_id) THEN
    RAISE EXCEPTION 'Ville introuvable';
  END IF;
  IF EXISTS (SELECT 1 FROM point_vente WHERE ville_id = p_ville_id) THEN
    RAISE EXCEPTION 'Ville référencée par un point de vente';
  END IF;
  DELETE FROM affectation_ville_zone WHERE ville_id = p_ville_id;
  DELETE FROM ville WHERE id = p_ville_id;
END;
$$;

REVOKE ALL ON FUNCTION supprimer_ville(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION supprimer_ville(UUID) TO app_societe;

COMMIT;
