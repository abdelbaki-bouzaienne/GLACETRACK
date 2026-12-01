import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import {
  Audit,
  CartePointVente,
  Intervention,
  Reclamation,
  Utilisateur,
  fetchAudits,
  fetchCartePointsVente,
  fetchInterventions,
  fetchReclamations,
  fetchUtilisateurs,
} from "../api";
import { flattenNav, navForRole, profilLabel } from "../auth";
import { EntityIcon } from "../icons";
import { useSession } from "../session";

export function DashboardPage() {
  const {
    token,
    user,
    role,
    estAdmin,
    estResponsable,
    estGros,
    estDetaille,
    estTechnicien,
    estAuditeur,
  } = useSession();
  const [pdvs, setPdvs] = useState<CartePointVente[] | null>(null);
  const [recs, setRecs] = useState<Reclamation[]>([]);
  const [intervs, setIntervs] = useState<Intervention[]>([]);
  const [audits, setAudits] = useState<Audit[]>([]);
  const [users, setUsers] = useState<Utilisateur[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        if (estAdmin) {
          const u = await fetchUtilisateurs(token);
          if (!cancelled) setUsers(u);
          return;
        }
        const tasks: Promise<unknown>[] = [fetchCartePointsVente(token)];
        if (estResponsable || estGros || estDetaille) {
          tasks.push(fetchReclamations(token).catch(() => []));
        } else {
          tasks.push(Promise.resolve([]));
        }
        if (estResponsable || estTechnicien) {
          tasks.push(fetchInterventions(token).catch(() => []));
        } else {
          tasks.push(Promise.resolve([]));
        }
        if (estResponsable || estAuditeur || estGros) {
          tasks.push(fetchAudits(token).catch(() => []));
        } else {
          tasks.push(Promise.resolve([]));
        }
        const [c, r, i, a] = (await Promise.all(tasks)) as [
          CartePointVente[],
          Reclamation[],
          Intervention[],
          Audit[],
        ];
        if (!cancelled) {
          setPdvs(c);
          setRecs(r);
          setIntervs(i);
          setAudits(a);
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
  }, [
    token,
    estAdmin,
    estResponsable,
    estGros,
    estDetaille,
    estTechnicien,
    estAuditeur,
  ]);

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

  const userKpis = useMemo(() => {
    const actifs = users.filter((u) => u.actif !== false).length;
    const byProfil: Record<string, number> = {};
    for (const u of users) {
      byProfil[u.profil] = (byProfil[u.profil] ?? 0) + 1;
    }
    return { total: users.length, actifs, inactifs: users.length - actifs, byProfil };
  }, [users]);

  const title =
    role === "admin"
      ? "Dashboard administration"
      : role === "responsable"
        ? "Dashboard pilotage"
        : role === "gros"
          ? "Dashboard réseau"
          : role === "detaille"
            ? "Dashboard client"
            : role === "technicien"
              ? "Dashboard technicien"
              : role === "auditeur"
                ? "Dashboard auditeur"
                : "Dashboard";

  const lede =
    role === "admin"
      ? "Utilisateurs, rôles, configuration et référentiels — hors pilotage parc."
      : role === "responsable"
        ? "Gros, techniciens, contrats, interventions, audits — lecture du parc (clients, PdV, frigos)."
        : role === "gros"
          ? "Santé du parc frigos sur votre périmètre."
          : role === "detaille"
            ? "Portail client : frigos, contrats, déclaration panne + photos, suivi et confirmation OK."
            : role === "technicien"
              ? "Interventions, carte/itinéraire, diagnostic, pièces, photos avant/après, clôture."
              : role === "auditeur"
                ? "Réalisation d'audits, photos critères, comparaison successive."
                : "Vue d'ensemble.";

  const eyebrow =
    role === "admin" ? "Administration" : role === "responsable" ? "Pilotage société" : "Pilotage";

  const ouvertes = recs.filter((r) => r.statut === "OUVERTE" || r.statut === "EN_COURS");
  const pdvCritiques = (pdvs ?? [])
    .filter((p) => p.nb_panne > 0)
    .sort((a, b) => b.nb_panne - a.nb_panne)
    .slice(0, 5);
  const intervActives = intervs.filter((i) => i.statut === "PLANIFIEE" || i.statut === "EN_COURS");
  const auditsOuverts = audits.filter((a) => a.statut === "PLANIFIE" || a.statut === "EN_COURS");

  return (
    <div className="page dash">
      <header className="page-head">
        <div>
          <p className="eyebrow">{eyebrow}</p>
          <h2>{title}</h2>
          <p className="lede">{lede}</p>
        </div>
        {(estResponsable || estGros || estDetaille || estTechnicien || estAuditeur) && (
          <Link className="btn-text" to="/carte">
            Ouvrir la carte →
          </Link>
        )}
      </header>

      {user && (
        <nav className="entity-board" aria-label="Entités">
          {flattenNav(navForRole(user.profil))
            .filter((item) => item.to !== "/" && item.to !== "/profil")
            .map((item) => (
              <Link key={item.to} to={item.to} className="entity-card">
                <EntityIcon name={item.icon} />
                <span>{item.label}</span>
              </Link>
            ))}
        </nav>
      )}

      {error && <div className="error banner">{error}</div>}

      {estAdmin && (
        <>
          <section className="kpi-strip" aria-label="Indicateurs comptes">
            <div className="kpi">
              <span className="kpi-label">Comptes</span>
              <strong className="kpi-value">{userKpis.total}</strong>
            </div>
            <div className="kpi ok">
              <span className="kpi-label">Actifs</span>
              <strong className="kpi-value">{userKpis.actifs}</strong>
            </div>
            <div className="kpi warn">
              <span className="kpi-label">Inactifs</span>
              <strong className="kpi-value">{userKpis.inactifs}</strong>
            </div>
            <div className="kpi">
              <span className="kpi-label">Profils distincts</span>
              <strong className="kpi-value">{Object.keys(userKpis.byProfil).length}</strong>
            </div>
          </section>
          <div className="dash-grid">
            <section className="panel-block">
              <header className="block-head">
                <h3>Répartition par rôle</h3>
                <Link to="/utilisateurs" className="btn-text">
                  Voir tout
                </Link>
              </header>
              <ul className="plain-list">
                {Object.entries(userKpis.byProfil)
                  .sort((a, b) => b[1] - a[1])
                  .map(([profil, n]) => (
                    <li key={profil}>
                      <strong>{profilLabel(profil)}</strong>
                      <span className="badge">{n}</span>
                    </li>
                  ))}
              </ul>
            </section>
            <section className="panel-block">
              <header className="block-head">
                <h3>Raccourcis config</h3>
              </header>
              <ul className="plain-list">
                <li>
                  <Link to="/referentiels" className="btn-text">
                    Référentiels géo / zones →
                  </Link>
                </li>
                <li>
                  <Link to="/config" className="btn-text">
                    Configuration plateforme →
                  </Link>
                </li>
              </ul>
              <p className="muted" style={{ marginTop: "0.75rem" }}>
                Le pilotage parc (carte, interventions, KPIs) est réservé au{" "}
                <strong>responsable société</strong>.
              </p>
            </section>
          </div>
        </>
      )}

      {(estResponsable || estGros || estDetaille) && (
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
      )}

      {estTechnicien && (
        <section className="kpi-strip" aria-label="Indicateurs interventions">
          <div className="kpi">
            <span className="kpi-label">Assignées</span>
            <strong className="kpi-value">{intervs.length}</strong>
          </div>
          <div className="kpi warn">
            <span className="kpi-label">À traiter</span>
            <strong className="kpi-value">{intervActives.length}</strong>
          </div>
          <div className="kpi ok">
            <span className="kpi-label">Réalisées</span>
            <strong className="kpi-value">
              {intervs.filter((i) => i.statut === "REALISEE").length}
            </strong>
          </div>
        </section>
      )}

      {estAuditeur && (
        <section className="kpi-strip" aria-label="Indicateurs audits">
          <div className="kpi">
            <span className="kpi-label">Audits</span>
            <strong className="kpi-value">{audits.length}</strong>
          </div>
          <div className="kpi warn">
            <span className="kpi-label">À venir / en cours</span>
            <strong className="kpi-value">{auditsOuverts.length}</strong>
          </div>
          <div className="kpi ok">
            <span className="kpi-label">Terminés</span>
            <strong className="kpi-value">
              {audits.filter((a) => a.statut === "TERMINE").length}
            </strong>
          </div>
        </section>
      )}

      {!estAdmin && (
        <div className="dash-grid">
          {(estResponsable || estGros || estDetaille) && (
            <section className="panel-block">
              <header className="block-head">
                <h3>Alertes parc</h3>
                <span className="muted">{pdvCritiques.length} PdV avec panne</span>
              </header>
              {pdvCritiques.length === 0 ? (
                <p className="empty-hint">Aucune panne signalée sur le parc visible.</p>
              ) : (
                <ul className="plain-list">
                  {pdvCritiques.map((p) => (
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
          )}

          {(estResponsable || estGros || estDetaille) && (
            <section className="panel-block">
              <header className="block-head">
                <h3>Réclamations ouvertes</h3>
                <Link to="/reclamations" className="btn-text">
                  Voir tout
                </Link>
              </header>
              {ouvertes.length === 0 ? (
                <p className="empty-hint">Aucune réclamation ouverte.</p>
              ) : (
                <ul className="plain-list">
                  {ouvertes.slice(0, 6).map((r) => (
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
          )}

          {(estResponsable || estTechnicien) && (
            <section className="panel-block">
              <header className="block-head">
                <h3>Interventions</h3>
                <Link to="/interventions" className="btn-text">
                  Voir tout
                </Link>
              </header>
              {intervActives.length === 0 ? (
                <p className="empty-hint">Aucune intervention active.</p>
              ) : (
                <ul className="plain-list">
                  {intervActives.slice(0, 6).map((i) => (
                    <li key={i.id}>
                      <div>
                        <strong>{i.type_intervention}</strong>
                        <span className="muted">
                          {i.date_planifiee} · {i.statut}
                        </span>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          )}

          {(estResponsable || estAuditeur || estGros) && (
            <section className="panel-block">
              <header className="block-head">
                <h3>Audits</h3>
                <Link to="/audits" className="btn-text">
                  Voir tout
                </Link>
              </header>
              {auditsOuverts.length === 0 ? (
                <p className="empty-hint">Aucun audit à venir.</p>
              ) : (
                <ul className="plain-list">
                  {auditsOuverts.slice(0, 6).map((a) => (
                    <li key={a.id}>
                      <div>
                        <strong>{a.reference}</strong>
                        <span className="muted">
                          {a.date_planifiee} · {a.statut}
                        </span>
                      </div>
                    </li>
                  ))}
                </ul>
              )}
            </section>
          )}
        </div>
      )}
    </div>
  );
}
