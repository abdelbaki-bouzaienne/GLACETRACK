-- =====================================================================
-- Réseau de distribution de glace : schéma v2.1 consolidé = v2 + migration (PostgreSQL 15+ / PostGIS)
--
-- Principes
--  1. Le revendeur gros d'un point de vente se DÉDUIT (jamais stocké) :
--       point_vente -> ville -> zone (période) -> revendeur gros (période)
--     Les deux rattachements sont temporels (DATERANGE + EXCLUDE) :
--     on peut retrouver zone et gros à n'importe quelle date.
--  2. Sécurité en profondeur :
--       - deux rôles SQL distincts : app_societe / app_gros (un pool de
--         connexions par rôle côté backend) ;
--       - RLS sur TOUTES les tables de données (aucun accès par défaut) ;
--       - changements de rattachement uniquement via fonctions SECURITY
--         DEFINER qui lisent l'identité dans le contexte de session
--         (app.user_id), jamais dans un paramètre.
--  3. Mobile hors-ligne : clés UUID générables côté appareil (insertions
--     idempotentes), colonnes updated_at + version (concurrence optimiste).
--
-- Contexte à poser par le backend dans CHAQUE transaction :
--     SELECT set_config('app.user_id', '<uuid utilisateur>', true);
--     SELECT set_config('app.revendeur_gros_id', '<uuid gros>', true); -- rôle app_gros
--
-- Matrice de droits (S = société, G = revendeur gros ; lecture = L, écriture = E)
--   référentiels (zone, ville, produit, modèles, paramètres) : S L+E | G L
--   affectations zone/gros, ville/zone : S L (écriture par fonction) | G L (les siennes)
--   revendeurs gros / détaillants / utilisateurs : S L+E | G L (son périmètre)
--   points de vente, réfrigérateurs, affectations équipement : S L+E | G L (son périmètre)
--   visites, réclamations, pièces jointes, documents : S L+E | G L+E (son périmètre)
--   interventions : S L+E | G L (son périmètre)
--   audits, résultats, contrats, signatures : S L+E | G L+E planification/engagement (Walid ; voir init/51)
--   actions correctives : S L+E | G L + mise à jour du statut (pas de vérification)
--   commandes, livraisons, stock : S L+E | G L+E (son périmètre / ses données)
--   notifications : chacun les siennes
-- =====================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS postgis;

-- ---------------------------------------------------------------------
-- 0. Rôles (à rendre LOGIN avec mot de passe par environnement)
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_societe') THEN
        CREATE ROLE app_societe NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_gros') THEN
        CREATE ROLE app_gros NOLOGIN;
    END IF;
END $$;

-- ---------------------------------------------------------------------
-- 1. Paramètres et acteurs
-- ---------------------------------------------------------------------
CREATE TABLE parametre (
    cle         VARCHAR(60) PRIMARY KEY,
    valeur_num  NUMERIC NOT NULL,
    description TEXT
);
INSERT INTO parametre (cle, valeur_num, description) VALUES
  ('seuil_ecart_gps_m',        200, 'Écart GPS (m) entre visite et point de vente au-delà duquel une alerte est levée'),
  ('jours_max_sans_visite',     90, 'Jours sans visite d''un réfrigérateur avant alerte'),
  ('jours_max_sans_livraison',  30, 'Jours sans livraison d''un point de vente équipé avant alerte');

CREATE FUNCTION param_num(p_cle TEXT) RETURNS NUMERIC
LANGUAGE sql STABLE AS $$ SELECT valeur_num FROM parametre WHERE cle = p_cle $$;

CREATE FUNCTION app_user_id() RETURNS UUID
LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('app.user_id', TRUE), '')::UUID $$;

CREATE FUNCTION app_gros_id() RETURNS UUID
LANGUAGE sql STABLE AS $$ SELECT NULLIF(current_setting('app.revendeur_gros_id', TRUE), '')::UUID $$;

CREATE TABLE revendeur_gros (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code              VARCHAR(30)  NOT NULL UNIQUE,
    raison_sociale    VARCHAR(200) NOT NULL,
    matricule_fiscal  VARCHAR(50)  UNIQUE,
    adresse           TEXT,
    telephone         VARCHAR(30),
    email             VARCHAR(150),
    actif             BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE utilisateur (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    identifiant       VARCHAR(100) NOT NULL UNIQUE,
    nom_complet       VARCHAR(200) NOT NULL,
    profil            VARCHAR(30)  NOT NULL
        CHECK (profil IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE',
                          'RESPONSABLE_REVENDEUR_GROS', 'AUDITEUR', 'TECHNICIEN')),
    revendeur_gros_id UUID REFERENCES revendeur_gros(id),
    actif             BOOLEAN NOT NULL DEFAULT TRUE,
    CHECK ((profil = 'RESPONSABLE_REVENDEUR_GROS') = (revendeur_gros_id IS NOT NULL))
);

CREATE TABLE revendeur_detaille (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code              VARCHAR(30)  NOT NULL UNIQUE,
    raison_sociale    VARCHAR(200) NOT NULL,
    matricule_fiscal  VARCHAR(50)  UNIQUE,
    responsable       VARCHAR(150),
    adresse           TEXT,
    telephone         VARCHAR(30),
    email             VARCHAR(150),
    actif             BOOLEAN NOT NULL DEFAULT TRUE
);

-- ---------------------------------------------------------------------
-- 2. Géographie : administratif + zones commerciales (temporelles)
-- ---------------------------------------------------------------------
CREATE TABLE gouvernorat (
    id    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code  VARCHAR(20)  NOT NULL UNIQUE,
    nom   VARCHAR(150) NOT NULL
);

CREATE TABLE delegation (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code            VARCHAR(20)  NOT NULL UNIQUE,
    nom             VARCHAR(150) NOT NULL,
    gouvernorat_id  UUID NOT NULL REFERENCES gouvernorat(id)
);

CREATE TABLE zone (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code         VARCHAR(30)  NOT NULL UNIQUE,
    nom          VARCHAR(150) NOT NULL,
    description  TEXT,
    actif        BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE ville (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code           VARCHAR(30)  NOT NULL UNIQUE,
    nom            VARCHAR(150) NOT NULL,
    delegation_id  UUID NOT NULL REFERENCES delegation(id)
);
CREATE INDEX idx_ville_delegation ON ville(delegation_id);

-- Zone commerciale d'une ville, par période : une ville = une seule zone à une date donnée.
CREATE TABLE affectation_ville_zone (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    ville_id      UUID NOT NULL REFERENCES ville(id),
    zone_id       UUID NOT NULL REFERENCES zone(id),
    periode       DATERANGE NOT NULL,
    autorise_par  UUID NOT NULL REFERENCES utilisateur(id),
    motif         TEXT NOT NULL,
    cree_le       TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    EXCLUDE USING gist (ville_id WITH =, periode WITH &&)
);
CREATE INDEX idx_avz_zone ON affectation_ville_zone(zone_id);

-- Revendeur gros d'une zone, par période : un seul gros par zone à une date donnée.
-- (Un gros peut avoir plusieurs zones. Pour l'interdire :
--  EXCLUDE USING gist (revendeur_gros_id WITH =, periode WITH &&).)
CREATE TABLE affectation_zone_gros (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    zone_id            UUID NOT NULL REFERENCES zone(id),
    revendeur_gros_id  UUID NOT NULL REFERENCES revendeur_gros(id),
    periode            DATERANGE NOT NULL,
    autorise_par       UUID NOT NULL REFERENCES utilisateur(id),
    motif              TEXT NOT NULL,
    cree_le            TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    EXCLUDE USING gist (zone_id WITH =, periode WITH &&)
);
CREATE INDEX idx_azg_gros ON affectation_zone_gros(revendeur_gros_id);

CREATE FUNCTION zone_de_ville(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
RETURNS UUID LANGUAGE sql STABLE AS $$
    SELECT zone_id FROM affectation_ville_zone
    WHERE ville_id = p_ville_id AND periode @> p_date
$$;

CREATE FUNCTION gros_courant(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
RETURNS UUID LANGUAGE sql STABLE AS $$
    SELECT azg.revendeur_gros_id
    FROM affectation_ville_zone avz
    JOIN affectation_zone_gros azg
      ON azg.zone_id = avz.zone_id AND azg.periode @> p_date
    WHERE avz.ville_id = p_ville_id AND avz.periode @> p_date
$$;

-- Toute ville doit avoir au moins une période de zone (contrôle différé à la validation).
CREATE FUNCTION ville_zone_requise() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM affectation_ville_zone WHERE ville_id = NEW.id) THEN
        RAISE EXCEPTION 'La ville % doit être rattachée à une zone commerciale', NEW.code
            USING ERRCODE = '23514';
    END IF;
    RETURN NULL;
END $$;

CREATE CONSTRAINT TRIGGER trg_ville_zone_requise
AFTER INSERT ON ville
DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION ville_zone_requise();

-- ---------------------------------------------------------------------
-- 3. Points de vente
-- ---------------------------------------------------------------------
CREATE TABLE point_vente (
    id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code                   VARCHAR(30)  NOT NULL UNIQUE,
    nom                    VARCHAR(200) NOT NULL,
    type_point_vente       VARCHAR(30)  NOT NULL
        CHECK (type_point_vente IN ('GRANDE_SURFACE', 'SUPERMARCHE', 'SUPERETTE',
                                    'EPICERIE', 'AUTRE')),
    adresse                TEXT,
    ville_id               UUID NOT NULL REFERENCES ville(id),
    revendeur_detaille_id  UUID NOT NULL REFERENCES revendeur_detaille(id),
    geom                   geography(Point, 4326),
    superficie             NUMERIC(12,2) CHECK (superficie IS NULL OR superficie >= 0),
    telephone              VARCHAR(30),
    email                  VARCHAR(150),
    contrat_numero         VARCHAR(60),
    contrat_date           DATE,
    actif                  BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at             TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version                INTEGER NOT NULL DEFAULT 1
);
CREATE INDEX idx_pv_ville      ON point_vente(ville_id);
CREATE INDEX idx_pv_detaillant ON point_vente(revendeur_detaille_id);
CREATE INDEX idx_pv_geom       ON point_vente USING gist (geom);

-- ---------------------------------------------------------------------
-- 4. Réfrigérateurs
-- ---------------------------------------------------------------------
CREATE TABLE modele_refrigerateur (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    marque              VARCHAR(100) NOT NULL,
    modele              VARCHAR(100) NOT NULL,
    volume_litres       INTEGER NOT NULL CHECK (volume_litres > 0),
    volume_min_litres   INTEGER,
    volume_max_litres   INTEGER,
    catalogue           BOOLEAN NOT NULL DEFAULT true,
    UNIQUE (marque, modele)
);

CREATE TABLE refrigerateur (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    numero_serie      VARCHAR(100) NOT NULL UNIQUE,
    modele_id         UUID NOT NULL REFERENCES modele_refrigerateur(id),
    volume_litres     INTEGER CHECK (volume_litres IS NULL OR volume_litres > 0),
    date_acquisition  DATE,
    etat              VARCHAR(30) NOT NULL DEFAULT 'FONCTIONNEL'
        CHECK (etat IN ('FONCTIONNEL', 'EN_PANNE', 'EN_MAINTENANCE', 'HORS_SERVICE')),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version           INTEGER NOT NULL DEFAULT 1
);

-- Sans affectation en cours, le réfrigérateur est « en stock / entrepôt ».
CREATE TABLE affectation_equipement (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    refrigerateur_id  UUID NOT NULL REFERENCES refrigerateur(id),
    point_vente_id    UUID NOT NULL REFERENCES point_vente(id),
    periode           DATERANGE NOT NULL,
    CHECK (NOT isempty(periode) AND NOT lower_inf(periode)),
    EXCLUDE USING gist (refrigerateur_id WITH =, periode WITH &&)
);
CREATE INDEX idx_ae_pv ON affectation_equipement(point_vente_id);

-- ---------------------------------------------------------------------
-- 5. Terrain : visites, réclamations, interventions
-- ---------------------------------------------------------------------
-- Append-only : l'appareil génère l'UUID, l'insertion est idempotente
-- (INSERT ... ON CONFLICT (id) DO NOTHING). date_visite = heure appareil,
-- recu_le = heure serveur.
CREATE TABLE visite_equipement (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    affectation_id   UUID NOT NULL REFERENCES affectation_equipement(id),
    geom             geography(Point, 4326) NOT NULL,
    precision_gps_m  NUMERIC(7,1) CHECK (precision_gps_m IS NULL OR precision_gps_m >= 0),
    date_visite      TIMESTAMPTZ NOT NULL,
    recu_le          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    utilisateur_id   UUID NOT NULL REFERENCES utilisateur(id),
    commentaire      TEXT
);
CREATE INDEX idx_visite_aff  ON visite_equipement(affectation_id, date_visite DESC);
CREATE INDEX idx_visite_geom ON visite_equipement USING gist (geom);

CREATE FUNCTION visite_dans_periode() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_periode DATERANGE;
BEGIN
    SELECT periode INTO v_periode FROM affectation_equipement WHERE id = NEW.affectation_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Affectation introuvable' USING ERRCODE = '23503';
    END IF;
    IF NOT (v_periode @> (NEW.date_visite AT TIME ZONE 'Africa/Tunis')::DATE) THEN
        RAISE EXCEPTION 'La date de visite % est hors de la période d''affectation %',
            NEW.date_visite, v_periode USING ERRCODE = '23514';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_visite_dans_periode
BEFORE INSERT OR UPDATE OF affectation_id, date_visite ON visite_equipement
FOR EACH ROW EXECUTE FUNCTION visite_dans_periode();

CREATE TABLE reclamation (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference        VARCHAR(40) NOT NULL UNIQUE,
    affectation_id   UUID NOT NULL REFERENCES affectation_equipement(id),
    declaree_par     UUID NOT NULL REFERENCES utilisateur(id),
    date_creation    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    description      TEXT NOT NULL,
    priorite         VARCHAR(10) NOT NULL DEFAULT 'NORMALE'
        CHECK (priorite IN ('BASSE', 'NORMALE', 'HAUTE', 'URGENTE')),
    statut           VARCHAR(20) NOT NULL DEFAULT 'OUVERTE'
        CHECK (statut IN ('OUVERTE', 'EN_COURS', 'RESOLUE', 'CLOTUREE')),
    date_resolution  TIMESTAMPTZ,
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version          INTEGER NOT NULL DEFAULT 1,
    UNIQUE (id, affectation_id)
);
CREATE INDEX idx_reclamation_aff ON reclamation(affectation_id);

CREATE TABLE intervention (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reclamation_id     UUID,                       -- NULL : intervention préventive
    affectation_id     UUID NOT NULL REFERENCES affectation_equipement(id),
    technicien_id      UUID NOT NULL REFERENCES utilisateur(id),
    type_intervention  VARCHAR(20) NOT NULL
        CHECK (type_intervention IN ('CORRECTIVE', 'PREVENTIVE', 'INSTALLATION', 'RETRAIT')),
    date_planifiee     DATE NOT NULL,
    date_realisation   TIMESTAMPTZ,
    statut             VARCHAR(20) NOT NULL DEFAULT 'PLANIFIEE'
        CHECK (statut IN ('PLANIFIEE', 'EN_COURS', 'REALISEE', 'ANNULEE')),
    rapport            TEXT,
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version            INTEGER NOT NULL DEFAULT 1,
    -- la réclamation et l'intervention concernent la même affectation
    FOREIGN KEY (reclamation_id, affectation_id) REFERENCES reclamation(id, affectation_id)
);
CREATE INDEX idx_intervention_aff ON intervention(affectation_id);
CREATE INDEX idx_intervention_rec ON intervention(reclamation_id);

-- ---------------------------------------------------------------------
-- 6. Audits : modèles, critères, planification, résultats, actions
-- ---------------------------------------------------------------------
CREATE TABLE modele_audit (
    id           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code         VARCHAR(30)  NOT NULL UNIQUE,
    nom          VARCHAR(150) NOT NULL,
    description  TEXT,
    actif        BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE critere_audit (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    modele_id     UUID NOT NULL REFERENCES modele_audit(id),
    code          VARCHAR(30)  NOT NULL,
    libelle       TEXT NOT NULL,
    ordre         SMALLINT NOT NULL DEFAULT 0,
    obligatoire   BOOLEAN NOT NULL DEFAULT TRUE,
    photo_requise BOOLEAN NOT NULL DEFAULT FALSE,
    UNIQUE (modele_id, code),
    UNIQUE (id, modele_id)
);

CREATE TABLE audit (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference         VARCHAR(40) NOT NULL UNIQUE,
    modele_id         UUID NOT NULL REFERENCES modele_audit(id),
    point_vente_id    UUID NOT NULL REFERENCES point_vente(id),
    auditeur_id       UUID NOT NULL REFERENCES utilisateur(id),
    date_planifiee    DATE NOT NULL,
    date_realisation  TIMESTAMPTZ,
    statut            VARCHAR(20) NOT NULL DEFAULT 'PLANIFIE'
        CHECK (statut IN ('PLANIFIE', 'EN_COURS', 'TERMINE', 'ANNULE')),
    commentaire       TEXT,
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version           INTEGER NOT NULL DEFAULT 1,
    CHECK (statut <> 'TERMINE' OR date_realisation IS NOT NULL),
    UNIQUE (id, modele_id)
);
CREATE INDEX idx_audit_pv ON audit(point_vente_id, date_planifiee DESC);

-- gravite renseignée si et seulement si le résultat est NON_CONFORME.
-- Le critère doit appartenir au modèle de l'audit (clés étrangères composées).
CREATE TABLE resultat_audit (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    audit_id    UUID NOT NULL,
    modele_id   UUID NOT NULL,                      -- renseigné par trigger
    critere_id  UUID NOT NULL,
    resultat    VARCHAR(20) NOT NULL
        CHECK (resultat IN ('CONFORME', 'NON_CONFORME', 'NON_APPLICABLE')),
    gravite     VARCHAR(10) CHECK (gravite IN ('MINEURE', 'MAJEURE', 'CRITIQUE')),
    commentaire TEXT,
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version     INTEGER NOT NULL DEFAULT 1,
    UNIQUE (audit_id, critere_id),
    CHECK ((resultat = 'NON_CONFORME') = (gravite IS NOT NULL)),
    FOREIGN KEY (audit_id, modele_id)    REFERENCES audit(id, modele_id),
    FOREIGN KEY (critere_id, modele_id)  REFERENCES critere_audit(id, modele_id)
);

CREATE TABLE action_corrective (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    resultat_id      UUID NOT NULL REFERENCES resultat_audit(id),
    description      TEXT NOT NULL,
    responsable_id   UUID REFERENCES utilisateur(id),
    echeance         DATE NOT NULL,
    statut           VARCHAR(20) NOT NULL DEFAULT 'A_FAIRE'
        CHECK (statut IN ('A_FAIRE', 'EN_COURS', 'FAIT', 'VERIFIEE', 'ABANDONNEE')),
    date_realisation TIMESTAMPTZ,
    verifiee_par     UUID REFERENCES utilisateur(id),
    commentaire      TEXT,
    updated_at       TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version          INTEGER NOT NULL DEFAULT 1,
    CHECK ((statut = 'VERIFIEE') = (verifiee_par IS NOT NULL)),
    CHECK (statut NOT IN ('FAIT', 'VERIFIEE') OR date_realisation IS NOT NULL)
);
CREATE INDEX idx_action_resultat ON action_corrective(resultat_id);

-- ---------------------------------------------------------------------
-- 7. Documents, pièces jointes (photos), contrats, signatures
-- ---------------------------------------------------------------------
CREATE TABLE document (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    nom_fichier       VARCHAR(255) NOT NULL,
    type_mime         VARCHAR(100) NOT NULL,
    taille_octets     BIGINT CHECK (taille_octets IS NULL OR taille_octets >= 0),
    chemin_stockage   TEXT NOT NULL,
    empreinte_sha256  CHAR(64),
    cree_le           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    cree_par          UUID REFERENCES utilisateur(id)
);

CREATE TABLE contrat (
    id                     UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference              VARCHAR(60) NOT NULL UNIQUE,
    type_contrat           VARCHAR(30) NOT NULL
        CHECK (type_contrat IN ('REVENDEUR_GROS', 'REVENDEUR_DETAILLE', 'EQUIPEMENT', 'AUTRE')),
    revendeur_gros_id      UUID REFERENCES revendeur_gros(id),
    revendeur_detaille_id  UUID REFERENCES revendeur_detaille(id),
    date_signature         DATE,
    date_fin               DATE,
    statut                 VARCHAR(20) NOT NULL DEFAULT 'BROUILLON'
        CHECK (statut IN ('BROUILLON', 'ACTIF', 'EXPIRE', 'RESILIE')),
    document_id            UUID REFERENCES document(id),
    updated_at             TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version                INTEGER NOT NULL DEFAULT 1,
    CHECK (num_nonnulls(revendeur_gros_id, revendeur_detaille_id) = 1),
    CHECK (statut = 'BROUILLON' OR date_signature IS NOT NULL),
    CHECK (date_fin IS NULL OR date_signature IS NULL OR date_fin >= date_signature)
);

CREATE TABLE contrat_signature (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    contrat_id      UUID NOT NULL REFERENCES contrat(id),
    partie          VARCHAR(10) NOT NULL CHECK (partie IN ('SOCIETE', 'REVENDEUR')),
    signataire_nom  VARCHAR(150) NOT NULL,
    fonction        VARCHAR(100),
    signe_le        TIMESTAMPTZ NOT NULL,
    mode_signature  VARCHAR(30) NOT NULL
        CHECK (mode_signature IN ('PAPIER_SCANNE', 'TABLETTE', 'ELECTRONIQUE')),
    document_id     UUID REFERENCES document(id),
    UNIQUE (contrat_id, partie)
);

-- Une pièce jointe (photo, scan...) est rattachée à EXACTEMENT un objet métier.
CREATE TABLE piece_jointe (
    id                    UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    document_id           UUID NOT NULL REFERENCES document(id),
    categorie             VARCHAR(30) NOT NULL
        CHECK (categorie IN ('FACADE', 'INTERIEUR', 'REFRIGERATEUR', 'AUDIT', 'REPARATION',
                             'PREUVE_CORRECTION', 'CONTRAT', 'AUTRE')),
    point_vente_id        UUID REFERENCES point_vente(id),
    refrigerateur_id      UUID REFERENCES refrigerateur(id),
    visite_id             UUID REFERENCES visite_equipement(id),
    audit_id              UUID REFERENCES audit(id),
    resultat_id           UUID REFERENCES resultat_audit(id),
    action_corrective_id  UUID REFERENCES action_corrective(id),
    reclamation_id        UUID REFERENCES reclamation(id),
    intervention_id       UUID REFERENCES intervention(id),
    contrat_id            UUID REFERENCES contrat(id),
    prise_le              TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    prise_par             UUID REFERENCES utilisateur(id),
    geom                  geography(Point, 4326),
    supprime_le           TIMESTAMPTZ,             -- suppression logique (synchro mobile)
    updated_at            TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version               INTEGER NOT NULL DEFAULT 1,
    CHECK (num_nonnulls(point_vente_id, refrigerateur_id, visite_id, audit_id, resultat_id,
                        action_corrective_id, reclamation_id, intervention_id, contrat_id) = 1)
);
CREATE INDEX idx_pj_pv        ON piece_jointe(point_vente_id)   WHERE point_vente_id IS NOT NULL;
CREATE INDEX idx_pj_frigo     ON piece_jointe(refrigerateur_id) WHERE refrigerateur_id IS NOT NULL;
CREATE INDEX idx_pj_resultat  ON piece_jointe(resultat_id)      WHERE resultat_id IS NOT NULL;
CREATE INDEX idx_pj_audit     ON piece_jointe(audit_id)         WHERE audit_id IS NOT NULL;

-- Verrou des résultats d'audit + renseignement du modèle
CREATE FUNCTION resultat_audit_garde() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_audit UUID; v_statut TEXT; v_modele UUID;
BEGIN
    v_audit := CASE WHEN TG_OP = 'DELETE' THEN OLD.audit_id ELSE NEW.audit_id END;
    SELECT statut, modele_id INTO v_statut, v_modele FROM audit WHERE id = v_audit;
    IF v_statut IN ('TERMINE', 'ANNULE') THEN
        RAISE EXCEPTION 'Audit clos : résultats non modifiables' USING ERRCODE = '23514';
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    NEW.modele_id := v_modele;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_resultat_audit_garde
BEFORE INSERT OR UPDATE OR DELETE ON resultat_audit
FOR EACH ROW EXECUTE FUNCTION resultat_audit_garde();

-- Clôture d'un audit : critères obligatoires renseignés, photos requises présentes.
CREATE FUNCTION audit_cloture_controle() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_manquants TEXT; v_sans_photo TEXT;
BEGIN
    IF OLD.statut IN ('TERMINE', 'ANNULE') AND NEW.statut <> OLD.statut THEN
        RAISE EXCEPTION 'Un audit clos ne peut pas être rouvert' USING ERRCODE = '23514';
    END IF;
    IF NEW.statut = 'TERMINE' AND OLD.statut <> 'TERMINE' THEN
        SELECT string_agg(c.code, ', ' ORDER BY c.ordre) INTO v_manquants
        FROM critere_audit c
        WHERE c.modele_id = NEW.modele_id AND c.obligatoire
          AND NOT EXISTS (SELECT 1 FROM resultat_audit r
                          WHERE r.audit_id = NEW.id AND r.critere_id = c.id);
        IF v_manquants IS NOT NULL THEN
            RAISE EXCEPTION 'Critères obligatoires sans résultat : %', v_manquants
                USING ERRCODE = '23514';
        END IF;

        SELECT string_agg(c.code, ', ' ORDER BY c.ordre) INTO v_sans_photo
        FROM resultat_audit r
        JOIN critere_audit c ON c.id = r.critere_id
        WHERE r.audit_id = NEW.id AND c.photo_requise AND r.resultat <> 'NON_APPLICABLE'
          AND NOT EXISTS (SELECT 1 FROM piece_jointe p
                          WHERE p.resultat_id = r.id AND p.supprime_le IS NULL);
        IF v_sans_photo IS NOT NULL THEN
            RAISE EXCEPTION 'Photo requise manquante pour : %', v_sans_photo
                USING ERRCODE = '23514';
        END IF;
        NEW.date_realisation := COALESCE(NEW.date_realisation, NOW());
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_audit_cloture_controle
BEFORE UPDATE OF statut ON audit
FOR EACH ROW EXECUTE FUNCTION audit_cloture_controle();

-- ---------------------------------------------------------------------
-- 8. Distribution : produits, commandes, livraisons, stock
-- ---------------------------------------------------------------------
CREATE TABLE produit (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code             VARCHAR(30)  NOT NULL UNIQUE,
    nom              VARCHAR(150) NOT NULL,
    conditionnement  VARCHAR(60),
    prix_unitaire    NUMERIC(12,3) NOT NULL CHECK (prix_unitaire >= 0),
    actif            BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE commande (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference       VARCHAR(40) NOT NULL UNIQUE,
    point_vente_id  UUID NOT NULL REFERENCES point_vente(id),
    date_commande   TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    statut          VARCHAR(20) NOT NULL DEFAULT 'EN_ATTENTE'
        CHECK (statut IN ('EN_ATTENTE', 'CONFIRMEE', 'LIVREE', 'ANNULEE')),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version         INTEGER NOT NULL DEFAULT 1,
    UNIQUE (id, point_vente_id)
);

CREATE TABLE ligne_commande (
    commande_id  UUID NOT NULL REFERENCES commande(id) ON DELETE CASCADE,
    produit_id   UUID NOT NULL REFERENCES produit(id),
    quantite     NUMERIC(12,2) NOT NULL CHECK (quantite > 0),
    PRIMARY KEY (commande_id, produit_id)
);

-- revendeur_gros_id et zone_id sont FIGÉS à l'insertion (calculés par trigger
-- à la date de livraison) : l'historique ne bouge plus ensuite.
CREATE TABLE livraison (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reference          VARCHAR(40) NOT NULL UNIQUE,
    commande_id        UUID,
    point_vente_id     UUID NOT NULL REFERENCES point_vente(id),
    revendeur_gros_id  UUID NOT NULL REFERENCES revendeur_gros(id),
    zone_id            UUID NOT NULL REFERENCES zone(id),
    date_livraison     DATE NOT NULL DEFAULT CURRENT_DATE,
    statut             VARCHAR(20) NOT NULL DEFAULT 'PLANIFIEE'
        CHECK (statut IN ('PLANIFIEE', 'EN_COURS', 'LIVREE', 'ECHEC')),
    anomalie           TEXT,
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    version            INTEGER NOT NULL DEFAULT 1,
    -- la commande liée concerne le même point de vente
    FOREIGN KEY (commande_id, point_vente_id) REFERENCES commande(id, point_vente_id)
);
CREATE INDEX idx_livraison_pv   ON livraison(point_vente_id, date_livraison DESC);
CREATE INDEX idx_livraison_gros ON livraison(revendeur_gros_id, date_livraison DESC);
CREATE INDEX idx_livraison_zone ON livraison(zone_id, date_livraison DESC);

CREATE TABLE ligne_livraison (
    livraison_id     UUID NOT NULL REFERENCES livraison(id) ON DELETE CASCADE,
    produit_id       UUID NOT NULL REFERENCES produit(id),
    quantite_livree  NUMERIC(12,2) NOT NULL CHECK (quantite_livree >= 0),
    PRIMARY KEY (livraison_id, produit_id)
);

CREATE TABLE stock_revendeur_gros (
    revendeur_gros_id  UUID NOT NULL REFERENCES revendeur_gros(id),
    produit_id         UUID NOT NULL REFERENCES produit(id),
    quantite           NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (quantite >= 0),
    date_maj           TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (revendeur_gros_id, produit_id)
);

CREATE FUNCTION livraison_fixer_gros() RETURNS TRIGGER
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_ville UUID; v_gros UUID; v_zone UUID;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF NEW.point_vente_id <> OLD.point_vente_id
           OR NEW.date_livraison <> OLD.date_livraison
           OR NEW.revendeur_gros_id <> OLD.revendeur_gros_id
           OR NEW.zone_id <> OLD.zone_id THEN
            RAISE EXCEPTION 'Point de vente, date, gros et zone d''une livraison sont immuables'
                USING ERRCODE = '23514';
        END IF;
        RETURN NEW;
    END IF;

    SELECT ville_id INTO v_ville FROM point_vente WHERE id = NEW.point_vente_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Point de vente introuvable' USING ERRCODE = '23503';
    END IF;
    v_gros := gros_courant(v_ville, NEW.date_livraison);
    v_zone := zone_de_ville(v_ville, NEW.date_livraison);
    IF v_gros IS NULL OR v_zone IS NULL THEN
        RAISE EXCEPTION 'Aucun revendeur gros responsable pour ce point de vente au %',
            NEW.date_livraison USING ERRCODE = '23514';
    END IF;
    NEW.revendeur_gros_id := v_gros;
    NEW.zone_id := v_zone;
    RETURN NEW;
END $$;

CREATE TRIGGER trg_livraison_fixer_gros
BEFORE INSERT OR UPDATE ON livraison
FOR EACH ROW EXECUTE FUNCTION livraison_fixer_gros();

-- ---------------------------------------------------------------------
-- 9. Transverse : notifications, synchronisation
-- ---------------------------------------------------------------------
-- Générées par le backend (jobs planifiés : audits à venir, actions en retard...).
CREATE TABLE notification (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    destinataire_id UUID NOT NULL REFERENCES utilisateur(id),
    type            VARCHAR(30) NOT NULL
        CHECK (type IN ('AUDIT_PLANIFIE', 'INTERVENTION_PLANIFIEE', 'ACTION_EN_RETARD',
                        'RECLAMATION_OUVERTE', 'LIVRAISON_ANOMALIE', 'ALERTE_FRIGO', 'AUTRE')),
    titre           VARCHAR(200) NOT NULL,
    corps           TEXT,
    objet_type      VARCHAR(30),
    objet_id        UUID,
    cree_le         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    lue_le          TIMESTAMPTZ
);
CREATE INDEX idx_notification_dest ON notification(destinataire_id, cree_le DESC) WHERE lue_le IS NULL;

-- Synchro mobile : updated_at (serveur) + version (concurrence optimiste :
-- UPDATE ... WHERE id = ? AND version = <version connue de l'appareil>).
-- Tirage incrémental : WHERE updated_at > <curseur> - recouvrement de 2 minutes,
-- les écritures étant idempotentes.
CREATE FUNCTION touch_row() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at := clock_timestamp();
    NEW.version := OLD.version + 1;
    RETURN NEW;
END $$;

DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['point_vente', 'refrigerateur', 'reclamation', 'intervention',
                             'audit', 'resultat_audit', 'action_corrective', 'piece_jointe',
                             'commande', 'livraison', 'contrat']
    LOOP
        EXECUTE format('CREATE TRIGGER trg_touch BEFORE UPDATE ON %I
                        FOR EACH ROW EXECUTE FUNCTION touch_row()', t);
    END LOOP;
END $$;

-- ---------------------------------------------------------------------
-- 10. Changements réservés à la société (identité lue dans app.user_id)
-- ---------------------------------------------------------------------
CREATE FUNCTION exiger_societe(p_motif TEXT) RETURNS UUID
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_id UUID := app_user_id(); v_profil TEXT;
BEGIN
    IF v_id IS NULL THEN
        RAISE EXCEPTION 'Utilisateur non identifié (app.user_id absent)' USING ERRCODE = '42501';
    END IF;
    SELECT profil INTO v_profil FROM utilisateur WHERE id = v_id AND actif;
    IF v_profil IS NULL OR v_profil NOT IN ('ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE') THEN
        RAISE EXCEPTION 'Seule la société peut modifier les rattachements commerciaux'
            USING ERRCODE = '42501';
    END IF;
    IF p_motif IS NULL OR btrim(p_motif) = '' THEN
        RAISE EXCEPTION 'Un motif est obligatoire' USING ERRCODE = '23514';
    END IF;
    RETURN v_id;
END $$;

-- Remplace le gros d'une zone à partir de p_date_effet (>= aujourd'hui).
-- Effet : tous les points de vente des villes de la zone changent de gros à cette date.
CREATE FUNCTION changer_gros_zone(
    p_zone_id UUID, p_nouveau_gros_id UUID, p_date_effet DATE, p_motif TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
    v_user UUID := exiger_societe(p_motif);
    v_courant affectation_zone_gros%ROWTYPE;
    v_id UUID;
BEGIN
    IF p_date_effet < CURRENT_DATE THEN
        RAISE EXCEPTION 'La date d''effet ne peut pas être dans le passé' USING ERRCODE = '23514';
    END IF;
    PERFORM 1 FROM zone WHERE id = p_zone_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Zone introuvable' USING ERRCODE = '23503';
    END IF;

    SELECT * INTO v_courant FROM affectation_zone_gros
    WHERE zone_id = p_zone_id AND upper_inf(periode);
    IF FOUND THEN
        IF v_courant.revendeur_gros_id = p_nouveau_gros_id THEN
            RAISE EXCEPTION 'Ce revendeur gros est déjà responsable de la zone' USING ERRCODE = '23514';
        END IF;
        IF p_date_effet <= lower(v_courant.periode) THEN
            RAISE EXCEPTION 'Date d''effet antérieure au début de l''affectation en cours (changement déjà planifié ?)'
                USING ERRCODE = '23514';
        END IF;
        UPDATE affectation_zone_gros
        SET periode = daterange(lower(periode), p_date_effet, '[)')
        WHERE id = v_courant.id;
    END IF;

    INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
    VALUES (p_zone_id, p_nouveau_gros_id, daterange(p_date_effet, NULL, '[)'), v_user, p_motif)
    RETURNING id INTO v_id;
    RETURN v_id;
END $$;

-- Déplace une ville vers une autre zone à partir de p_date_effet (>= aujourd'hui).
CREATE FUNCTION changer_zone_ville(
    p_ville_id UUID, p_nouvelle_zone_id UUID, p_date_effet DATE, p_motif TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
    v_user UUID := exiger_societe(p_motif);
    v_courant affectation_ville_zone%ROWTYPE;
    v_id UUID;
BEGIN
    IF p_date_effet < CURRENT_DATE THEN
        RAISE EXCEPTION 'La date d''effet ne peut pas être dans le passé' USING ERRCODE = '23514';
    END IF;
    PERFORM 1 FROM ville WHERE id = p_ville_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ville introuvable' USING ERRCODE = '23503';
    END IF;

    SELECT * INTO v_courant FROM affectation_ville_zone
    WHERE ville_id = p_ville_id AND upper_inf(periode);
    IF FOUND THEN
        IF v_courant.zone_id = p_nouvelle_zone_id THEN
            RAISE EXCEPTION 'La ville appartient déjà à cette zone' USING ERRCODE = '23514';
        END IF;
        IF p_date_effet <= lower(v_courant.periode) THEN
            RAISE EXCEPTION 'Date d''effet antérieure au début de l''affectation en cours (changement déjà planifié ?)'
                USING ERRCODE = '23514';
        END IF;
        UPDATE affectation_ville_zone
        SET periode = daterange(lower(periode), p_date_effet, '[)')
        WHERE id = v_courant.id;
    END IF;

    INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
    VALUES (p_ville_id, p_nouvelle_zone_id, daterange(p_date_effet, NULL, '[)'), v_user, p_motif)
    RETURNING id INTO v_id;
    RETURN v_id;
END $$;

-- Crée une ville et sa première zone de façon atomique.
CREATE FUNCTION creer_ville(
    p_code VARCHAR, p_nom VARCHAR, p_delegation_id UUID, p_zone_id UUID,
    p_date_debut DATE, p_motif TEXT)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_user UUID := exiger_societe(p_motif); v_id UUID;
BEGIN
    INSERT INTO ville (code, nom, delegation_id) VALUES (p_code, p_nom, p_delegation_id)
    RETURNING id INTO v_id;
    INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
    VALUES (v_id, p_zone_id, daterange(p_date_debut, NULL, '[)'), v_user, p_motif);
    RETURN v_id;
END $$;

REVOKE ALL ON FUNCTION exiger_societe(TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION changer_gros_zone(UUID, UUID, DATE, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION changer_zone_ville(UUID, UUID, DATE, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION creer_ville(VARCHAR, VARCHAR, UUID, UUID, DATE, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION changer_gros_zone(UUID, UUID, DATE, TEXT) TO app_societe;
GRANT EXECUTE ON FUNCTION changer_zone_ville(UUID, UUID, DATE, TEXT) TO app_societe;
GRANT EXECUTE ON FUNCTION creer_ville(VARCHAR, VARCHAR, UUID, UUID, DATE, TEXT) TO app_societe;

-- ---------------------------------------------------------------------
-- 11. Vues de pilotage (security_invoker : la RLS de l'appelant s'applique)
-- ---------------------------------------------------------------------
CREATE VIEW v_point_vente_gros WITH (security_invoker = true) AS
SELECT pv.id AS point_vente_id, pv.code AS point_vente_code, pv.revendeur_detaille_id,
       pv.ville_id, avz.zone_id, azg.revendeur_gros_id
FROM point_vente pv
LEFT JOIN affectation_ville_zone avz
       ON avz.ville_id = pv.ville_id AND avz.periode @> CURRENT_DATE
LEFT JOIN affectation_zone_gros azg
       ON azg.zone_id = avz.zone_id AND azg.periode @> CURRENT_DATE;

CREATE VIEW v_gros_detaillant WITH (security_invoker = true) AS
SELECT DISTINCT revendeur_gros_id, revendeur_detaille_id
FROM v_point_vente_gros
WHERE revendeur_gros_id IS NOT NULL;

CREATE VIEW v_derniere_position_frigo WITH (security_invoker = true) AS
SELECT DISTINCT ON (ae.refrigerateur_id)
       ae.refrigerateur_id, ae.point_vente_id, ve.date_visite, ve.precision_gps_m,
       ve.geom AS geom_visite, ST_Distance(ve.geom, pv.geom) AS ecart_metres
FROM affectation_equipement ae
JOIN point_vente pv ON pv.id = ae.point_vente_id
JOIN visite_equipement ve ON ve.affectation_id = ae.id
WHERE ae.periode @> CURRENT_DATE
ORDER BY ae.refrigerateur_id, ve.date_visite DESC;

-- Réfrigérateurs en alerte : état dégradé, sans visite récente, ou position suspecte.
CREATE VIEW v_frigo_alertes WITH (security_invoker = true) AS
SELECT * FROM (
    WITH dernier AS (
        SELECT DISTINCT ON (ae.id)
               ae.id AS affectation_id, ve.date_visite,
               ST_Distance(ve.geom, pv.geom) AS ecart_m
        FROM affectation_equipement ae
        JOIN point_vente pv ON pv.id = ae.point_vente_id
        LEFT JOIN visite_equipement ve ON ve.affectation_id = ae.id
        WHERE ae.periode @> CURRENT_DATE
        ORDER BY ae.id, ve.date_visite DESC NULLS LAST
    )
    SELECT ae.refrigerateur_id, ae.point_vente_id,
           d.date_visite AS derniere_visite, d.ecart_m,
           array_remove(ARRAY[
               CASE WHEN r.etat <> 'FONCTIONNEL' THEN 'ETAT_' || r.etat END,
               CASE WHEN d.date_visite IS NULL
                      OR d.date_visite < NOW() - make_interval(days => param_num('jours_max_sans_visite')::INT)
                    THEN 'SANS_VISITE_RECENTE' END,
               CASE WHEN d.ecart_m > param_num('seuil_ecart_gps_m') THEN 'ECART_GPS' END
           ], NULL) AS alertes
    FROM dernier d
    JOIN affectation_equipement ae ON ae.id = d.affectation_id
    JOIN refrigerateur r ON r.id = ae.refrigerateur_id
) x
WHERE cardinality(alertes) > 0;

-- Points de vente équipés sans livraison récente (insuffisamment approvisionnés).
CREATE VIEW v_pv_sans_livraison WITH (security_invoker = true) AS
SELECT pv.id AS point_vente_id, pv.code, max(l.date_livraison) AS derniere_livraison
FROM point_vente pv
JOIN affectation_equipement ae ON ae.point_vente_id = pv.id AND ae.periode @> CURRENT_DATE
LEFT JOIN livraison l ON l.point_vente_id = pv.id AND l.statut = 'LIVREE'
WHERE pv.actif
GROUP BY pv.id, pv.code
HAVING max(l.date_livraison) IS NULL
    OR max(l.date_livraison) < CURRENT_DATE - param_num('jours_max_sans_livraison')::INT;

-- Statistiques : zone et gros de l'époque (figés dans la livraison).
CREATE VIEW v_stats_livraisons_mensuelles WITH (security_invoker = true) AS
SELECT date_trunc('month', l.date_livraison)::DATE AS mois,
       l.zone_id, l.revendeur_gros_id, pv.revendeur_detaille_id, ll.produit_id,
       count(DISTINCT l.id) AS nb_livraisons,
       sum(ll.quantite_livree) AS quantite
FROM livraison l
JOIN ligne_livraison ll ON ll.livraison_id = l.id
JOIN point_vente pv ON pv.id = l.point_vente_id
WHERE l.statut = 'LIVREE'
GROUP BY 1, 2, 3, 4, 5;

CREATE VIEW v_audit_score WITH (security_invoker = true) AS
SELECT a.id AS audit_id, a.point_vente_id, a.statut,
       count(*) FILTER (WHERE r.resultat = 'CONFORME')     AS nb_conformes,
       count(*) FILTER (WHERE r.resultat = 'NON_CONFORME') AS nb_non_conformes,
       count(*) FILTER (WHERE r.gravite = 'CRITIQUE')      AS nb_critiques,
       round(100.0 * count(*) FILTER (WHERE r.resultat = 'CONFORME')
             / NULLIF(count(*) FILTER (WHERE r.resultat IN ('CONFORME', 'NON_CONFORME')), 0), 1)
             AS score_pct
FROM audit a
LEFT JOIN resultat_audit r ON r.audit_id = a.id
GROUP BY a.id, a.point_vente_id, a.statut;

CREATE VIEW v_actions_en_retard WITH (security_invoker = true) AS
SELECT ac.id AS action_id, ac.echeance, ac.statut, ac.responsable_id,
       ra.audit_id, a.point_vente_id, ra.gravite
FROM action_corrective ac
JOIN resultat_audit ra ON ra.id = ac.resultat_id
JOIN audit a ON a.id = ra.audit_id
WHERE ac.echeance < CURRENT_DATE AND ac.statut IN ('A_FAIRE', 'EN_COURS');

-- Noms visibles pour un gros : personnel de la société et de son propre réseau.
-- (vue exécutée avec les droits du propriétaire : volontairement sans security_invoker)
CREATE VIEW v_utilisateur_public AS
SELECT id, nom_complet, profil, revendeur_gros_id
FROM utilisateur
WHERE actif AND (revendeur_gros_id IS NULL OR revendeur_gros_id = app_gros_id());

-- ---------------------------------------------------------------------
-- 12. Droits (RBAC) : rôles, GRANT, RLS sur toutes les tables de données
-- ---------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO app_societe, app_gros;

-- Société : tout, sauf écriture directe sur les affectations temporelles.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO app_societe;
REVOKE INSERT, UPDATE, DELETE ON affectation_zone_gros, affectation_ville_zone FROM app_societe;

-- Revendeur gros : lecture des référentiels ...
GRANT SELECT ON gouvernorat, delegation, zone, ville, affectation_ville_zone, produit,
                modele_refrigerateur, parametre, modele_audit, critere_audit TO app_gros;
-- ... lecture de son périmètre (filtré par RLS) ...
GRANT SELECT ON revendeur_gros, affectation_zone_gros, utilisateur, point_vente,
                revendeur_detaille, refrigerateur, affectation_equipement, intervention,
                audit, resultat_audit, contrat, contrat_signature TO app_gros;
-- ... écriture limitée à son activité.
GRANT SELECT, INSERT, UPDATE, DELETE ON livraison, ligne_livraison, commande, ligne_commande,
                                       stock_revendeur_gros TO app_gros;
GRANT SELECT, INSERT ON visite_equipement TO app_gros;
GRANT SELECT, INSERT ON reclamation TO app_gros;
GRANT UPDATE (statut, priorite, date_resolution) ON reclamation TO app_gros;
GRANT SELECT, INSERT, UPDATE ON piece_jointe TO app_gros;
GRANT SELECT, INSERT ON document TO app_gros;
GRANT SELECT ON action_corrective TO app_gros;
GRANT UPDATE (statut, date_realisation, commentaire) ON action_corrective TO app_gros;
GRANT SELECT ON notification TO app_gros;
GRANT UPDATE (lue_le) ON notification TO app_gros;
GRANT SELECT ON v_point_vente_gros, v_gros_detaillant, v_derniere_position_frigo,
                v_frigo_alertes, v_pv_sans_livraison, v_stats_livraisons_mensuelles,
                v_audit_score, v_actions_en_retard, v_utilisateur_public TO app_gros;

-- RLS : activée partout où des données métier sont exposées.
-- Société : accès complet. Gros : uniquement son périmètre. Sans rôle, rien.
DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'revendeur_gros', 'affectation_zone_gros', 'utilisateur', 'point_vente',
        'revendeur_detaille', 'refrigerateur', 'affectation_equipement', 'visite_equipement',
        'reclamation', 'intervention', 'audit', 'resultat_audit', 'action_corrective',
        'piece_jointe', 'document', 'contrat', 'contrat_signature', 'commande',
        'ligne_commande', 'livraison', 'ligne_livraison', 'stock_revendeur_gros',
        'notification']
    LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('CREATE POLICY soc_all ON %I FOR ALL TO app_societe USING (true) WITH CHECK (true)', t);
    END LOOP;
END $$;

-- Politiques du revendeur gros. Chaque table s'appuie sur la table parente déjà filtrée.
CREATE POLICY gros_sel ON revendeur_gros FOR SELECT TO app_gros
    USING (id = app_gros_id());
CREATE POLICY gros_sel ON affectation_zone_gros FOR SELECT TO app_gros
    USING (revendeur_gros_id = app_gros_id());
CREATE POLICY gros_sel ON utilisateur FOR SELECT TO app_gros
    USING (revendeur_gros_id = app_gros_id() OR id = app_user_id());
CREATE POLICY gros_sel ON point_vente FOR SELECT TO app_gros
    USING (gros_courant(ville_id) = app_gros_id());
CREATE POLICY gros_sel ON revendeur_detaille FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM point_vente pv WHERE pv.revendeur_detaille_id = revendeur_detaille.id));
CREATE POLICY gros_sel ON affectation_equipement FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM point_vente pv WHERE pv.id = affectation_equipement.point_vente_id));
CREATE POLICY gros_sel ON refrigerateur FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.refrigerateur_id = refrigerateur.id));
CREATE POLICY gros_all ON visite_equipement FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.id = visite_equipement.affectation_id))
    WITH CHECK (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.id = visite_equipement.affectation_id));
CREATE POLICY gros_all ON reclamation FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.id = reclamation.affectation_id))
    WITH CHECK (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.id = reclamation.affectation_id));
CREATE POLICY gros_sel ON intervention FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM affectation_equipement ae WHERE ae.id = intervention.affectation_id));
CREATE POLICY gros_sel ON audit FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM point_vente pv WHERE pv.id = audit.point_vente_id));
CREATE POLICY gros_sel ON resultat_audit FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM audit a WHERE a.id = resultat_audit.audit_id));
CREATE POLICY gros_all ON action_corrective FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM resultat_audit ra WHERE ra.id = action_corrective.resultat_id))
    WITH CHECK (EXISTS (SELECT 1 FROM resultat_audit ra WHERE ra.id = action_corrective.resultat_id));
CREATE POLICY gros_sel ON contrat FOR SELECT TO app_gros
    USING (revendeur_gros_id = app_gros_id()
           OR EXISTS (SELECT 1 FROM revendeur_detaille rd WHERE rd.id = contrat.revendeur_detaille_id));
CREATE POLICY gros_sel ON contrat_signature FOR SELECT TO app_gros
    USING (EXISTS (SELECT 1 FROM contrat c WHERE c.id = contrat_signature.contrat_id));
CREATE POLICY gros_all ON commande FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM point_vente pv WHERE pv.id = commande.point_vente_id))
    WITH CHECK (EXISTS (SELECT 1 FROM point_vente pv WHERE pv.id = commande.point_vente_id));
CREATE POLICY gros_all ON ligne_commande FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM commande c WHERE c.id = ligne_commande.commande_id))
    WITH CHECK (EXISTS (SELECT 1 FROM commande c WHERE c.id = ligne_commande.commande_id));
CREATE POLICY gros_all ON livraison FOR ALL TO app_gros
    USING (revendeur_gros_id = app_gros_id())
    WITH CHECK (revendeur_gros_id = app_gros_id());
CREATE POLICY gros_all ON ligne_livraison FOR ALL TO app_gros
    USING (EXISTS (SELECT 1 FROM livraison l WHERE l.id = ligne_livraison.livraison_id))
    WITH CHECK (EXISTS (SELECT 1 FROM livraison l WHERE l.id = ligne_livraison.livraison_id));
CREATE POLICY gros_all ON stock_revendeur_gros FOR ALL TO app_gros
    USING (revendeur_gros_id = app_gros_id())
    WITH CHECK (revendeur_gros_id = app_gros_id());
CREATE POLICY gros_all ON notification FOR ALL TO app_gros
    USING (destinataire_id = app_user_id())
    WITH CHECK (destinataire_id = app_user_id());

-- Pièces jointes : visibles / ajoutables si l'objet rattaché est visible.
DO $$
DECLARE v_expr TEXT := $e$
       EXISTS (SELECT 1 FROM point_vente x          WHERE x.id = piece_jointe.point_vente_id)
    OR EXISTS (SELECT 1 FROM refrigerateur x        WHERE x.id = piece_jointe.refrigerateur_id)
    OR EXISTS (SELECT 1 FROM visite_equipement x    WHERE x.id = piece_jointe.visite_id)
    OR EXISTS (SELECT 1 FROM audit x                WHERE x.id = piece_jointe.audit_id)
    OR EXISTS (SELECT 1 FROM resultat_audit x       WHERE x.id = piece_jointe.resultat_id)
    OR EXISTS (SELECT 1 FROM action_corrective x    WHERE x.id = piece_jointe.action_corrective_id)
    OR EXISTS (SELECT 1 FROM reclamation x          WHERE x.id = piece_jointe.reclamation_id)
    OR EXISTS (SELECT 1 FROM intervention x         WHERE x.id = piece_jointe.intervention_id)
    OR EXISTS (SELECT 1 FROM contrat x              WHERE x.id = piece_jointe.contrat_id)
$e$;
BEGIN
    EXECUTE format('CREATE POLICY gros_all ON piece_jointe FOR ALL TO app_gros USING (%s) WITH CHECK (%s)',
                   v_expr, v_expr);
END $$;

-- Documents : ceux que j'ai créés, ceux rattachés à une pièce ou un contrat visibles.
CREATE POLICY gros_all ON document FOR ALL TO app_gros
    USING (cree_par = app_user_id()
           OR EXISTS (SELECT 1 FROM piece_jointe p WHERE p.document_id = document.id)
           OR EXISTS (SELECT 1 FROM contrat c WHERE c.document_id = document.id)
           OR EXISTS (SELECT 1 FROM contrat_signature s WHERE s.document_id = document.id))
    WITH CHECK (cree_par = app_user_id());

COMMIT;
