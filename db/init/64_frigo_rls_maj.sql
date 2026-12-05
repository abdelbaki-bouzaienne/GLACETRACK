-- Un frigo visible dans l'arbre (affectation dans la zone du gros) doit
-- pouvoir être modifié même si revendeur_gros_id est encore vide.
-- L'ancien WITH CHECK (revendeur_gros_id = app_gros_id() seul) rejetait
-- l'UPDATE : « new row violates row-level security policy » → HTTP 500.

DROP POLICY IF EXISTS gros_all ON refrigerateur;
CREATE POLICY gros_all ON refrigerateur FOR ALL TO app_gros
  USING (
    revendeur_gros_id = app_gros_id()
    OR EXISTS (
      SELECT 1
      FROM affectation_equipement ae
      JOIN point_vente pv ON pv.id = ae.point_vente_id
      WHERE ae.refrigerateur_id = refrigerateur.id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
  )
  WITH CHECK (
    revendeur_gros_id = app_gros_id()
    OR EXISTS (
      SELECT 1
      FROM affectation_equipement ae
      JOIN point_vente pv ON pv.id = ae.point_vente_id
      WHERE ae.refrigerateur_id = refrigerateur.id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
  );

UPDATE refrigerateur r
SET revendeur_gros_id = sub.gros_id
FROM (
  SELECT DISTINCT ON (ae.refrigerateur_id)
         ae.refrigerateur_id AS rid,
         gros_courant(pv.ville_id) AS gros_id
  FROM affectation_equipement ae
  JOIN point_vente pv ON pv.id = ae.point_vente_id
  WHERE ae.periode @> CURRENT_DATE
    AND gros_courant(pv.ville_id) IS NOT NULL
  ORDER BY ae.refrigerateur_id
) sub
WHERE r.id = sub.rid
  AND r.revendeur_gros_id IS NULL;

-- Une ville avec deux périodes de zone qui se chevauchent faisait échouer
-- zone_de_ville (plusieurs lignes) et donc toute la liste des frigos,
-- alors que l'arbre ne passe pas par cette fonction.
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
