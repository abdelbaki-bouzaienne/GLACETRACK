-- Contrat champs contrat sur la fiche point de vente (scan + numéro/date).
-- La table contrat reste en place ; navigation Contrats masquée côté apps.

ALTER TABLE point_vente
  ADD COLUMN IF NOT EXISTS contrat_numero VARCHAR(60),
  ADD COLUMN IF NOT EXISTS contrat_date DATE;
