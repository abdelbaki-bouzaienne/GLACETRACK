import type { GrosArbreClient, GrosArbrePdv } from "../api";

function litres(n: number) {
  return n.toLocaleString("fr-TN");
}

function Caret({ open }: { open: boolean }) {
  return <span className="forest-caret">{open ? "▾" : "▸"}</span>;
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
      <button type="button" className="btn-text" onClick={onToggle}>
        Détails PdV →
      </button>
      {open && (
        <ul className="forest-frigos">
          {pv.frigos.length === 0 && <li className="muted">Aucun frigo affecté</li>}
          {pv.frigos.map((f) => (
            <li key={f.id}>
              <span className="mono">{f.numero_serie}</span>
              <span className="muted">
                {" "}
                · {f.etat}
                {f.volume_litres != null ? ` · ${f.volume_litres} L` : ""}
              </span>
            </li>
          ))}
        </ul>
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
                {c.nb_pdv} PdV · {c.nb_frigos} frigo{c.nb_frigos > 1 ? "s" : ""} · {litres(c.volume_total_litres)} L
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
