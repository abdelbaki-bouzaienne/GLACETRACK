"""Patches schéma idempotents au démarrage (bases déjà déployées).

Évite les 500 quand le code attend des colonnes/politiques absentes
(ex. contrat sur PdV, récursion RLS affectation).
"""
from __future__ import annotations

import logging

from .db import admin_pool

logger = logging.getLogger("glacetrack.schema")

# Idempotent : ADD COLUMN IF NOT EXISTS + REPLACE FUNCTION / DROP+CREATE POLICY.
_PATCHES: list[tuple[str, str]] = [
    (
        "65_pdv_contrat_scan",
        """
        ALTER TABLE point_vente
          ADD COLUMN IF NOT EXISTS contrat_numero VARCHAR(60),
          ADD COLUMN IF NOT EXISTS contrat_date DATE;
        """,
    ),
    (
        "66_fix_affectation_rls_recursion",
        """
        CREATE OR REPLACE FUNCTION refrigerateur_appartient_gros(p_refrigerateur_id UUID)
        RETURNS boolean
        LANGUAGE sql
        STABLE
        SECURITY DEFINER
        SET search_path = public, pg_temp
        AS $$
          SELECT EXISTS (
            SELECT 1 FROM refrigerateur r
            WHERE r.id = p_refrigerateur_id
              AND r.revendeur_gros_id = app_gros_id()
          );
        $$;

        CREATE OR REPLACE FUNCTION frigo_visible_via_affectation_gros(p_refrigerateur_id UUID)
        RETURNS boolean
        LANGUAGE sql
        STABLE
        SECURITY DEFINER
        SET search_path = public, pg_temp
        AS $$
          SELECT EXISTS (
            SELECT 1
            FROM affectation_equipement ae
            JOIN point_vente pv ON pv.id = ae.point_vente_id
            WHERE ae.refrigerateur_id = p_refrigerateur_id
              AND gros_courant(pv.ville_id) = app_gros_id()
          );
        $$;

        REVOKE ALL ON FUNCTION refrigerateur_appartient_gros(UUID) FROM PUBLIC;
        REVOKE ALL ON FUNCTION frigo_visible_via_affectation_gros(UUID) FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION refrigerateur_appartient_gros(UUID) TO app_gros, app_societe;
        GRANT EXECUTE ON FUNCTION frigo_visible_via_affectation_gros(UUID) TO app_gros, app_societe;

        DROP POLICY IF EXISTS gros_all ON refrigerateur;
        CREATE POLICY gros_all ON refrigerateur FOR ALL TO app_gros
          USING (
            revendeur_gros_id = app_gros_id()
            OR frigo_visible_via_affectation_gros(id)
          )
          WITH CHECK (
            revendeur_gros_id = app_gros_id()
            OR frigo_visible_via_affectation_gros(id)
          );

        DROP POLICY IF EXISTS gros_all ON affectation_equipement;
        CREATE POLICY gros_all ON affectation_equipement FOR ALL TO app_gros
          USING (
            EXISTS (
              SELECT 1 FROM point_vente pv
              WHERE pv.id = affectation_equipement.point_vente_id
                AND gros_courant(pv.ville_id) = app_gros_id()
            )
          )
          WITH CHECK (
            EXISTS (
              SELECT 1 FROM point_vente pv
              WHERE pv.id = point_vente_id
                AND gros_courant(pv.ville_id) = app_gros_id()
            )
            AND refrigerateur_appartient_gros(refrigerateur_id)
          );
        """,
    ),
    (
        "67_affecter_zone_gros_fn",
        """
        CREATE OR REPLACE FUNCTION affecter_zone_gros(
          p_zone_id UUID,
          p_revendeur_gros_id UUID,
          p_motif TEXT DEFAULT 'Affectation zone gros admin'
        )
        RETURNS UUID
        LANGUAGE plpgsql
        SECURITY DEFINER
        SET search_path = public, pg_temp
        AS $$
        DECLARE
          v_user UUID := exiger_societe(p_motif);
          v_courant affectation_zone_gros%ROWTYPE;
          v_id UUID;
        BEGIN
          IF NOT EXISTS (SELECT 1 FROM zone WHERE id = p_zone_id AND actif) THEN
            RAISE EXCEPTION 'Zone introuvable ou inactive' USING ERRCODE = 'P0002';
          END IF;
          IF NOT EXISTS (SELECT 1 FROM revendeur_gros WHERE id = p_revendeur_gros_id AND actif) THEN
            RAISE EXCEPTION 'Revendeur gros introuvable ou inactif' USING ERRCODE = 'P0002';
          END IF;

          SELECT * INTO v_courant
          FROM affectation_zone_gros
          WHERE zone_id = p_zone_id AND upper_inf(periode)
          FOR UPDATE;

          IF FOUND THEN
            IF v_courant.revendeur_gros_id = p_revendeur_gros_id THEN
              RETURN v_courant.id;
            END IF;
            IF lower(v_courant.periode) >= CURRENT_DATE THEN
              DELETE FROM affectation_zone_gros WHERE id = v_courant.id;
            ELSE
              UPDATE affectation_zone_gros
              SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
              WHERE id = v_courant.id;
            END IF;
          END IF;

          INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
          VALUES (p_zone_id, p_revendeur_gros_id, daterange(CURRENT_DATE, NULL, '[)'), v_user, p_motif)
          RETURNING id INTO v_id;
          RETURN v_id;
        END;
        $$;

        REVOKE ALL ON FUNCTION affecter_zone_gros(UUID, UUID, TEXT) FROM PUBLIC;
        GRANT EXECUTE ON FUNCTION affecter_zone_gros(UUID, UUID, TEXT) TO app_societe;
        """,
    ),
    (
        "67_gros_courant_security_definer",
        """
        CREATE OR REPLACE FUNCTION gros_courant(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
        RETURNS UUID
        LANGUAGE sql
        STABLE
        SECURITY DEFINER
        SET search_path = public, pg_temp
        AS $$
            SELECT azg.revendeur_gros_id
            FROM affectation_ville_zone avz
            JOIN affectation_zone_gros azg
              ON azg.zone_id = avz.zone_id AND azg.periode @> p_date
            WHERE avz.ville_id = p_ville_id AND avz.periode @> p_date
            ORDER BY lower(avz.periode) DESC
            LIMIT 1
        $$;

        CREATE OR REPLACE FUNCTION zone_de_ville(p_ville_id UUID, p_date DATE DEFAULT CURRENT_DATE)
        RETURNS UUID
        LANGUAGE sql
        STABLE
        SECURITY DEFINER
        SET search_path = public, pg_temp
        AS $$
            SELECT zone_id FROM affectation_ville_zone
            WHERE ville_id = p_ville_id AND periode @> p_date
            ORDER BY lower(periode) DESC
            LIMIT 1
        $$;
        """,
    ),
    (
        "67_nord_ouest_cinq_gouvernorats_rg_nc_01",
        """
        UPDATE zone
        SET description = 'Béja, Jendouba, Le Kef, Siliana, Kasserine',
            nom = 'Nord-Ouest',
            actif = TRUE
        WHERE code = 'Z-NORD-OUEST';

        UPDATE zone
        SET description = 'Kairouan, Sidi Bouzid'
        WHERE code = 'Z-CENTRE-OUEST' AND actif;

        UPDATE zone
        SET actif = FALSE,
            description = coalesce(description, '') || ' (migrée vers Z-NORD-OUEST)'
        WHERE code = 'Z-SECGG' AND actif;

        DO $body$
        DECLARE
          v_zone UUID;
          v_admin UUID;
          v_ville UUID;
          v_courant affectation_ville_zone%ROWTYPE;
          v_gros UUID;
          v_azg affectation_zone_gros%ROWTYPE;
        BEGIN
          SELECT id INTO v_zone FROM zone WHERE code = 'Z-NORD-OUEST' AND actif LIMIT 1;
          IF v_zone IS NULL THEN
            RETURN;
          END IF;

          SELECT id INTO v_admin
          FROM utilisateur
          WHERE profil = 'ADMIN_SOCIETE' AND actif
          ORDER BY identifiant
          LIMIT 1;
          IF v_admin IS NULL THEN
            SELECT id INTO v_admin FROM utilisateur ORDER BY 1 LIMIT 1;
          END IF;
          IF v_admin IS NULL THEN
            RETURN;
          END IF;

          FOR v_ville IN
            SELECT DISTINCT v.id
            FROM ville v
            JOIN delegation d ON d.id = v.delegation_id
            JOIN gouvernorat g ON g.id = d.gouvernorat_id
            WHERE g.code IN ('21', '22', '23', '24', '42')
               OR lower(g.nom) IN ('beja', 'béja', 'jendouba', 'le kef', 'siliana', 'kasserine')
               OR v.code ~ '^(21|22|23|24|42)'
          LOOP
            SELECT * INTO v_courant
            FROM affectation_ville_zone
            WHERE ville_id = v_ville AND upper_inf(periode)
            FOR UPDATE;

            IF FOUND THEN
              IF v_courant.zone_id = v_zone THEN
                CONTINUE;
              END IF;
              IF lower(v_courant.periode) >= CURRENT_DATE THEN
                DELETE FROM affectation_ville_zone WHERE id = v_courant.id;
              ELSE
                UPDATE affectation_ville_zone
                SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
                WHERE id = v_courant.id;
              END IF;
            END IF;

            INSERT INTO affectation_ville_zone (ville_id, zone_id, periode, autorise_par, motif)
            VALUES (
              v_ville, v_zone, daterange(CURRENT_DATE, NULL, '[)'), v_admin,
              'Remapping Nord-Ouest (Béja/Jendouba/Le Kef/Siliana/Kasserine)'
            );
          END LOOP;

          SELECT id INTO v_gros
          FROM revendeur_gros
          WHERE actif AND (
            code = 'RG-NC-01'
            OR upper(raison_sociale) LIKE '%SECGG%'
          )
          ORDER BY CASE WHEN code = 'RG-NC-01' THEN 0 ELSE 1 END
          LIMIT 1;

          IF v_gros IS NULL THEN
            RETURN;
          END IF;

          SELECT * INTO v_azg
          FROM affectation_zone_gros
          WHERE zone_id = v_zone AND upper_inf(periode)
          FOR UPDATE;

          IF FOUND THEN
            IF v_azg.revendeur_gros_id = v_gros THEN
              RETURN;
            END IF;
            IF lower(v_azg.periode) >= CURRENT_DATE THEN
              DELETE FROM affectation_zone_gros WHERE id = v_azg.id;
            ELSE
              UPDATE affectation_zone_gros
              SET periode = daterange(lower(periode), CURRENT_DATE, '[)')
              WHERE id = v_azg.id;
            END IF;
          END IF;

          INSERT INTO affectation_zone_gros (zone_id, revendeur_gros_id, periode, autorise_par, motif)
          VALUES (
            v_zone, v_gros, daterange(CURRENT_DATE, NULL, '[)'), v_admin,
            'Affectation Nord-Ouest → RG-NC-01 (SECGG)'
          );
        END
        $body$;
        """,
    ),
    (
        "68_familles_conservateur",
        """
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
        """,
    ),
]


async def apply_schema_patches() -> None:
    pool = admin_pool()
    async with pool.acquire() as conn:
        for name, sql in _PATCHES:
            try:
                await conn.execute(sql)
                logger.info("schema patch ok: %s", name)
            except Exception:
                logger.exception("schema patch failed: %s", name)
                # On continue : un patch échoué ne doit pas empêcher le boot,
                # mais les routes concernées resteront en erreur jusqu'à correction.
                continue
