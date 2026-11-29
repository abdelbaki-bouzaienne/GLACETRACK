-- =====================================================================
-- Migration schéma v2 -> v2.1 (synchronisation hors-ligne)
-- À appliquer sur une base déjà au niveau v2. Voir le document
-- « Plan de synchronisation hors-ligne et API backend », section 12.
--
--  1. affectation_equipement : updated_at + version (tirage incrémental).
--     Pas de suppression logique : une affectation n'est jamais supprimée,
--     elle est CLÔTURÉE en fermant sa période (la disparition du périmètre
--     est gérée par la réconciliation des identifiants visibles).
--  2. Index (updated_at, id) sur les 12 tables synchronisées ;
--     index de tirage sur visite_equipement (recu_le) et notification (cree_le).
--  3. client_cree_le : heure de saisie sur l'appareil pour les objets créés
--     hors-ligne (distincte de l'heure de réception serveur).
--  4. appareil : préfixe de référence, révocation en cas de perte, dernier
--     synchronisme, écart d'horloge mesuré.
--  5. mutation_recue : déduplication des commandes qui ne sont pas des objets
--     (clé d'idempotence reçue + résultat renvoyé).
-- =====================================================================

BEGIN;

-- ---------------------------------------------------------------------
-- 1. Versionnage des affectations d'équipement
-- ---------------------------------------------------------------------
ALTER TABLE affectation_equipement
    ADD COLUMN updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    ADD COLUMN version    INTEGER     NOT NULL DEFAULT 1;

CREATE TRIGGER trg_touch BEFORE UPDATE ON affectation_equipement
FOR EACH ROW EXECUTE FUNCTION touch_row();

-- ---------------------------------------------------------------------
-- 2. Index de tirage incrémental
-- ---------------------------------------------------------------------
DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['point_vente', 'refrigerateur', 'reclamation', 'intervention',
                             'audit', 'resultat_audit', 'action_corrective', 'piece_jointe',
                             'commande', 'livraison', 'contrat', 'affectation_equipement']
    LOOP
        EXECUTE format('CREATE INDEX %I ON %I (updated_at, id)', 'idx_sync_' || t, t);
    END LOOP;
END $$;

CREATE INDEX idx_visite_recu         ON visite_equipement (recu_le, id);
CREATE INDEX idx_notification_pull   ON notification (destinataire_id, cree_le, id);

-- ---------------------------------------------------------------------
-- 3. Heure de saisie côté appareil
-- ---------------------------------------------------------------------
DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['reclamation', 'intervention', 'resultat_audit',
                             'action_corrective', 'commande', 'livraison']
    LOOP
        EXECUTE format('ALTER TABLE %I ADD COLUMN client_cree_le TIMESTAMPTZ', t);
    END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- 4. Appareils
-- ---------------------------------------------------------------------
-- code : préfixe des références générées hors-ligne (ex. R-A042-20261129-0007).
CREATE TABLE appareil (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code             VARCHAR(10) NOT NULL UNIQUE CHECK (code ~ '^[A-Z0-9]{2,10}$'),
    utilisateur_id   UUID NOT NULL REFERENCES utilisateur(id),
    libelle          VARCHAR(100),
    plateforme       VARCHAR(10) NOT NULL CHECK (plateforme IN ('ANDROID', 'IOS')),
    version_appli    VARCHAR(30),
    statut           VARCHAR(10) NOT NULL DEFAULT 'ACTIF' CHECK (statut IN ('ACTIF', 'REVOQUE')),
    dernier_sync     TIMESTAMPTZ,
    ecart_horloge_s  INTEGER,                  -- dernier écart mesuré appareil / serveur (s)
    cree_le          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoque_le       TIMESTAMPTZ,
    CHECK ((statut = 'REVOQUE') = (revoque_le IS NOT NULL))
);
CREATE INDEX idx_appareil_utilisateur ON appareil(utilisateur_id);

-- Un appareil révoqué ne peut pas être réactivé : on enregistre un nouvel appareil.
CREATE FUNCTION appareil_garde() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.statut = 'REVOQUE' AND NEW.statut <> 'REVOQUE' THEN
        RAISE EXCEPTION 'Un appareil révoqué ne peut pas être réactivé : enregistrer un nouvel appareil'
            USING ERRCODE = '23514';
    END IF;
    IF NEW.statut = 'REVOQUE' AND NEW.revoque_le IS NULL THEN
        NEW.revoque_le := NOW();
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_appareil_garde
BEFORE INSERT OR UPDATE ON appareil
FOR EACH ROW EXECUTE FUNCTION appareil_garde();

-- ---------------------------------------------------------------------
-- 5. Mutations déjà reçues (déduplication)
-- ---------------------------------------------------------------------
-- À purger périodiquement : DELETE FROM mutation_recue WHERE recu_le < NOW() - INTERVAL '30 days'.
CREATE TABLE mutation_recue (
    appareil_id  UUID NOT NULL REFERENCES appareil(id),
    cle          UUID NOT NULL,
    type         VARCHAR(60) NOT NULL,
    recu_le      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resultat     JSONB,
    PRIMARY KEY (appareil_id, cle)
);
CREATE INDEX idx_mutation_recue_date ON mutation_recue(recu_le);

-- ---------------------------------------------------------------------
-- Droits et RLS des nouvelles tables
-- ---------------------------------------------------------------------
GRANT SELECT, INSERT, UPDATE, DELETE ON appareil, mutation_recue TO app_societe;

-- Revendeur gros : enregistre et lit SES appareils ; ne peut ni les révoquer ni les réactiver.
GRANT SELECT, INSERT ON appareil TO app_gros;
GRANT UPDATE (dernier_sync, version_appli, ecart_horloge_s) ON appareil TO app_gros;
GRANT SELECT, INSERT ON mutation_recue TO app_gros;

ALTER TABLE appareil ENABLE ROW LEVEL SECURITY;
CREATE POLICY soc_all ON appareil FOR ALL TO app_societe USING (true) WITH CHECK (true);
CREATE POLICY gros_all ON appareil FOR ALL TO app_gros
    USING (utilisateur_id = app_user_id())
    WITH CHECK (utilisateur_id = app_user_id());

ALTER TABLE mutation_recue ENABLE ROW LEVEL SECURITY;
CREATE POLICY soc_all ON mutation_recue FOR ALL TO app_societe USING (true) WITH CHECK (true);
CREATE POLICY gros_all ON mutation_recue FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM appareil a WHERE a.id = mutation_recue.appareil_id))
    WITH CHECK (EXISTS (SELECT 1 FROM appareil a WHERE a.id = mutation_recue.appareil_id));

COMMIT;
