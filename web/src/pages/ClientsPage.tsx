import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  GrosArbreClient,
  RevendeurDetaille,
  RevendeurGros,
  Ville,
  Zone,
  createClient,
  deleteClient,
  fetchClients,
  fetchClientsArbre,
  fetchDelegations,
  fetchGouvernorats,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  patchClient,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

const empty = {
  code: "",
  raison_sociale: "",
  responsable: "",
  adresse: "",
  telephone: "",
  email: "",
  actif: true,
};

type ViewMode = "table" | "arbre";

export function ClientsPage() {
  const { token, canWriteReseau, canWriteSociete } = useSession();
  const [rows, setRows] = useState<RevendeurDetaille[]>([]);
  const [arbre, setArbre] = useState<GrosArbreClient[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [q, setQ] = useState("");
  const [actif, setActif] = useState("");
  const [grosF, setGrosF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const [form, setForm] = useState(empty);
  const [editing, setEditing] = useState<RevendeurDetaille | null>(null);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const filters = useMemo(
    () => ({
      actif: actif || undefined,
      revendeur_gros_id: grosF || undefined,
      zone_id: zoneF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
    }),
    [actif, grosF, zoneF, gouvF, delF, villeF]
  );

  async function reload() {
    const [r, a, g, z, gv, d, v] = await Promise.all([
      fetchClients(token, filters),
      fetchClientsArbre(token, filters),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
      fetchVilles(token).catch(() => [] as Ville[]),
    ]);
    setRows(r);
    setArbre(a);
    setGrosList(g.filter((x) => x.actif !== false));
    setZones(z.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    setVilles(v);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, filters]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.raison_sociale, r.responsable, r.telephone, r.email]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q]);

  const arbreFiltered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return arbre;
    return arbre.filter((c) =>
      [c.code, c.raison_sociale].some((v) => v.toLowerCase().includes(needle))
    );
  }, [arbre, q]);

  const totauxFiltres = useMemo(() => {
    const source = view === "arbre" ? arbreFiltered : filtered;
    return {
      n: source.length,
      pdv: source.reduce((s, r) => s + (r.nb_pdv ?? 0), 0),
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
    setExpanded((prev) => ({ ...prev, [key]: !(prev[key] ?? true) }));
  }

  function openCreate() {
    setEditing(null);
    setForm(empty);
    setOpen(true);
  }

  function openEdit(r: RevendeurDetaille) {
    setEditing(r);
    setForm({
      code: r.code,
      raison_sociale: r.raison_sociale,
      responsable: r.responsable ?? "",
      adresse: r.adresse ?? "",
      telephone: r.telephone ?? "",
      email: r.email ?? "",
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
        await patchClient(token, editing.id, {
          raison_sociale: form.raison_sociale,
          responsable: form.responsable || null,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          email: form.email || null,
          actif: form.actif,
        });
      } else {
        await createClient(token, {
          code: form.code,
          raison_sociale: form.raison_sociale,
          responsable: form.responsable || null,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          email: form.email || null,
        });
      }
      setForm(empty);
      setEditing(null);
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(r: RevendeurDetaille) {
    if (!canWriteReseau) return;
    if (!confirm(`Supprimer (désactiver) le client ${r.code} ?`)) return;
    try {
      await deleteClient(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Clients</p>
          <h2>Revendeurs détaillants</h2>
          <p className="lede">
            Clients du réseau — écriture revendeur gros ; lecture seule pour le responsable société.
          </p>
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
          {canWriteReseau && (
            <button type="button" className="btn-primary" onClick={openCreate}>
              Nouveau client
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={view === "table" ? filtered.length : arbreFiltered.length}
        resultLabel="clients"
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom, responsable…"
          />
        </FilterField>
        <FilterField label="Actif">
          <select value={actif} onChange={(e) => setActif(e.target.value)}>
            <option value="">Tous</option>
            <option value="1">Oui</option>
            <option value="0">Non</option>
          </select>
        </FilterField>
        {canWriteSociete && (
          <FilterField label="Revendeur gros">
            <select value={grosF} onChange={(e) => setGrosF(e.target.value)}>
              <option value="">Tous</option>
              {grosList.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.code} — {g.raison_sociale}
                </option>
              ))}
            </select>
          </FilterField>
        )}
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
        {totauxFiltres.n} client{totauxFiltres.n > 1 ? "s" : ""} ·{" "}
        {totauxFiltres.pdv.toLocaleString("fr-TN")} PdV ·{" "}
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
                <th>PdV</th>
                <th>Frigos</th>
                <th>Volume (L)</th>
                <th>Responsable</th>
                <th>Téléphone</th>
                <th>Statut</th>
                {canWriteReseau && <th>Actions</th>}
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.raison_sociale}</td>
                  <td className="mono">{r.nb_pdv ?? 0}</td>
                  <td className="mono">{r.nb_frigos ?? 0}</td>
                  <td className="mono">
                    {(r.volume_total_litres ?? 0).toLocaleString("fr-TN")}
                  </td>
                  <td>{r.responsable ?? "—"}</td>
                  <td>{r.telephone ?? "—"}</td>
                  <td>{r.actif ? "Actif" : "Inactif"}</td>
                  {canWriteReseau && (
                    <td className="row-actions">
                      <button type="button" className="btn-link ico-edit" onClick={() => openEdit(r)}>
                        Modifier
                      </button>
                      <button type="button" className="btn-link danger" onClick={() => onDelete(r)}>
                        Supprimer
                      </button>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
          {filtered.length === 0 && <p className="empty-hint padded">Aucun client.</p>}
        </div>
      ) : (
        <div className="tree-panel">
          {arbreFiltered.length === 0 && <p className="empty-hint padded">Aucun client.</p>}
          <ul className="tree-root">
            {arbreFiltered.map((c) => {
              const cKey = `c-${c.id}`;
              const cOpen = expanded[cKey] ?? true;
              return (
                <li key={c.id} className="tree-node">
                  <button
                    type="button"
                    className="tree-toggle"
                    onClick={() => toggle(cKey)}
                    aria-expanded={cOpen}
                  >
                    <span className="tree-caret">{cOpen ? "▾" : "▸"}</span>
                    <strong>
                      {c.code} — {c.raison_sociale}
                    </strong>
                    <span className="muted">
                      {" "}
                      · {c.nb_pdv} PdV · {c.nb_frigos} frigo{c.nb_frigos > 1 ? "s" : ""} ·{" "}
                      {(c.volume_total_litres ?? 0).toLocaleString("fr-TN")} L
                      {!c.actif ? " · inactif" : ""}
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
                                · {pv.nb_frigos} frigo{pv.nb_frigos > 1 ? "s" : ""} ·{" "}
                                {(pv.volume_total_litres ?? 0).toLocaleString("fr-TN")} L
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
                                      {f.volume_litres != null ? ` · ${f.volume_litres} L` : ""}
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
          </ul>
        </div>
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le client" : "Nouveau client"}</h3>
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
              Responsable
              <input
                value={form.responsable}
                onChange={(e) => setForm({ ...form, responsable: e.target.value })}
              />
            </label>
            <label>
              Adresse
              <input
                value={form.adresse}
                onChange={(e) => setForm({ ...form, adresse: e.target.value })}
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
                type="email"
                value={form.email}
                onChange={(e) => setForm({ ...form, email: e.target.value })}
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
