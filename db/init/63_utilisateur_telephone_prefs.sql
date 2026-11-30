-- Téléphone utilisateur + préférences digests e-mail (v1.2 sans Redis).
ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS telephone VARCHAR(30);

ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS email_digests_actifs BOOLEAN NOT NULL DEFAULT TRUE;

ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS email_format VARCHAR(10) NOT NULL DEFAULT 'html'
    CHECK (email_format IN ('html', 'text'));

-- Préférences par digest : clé = id digest, valeur bool.
-- Clé absente = activé (opt-out). Ex. {"interventions_tech": false}
ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS email_prefs JSONB NOT NULL DEFAULT '{}'::jsonb;

COMMENT ON COLUMN utilisateur.telephone IS 'Téléphone de contact (tech, auditeur, etc.)';
COMMENT ON COLUMN utilisateur.email_digests_actifs IS
  'Master switch digests e-mail (false = aucun digest)';
COMMENT ON COLUMN utilisateur.email_format IS 'html | text — corps des digests';
COMMENT ON COLUMN utilisateur.email_prefs IS
  'JSON opt-out par digest (clé absente = activé)';

-- Seed téléphones démo
UPDATE utilisateur SET telephone = v.tel
FROM (VALUES
  ('22222222-2222-2222-2222-222222222001'::uuid, '+21671000001'),
  ('22222222-2222-2222-2222-222222222002'::uuid, '+21671000002'),
  ('22222222-2222-2222-2222-222222222003'::uuid, '+21671123456'),
  ('22222222-2222-2222-2222-222222222004'::uuid, '+21672234567'),
  ('22222222-2222-2222-2222-222222222005'::uuid, '+21671000005'),
  ('22222222-2222-2222-2222-222222222006'::uuid, '+21698000111'),
  ('22222222-2222-2222-2222-222222222007'::uuid, '+21671000007')
) AS v(id, tel)
WHERE utilisateur.id = v.id
  AND (utilisateur.telephone IS NULL OR utilisateur.telephone = '');
