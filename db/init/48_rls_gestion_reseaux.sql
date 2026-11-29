-- =====================================================================
-- Droits métier (additif, schéma v2.1 inchangé) :
--   Gros : CRUD clients (detaillants), PdV, frigos, affectations (périmètre)
--   Gros : valider réclamation panne → notifie la société
--   Société : CRUD déjà complet (gros, techniciens, interventions)
-- =====================================================================
BEGIN;

-- Rattachement explicite client / frigo → revendeur gros
ALTER TABLE revendeur_detaille
  ADD COLUMN IF NOT EXISTS revendeur_gros_id UUID REFERENCES revendeur_gros(id);

ALTER TABLE refrigerateur
  ADD COLUMN IF NOT EXISTS revendeur_gros_id UUID REFERENCES revendeur_gros(id);

CREATE INDEX IF NOT EXISTS idx_rd_gros ON revendeur_detaille(revendeur_gros_id);
CREATE INDEX IF NOT EXISTS idx_frigo_gros ON refrigerateur(revendeur_gros_id);

-- Backfill depuis le réseau actuel
UPDATE revendeur_detaille rd
SET revendeur_gros_id = sub.gros_id
FROM (
  SELECT DISTINCT ON (pv.revendeur_detaille_id)
         pv.revendeur_detaille_id AS rd_id,
         gros_courant(pv.ville_id) AS gros_id
  FROM point_vente pv
  WHERE gros_courant(pv.ville_id) IS NOT NULL
  ORDER BY pv.revendeur_detaille_id
) sub
WHERE rd.id = sub.rd_id
  AND rd.revendeur_gros_id IS NULL;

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

-- Stock société non affecté : laisse NULL (visible société uniquement)

-- Grants écriture périmètre
GRANT SELECT, INSERT, UPDATE, DELETE ON revendeur_detaille TO app_gros;
GRANT SELECT, INSERT, UPDATE, DELETE ON point_vente TO app_gros;
GRANT SELECT, INSERT, UPDATE, DELETE ON refrigerateur TO app_gros;
GRANT SELECT, INSERT, UPDATE, DELETE ON affectation_equipement TO app_gros;
GRANT INSERT ON notification TO app_gros;

-- Politiques RLS : remplacer lecture seule
DROP POLICY IF EXISTS gros_sel ON revendeur_detaille;
CREATE POLICY gros_all ON revendeur_detaille FOR ALL TO app_gros
  USING (revendeur_gros_id = app_gros_id())
  WITH CHECK (revendeur_gros_id = app_gros_id());

DROP POLICY IF EXISTS gros_sel ON point_vente;
CREATE POLICY gros_all ON point_vente FOR ALL TO app_gros
  USING (gros_courant(ville_id) = app_gros_id())
  WITH CHECK (
    gros_courant(ville_id) = app_gros_id()
    AND EXISTS (
      SELECT 1 FROM revendeur_detaille rd
      WHERE rd.id = revendeur_detaille_id
        AND rd.revendeur_gros_id = app_gros_id()
    )
  );

DROP POLICY IF EXISTS gros_sel ON refrigerateur;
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
  WITH CHECK (revendeur_gros_id = app_gros_id());

DROP POLICY IF EXISTS gros_sel ON affectation_equipement;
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
    AND EXISTS (
      SELECT 1 FROM refrigerateur r
      WHERE r.id = refrigerateur_id
        AND r.revendeur_gros_id = app_gros_id()
    )
  );

-- Validation réclamation par le gros + notification société (SECURITY DEFINER)
CREATE OR REPLACE FUNCTION valider_reclamation_panne(p_reclamation_id UUID, p_motif TEXT DEFAULT NULL)
RETURNS reclamation
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec reclamation%ROWTYPE;
  v_dest UUID;
  v_titre TEXT;
BEGIN
  IF app_gros_id() IS NULL AND NOT EXISTS (
    SELECT 1 FROM utilisateur
    WHERE id = app_user_id()
      AND profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE')
  ) THEN
    RAISE EXCEPTION 'Validation réservée au revendeur gros ou à la société'
      USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_rec FROM reclamation WHERE id = p_reclamation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Réclamation introuvable' USING ERRCODE = 'P0002';
  END IF;

  IF v_rec.statut NOT IN ('OUVERTE') THEN
    RAISE EXCEPTION 'Seule une réclamation OUVERTE peut être validée (statut=%)', v_rec.statut
      USING ERRCODE = '23514';
  END IF;

  -- Périmètre gros : l'affectation doit être visible
  IF app_gros_id() IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1
      FROM affectation_equipement ae
      JOIN point_vente pv ON pv.id = ae.point_vente_id
      WHERE ae.id = v_rec.affectation_id
        AND gros_courant(pv.ville_id) = app_gros_id()
    ) THEN
      RAISE EXCEPTION 'Réclamation hors périmètre' USING ERRCODE = '42501';
    END IF;
  END IF;

  UPDATE reclamation
  SET statut = 'EN_COURS',
      description = CASE
        WHEN p_motif IS NULL OR btrim(p_motif) = '' THEN description
        ELSE description || E'\n\n[Validée gros] ' || p_motif
      END
  WHERE id = p_reclamation_id
  RETURNING * INTO v_rec;

  v_titre := 'Réclamation validée : ' || v_rec.reference;

  FOR v_dest IN
    SELECT id FROM utilisateur
    WHERE actif AND profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE')
  LOOP
    INSERT INTO notification (destinataire_id, type, titre, corps, objet_type, objet_id)
    VALUES (
      v_dest,
      'RECLAMATION_OUVERTE',
      v_titre,
      'Le revendeur gros a validé une réclamation de panne à traiter (intervention maintenance).'
        || E'\nRéf. ' || v_rec.reference || E'\n' || left(v_rec.description, 400),
      'reclamation',
      v_rec.id
    );
  END LOOP;

  RETURN v_rec;
END;
$$;

REVOKE ALL ON FUNCTION valider_reclamation_panne(UUID, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION valider_reclamation_panne(UUID, TEXT) TO app_gros, app_societe;

COMMIT;
