-- =====================================================================
-- Rôle détaillant (client) — additif, sans réécrire le schéma v2.1
-- Profil RESPONSABLE_REVENDEUR_DETAILLE + lien revendeur_detaille_id
-- =====================================================================

ALTER TABLE utilisateur DROP CONSTRAINT IF EXISTS utilisateur_profil_check;
ALTER TABLE utilisateur ADD CONSTRAINT utilisateur_profil_check
  CHECK (profil IN (
    'ADMIN_SOCIETE', 'RESPONSABLE_SOCIETE',
    'RESPONSABLE_REVENDEUR_GROS', 'RESPONSABLE_REVENDEUR_DETAILLE',
    'AUDITEUR', 'TECHNICIEN'
  ));

ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS revendeur_detaille_id UUID REFERENCES revendeur_detaille(id);

ALTER TABLE utilisateur DROP CONSTRAINT IF EXISTS utilisateur_gros_check;
ALTER TABLE utilisateur DROP CONSTRAINT IF EXISTS utilisateur_check;
-- Gros ↔ revendeur_gros_id ; détaillant ↔ revendeur_detaille_id
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'utilisateur_scope_check'
  ) THEN
    ALTER TABLE utilisateur ADD CONSTRAINT utilisateur_scope_check CHECK (
      (profil = 'RESPONSABLE_REVENDEUR_GROS') = (revendeur_gros_id IS NOT NULL)
      AND (profil = 'RESPONSABLE_REVENDEUR_DETAILLE') = (revendeur_detaille_id IS NOT NULL)
    );
  END IF;
END $$;

COMMENT ON COLUMN utilisateur.revendeur_detaille_id IS
  'Périmètre client pour RESPONSABLE_REVENDEUR_DETAILLE';
