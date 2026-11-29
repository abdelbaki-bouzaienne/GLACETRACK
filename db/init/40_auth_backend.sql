-- =====================================================================
-- Complément backend (additif, ne modifie pas le schéma v2.1 fourni) :
-- stockage des condensats de mots de passe pour l'authentification JWT.
-- Seul le rôle app_societe (pool de connexions « société » du backend,
-- utilisé par l'endpoint de connexion) peut lire/écrire cette table.
-- =====================================================================
BEGIN;

CREATE TABLE utilisateur_auth (
    utilisateur_id    UUID PRIMARY KEY REFERENCES utilisateur(id) ON DELETE CASCADE,
    mot_de_passe_hash TEXT NOT NULL,          -- format : pbkdf2_sha256$<itérations>$<sel hex>$<hash hex>
    maj_le            TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON utilisateur_auth TO app_societe;

ALTER TABLE utilisateur_auth ENABLE ROW LEVEL SECURITY;
CREATE POLICY soc_all ON utilisateur_auth FOR ALL TO app_societe USING (true) WITH CHECK (true);

COMMIT;
