import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  GrosArbreNode,
  RevendeurGros,
  Ville,
  Zone,
  createRevendeurGros,
  deleteRevendeurGros,
  fetchDelegations,
  fetchGouvernorats,
  fetchRevendeursGros,
  fetchRevendeursGrosArbre,
  fetchVilles,
  fetchZones,
  patchRevendeurGros,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

const empty = {
  code: "",
  raison_sociale: "",
  matricule_fiscal: "",
  telephone: "",
  email: "",
  adresse: "",
  actif: true,
};

type ViewMode = "table" | "arbre";

export function RevendeursGrosPage() {
  const { token, canWriteSociete } = useSession();
  const [rows, setRows] = useState<RevendeurGros[]>([]);
  const [arbre, setArbre] = useState<GrosArbreNode[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [q, setQ] = useState("");
  const [actifF, setActifF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<RevendeurGros | null>(null);
  const [form, setForm] = useState(empty);

  const filters = useMemo(
    () => ({
      actif: actifF || undefined,
      zone_id: zoneF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
    }),
    [actifF, zoneF, gouvF, delF, villeF]
  );

  async function reload() {
    const [r, a, z, gv, d, v] = await Promise.all([
      fetchRevendeursGros(token, filters),
      fetchRevendeursGrosArbre(token, filters),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
      fetchVilles(token).catch(() => [] as Ville[]),
    ]);
    setRows(r);
    setArbre(a);
    setZones(z.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    setVilles(v);
  }

  useEffect(() => {
    if (!canWriteSociete) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canWriteSociete, filters]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.raison_sociale, r.telephone, r.email]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q]);

  const arbreFiltered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return arbre;
    return arbre.filter((g) =>
      [g.code, g.raison_sociale].some((v) => v.toLowerCase().includes(needle))
    );
  }, [arbre, q]);

  const totauxFiltres = useMemo(() => {
    const source = view === "arbre" ? arbreFiltered : filtered;
    return {
      n: source.length,
      clients: source.reduce((s, r) => s + (r.nb_clients ?? 0), 0),
      frigos: source.reduce((s, r) => s + (r.nb_frigos ?? 0), 0),
      litres: source.reduce((s, r) => s + (r.volume_total_litres ?? 0), 0),
    };
  }, [view, filtered, arbreFiltered]);

  const delsFiltered = useMemo(
    () => dels.filter((d) => !gouvF || d.gouvernorat_id === gouvF),
    [dels, gouvF]
  );
  const villesFiltered = useMemo(
    () =>
      villes.filter((v) => {
        if (delF && v.delegation_id !== delF) return false;
        if (zoneF && (v.zone_id ?? "") !== zoneF) return false;
        if (gouvF) {
          const del = dels.find((d) => d.id === v.delegation_id);
          if (del && del.gouvernorat_id !== gouvF) return false;
        }
        return true;
      }),
    [villes, dels, gouvF, delF, zoneF]
  );

  function toggle(key: string) {
    setExpanded((prev) => ({ ...prev, [key]: !prev[key] }));
  }

  function openCreate() {
    setEditing(null);
    setForm(empty);
    setOpen(true);
  }

  function openEdit(r: RevendeurGros) {
    setEditing(r);
    setForm({
      code: r.code,
      raison_sociale: r.raison_sociale,
      matricule_fiscal: r.matricule_fiscal ?? "",
      telephone: r.telephone ?? "",
      email: r.email ?? "",
      adresse: r.adresse ?? "",
      actif: r.actif,
    });
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        await patchRevendeurGros(token, editing.id, {
          raison_sociale: form.raison_sociale,
          matricule_fiscal: form.matricule_fiscal || null,
          telephone: form.telephone || null,
          email: form.email || null,
          adresse: form.adresse || null,
          actif: form.actif,
        });
      } else {
        await createRevendeurGros(token, {
          code: form.code,
          raison_sociale: form.raison_sociale,
          matricule_fiscal: form.matricule_fiscal || null,
          telephone: form.telephone || null,
          email: form.email || null,
          adresse: form.adresse || null,
        });
      }
      setOpen(false);
      setEditing(null);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(r: RevendeurGros) {
    if (!confirm(`Supprimer (désactiver) ${r.code} ?`)) return;
    try {
      await deleteRevendeurGros(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  if (!canWriteSociete) {
    return <p className="empty-hint padded">Réservé à la société.</p>;
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Société</p>
          <h2>Revendeurs gros</h2>
          <p className="lede">CRUD des partenaires grossistes du réseau.</p>
        </div>
        <div className="row-actions">
          <div className="tab-bar" role="tablist" aria-label="Vue">
            <button
              type="button"
              role="tab"
              className={view === "table" ? "tab active" : "tab"}
              aria-selected={view === "table"}
              onClick={() => setView("table")}
            >
              Tableau
            </button>
            <button
              type="button"
              role="tab"
              className={view === "arbre" ? "tab active" : "tab"}
              aria-selected={view === "arbre"}
              onClick={() => setView("arbre")}
            >
              Arbre
            </button>
          </div>
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau gros
          </button>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={view === "table" ? filtered.length : arbreFiltered.length}
        resultLabel="revendeurs"
      >
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Code, nom…" />
        </FilterField>
        <FilterField label="Actif">
          <select value={actifF} onChange={(e) => setActifF(e.target.value)}>
            <option value="">Tous</option>
            <option value="1">Oui</option>
            <option value="0">Non</option>
          </select>
        </FilterField>
        <FilterField label="Zone">
          <select value={zoneF} onChange={(e) => setZoneF(e.target.value)}>
            <option value="">Toutes</option>
            {zones.map((z) => (
              <option key={z.id} value={z.id}>
                {z.code} — {z.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Gouvernorat">
          <select
            value={gouvF}
            onChange={(e) => {
              setGouvF(e.target.value);
              setDelF("");
              setVilleF("");
            }}
          >
            <option value="">Tous</option>
            {gouv.map((g) => (
              <option key={g.id} value={g.id}>
                {g.code} — {g.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Délégation">
          <select
            value={delF}
            onChange={(e) => {
              setDelF(e.target.value);
              setVilleF("");
            }}
          >
            <option value="">Toutes</option>
            {delsFiltered.map((d) => (
              <option key={d.id} value={d.id}>
                {d.code} — {d.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Ville">
          <select value={villeF} onChange={(e) => setVilleF(e.target.value)}>
            <option value="">Toutes</option>
            {villesFiltered.map((v) => (
              <option key={v.id} value={v.id}>
                {v.code} — {v.nom}
              </option>
            ))}
          </select>
        </FilterField>
      </FilterBar>

      <p className="banner muted" style={{ marginTop: 0 }}>
        {totauxFiltres.n} revendeur{totauxFiltres.n > 1 ? "s" : ""} ·{" "}
        {totauxFiltres.clients.toLocaleString("fr-TN")} client
        {totauxFiltres.clients > 1 ? "s" : ""} ·{" "}
        {totauxFiltres.frigos.toLocaleString("fr-TN")} frigo
        {totauxFiltres.frigos > 1 ? "s" : ""} ·{" "}
        {totauxFiltres.litres.toLocaleString("fr-TN")} L
      </p>

      {view === "table" ? (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Raison sociale</th>
                <th>Clients</th>
                <th>Frigos</th>
                <th>Volume (L)</th>
                <th>Téléphone</th>
                <th>Email</th>
                <th>Actif</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.raison_sociale}</td>
                  <td className="mono">{r.nb_clients ?? 0}</td>
                  <td className="mono">{r.nb_frigos ?? 0}</td>
                  <td className="mono">
                    {(r.volume_total_litres ?? 0).toLocaleString("fr-TN")}
                  </td>
                  <td>{r.telephone ?? "—"}</td>
                  <td>{r.email ?? "—"}</td>
                  <td>{r.actif ? "Oui" : "Non"}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link ico-edit" onClick={() => openEdit(r)}>
                      Modifier
                    </button>
                    <button type="button" className="btn-link danger" onClick={() => onDelete(r)}>
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {filtered.length === 0 && <p className="empty-hint padded">Aucun revendeur gros.</p>}
        </div>
      ) : (
        <div className="tree-panel">
          {arbreFiltered.length === 0 && (
            <p className="empty-hint padded">Aucun revendeur gros.</p>
          )}
          <ul className="tree-root">
            {arbreFiltered.map((g) => {
              const gKey = `g-${g.id}`;
              const gOpen = expanded[gKey] ?? true;
              return (
                <li key={g.id} className="tree-node">
                  <button
                    type="button"
                    className="tree-toggle"
                    onClick={() => toggle(gKey)}
                    aria-expanded={gOpen}
                  >
                    <span className="tree-caret">{gOpen ? "▾" : "▸"}</span>
                    <strong>
                      {g.code} — {g.raison_sociale}
                    </strong>
                    <span className="muted">
                      {" "}
                      · {g.nb_clients} client{g.nb_clients > 1 ? "s" : ""} · {g.nb_pdv}{" "}
                      PdV · {g.nb_frigos} frigo{g.nb_frigos > 1 ? "s" : ""} ·{" "}
                      {(g.volume_total_litres ?? 0).toLocaleString("fr-TN")} L
                      {!g.actif ? " · inactif" : ""}
                    </span>
                  </button>
                  {gOpen && (
                    <ul className="tree-children">
                      {g.clients.map((c) => {
                        const cKey = `c-${c.id}-${g.id}`;
                        const cOpen = expanded[cKey] ?? true;
                        return (
                          <li key={cKey} className="tree-node">
                            <button
                              type="button"
                              className="tree-toggle"
                              onClick={() => toggle(cKey)}
                              aria-expanded={cOpen}
                            >
                              <span className="tree-caret">{cOpen ? "▾" : "▸"}</span>
                              <span>
                                Client {c.code} — {c.raison_sociale}
                              </span>
                              <span className="muted">
                                {" "}
                                · {c.nb_pdv ?? c.points_vente.length} PdV ·{" "}
                                {c.nb_frigos ??
                                  c.points_vente.reduce((s, p) => s + p.frigos.length, 0)}{" "}
                                frigo
                                {(c.nb_frigos ?? 0) > 1 ? "s" : ""} ·{" "}
                                {(
                                  c.volume_total_litres ??
                                  c.points_vente.reduce(
                                    (s, p) =>
                                      s +
                                      p.frigos.reduce((a, f) => a + (f.volume_litres ?? 0), 0),
                                    0
                                  )
                                ).toLocaleString("fr-TN")}{" "}
                                L
                              </span>
                            </button>
                            {cOpen && (
                              <ul className="tree-children">
                                {c.points_vente.map((pv) => {
                                  const pKey = `p-${pv.id}`;
                                  const pOpen = expanded[pKey] ?? true;
                                  return (
                                    <li key={pv.id} className="tree-node">
                                      <button
                                        type="button"
                                        className="tree-toggle"
                                        onClick={() => toggle(pKey)}
                                        aria-expanded={pOpen}
                                      >
                                        <span className="tree-caret">{pOpen ? "▾" : "▸"}</span>
                                        <span>
                                          PdV {pv.code} — {pv.nom}
                                        </span>
                                        <span className="muted">
                                          {" "}
                                          · {pv.nb_frigos ?? pv.frigos.length} frigo
                                          {(pv.nb_frigos ?? pv.frigos.length) > 1 ? "s" : ""} ·{" "}
                                          {(
                                            pv.volume_total_litres ??
                                            pv.frigos.reduce(
                                              (s, f) => s + (f.volume_litres ?? 0),
                                              0
                                            )
                                          ).toLocaleString("fr-TN")}{" "}
                                          L
                                        </span>
                                      </button>
                                      {pOpen && (
                                        <ul className="tree-children tree-leaves">
                                          {pv.frigos.length === 0 && (
                                            <li className="muted">Aucun frigo affecté</li>
                                          )}
                                          {pv.frigos.map((f) => (
                                            <li key={f.id}>
                                              <span className="mono">{f.numero_serie}</span>
                                              <span className="muted">
                                                {" "}
                                                · {f.etat}
                                                {f.volume_litres != null
                                                  ? ` · ${f.volume_litres} L`
                                                  : ""}
                                              </span>
                                            </li>
                                          ))}
                                        </ul>
                                      )}
                                    </li>
                                  );
                                })}
                                {c.points_vente.length === 0 && (
                                  <li className="muted">Aucun point de vente</li>
                                )}
                              </ul>
                            )}
                          </li>
                        );
                      })}
                      {g.clients.length === 0 && (
                        <li className="muted">Aucun client</li>
                      )}
                    </ul>
                  )}
                </li>
              );
            })}
          </ul>
        </div>
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>{editing ? "Modifier le gros" : "Nouveau revendeur gros"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                Code
                <input
                  required
                  value={form.code}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              </label>
            )}
            <label>
              Raison sociale
              <input
                required
                value={form.raison_sociale}
                onChange={(e) => setForm({ ...form, raison_sociale: e.target.value })}
              />
            </label>
            <label>
              Matricule fiscal
              <input
                value={form.matricule_fiscal}
                onChange={(e) => setForm({ ...form, matricule_fiscal: e.target.value })}
              />
            </label>
            <label>
              Téléphone
              <input
                value={form.telephone}
                onChange={(e) => setForm({ ...form, telephone: e.target.value })}
              />
            </label>
            <label>
              Email
              <input
                value={form.email}
                onChange={(e) => setForm({ ...form, email: e.target.value })}
              />
            </label>
            <label>
              Adresse
              <input
                value={form.adresse}
                onChange={(e) => setForm({ ...form, adresse: e.target.value })}
              />
            </label>
            {editing && (
              <label className="check-row">
                <input
                  type="checkbox"
                  checked={form.actif}
                  onChange={(e) => setForm({ ...form, actif: e.target.checked })}
                />
                Actif
              </label>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
