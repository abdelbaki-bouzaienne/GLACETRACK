-- Email contact sur les comptes utilisateurs (digests / notifications).
ALTER TABLE utilisateur
  ADD COLUMN IF NOT EXISTS email VARCHAR(150);

COMMENT ON COLUMN utilisateur.email IS
  'Adresse e-mail de contact (digests périodiques, alertes). Nullable.';

-- Seed démo (idempotent)
UPDATE utilisateur SET email = v.email
FROM (VALUES
  ('22222222-2222-2222-2222-222222222001'::uuid, 'admin@glacetrack.tn'),
  ('22222222-2222-2222-2222-222222222002'::uuid, 'responsable@glacetrack.tn'),
  ('22222222-2222-2222-2222-222222222003'::uuid, 'karim.bensalah@dgtun.tn'),
  ('22222222-2222-2222-2222-222222222004'::uuid, 'sami.trabelsi@capbonfroid.tn'),
  ('22222222-2222-2222-2222-222222222005'::uuid, 'nadia.jebali@glacetrack.tn'),
  ('22222222-2222-2222-2222-222222222006'::uuid, 'mohamed.khelifi@glacetrack.tn'),
  ('22222222-2222-2222-2222-222222222007'::uuid, 'ali.mejri@epiceries-centre.tn')
) AS v(id, email)
WHERE utilisateur.id = v.id
  AND (utilisateur.email IS NULL OR utilisateur.email = '');
