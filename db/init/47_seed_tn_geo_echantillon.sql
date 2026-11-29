-- =====================================================================
-- Échantillon INS 2012 (Tunis + Nabeul) pour brancher délégations / imadas
-- Source : Code géographique de la Tunisie, INS, 31/12/2012.
-- Le référentiel national complet s'importe ensuite via CSV (voir commentaires
-- dans referentiel_geographique_tunisie_postgresql.sql).
-- =====================================================================
BEGIN;

INSERT INTO tn_geo.delegation (code, name_fr, name_ar, governorate_code, observed_as_of)
VALUES
  ('1153', 'Bab El Bhar', 'باب البحر', '11', DATE '2012-12-31'),
  ('1171', 'La Marsa',    'المرسى',   '11', DATE '2012-12-31'),
  ('1551', 'Nabeul',      'نابل',     '15', DATE '2012-12-31'),
  ('1566', 'Hammamet',    'الحمامات', '15', DATE '2012-12-31')
ON CONFLICT (code) DO UPDATE SET
  name_fr = EXCLUDED.name_fr,
  name_ar = EXCLUDED.name_ar,
  governorate_code = EXCLUDED.governorate_code,
  is_active = TRUE;

INSERT INTO tn_geo.imada (code, name_fr, name_ar, delegation_code, observed_as_of)
VALUES
  ('115351', 'Bab El Bhar',       'باب البحر',     '1153', DATE '2012-12-31'),
  ('117151', 'La Marsa Plage',    'المرسى الشاطئ', '1171', DATE '2012-12-31'),
  ('155151', 'El Asouak',         'الأسواق',       '1551', DATE '2012-12-31'),
  ('156651', 'Sidi Djedidi',      'سيدي جديدي',   '1566', DATE '2012-12-31')
ON CONFLICT (code) DO UPDATE SET
  name_fr = EXCLUDED.name_fr,
  name_ar = EXCLUDED.name_ar,
  delegation_code = EXCLUDED.delegation_code,
  is_active = TRUE;

-- Délégations → public.delegation (les imadas → villes via le seed démo + zones)
SELECT * FROM sync_tn_geo_delegations();

COMMIT;
