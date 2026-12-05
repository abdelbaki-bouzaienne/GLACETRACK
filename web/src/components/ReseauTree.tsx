import { useEffect, useMemo, useRef, useState } from "react";
import type { GrosArbreClient, GrosArbrePdv } from "../api";
import { ItineraireButton } from "./ItineraireButton";

function litres(n: number) {
  return n.toLocaleString("fr-TN");
}

function Caret({ open }: { open: boolean }) {
  return <span className="forest-caret">{open ? "▾" : "▸"}</span>;
}

const ETAT_ORDRE = ["FONCTIONNEL", "EN_PANNE", "EN_MAINTENANCE", "HORS_SERVICE"];

function etatLabel(etat: string, n: number): string {
  if (etat === "FONCTIONNEL") return n > 1 ? "fonctionnels" : "fonctionnel";
  if (etat === "EN_PANNE") return "en panne";
  if (etat === "EN_MAINTENANCE") return "en maintenance";
  if (etat === "HORS_SERVICE") return "hors service";
  return etat.toLowerCase().replace(/_/g, " ");
}

function parEtat(frigos: GrosArbrePdv["frigos"]) {
  const buckets = new Map<string, { n: number; litres: number; items: GrosArbrePdv["frigos"] }>();
  for (const f of frigos) {
    const key = f.etat || "AUTRE";
    const bucket = buckets.get(key) ?? { n: 0, litres: 0, items: [] };
    bucket.n += 1;
    bucket.litres += f.volume_litres ?? 0;
    bucket.items.push(f);
    buckets.set(key, bucket);
  }
  return [...buckets.entries()]
    .sort((a, b) => {
      const ia = ETAT_ORDRE.indexOf(a[0]);
      const ib = ETAT_ORDRE.indexOf(b[0]);
      return (ia < 0 ? 99 : ia) - (ib < 0 ? 99 : ib);
    })
    .map(([etat, bucket]) => ({ etat, ...bucket }));
}

export function PdvBranch({
  pv,
  open,
  onToggle,
  villeNom,
}: {
  pv: GrosArbrePdv;
  open: boolean;
  onToggle: () => void;
  villeNom?: string | null;
}) {
  const place = [pv.adresse, pv.ville_nom || villeNom].filter(Boolean).join(" · ");
  return (
    <div className="forest-pdv">
      <button type="button" className="forest-pdv-main" onClick={onToggle} aria-expanded={open}>
        <span className="forest-shop" aria-hidden />
        <span>
          <strong>{pv.nom}</strong>
          {place && <span className="muted">{place}</span>}
        </span>
      </button>
      <span className="forest-pdv-actions">
        <ItineraireButton pdvId={pv.id} />
        <button type="button" className="btn-text" onClick={onToggle}>
          Détails PdV →
        </button>
      </span>
      {open && (
        <div className="forest-frigos">
          {pv.frigos.length === 0 && <p className="muted">Aucun conservateur affecté</p>}
          {parEtat(pv.frigos).map((g) => (
            <section key={g.etat} className="frigo-etat">
              <p className={`etat-sum etat-${g.etat}`}>
                {g.n} {etatLabel(g.etat, g.n)} · {litres(g.litres)} L
              </p>
              <ul>
                {g.items.map((f) => (
                  <li key={f.id}>
                    <span className="mono">{f.numero_serie}</span>
                    {f.volume_litres != null && (
                      <span className="muted"> · {f.volume_litres} L</span>
                    )}
                  </li>
                ))}
              </ul>
            </section>
          ))}
        </div>
      )}
    </div>
  );
}

export function ClientForest({
  banner,
  clients,
  expanded,
  onToggle,
  empty = "Aucun client.",
}: {
  banner?: { kicker: string; title: string };
  clients: GrosArbreClient[];
  expanded: Record<string, boolean>;
  onToggle: (key: string) => void;
  empty?: string;
}) {
  return (
    <div className="forest">
      {banner && (
        <div className="forest-banner">
          <span className="forest-store" aria-hidden />
          <div>
            <p>{banner.kicker}</p>
            <strong>{banner.title}</strong>
          </div>
        </div>
      )}
      {clients.length === 0 && <p className="empty-hint padded">{empty}</p>}
      {clients.map((c, index) => {
        const cKey = `c-${c.id}`;
        const cOpen = expanded[cKey] ?? index === 0;
        const meta = [c.responsable, c.telephone].filter(Boolean).join(" · ");
        return (
          <article key={c.id} className="forest-client">
            <div className="forest-client-row">
              <button
                type="button"
                className="forest-toggle"
                onClick={() => onToggle(cKey)}
                aria-expanded={cOpen}
              >
                <Caret open={cOpen} />
                <span className="code-pill">{c.code}</span>
                <span className="forest-identity">
                  <span className="forest-name">
                    <strong>{c.raison_sociale}</strong>
                    <span className={c.actif ? "pill ok" : "pill"}>{c.actif ? "Actif" : "Inactif"}</span>
                  </span>
                  {meta && <span className="muted">{meta}</span>}
                </span>
              </button>
              <p className="forest-metrics">
                {c.nb_pdv} PdV · {c.nb_frigos} conservateur{c.nb_frigos > 1 ? "s" : ""} · {litres(c.volume_total_litres)} L
              </p>
            </div>
            {cOpen && (
              <div className="forest-pdvs">
                {c.points_vente.length === 0 && <p className="muted">Aucun point de vente</p>}
                {c.points_vente.map((pv) => {
                  const pKey = `p-${pv.id}`;
                  return (
                    <PdvBranch
                      key={pv.id}
                      pv={pv}
                      open={expanded[pKey] ?? false}
                      onToggle={() => onToggle(pKey)}
                    />
                  );
                })}
              </div>
            )}
          </article>
        );
      })}
    </div>
  );
}

const ARBRE_PLACEHOLDER = "Filtrer dans l'arborescence (client, PdV, n° série conservateur)...";

function contains(value: string | null | undefined, needle: string) {
  return (value ?? "").toLowerCase().includes(needle);
}

function filterPdv(pv: GrosArbrePdv, needle: string): GrosArbrePdv | null {
  if ([pv.code, pv.nom, pv.adresse, pv.ville_nom].some((v) => contains(v, needle))) return pv;
  const frigos = pv.frigos.filter((f) => contains(f.numero_serie, needle));
  if (frigos.length === 0) return null;
  return {
    ...pv,
    frigos,
    nb_frigos: frigos.length,
    volume_total_litres: frigos.reduce((sum, f) => sum + (f.volume_litres ?? 0), 0),
  };
}

function filterClient(client: GrosArbreClient, needle: string): GrosArbreClient | null {
  if ([client.code, client.raison_sociale, client.responsable, client.telephone].some((v) => contains(v, needle))) {
    return client;
  }
  const points = client.points_vente
    .map((pv) => filterPdv(pv, needle))
    .filter((pv): pv is GrosArbrePdv => pv !== null);
  if (points.length === 0) return null;
  return {
    ...client,
    points_vente: points,
    nb_pdv: points.length,
    nb_frigos: points.reduce((sum, pv) => sum + pv.nb_frigos, 0),
    volume_total_litres: points.reduce((sum, pv) => sum + pv.volume_total_litres, 0),
  };
}

function ArbreToolbar({
  query,
  onQuery,
  onExpand,
  onCollapse,
}: {
  query: string;
  onQuery: (value: string) => void;
  onExpand: () => void;
  onCollapse: () => void;
}) {
  return (
    <div className="arbre-tools">
      <label className="arbre-search">
        <svg viewBox="0 0 24 24" aria-hidden>
          <circle cx="11" cy="11" r="6.5" />
          <path d="M16 16l5 5" />
        </svg>
        <input
          value={query}
          onChange={(e) => onQuery(e.target.value)}
          placeholder={ARBRE_PLACEHOLDER}
          aria-label={ARBRE_PLACEHOLDER}
        />
      </label>
      {query.trim() && (
        <button type="button" className="btn-reset-filters" onClick={() => onQuery("")}>
          Réinitialiser
        </button>
      )}
      <button type="button" className="btn-ghost" onClick={onExpand}>
        Tout déplier
      </button>
      <button type="button" className="btn-ghost" onClick={onCollapse}>
        Tout réduire
      </button>
    </div>
  );
}

export type ArbreGroup = {
  id: string;
  banner?: { kicker: string; title: string };
  clients: GrosArbreClient[];
};

/** Vue arbre clients : recherche, tout déplier, tout réduire. */
export function ClientArbres({
  groups,
  empty = "Aucun client.",
}: {
  groups: ArbreGroup[];
  empty?: string;
}) {
  const [query, setQuery] = useState("");
  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const hadQuery = useRef(false);
  const needle = query.trim().toLowerCase();

  const shown = useMemo(
    () =>
      groups
        .map((group) => {
          if (!needle) return group;
          const bannerHit =
            contains(group.banner?.kicker, needle) || contains(group.banner?.title, needle);
          if (bannerHit) return group;
          return {
            ...group,
            clients: group.clients
              .map((client) => filterClient(client, needle))
              .filter((client): client is GrosArbreClient => client !== null),
          };
        })
        .filter((group) => group.clients.length > 0 || (!needle && groups.length > 0)),
    [groups, needle],
  );

  useEffect(() => {
    const active = needle.length > 0;
    if (active && !hadQuery.current) {
      setExpanded((prev) => {
        const next = { ...prev };
        for (const group of shown) {
          for (const client of group.clients) {
            next[`c-${client.id}`] = true;
            for (const pv of client.points_vente) next[`p-${pv.id}`] = true;
          }
        }
        return next;
      });
    }
    hadQuery.current = active;
  }, [needle, shown]);

  function paint(open: boolean) {
    const next: Record<string, boolean> = {};
    for (const group of groups) {
      for (const client of group.clients) {
        next[`c-${client.id}`] = open;
        for (const pv of client.points_vente) next[`p-${pv.id}`] = open;
      }
    }
    setExpanded(next);
  }

  function toggle(key: string, fallback: boolean) {
    setExpanded((prev) => ({ ...prev, [key]: !(key in prev ? prev[key] : fallback) }));
  }

  const visible = needle ? shown.filter((group) => group.clients.length > 0) : shown;

  return (
    <div className="arbre">
      <ArbreToolbar
        query={query}
        onQuery={setQuery}
        onExpand={() => paint(true)}
        onCollapse={() => paint(false)}
      />
      {groups.length === 0 && <p className="empty-hint padded">{empty}</p>}
      {groups.length > 0 && visible.length === 0 && (
        <p className="empty-hint padded">Aucun résultat dans l'arborescence.</p>
      )}
      {visible.map((group) => (
        <ClientForest
          key={group.id}
          banner={group.banner}
          clients={group.clients}
          expanded={expanded}
          onToggle={(key) => {
            const client = group.clients.find((c) => key === `c-${c.id}`);
            const index = client ? group.clients.indexOf(client) : -1;
            toggle(key, key.startsWith("c-") ? index === 0 : false);
          }}
        />
      ))}
    </div>
  );
}

/** Vue arbre des points de vente : même barre de recherche et de dépliage. */
export function PdvArbre({
  pdvs,
  empty = "Aucun point de vente.",
}: {
  pdvs: GrosArbrePdv[];
  empty?: string;
}) {
  const [query, setQuery] = useState("");
  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const hadQuery = useRef(false);
  const needle = query.trim().toLowerCase();
  const shown = useMemo(
    () =>
      needle
        ? pdvs.map((pv) => filterPdv(pv, needle)).filter((pv): pv is GrosArbrePdv => pv !== null)
        : pdvs,
    [pdvs, needle],
  );

  useEffect(() => {
    const active = needle.length > 0;
    if (active && !hadQuery.current) {
      setExpanded((prev) => {
        const next = { ...prev };
        for (const pv of shown) next[`p-${pv.id}`] = true;
        return next;
      });
    }
    hadQuery.current = active;
  }, [needle, shown]);

  function paint(open: boolean) {
    const next: Record<string, boolean> = {};
    for (const pv of pdvs) next[`p-${pv.id}`] = open;
    setExpanded(next);
  }

  return (
    <div className="arbre">
      <ArbreToolbar
        query={query}
        onQuery={setQuery}
        onExpand={() => paint(true)}
        onCollapse={() => paint(false)}
      />
      {pdvs.length === 0 && <p className="empty-hint padded">{empty}</p>}
      {pdvs.length > 0 && shown.length === 0 && (
        <p className="empty-hint padded">Aucun résultat dans l'arborescence.</p>
      )}
      <div className="forest">
        {shown.map((pv) => (
          <PdvBranch
            key={pv.id}
            pv={pv}
            villeNom={pv.ville_nom}
            open={expanded[`p-${pv.id}`] ?? false}
            onToggle={() =>
              setExpanded((prev) => ({ ...prev, [`p-${pv.id}`]: !(prev[`p-${pv.id}`] ?? false) }))
            }
          />
        ))}
      </div>
    </div>
  );
}
