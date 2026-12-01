import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  GrosArbrePdv,
  PointVente,
  RevendeurDetaille,
  RevendeurGros,
  Ville,
  Zone,
  createPointVente,
  deletePointVente,
  fetchClients,
  fetchDelegations,
  fetchGouvernorats,
  fetchPointsVente,
  fetchPointsVenteArbre,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  patchPointVente,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { PhotoSlots, SLOTS_PDV } from "../components/PhotoSlots";
import { useSession } from "../session";

const TYPES = ["EPICERIE", "SUPERETTE", "SUPERMARCHE", "GRANDE_SURFACE", "AUTRE"];

const emptyForm = {
  code: "",
  nom: "",
  type_point_vente: "EPICERIE",
  ville_id: "",
  revendeur_detaille_id: "",
  adresse: "",
  telephone: "",
  lon: "",
  lat: "",
  actif: true,
};

type ViewMode = "table" | "arbre";

export function PointsVentePage() {
  const { token, canWriteReseau, canWriteSociete } = useSession();
  const [rows, setRows] = useState<PointVente[]>([]);
  const [arbre, setArbre] = useState<GrosArbrePdv[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<PointVente | null>(null);
  const [q, setQ] = useState("");
  const [typeF, setTypeF] = useState("");
  const [clientF, setClientF] = useState("");
  const [grosF, setGrosF] = useState("");
  const [actifF, setActifF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [expanded, setExpanded] = useState<Record<string, boolean>>({});
  const [form, setForm] = useState(emptyForm);

  const filters = useMemo(
    () => ({
      actif: actifF || undefined,
      type_point_vente: typeF || undefined,
      revendeur_detaille_id: clientF || undefined,
      revendeur_gros_id: grosF || undefined,
      zone_id: zoneF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
    }),
    [actifF, typeF, clientF, grosF, zoneF, gouvF, delF, villeF]
  );

  async function reload() {
    const [pv, a, v, c, g, z, gv, d] = await Promise.all([
      fetchPointsVente(token, filters),
      fetchPointsVenteArbre(token, filters),
      fetchVilles(token),
      fetchClients(token),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
    ]);
    setRows(pv);
    setArbre(a);
    setVilles(v);
    setClients(c);
    setGrosList(g.filter((x) => x.actif !== false));
    setZones(z.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, filters]);

  const villeNom = (id: string) => villes.find((v) => v.id === id)?.nom ?? id.slice(0, 8);
  const clientNom = (id: string) =>
    clients.find((c) => c.id === id)?.raison_sociale ?? id.slice(0, 8);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.nom, r.adresse, villeNom(r.ville_id), clientNom(r.revendeur_detaille_id)]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q, villes, clients]);

  const arbreFiltered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return arbre;
    return arbre.filter((pv) =>
      [pv.code, pv.nom].some((v) => v.toLowerCase().includes(needle))
    );
  }, [arbre, q]);

  const totauxFiltres = useMemo(() => {
    const source = view === "arbre" ? arbreFiltered : filtered;
    return {
      n: source.length,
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
  const clientsFiltered = useMemo(
    () => clients.filter((c) => !grosF || c.revendeur_gros_id === grosF),
    [clients, grosF]
  );

  function toggle(key: string) {
    setExpanded((prev) => ({ ...prev, [key]: !(prev[key] ?? true) }));
  }

  function openCreate() {
    setEditing(null);
    setForm(emptyForm);
    setOpen(true);
  }

  function openEdit(pv: PointVente) {
    setEditing(pv);
    setForm({
      code: pv.code,
      nom: pv.nom,
      type_point_vente: pv.type_point_vente,
      ville_id: pv.ville_id,
      revendeur_detaille_id: pv.revendeur_detaille_id,
      adresse: pv.adresse ?? "",
      telephone: pv.telephone ?? "",
      lon: pv.position?.lon != null ? String(pv.position.lon) : "",
      lat: pv.position?.lat != null ? String(pv.position.lat) : "",
      actif: pv.actif,
    });
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        const body: Record<string, unknown> = {
          nom: form.nom,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          actif: form.actif,
          version: editing.version,
        };
        if (form.lon && form.lat) {
          body.position = { lon: Number(form.lon), lat: Number(form.lat) };
        }
        await patchPointVente(token, editing.id, body);
      } else {
        const body: Record<string, unknown> = {
          code: form.code,
          nom: form.nom,
          type_point_vente: form.type_point_vente,
          ville_id: form.ville_id,
          revendeur_detaille_id: form.revendeur_detaille_id,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
        };
        if (form.lon && form.lat) {
          body.position = { lon: Number(form.lon), lat: Number(form.lat) };
        }
        await createPointVente(token, body);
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

  async function onDelete(pv: PointVente) {
    if (!canWriteReseau) return;
    if (!confirm(`Supprimer (désactiver) le PdV ${pv.code} ?`)) return;
    try {
      await deletePointVente(token, pv.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Réseau</p>
          <h2>Points de vente</h2>
          <p className="lede">PdV par client — gérés par le revendeur gros.</p>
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
              Nouveau PdV
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={view === "table" ? filtered.length : arbreFiltered.length}
        resultLabel="PdV"
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom, ville…"
          />
        </FilterField>
        <FilterField label="Type">
          <select value={typeF} onChange={(e) => setTypeF(e.target.value)}>
            <option value="">Tous</option>
            {TYPES.map((t) => (
              <option key={t} value={t}>
                {t}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Actif">
          <select value={actifF} onChange={(e) => setActifF(e.target.value)}>
            <option value="">Tous</option>
            <option value="1">Oui</option>
            <option value="0">Non</option>
          </select>
        </FilterField>
        {canWriteSociete && (
          <FilterField label="Revendeur gros">
            <select
              value={grosF}
              onChange={(e) => {
                setGrosF(e.target.value);
                setClientF("");
              }}
            >
              <option value="">Tous</option>
              {grosList.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.code} — {g.raison_sociale}
                </option>
              ))}
            </select>
          </FilterField>
        )}
        <FilterField label="Client">
          <select value={clientF} onChange={(e) => setClientF(e.target.value)}>
            <option value="">Tous</option>
            {clientsFiltered.map((c) => (
              <option key={c.id} value={c.id}>
                {c.raison_sociale}
              </option>
            ))}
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
        {totauxFiltres.n} PdV · {totauxFiltres.frigos.toLocaleString("fr-TN")} frigo
        {totauxFiltres.frigos > 1 ? "s" : ""} · {totauxFiltres.litres.toLocaleString("fr-TN")} L
      </p>

      {view === "table" ? (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Type</th>
                <th>Frigos</th>
                <th>Volume (L)</th>
                <th>Ville</th>
                <th>Client</th>
                <th>Actif</th>
                {canWriteReseau && <th>Actions</th>}
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{r.type_point_vente}</td>
                  <td className="mono">{r.nb_frigos ?? 0}</td>
                  <td className="mono">
                    {(r.volume_total_litres ?? 0).toLocaleString("fr-TN")}
                  </td>
                  <td>{villeNom(r.ville_id)}</td>
                  <td>{clientNom(r.revendeur_detaille_id)}</td>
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
          {filtered.length === 0 && <p className="empty-hint padded">Aucun point de vente.</p>}
        </div>
      ) : (
        <div className="tree-panel">
          {arbreFiltered.length === 0 && (
            <p className="empty-hint padded">Aucun point de vente.</p>
          )}
          <ul className="tree-root">
            {arbreFiltered.map((pv) => {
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
                    <strong>
                      {pv.code} — {pv.nom}
                    </strong>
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
              <h3>{editing ? "Modifier le PdV" : "Nouveau point de vente"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <>
                <label>
                  Code
                  <input
                    required
                    value={form.code}
                    onChange={(e) => setForm({ ...form, code: e.target.value })}
                  />
                </label>
                <label>
                  Type
                  <select
                    value={form.type_point_vente}
                    onChange={(e) => setForm({ ...form, type_point_vente: e.target.value })}
                  >
                    {TYPES.map((t) => (
                      <option key={t} value={t}>
                        {t}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Ville
                  <select
                    required
                    value={form.ville_id}
                    onChange={(e) => setForm({ ...form, ville_id: e.target.value })}
                  >
                    <option value="">Choisir…</option>
                    {villes.map((v) => (
                      <option key={v.id} value={v.id}>
                        {v.nom} ({v.code})
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Client détaillant
                  <select
                    required
                    value={form.revendeur_detaille_id}
                    onChange={(e) =>
                      setForm({ ...form, revendeur_detaille_id: e.target.value })
                    }
                  >
                    <option value="">Choisir…</option>
                    {clients.map((c) => (
                      <option key={c.id} value={c.id}>
                        {c.raison_sociale}
                      </option>
                    ))}
                  </select>
                </label>
              </>
            )}
            <label>
              Nom
              <input
                required
                value={form.nom}
                onChange={(e) => setForm({ ...form, nom: e.target.value })}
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
            <div className="form-row">
              <label>
                Longitude
                <input
                  value={form.lon}
                  onChange={(e) => setForm({ ...form, lon: e.target.value })}
                />
              </label>
              <label>
                Latitude
                <input
                  value={form.lat}
                  onChange={(e) => setForm({ ...form, lat: e.target.value })}
                />
              </label>
            </div>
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
            {editing && (
              <PhotoSlots
                link={{ point_vente_id: editing.id }}
                slots={SLOTS_PDV}
                readOnly={!canWriteReseau}
              />
            )}
          </form>
        </div>
      )}
    </div>
  );
}
