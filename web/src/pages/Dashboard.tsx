import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import {
  CartePointVente,
  Reclamation,
  fetchCartePointsVente,
  fetchReclamations,
} from "../api";
import { useSession } from "../session";

export function DashboardPage() {
  const { token, estGros, estSociete } = useSession();
  const [pdvs, setPdvs] = useState<CartePointVente[] | null>(null);
  const [recs, setRecs] = useState<Reclamation[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const [c, r] = await Promise.all([
          fetchCartePointsVente(token),
          fetchReclamations(token).catch(() => [] as Reclamation[]),
        ]);
        if (!cancelled) {
          setPdvs(c);
          setRecs(r);
        }
      } catch (e) {
        if (!cancelled) {
          setError(e instanceof Error ? e.message : "Chargement impossible");
        }
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [token]);

  const kpis = useMemo(() => {
    const list = pdvs ?? [];
    return {
      pdv: list.length,
      f: list.reduce((n, p) => n + p.nb_fonctionnel, 0),
      m: list.reduce((n, p) => n + p.nb_maintenance, 0),
      p: list.reduce((n, p) => n + p.nb_panne, 0),
      total: list.reduce((n, p) => n + p.nb_total, 0),
    };
  }, [pdvs]);

  const alertes = useMemo(() => {
    const ouvertes = recs.filter((r) => r.statut === "OUVERTE" || r.statut === "EN_COURS");
    const pdvCritiques = (pdvs ?? [])
      .filter((p) => p.nb_panne > 0)
      .sort((a, b) => b.nb_panne - a.nb_panne)
      .slice(0, 5);
    return { ouvertes, pdvCritiques };
  }, [recs, pdvs]);

  return (
    <div className="page dash">
      <header className="page-head">
        <div>
          <p className="eyebrow">Pilotage</p>
          <h2>
            {estGros ? "Dashboard réseau" : estSociete ? "Dashboard global" : "Dashboard"}
          </h2>
          <p className="lede">
            Santé du parc réfrigéré{estGros ? " sur votre périmètre" : " — vue société"}.
          </p>
        </div>
        <Link className="btn-text" to="/carte">
          Ouvrir la carte →
        </Link>
      </header>

      {error && <div className="error banner">{error}</div>}

      <section className="kpi-strip" aria-label="Indicateurs parc">
        <div className="kpi">
          <span className="kpi-label">Points de vente</span>
          <strong className="kpi-value">{pdvs ? kpis.pdv : "—"}</strong>
        </div>
        <div className="kpi">
          <span className="kpi-label">Parc total</span>
          <strong className="kpi-value">{pdvs ? kpis.total : "—"}</strong>
        </div>
        <div className="kpi ok">
          <span className="kpi-label">Fonctionnels</span>
          <strong className="kpi-value">{pdvs ? kpis.f : "—"}</strong>
        </div>
        <div className="kpi warn">
          <span className="kpi-label">Maintenance</span>
          <strong className="kpi-value">{pdvs ? kpis.m : "—"}</strong>
        </div>
        <div className="kpi bad">
          <span className="kpi-label">En panne</span>
          <strong className="kpi-value">{pdvs ? kpis.p : "—"}</strong>
        </div>
      </section>

      <div className="dash-grid">
        <section className="panel-block">
          <header className="block-head">
            <h3>Alertes parc</h3>
            <span className="muted">{alertes.pdvCritiques.length} PdV avec panne</span>
          </header>
          {alertes.pdvCritiques.length === 0 ? (
            <p className="empty-hint">Aucune panne signalée sur le parc visible.</p>
          ) : (
            <ul className="plain-list">
              {alertes.pdvCritiques.map((p) => (
                <li key={p.point_vente_id}>
                  <div>
                    <strong>{p.nom}</strong>
                    <span className="muted">
                      {p.code} · {p.ville_nom ?? "—"}
                    </span>
                  </div>
                  <span className="badge etat-EN_PANNE">{p.nb_panne} panne</span>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="panel-block">
          <header className="block-head">
            <h3>Réclamations ouvertes</h3>
            <Link to="/reclamations" className="btn-text">
              Voir tout
            </Link>
          </header>
          {alertes.ouvertes.length === 0 ? (
            <p className="empty-hint">Aucune réclamation ouverte.</p>
          ) : (
            <ul className="plain-list">
              {alertes.ouvertes.slice(0, 6).map((r) => (
                <li key={r.id}>
                  <div>
                    <strong>{r.reference}</strong>
                    <span className="muted">{r.description.slice(0, 72)}</span>
                  </div>
                  <span className={`prio prio-${r.priorite}`}>{r.priorite}</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>
    </div>
  );
}
