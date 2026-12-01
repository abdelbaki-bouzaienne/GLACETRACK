import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import {
  Audit,
  CartePointVente,
  Contrat,
  Intervention,
  PointVente,
  Reclamation,
  Refrigerateur,
  RevendeurDetaille,
  RevendeurGros,
  Utilisateur,
  fetchAudits,
  fetchCartePointsVente,
  fetchClients,
  fetchContrats,
  fetchInterventions,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  fetchRevendeursGros,
  fetchUtilisateurs,
} from "../api";
import { profilLabel } from "../auth";
import { useSession } from "../session";

export function DashboardPage() {
  const {
    token,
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
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [contrats, setContrats] = useState<Contrat[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[] | null>(null);
  const [pdvRegistre, setPdvRegistre] = useState<PointVente[] | null>(null);
  const [frigos, setFrigos] = useState<Refrigerateur[] | null>(null);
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
        const [c, r, i, a, cls, cons, gros, magasins, liste] = (await Promise.all([
          fetchCartePointsVente(token),
          estResponsable || estGros || estDetaille
            ? fetchReclamations(token).catch(() => [])
            : Promise.resolve([]),
          estResponsable || estTechnicien
            ? fetchInterventions(token).catch(() => [])
            : Promise.resolve([]),
          estResponsable || estAuditeur || estGros
            ? fetchAudits(token).catch(() => [])
            : Promise.resolve([]),
          estGros || estResponsable
            ? fetchClients(token).catch(() => [])
            : Promise.resolve([]),
          estGros ? fetchContrats(token).catch(() => []) : Promise.resolve([]),
          estResponsable
            ? fetchRevendeursGros(token).catch(() => [])
            : Promise.resolve([]),
          estResponsable
            ? fetchPointsVente(token).catch(() => [])
            : Promise.resolve([]),
          estResponsable
            ? fetchRefrigerateurs(token).catch(() => null)
            : Promise.resolve(null),
        ])) as [
          CartePointVente[],
          Reclamation[],
          Intervention[],
          Audit[],
          RevendeurDetaille[],
          Contrat[],
          RevendeurGros[],
          PointVente[],
          Refrigerateur[] | null,
        ];
        if (!cancelled) {
          setPdvs(c);
          setRecs(r);
          setIntervs(i);
          setAudits(a);
          setClients(cls);
          setContrats(cons);
          setGrosList(estResponsable ? gros : null);
          setPdvRegistre(estResponsable ? magasins : null);
          setFrigos(liste);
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
      litres: list.reduce(
        (n, p) => n + p.refrigerateurs.reduce((s, f) => s + (f.volume_litres ?? 0), 0),
        0,
      ),
    };
  }, [pdvs]);

  const volumes = useMemo(() => {
    let ok = 0;
    let maint = 0;
    let panne = 0;
    for (const pv of pdvs ?? []) {
      for (const f of pv.refrigerateurs) {
        const v = f.volume_litres ?? 0;
        if (f.etat === "FONCTIONNEL") ok += v;
        else if (f.etat === "EN_MAINTENANCE") maint += v;
        else if (f.etat === "EN_PANNE" || f.etat === "HORS_SERVICE") panne += v;
      }
    }
    return { ok, maint, panne, total: ok + maint + panne };
  }, [pdvs]);

  const parc = useMemo(() => (frigos ? splitParc(frigos) : null), [frigos]);
  const partsAff = partsPourcent(
    parc
      ? [parc.fonctionnel.n, parc.maintenance.n, parc.panne.n]
      : [kpis.f, kpis.m, kpis.p],
  );
  const partsParc = parc ? partsPourcent([parc.affectes.n, parc.nonAffectes.n]) : null;

  const grosBoard = useMemo(() => {
    const actifs = clients.filter((c) => c.actif !== false).length;
    const alertes = new Set(
      (pdvs ?? [])
        .filter((p) => p.nb_panne > 0 && p.revendeur_detaille_id)
        .map((p) => p.revendeur_detaille_id as string),
    );
    const today = new Date().toISOString().slice(0, 10);
    const base = contrats.filter((c) => c.statut === "ACTIF" || c.statut === "EXPIRE");
    const aJour = contrats.filter(
      (c) => c.statut === "ACTIF" && (!c.date_fin || c.date_fin >= today),
    );
    return {
      actifs,
      total: clients.length,
      alertes: alertes.size,
      aJour: aJour.length,
      contrats: base.length,
      froid: kpis.total ? Math.round((kpis.f / kpis.total) * 100) : 0,
    };
  }, [clients, contrats, pdvs, kpis]);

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
        ? "Gros, techniciens, contrats, interventions, audits — lecture du parc (clients, PdV, conservateurs)."
        : role === "gros"
          ? "Santé du parc conservateurs sur votre périmètre."
          : role === "detaille"
            ? "Portail client : conservateurs, contrats, déclaration panne + photos, suivi et confirmation OK."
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

      {estGros && (
        <section className="kpi-board" aria-label="Indicateurs réseau">
          <article className="kpi-card">
            <p className="kpi-card-label">Réseau filtré</p>
            <span className="kpi-card-ico" aria-hidden>
              <KpiIcon name="people" />
            </span>
            <p className="kpi-card-value">
              <strong>{pdvs ? grosBoard.actifs : "—"}</strong>
              {pdvs ? ` / ${grosBoard.total} clients actifs` : ""}
            </p>
            <p className="kpi-card-sub">
              {pdvs ? `${kpis.pdv} points de vente rattachés` : "Chargement…"}
            </p>
          </article>
          <article className="kpi-card">
            <p className="kpi-card-label">Parc conservateurs & volume</p>
            <span className="kpi-card-ico" aria-hidden>
              <KpiIcon name="fridge" />
            </span>
            <p className="kpi-card-value">
              <strong>{pdvs ? kpis.total : "—"}</strong>
              {pdvs ? " conservateurs déployés" : ""}
            </p>
            <p className="kpi-card-sub">
              {pdvs ? `Capacité : ${kpis.litres.toLocaleString("fr-TN")} L` : "Chargement…"}
            </p>
          </article>
          <article className="kpi-card alert">
            <p className="kpi-card-label">Alertes froid & pannes</p>
            <span className="kpi-card-ico" aria-hidden>
              <KpiIcon name="alert" />
            </span>
            <p className="kpi-card-value">
              <strong>{pdvs ? grosBoard.alertes : "—"}</strong>
              {pdvs ? ` client${grosBoard.alertes > 1 ? "s" : ""} à traiter` : ""}
            </p>
            <button
              type="button"
              className="kpi-card-link"
              onClick={() =>
                document.getElementById("alertes-parc")?.scrollIntoView({ behavior: "smooth" })
              }
            >
              Cliquer pour isoler les alertes →
            </button>
          </article>
          <article className="kpi-card">
            <p className="kpi-card-label">Conformité & audits</p>
            <span className="kpi-card-ico" aria-hidden>
              <KpiIcon name="shield" />
            </span>
            <p className="kpi-card-value">
              <strong>{pdvs ? `${grosBoard.froid}%` : "—"}</strong>
              {pdvs ? " chaîne du froid" : ""}
            </p>
            <p className="kpi-card-sub">
              {grosBoard.aJour} / {grosBoard.contrats} contrats actifs à jour
            </p>
          </article>
        </section>
      )}

      {estDetaille && (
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

      {estResponsable && (
        <section className="societe-board" aria-label="Statistiques réseau">
          <div className="parc-blocs">
          <div className="parc-bloc">
            <ParcEntete
              n={parc ? parc.affectes.n : pdvs ? kpis.total : null}
              titre="Parc total affecté"
              litres={parc ? parc.affectes.litres : pdvs ? volumes.total : null}
              part={partsParc ? partsParc[0] : null}
              partTone="aff"
            />
            <div className="parc-details">
              <ParcCarte
                tone="ok"
                bucket={parc ? parc.fonctionnel : { n: kpis.f, litres: volumes.ok }}
                label="Fonctionnel"
                lien="/frigos"
                part={partsAff[0]}
                pret={Boolean(parc || pdvs)}
              />
              <ParcCarte
                tone="warn"
                bucket={parc ? parc.maintenance : { n: kpis.m, litres: volumes.maint }}
                label="Maintenance"
                lien="/interventions"
                part={partsAff[1]}
                pret={Boolean(parc || pdvs)}
              />
              <ParcCarte
                tone="bad"
                bucket={parc ? parc.panne : { n: kpis.p, litres: volumes.panne }}
                label="Panne"
                lien="/reclamations"
                part={partsAff[2]}
                pret={Boolean(parc || pdvs)}
              />
            </div>
          </div>
          <div className="parc-bloc">
            <ParcEntete
              n={parc ? parc.nonAffectes.n : null}
              titre="Parc non affecté"
              litres={parc ? parc.nonAffectes.litres : null}
              part={partsParc ? partsParc[1] : null}
              partTone="libre"
            />
            {parc && parc.nonAffectes.n > 0 && (
              <div className="parc-details">
                {cartesStock(parc).map((carte) => (
                  <ParcCarte
                    key={carte.label}
                    tone={carte.tone}
                    bucket={carte.bucket}
                    label={carte.label}
                    lien={carte.lien}
                    part={carte.part}
                    etiquetteDabord
                  />
                ))}
              </div>
            )}
          </div>
          </div>
          <div className="kpi-strip societe-counts">
            <div className="kpi">
              <span className="kpi-label">Revendeurs gros</span>
              <strong className="kpi-value">{grosList ? grosList.length : "—"}</strong>
            </div>
            <div className="kpi">
              <span className="kpi-label">Clients</span>
              <strong className="kpi-value">{grosList ? clients.length : "—"}</strong>
            </div>
            <div className="kpi">
              <span className="kpi-label">Points de vente</span>
              <strong className="kpi-value">{pdvRegistre ? pdvRegistre.length : "—"}</strong>
            </div>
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
            <section className="panel-block" id="alertes-parc">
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

function KpiIcon({ name }: { name: "people" | "fridge" | "alert" | "shield" }) {
  const common = {
    viewBox: "0 0 24 24",
    width: 16,
    height: 16,
    fill: "none",
    stroke: "currentColor",
    strokeWidth: 1.7,
    strokeLinecap: "round" as const,
    strokeLinejoin: "round" as const,
  };
  if (name === "people") {
    return (
      <svg {...common}>
        <circle cx="9" cy="8" r="2.2" />
        <circle cx="15.5" cy="8.5" r="1.7" />
        <path d="M4.8 17.5c.6-2.4 2.4-3.6 4.2-3.6s3.6 1.2 4.2 3.6M14 14.2c1.3-.3 2.6.2 3.3 1.6" />
      </svg>
    );
  }
  if (name === "fridge") {
    return (
      <svg {...common}>
        <rect x="7" y="3.5" width="10" height="17" rx="1.4" />
        <path d="M7 10.5h10M10 6.5v2" />
      </svg>
    );
  }
  if (name === "alert") {
    return (
      <svg {...common}>
        <path d="M12 4.5 4.8 18h14.4L12 4.5z" />
        <path d="M12 10v3.2M12 16.2h.01" />
      </svg>
    );
  }
  return (
    <svg {...common}>
      <path d="M12 3.8 6 6.2v5.2c0 3.4 2.4 5.6 6 7.3 3.6-1.7 6-3.9 6-7.3V6.2L12 3.8z" />
      <path d="M9.2 12.1 11 13.8l3.8-3.8" />
    </svg>
  );
}

type Bucket = { n: number; litres: number };

type ParcSplit = {
  total: Bucket;
  affectes: Bucket;
  fonctionnel: Bucket;
  maintenance: Bucket;
  panne: Bucket;
  nonAffectes: Bucket;
  nouveau: Bucket;
  horsService: Bucket;
  stockMaintenance: Bucket;
  stockPanne: Bucket;
};

function vide(): Bucket {
  return { n: 0, litres: 0 };
}

function plus(b: Bucket, litres: number) {
  b.n += 1;
  b.litres += litres;
}

function somme(...buckets: Bucket[]): Bucket {
  return buckets.reduce(
    (acc, b) => ({ n: acc.n + b.n, litres: acc.litres + b.litres }),
    vide(),
  );
}

/** Conservateurs au point de vente d'un côté, stock de l'autre. Un fonctionnel sans point de vente est un nouveau. */
function splitParc(rows: Refrigerateur[]): ParcSplit {
  const fonctionnel = vide();
  const maintenance = vide();
  const panne = vide();
  const nouveau = vide();
  const horsService = vide();
  const stockMaintenance = vide();
  const stockPanne = vide();
  for (const row of rows) {
    const litres = row.volume_litres ?? 0;
    const place = Boolean(row.point_vente_id);
    if (place) {
      if (row.etat === "FONCTIONNEL") plus(fonctionnel, litres);
      else if (row.etat === "EN_MAINTENANCE") plus(maintenance, litres);
      else plus(panne, litres);
    } else if (row.etat === "FONCTIONNEL") plus(nouveau, litres);
    else if (row.etat === "HORS_SERVICE") plus(horsService, litres);
    else if (row.etat === "EN_MAINTENANCE") plus(stockMaintenance, litres);
    else plus(stockPanne, litres);
  }
  const affectes = somme(fonctionnel, maintenance, panne);
  const nonAffectes = somme(nouveau, horsService, stockMaintenance, stockPanne);
  return {
    fonctionnel,
    maintenance,
    panne,
    nouveau,
    horsService,
    stockMaintenance,
    stockPanne,
    affectes,
    nonAffectes,
    total: somme(affectes, nonAffectes),
  };
}

function litresLabel(n: number) {
  return `${n.toLocaleString("fr-TN")} L`;
}

function partLabel(part: number) {
  return `${part}\u202f%`;
}

/** Parts entières qui totalisent 100. Le reste va aux plus grands restes. */
function partsPourcent(counts: number[]): number[] {
  const total = counts.reduce((sum, n) => sum + n, 0);
  if (total <= 0) return counts.map(() => 0);
  const floors = counts.map((n) => Math.floor((n * 100) / total));
  let rest = 100 - floors.reduce((sum, n) => sum + n, 0);
  const order = counts
    .map((n, i) => ({ i, rem: (n * 100) % total }))
    .sort((a, b) => b.rem - a.rem || a.i - b.i);
  const out = [...floors];
  for (const item of order) {
    if (rest <= 0) break;
    out[item.i] += 1;
    rest -= 1;
  }
  return out;
}

function cartesStock(parc: ParcSplit): { tone: string; bucket: Bucket; label: string; lien?: string; part: number }[] {
  const parts = partsPourcent([
    parc.nouveau.n,
    parc.stockMaintenance.n,
    parc.stockPanne.n,
    parc.horsService.n,
  ]);
  const cartes: { tone: string; bucket: Bucket; label: string; lien?: string; part: number }[] = [];
  if (parc.nouveau.n) cartes.push({ tone: "nouveau", bucket: parc.nouveau, label: "Nouveau", lien: "/affectations", part: parts[0] });
  if (parc.stockMaintenance.n) {
    cartes.push({ tone: "warn", bucket: parc.stockMaintenance, label: "Maintenance", lien: "/interventions", part: parts[1] });
  }
  if (parc.stockPanne.n) cartes.push({ tone: "bad", bucket: parc.stockPanne, label: "Panne", lien: "/reclamations", part: parts[2] });
  if (parc.horsService.n) cartes.push({ tone: "hors", bucket: parc.horsService, label: "Hors service", part: parts[3] });
  return cartes;
}

function ParcEntete({
  n,
  titre,
  litres,
  part,
  partTone,
}: {
  n: number | null;
  titre: string;
  litres: number | null;
  part: number | null;
  partTone: string;
}) {
  return (
    <div className="parc-total">
      <strong className="parc-total-n">{n == null ? "—" : n}</strong>
      <span className="parc-total-label">
        <span>{titre}</span>
        {part != null && <span className={`parc-part ${partTone}`}>{partLabel(part)}</span>}
      </span>
      <span className="parc-total-vol">{litres == null ? "—" : litresLabel(litres)}</span>
    </div>
  );
}

function ParcCarte({
  tone,
  bucket,
  label,
  pret = true,
  lien,
  part,
  etiquetteDabord = false,
}: {
  tone: string;
  bucket: Bucket;
  label: string;
  pret?: boolean;
  lien?: string;
  part?: number | null;
  etiquetteDabord?: boolean;
}) {
  const etiquette = (
    <span className="parc-card-etiquette">
      {lien ? (
        <Link to={lien} className="parc-card-link">
          {label}
        </Link>
      ) : (
        <span>{label}</span>
      )}
      {pret && part != null && <span className={`parc-part ${tone}`}>{partLabel(part)}</span>}
    </span>
  );
  const nombre = <strong>{pret ? bucket.n : "—"}</strong>;
  const volume = <span className="parc-card-vol">{pret ? litresLabel(bucket.litres) : "—"}</span>;
  return (
    <article className={`parc-card ${tone}${etiquetteDabord ? " label-first" : ""}`}>
      {etiquetteDabord ? etiquette : nombre}
      {etiquetteDabord ? nombre : etiquette}
      {volume}
    </article>
  );
}
