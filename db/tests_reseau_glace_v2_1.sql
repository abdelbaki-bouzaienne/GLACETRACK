-- Tests de la v2.1 (tout est annulé à la fin : ROLLBACK).
-- Prérequis : schéma v2 + migration_v2_vers_v2_1.sql appliqués.
-- Usage : psql -v ON_ERROR_STOP=1 -d <base> -f tests_reseau_glace_v2_1.sql
\set QUIET on
\pset tuples_only on
BEGIN;

CREATE TABLE test_ids (nom TEXT PRIMARY KEY, id UUID NOT NULL);
GRANT SELECT ON test_ids TO PUBLIC;
CREATE FUNCTION idt(p TEXT) RETURNS UUID LANGUAGE sql STABLE AS $$ SELECT id FROM test_ids WHERE nom = p $$;

CREATE FUNCTION test_erreur(p_nom TEXT, p_sql TEXT, p_etat TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
    BEGIN
        EXECUTE p_sql;
    EXCEPTION WHEN OTHERS THEN
        IF SQLSTATE = p_etat THEN
            RAISE NOTICE 'OK   %', p_nom;
            RETURN;
        END IF;
        RAISE EXCEPTION 'KO   % : code % (attendu %) : %', p_nom, SQLSTATE, p_etat, SQLERRM;
    END;
    RAISE EXCEPTION 'KO   % : aucune erreur levée', p_nom;
END $$;

CREATE FUNCTION test_egal(p_nom TEXT, p_sql TEXT, p_attendu TEXT) RETURNS VOID
LANGUAGE plpgsql AS $$
DECLARE v TEXT;
BEGIN
    EXECUTE p_sql INTO v;
    IF v IS DISTINCT FROM p_attendu THEN
        RAISE EXCEPTION 'KO   % : obtenu [%], attendu [%]', p_nom, v, p_attendu;
    END IF;
    RAISE NOTICE 'OK   %', p_nom;
END $$;

-- ---------------------------------------------------------------------
-- Jeu de données minimal
-- ---------------------------------------------------------------------
INSERT INTO revendeur_gros (code, raison_sociale) VALUES ('RG-001', 'Gros 1'), ('RG-002', 'Gros 2');
INSERT INTO utilisateur (identifiant, nom_complet, profil) VALUES
    ('admin', 'Admin', 'ADMIN_SOCIETE'), ('tech', 'Technicien', 'TECHNICIEN');
INSERT INTO utilisateur (identifiant, nom_complet, profil, revendeur_gros_id)
    SELECT 'resp_' || lower(replace(code, '-', '')), 'Resp ' || code, 'RESPONSABLE_REVENDEUR_GROS', id
    FROM revendeur_gros;
INSERT INTO gouvernorat (code, nom) VALUES ('G-08', 'G8');
INSERT INTO delegation (code, nom, gouvernorat_id) SELECT 'D-01', 'D1', id FROM gouvernorat;
INSERT INTO zone (code, nom) VALUES ('Z-1', 'Zone 1');
INSERT INTO ville (code, nom, delegation_id) SELECT 'V-1', 'Ville 1', id FROM delegation;
INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
    SELECT v.id, z.id, daterange(CURRENT_DATE - 100, NULL, '[)'), u.id, 'Initial'
    FROM ville v, zone z, utilisateur u WHERE u.identifiant = 'admin';
INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
    SELECT z.id, g.id, daterange(CURRENT_DATE - 100, NULL, '[)'), u.id, 'Initial'
    FROM zone z, revendeur_gros g, utilisateur u WHERE g.code = 'RG-001' AND u.identifiant = 'admin';
INSERT INTO revendeur_detaille (code, raison_sociale) VALUES ('RD-1', 'Détaillant 1');
INSERT INTO point_vente (code, nom, type_point_vente, ville_id, revendeur_detaille_id)
    SELECT 'PV-1', 'PV 1', 'SUPERETTE', v.id, r.id FROM ville v, revendeur_detaille r;
INSERT INTO modele_refrigerateur (marque, modele, volume_litres) VALUES ('M', 'M1', 300);
INSERT INTO refrigerateur (numero_serie, modele_id) SELECT 'SN-1', id FROM modele_refrigerateur;
INSERT INTO affectation_equipement (refrigerateur_id, point_vente_id, periode)
    SELECT r.id, p.id, daterange(CURRENT_DATE - 30, NULL, '[)') FROM refrigerateur r, point_vente p;

INSERT INTO test_ids
    SELECT code, id FROM revendeur_gros UNION ALL SELECT identifiant, id FROM utilisateur
    UNION ALL SELECT 'AE-1', id FROM affectation_equipement;

-- ---------------------------------------------------------------------
-- H. Index et versionnage pour la synchronisation
-- ---------------------------------------------------------------------
SELECT test_egal('H1 index de tirage (updated_at, id) sur 12 tables',
  $q$SELECT count(*)::text FROM pg_indexes WHERE schemaname = 'public' AND indexname LIKE 'idx\_sync\_%'$q$, '12');
SELECT test_egal('H2 affectation_equipement : version initiale 1',
  $q$SELECT version::text FROM affectation_equipement$q$, '1');
UPDATE affectation_equipement SET periode = daterange(lower(periode), CURRENT_DATE + 10, '[)');
SELECT test_egal('H3 clôturer une période incrémente la version (visible au tirage)',
  $q$SELECT version::text FROM affectation_equipement$q$, '2');
INSERT INTO reclamation (reference, affectation_id, declaree_par, description, client_cree_le)
    VALUES ('R-A042-20261129-0001', idt('AE-1'), idt('tech'), 'Saisie hors-ligne', '2026-11-28 10:00:00+01');
SELECT test_egal('H4 heure de saisie appareil conservée (client_cree_le)',
  $q$SELECT count(*)::text FROM reclamation WHERE client_cree_le IS NOT NULL$q$, '1');

-- ---------------------------------------------------------------------
-- I. Appareils
-- ---------------------------------------------------------------------
SELECT test_erreur('I1 code appareil invalide refusé',
  $q$INSERT INTO appareil (code, utilisateur_id, plateforme) VALUES ('a b', idt('tech'), 'IOS')$q$, '23514');
INSERT INTO appareil (code, utilisateur_id, plateforme) VALUES
    ('A001', idt('resp_rg001'), 'ANDROID'), ('A002', idt('resp_rg002'), 'IOS');
INSERT INTO test_ids SELECT 'D-' || code, id FROM appareil;
SELECT test_erreur('I2 code appareil unique',
  $q$INSERT INTO appareil (code, utilisateur_id, plateforme) VALUES ('A001', idt('tech'), 'IOS')$q$, '23505');

SET LOCAL ROLE app_gros;
SELECT set_config('app.revendeur_gros_id', idt('RG-001')::text, true);
SELECT set_config('app.user_id', idt('resp_rg001')::text, true);
SELECT test_egal('I3 un revendeur gros ne voit que ses appareils',
  $q$SELECT count(*)::text FROM appareil$q$, '1');
INSERT INTO appareil (code, utilisateur_id, plateforme) VALUES ('A003', idt('resp_rg001'), 'ANDROID');
SELECT test_egal('I4 enregistrement d''un second appareil par l''utilisateur',
  $q$SELECT count(*)::text FROM appareil$q$, '2');
SELECT test_erreur('I5 enregistrer un appareil au nom d''un autre utilisateur refusé',
  $q$INSERT INTO appareil (code, utilisateur_id, plateforme) VALUES ('A004', idt('resp_rg002'), 'IOS')$q$, '42501');
SELECT test_erreur('I6 révocation par un revendeur gros refusée',
  $q$UPDATE appareil SET statut = 'REVOQUE'$q$, '42501');
UPDATE appareil SET dernier_sync = NOW(), ecart_horloge_s = 3, version_appli = '1.4.0';
SELECT test_egal('I7 l''appareil publie son dernier synchronisme et son écart d''horloge',
  $q$SELECT count(*)::text FROM appareil WHERE dernier_sync IS NOT NULL AND ecart_horloge_s = 3$q$, '2');

-- ---------------------------------------------------------------------
-- J. Mutations reçues (idempotence)
-- ---------------------------------------------------------------------
INSERT INTO mutation_recue (appareil_id, cle, type) VALUES (idt('D-A001'), '11111111-1111-1111-1111-111111111111', 'notification.lue');
SELECT test_erreur('J1 même clé d''idempotence rejouée : détectée',
  $q$INSERT INTO mutation_recue (appareil_id, cle, type)
     VALUES (idt('D-A001'), '11111111-1111-1111-1111-111111111111', 'notification.lue')$q$, '23505');
SELECT test_erreur('J2 mutation au nom de l''appareil d''un autre utilisateur refusée',
  $q$INSERT INTO mutation_recue (appareil_id, cle, type) VALUES (idt('D-A002'), gen_random_uuid(), 'x')$q$, '42501');
SELECT test_egal('J3 un revendeur gros ne voit que les mutations de ses appareils',
  $q$SELECT count(*)::text FROM mutation_recue$q$, '1');
RESET ROLE;

-- ---------------------------------------------------------------------
-- K. Révocation par la société
-- ---------------------------------------------------------------------
SET LOCAL ROLE app_societe;
SELECT set_config('app.user_id', idt('admin')::text, true);
SELECT test_egal('K1 la société voit tous les appareils',
  $q$SELECT count(*)::text FROM appareil$q$, '3');
UPDATE appareil SET statut = 'REVOQUE' WHERE code = 'A001';
SELECT test_egal('K2 la révocation horodate automatiquement',
  $q$SELECT (revoque_le IS NOT NULL)::text FROM appareil WHERE code = 'A001'$q$, 'true');
SELECT test_erreur('K3 un appareil révoqué ne peut pas être réactivé',
  $q$UPDATE appareil SET statut = 'ACTIF', revoque_le = NULL WHERE code = 'A001'$q$, '23514');
RESET ROLE;

ROLLBACK;
