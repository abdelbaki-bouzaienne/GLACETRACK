-- =====================================================================
-- Photos typées + champs portail détaillant / technicien (additif Walid)
-- =====================================================================
BEGIN;

-- Catégories photo élargies
ALTER TABLE piece_jointe DROP CONSTRAINT IF EXISTS piece_jointe_categorie_check;
ALTER TABLE piece_jointe ADD CONSTRAINT piece_jointe_categorie_check
  CHECK (categorie IN (
    'FACADE', 'INTERIEUR', 'EMPLACEMENT', 'REFRIGERATEUR', 'PLAQUE',
    'AUDIT', 'REPARATION', 'AVANT', 'APRES', 'PREUVE_CORRECTION',
    'CONTRAT', 'AUTRE'
  ));

-- Intervention terrain enrichie
ALTER TABLE intervention ADD COLUMN IF NOT EXISTS diagnostic TEXT;
ALTER TABLE intervention ADD COLUMN IF NOT EXISTS pieces_utilisees TEXT;
ALTER TABLE intervention ADD COLUMN IF NOT EXISTS signe_par_nom VARCHAR(150);
ALTER TABLE intervention ADD COLUMN IF NOT EXISTS signe_le TIMESTAMPTZ;

-- Confirmation réparation par le détaillant
ALTER TABLE reclamation ADD COLUMN IF NOT EXISTS confirmation_ok BOOLEAN;
ALTER TABLE reclamation ADD COLUMN IF NOT EXISTS confirmation_le TIMESTAMPTZ;
ALTER TABLE reclamation ADD COLUMN IF NOT EXISTS confirmation_par UUID REFERENCES utilisateur(id);

COMMIT;
