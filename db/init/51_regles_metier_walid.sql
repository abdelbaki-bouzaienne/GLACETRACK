-- =====================================================================
-- Règles métier Walid (additif) :
-- 1) Audits : le gros planifie (INSERT/UPDATE) sur son périmètre PdV
-- 2) Réclamation : clôture seulement si toutes interventions sont closes
-- 3) Contrats : écriture gros sur son périmètre (engagement détaillant)
-- =====================================================================
BEGIN;

-- ---- 1. Audits : écriture gros + lecture auditeurs (pour planification) ----
GRANT SELECT, INSERT, UPDATE, DELETE ON audit TO app_gros;
GRANT SELECT ON modele_audit, critere_audit TO app_gros;
GRANT SELECT, INSERT, UPDATE ON resultat_audit TO app_gros;

DROP POLICY IF EXISTS gros_sel ON utilisateur;
CREATE POLICY gros_sel ON utilisateur FOR SELECT TO app_gros
  USING (
    revendeur_gros_id = app_gros_id()
    OR id = app_user_id()
    OR profil = 'AUDITEUR'
  );

DROP POLICY IF EXISTS gros_sel ON audit;
DROP POLICY IF EXISTS gros_all ON audit;
CREATE POLICY gros_all ON audit FOR ALL TO app_gros
  USING (
    EXISTS (
      SELECT 1 FROM point_vente pv
      WHERE pv.id = audit.point_vente_id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM point_vente pv
      WHERE pv.id = point_vente_id
        AND gros_courant(pv.ville_id) = app_gros_id()
    )
  );

-- ---- 2. Clôture réclamation conditionnelle ----
-- Interventions « closes » : REALISEE ou ANNULEE
CREATE OR REPLACE FUNCTION peut_cloturer_reclamation(p_reclamation_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
AS $$
  SELECT NOT EXISTS (
    SELECT 1 FROM intervention i
    WHERE i.reclamation_id = p_reclamation_id
      AND i.statut NOT IN ('REALISEE', 'ANNULEE')
  );
$$;

CREATE OR REPLACE FUNCTION trg_reclamation_cloture_interventions()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.statut IN ('CLOTUREE', 'RESOLUE')
     AND (OLD.statut IS DISTINCT FROM NEW.statut)
     AND NOT peut_cloturer_reclamation(NEW.id) THEN
    RAISE EXCEPTION
      'Réclamation % : clôture impossible — des interventions restent ouvertes',
      NEW.reference;
  END IF;
  IF NEW.statut IN ('CLOTUREE', 'RESOLUE') AND NEW.date_resolution IS NULL THEN
    NEW.date_resolution := clock_timestamp();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS reclamation_cloture_check ON reclamation;
CREATE TRIGGER reclamation_cloture_check
  BEFORE UPDATE OF statut ON reclamation
  FOR EACH ROW
  EXECUTE FUNCTION trg_reclamation_cloture_interventions();

CREATE OR REPLACE FUNCTION cloturer_reclamation(p_reclamation_id UUID)
RETURNS reclamation
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rec reclamation%ROWTYPE;
BEGIN
  SELECT * INTO v_rec FROM reclamation WHERE id = p_reclamation_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Réclamation introuvable';
  END IF;
  IF NOT peut_cloturer_reclamation(p_reclamation_id) THEN
    RAISE EXCEPTION
      'Clôture impossible : des interventions liées ne sont pas clôturées';
  END IF;
  UPDATE reclamation
  SET statut = 'CLOTUREE',
      date_resolution = COALESCE(date_resolution, clock_timestamp())
  WHERE id = p_reclamation_id
  RETURNING * INTO v_rec;
  RETURN v_rec;
END;
$$;

GRANT EXECUTE ON FUNCTION peut_cloturer_reclamation(UUID) TO app_gros, app_societe;
GRANT EXECUTE ON FUNCTION cloturer_reclamation(UUID) TO app_gros, app_societe;

-- ---- 3. Contrats : écriture gros (engagement détaillant / équipements) ----
GRANT SELECT, INSERT, UPDATE, DELETE ON contrat TO app_gros;
GRANT SELECT, INSERT, UPDATE ON contrat_signature TO app_gros;

DROP POLICY IF EXISTS gros_sel ON contrat;
DROP POLICY IF EXISTS gros_all ON contrat;
CREATE POLICY gros_all ON contrat FOR ALL TO app_gros
  USING (
    revendeur_gros_id = app_gros_id()
    OR EXISTS (
      SELECT 1 FROM revendeur_detaille rd
      WHERE rd.id = contrat.revendeur_detaille_id
        AND rd.revendeur_gros_id = app_gros_id()
    )
  )
  WITH CHECK (
    (
      revendeur_gros_id = app_gros_id()
      AND revendeur_detaille_id IS NULL
    )
    OR (
      revendeur_gros_id IS NULL
      AND EXISTS (
        SELECT 1 FROM revendeur_detaille rd
        WHERE rd.id = revendeur_detaille_id
          AND rd.revendeur_gros_id = app_gros_id()
      )
    )
  );

DROP POLICY IF EXISTS gros_sel ON contrat_signature;
DROP POLICY IF EXISTS gros_all ON contrat_signature;
CREATE POLICY gros_all ON contrat_signature FOR ALL TO app_gros
  USING (
    EXISTS (
      SELECT 1 FROM contrat c
      WHERE c.id = contrat_signature.contrat_id
        AND (
          c.revendeur_gros_id = app_gros_id()
          OR EXISTS (
            SELECT 1 FROM revendeur_detaille rd
            WHERE rd.id = c.revendeur_detaille_id
              AND rd.revendeur_gros_id = app_gros_id()
          )
        )
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM contrat c
      WHERE c.id = contrat_id
        AND (
          c.revendeur_gros_id = app_gros_id()
          OR EXISTS (
            SELECT 1 FROM revendeur_detaille rd
            WHERE rd.id = c.revendeur_detaille_id
              AND rd.revendeur_gros_id = app_gros_id()
          )
        )
    )
  );

COMMIT;
