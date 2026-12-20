-- Affectation : confirmation / exécution livraison par le gros
-- Flux : société crée l'affectation (proposée) → gros confirme → gros exécute.
-- SECURITY DEFINER : évite la récursion RLS (affectation ↔ refrigerateur).

ALTER TABLE affectation_equipement
  ADD COLUMN IF NOT EXISTS confirme_le timestamptz,
  ADD COLUMN IF NOT EXISTS confirme_par uuid REFERENCES utilisateur(id),
  ADD COLUMN IF NOT EXISTS execute_le timestamptz,
  ADD COLUMN IF NOT EXISTS execute_par uuid REFERENCES utilisateur(id);

COMMENT ON COLUMN affectation_equipement.confirme_le IS
  'Confirmation livraison par le revendeur gros (null = en attente)';
COMMENT ON COLUMN affectation_equipement.execute_le IS
  'Exécution / livraison effectuée par le gros (null = non livré)';

CREATE OR REPLACE FUNCTION confirmer_affectation_livraison(p_affectation_id UUID)
RETURNS affectation_equipement
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row affectation_equipement%ROWTYPE;
  v_gros UUID;
BEGIN
  IF app_gros_id() IS NULL THEN
    RAISE EXCEPTION 'Confirmation réservée au revendeur gros'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row FROM affectation_equipement WHERE id = p_affectation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Affectation introuvable' USING ERRCODE = 'P0002';
  END IF;

  -- Périmètre : PdV dans zone du gros + frigo rattaché
  SELECT r.revendeur_gros_id INTO v_gros
  FROM refrigerateur r WHERE r.id = v_row.refrigerateur_id;
  IF v_gros IS DISTINCT FROM app_gros_id() THEN
    RAISE EXCEPTION 'Affectation hors périmètre (conservateur)' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM point_vente pv
    WHERE pv.id = v_row.point_vente_id
      AND gros_courant(pv.ville_id) = app_gros_id()
  ) THEN
    RAISE EXCEPTION 'Affectation hors périmètre (PdV)' USING ERRCODE = '42501';
  END IF;

  IF v_row.confirme_le IS NOT NULL THEN
    RAISE EXCEPTION 'Affectation déjà confirmée' USING ERRCODE = '23514';
  END IF;

  UPDATE affectation_equipement
  SET confirme_le = now(), confirme_par = app_user_id()
  WHERE id = p_affectation_id
  RETURNING * INTO v_row;
  RETURN v_row;
END;
$$;

CREATE OR REPLACE FUNCTION executer_affectation_livraison(p_affectation_id UUID)
RETURNS affectation_equipement
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row affectation_equipement%ROWTYPE;
  v_gros UUID;
BEGIN
  IF app_gros_id() IS NULL THEN
    RAISE EXCEPTION 'Exécution réservée au revendeur gros'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_row FROM affectation_equipement WHERE id = p_affectation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Affectation introuvable' USING ERRCODE = 'P0002';
  END IF;

  SELECT r.revendeur_gros_id INTO v_gros
  FROM refrigerateur r WHERE r.id = v_row.refrigerateur_id;
  IF v_gros IS DISTINCT FROM app_gros_id() THEN
    RAISE EXCEPTION 'Affectation hors périmètre (conservateur)' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM point_vente pv
    WHERE pv.id = v_row.point_vente_id
      AND gros_courant(pv.ville_id) = app_gros_id()
  ) THEN
    RAISE EXCEPTION 'Affectation hors périmètre (PdV)' USING ERRCODE = '42501';
  END IF;

  IF v_row.execute_le IS NOT NULL THEN
    RAISE EXCEPTION 'Affectation déjà exécutée' USING ERRCODE = '23514';
  END IF;

  UPDATE affectation_equipement
  SET execute_le = now(),
      execute_par = app_user_id(),
      confirme_le = COALESCE(confirme_le, now()),
      confirme_par = COALESCE(confirme_par, app_user_id())
  WHERE id = p_affectation_id
  RETURNING * INTO v_row;
  RETURN v_row;
END;
$$;

GRANT EXECUTE ON FUNCTION confirmer_affectation_livraison(UUID) TO app_gros, app_societe;
GRANT EXECUTE ON FUNCTION executer_affectation_livraison(UUID) TO app_gros, app_societe;
