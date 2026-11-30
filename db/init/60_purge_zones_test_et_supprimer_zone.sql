-- =============================================================================
-- 1) Corrige supprimer_zone :
--    - 1er appel : soft-delete (actif=false), conserve les affectations
--    - 2e appel (déjà inactive) : purge définitive si pas de livraison / villes ouvertes
-- 2) Purge zones test / obsolètes (Z-SCRN-DEL, Z-TEST-DEL, Z-TN-NAT*).
-- =============================================================================

BEGIN;

DROP FUNCTION IF EXISTS supprimer_zone(UUID);

CREATE FUNCTION supprimer_zone(p_zone_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actif BOOLEAN;
  v_open INT;
BEGIN
  PERFORM exiger_societe('Suppression zone admin');

  SELECT actif INTO v_actif FROM zone WHERE id = p_zone_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Zone introuvable' USING ERRCODE = 'P0002';
  END IF;

  -- Déjà inactive → purge définitive (évite la « réapparition » en liste)
  IF v_actif IS FALSE THEN
    SELECT count(*)::INT INTO v_open
    FROM affectation_ville_zone
    WHERE zone_id = p_zone_id AND upper_inf(periode);
    IF v_open > 0 THEN
      RAISE EXCEPTION
        'Zone inactive encore liée à % ville(s) active(s) : réaffectez-les avant purge',
        v_open
        USING ERRCODE = '23514';
    END IF;
    IF EXISTS (SELECT 1 FROM livraison WHERE zone_id = p_zone_id) THEN
      RAISE EXCEPTION
        'Zone référencée par des livraisons : purge impossible'
        USING ERRCODE = '23503';
    END IF;

    DELETE FROM affectation_ville_zone WHERE zone_id = p_zone_id;
    DELETE FROM affectation_zone_gros WHERE zone_id = p_zone_id;
    DELETE FROM zone WHERE id = p_zone_id;
    RETURN 'purged';
  END IF;

  -- Soft-delete : ne pas toucher aux affectations (pas de réinsertion / orphelin)
  UPDATE zone SET actif = FALSE WHERE id = p_zone_id;
  RETURN 'deactivated';
END;
$$;

REVOKE ALL ON FUNCTION supprimer_zone(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION supprimer_zone(UUID) TO app_societe;

-- Purge immédiate des zones de test / vestiges (0 livraison attendue)
DELETE FROM affectation_ville_zone
WHERE zone_id IN (
  SELECT id FROM zone
  WHERE code IN ('Z-SCRN-DEL', 'Z-TEST-DEL')
     OR code LIKE 'Z-TN-NAT%'
     OR code LIKE '%-OLD-%'
);

DELETE FROM affectation_zone_gros
WHERE zone_id IN (
  SELECT id FROM zone
  WHERE code IN ('Z-SCRN-DEL', 'Z-TEST-DEL')
     OR code LIKE 'Z-TN-NAT%'
     OR code LIKE '%-OLD-%'
);

DELETE FROM zone
WHERE code IN ('Z-SCRN-DEL', 'Z-TEST-DEL')
   OR code LIKE 'Z-TN-NAT%'
   OR code LIKE '%-OLD-%';

COMMIT;
