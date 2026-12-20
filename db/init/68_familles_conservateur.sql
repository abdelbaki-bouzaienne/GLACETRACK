-- Familles de conservateurs + capacité réelle sur chaque appareil.
-- Les 3 modèles de démonstration restent pour les frigos déjà créés.

ALTER TABLE modele_refrigerateur
  ADD COLUMN IF NOT EXISTS volume_min_litres INTEGER,
  ADD COLUMN IF NOT EXISTS volume_max_litres INTEGER,
  ADD COLUMN IF NOT EXISTS catalogue BOOLEAN NOT NULL DEFAULT true;

UPDATE modele_refrigerateur
SET volume_min_litres = COALESCE(volume_min_litres, volume_litres),
    volume_max_litres = COALESCE(volume_max_litres, volume_litres)
WHERE volume_min_litres IS NULL OR volume_max_litres IS NULL;

UPDATE modele_refrigerateur
SET catalogue = false
WHERE id IN (
  '88888888-8888-8888-8888-888888888001',
  '88888888-8888-8888-8888-888888888002',
  '88888888-8888-8888-8888-888888888003'
);

ALTER TABLE refrigerateur
  ADD COLUMN IF NOT EXISTS volume_litres INTEGER;

UPDATE refrigerateur r
SET volume_litres = m.volume_litres
FROM modele_refrigerateur m
WHERE r.modele_id = m.id
  AND r.volume_litres IS NULL;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM refrigerateur WHERE volume_litres IS NULL
  ) THEN
    RAISE EXCEPTION 'refrigerateur.volume_litres incomplet';
  END IF;
END $$;

ALTER TABLE refrigerateur
  ALTER COLUMN volume_litres SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'refrigerateur_volume_litres_check'
  ) THEN
    ALTER TABLE refrigerateur
      ADD CONSTRAINT refrigerateur_volume_litres_check CHECK (volume_litres > 0);
  END IF;
END $$;

INSERT INTO modele_refrigerateur (
  id, marque, modele, volume_litres, volume_min_litres, volume_max_litres, catalogue
) VALUES
  ('a1000000-0000-4000-8000-000000000001', 'Horizontal vitré', '', 100, 100, 1000, true),
  ('a1000000-0000-4000-8000-000000000002', 'Horizontal plein', '', 100, 100, 1000, true),
  ('a1000000-0000-4000-8000-000000000003', 'Vertical à porte vitré', '', 300, 300, 2500, true),
  ('a1000000-0000-4000-8000-000000000004', 'Îlot vitré', '', 300, 300, 3000, true),
  ('a1000000-0000-4000-8000-000000000005', 'Vitrine à glaces artisanales', '', 100, 100, 1000, true)
ON CONFLICT (id) DO UPDATE SET
  marque = EXCLUDED.marque,
  modele = EXCLUDED.modele,
  volume_litres = EXCLUDED.volume_litres,
  volume_min_litres = EXCLUDED.volume_min_litres,
  volume_max_litres = EXCLUDED.volume_max_litres,
  catalogue = EXCLUDED.catalogue;
