-- Évite la récursion RLS entre refrigerateur ↔ affectation_equipement.
-- gros_all(refrigerateur) lit affectation_equipement ; gros_all(affectation)
-- lit refrigerateur → « infinite recursion detected in policy ».

CREATE OR REPLACE FUNCTION refrigerateur_appartient_gros(p_refrigerateur_id UUID)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1 FROM refrigerateur r
    WHERE r.id = p_refrigerateur_id
      AND r.revendeur_gros_id = app_gros_id()
  );
$$;

CREATE OR REPLACE FUNCTION frigo_visible_via_affectation_gros(p_refrigerateur_id UUID)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM affectation_equipement ae
    JOIN point_vente pv ON pv.id = ae.point_vente_id
    WHERE ae.refrigerateur_id = p_refrigerateur_id
      AND gros_courant(pv.ville_id) = app_gros_id()
  );
$$;

REVOKE ALL ON FUNCTION refrigerateur_appartient_gros(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION frigo_visible_via_affectation_gros(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION refrigerateur_appartient_gros(UUID) TO app_gros, app_societe;
GRANT EXECUTE ON FUNCTION frigo_visible_via_affectation_gros(UUID) TO app_gros, app_societe;

DROP POLICY IF EXISTS gros_all ON refrigerateur;
CREATE POLICY gros_all ON refrigerateur FOR ALL TO app_gros
  USING (
    revendeur_gros_id = app_gros_id()
    OR frigo_visible_via_affectation_gros(id)
  )
  WITH CHECK (
    revendeur_gros_id = app_gros_id()
    OR frigo_visible_via_affectation_gros(id)
  );

DROP POLICY IF EXISTS gros_all ON affectation_equipement;
CREATE POLICY gros_all ON affectation_equipement FOR ALL TO app_gros
  USING (
    EXISTS (
      SELECT 1 FROM point_vente pv
      WHERE pv.id = affectation_equipement.point_vente_id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM point_vente pv
      WHERE pv.id = point_vente_id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
    AND refrigerateur_appartient_gros(refrigerateur_id)
  );
