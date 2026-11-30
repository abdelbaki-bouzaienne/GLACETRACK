import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  Ville,
  Zone,
  createDelegation,
  createGouvernorat,
  createVille,
  createZone,
  deleteDelegation,
  deleteGouvernorat,
  deleteVille,
  deleteZone,
  fetchDelegations,
  fetchGouvernorats,
  fetchVilles,
  fetchZones,
  patchDelegation,
  patchGouvernorat,
  patchVille,
  patchZone,
  syncTnGeo,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

type Tab = "gouvernorats" | "delegations" | "villes" | "zones";

export function ReferentielsPage() {
  const { token, canAdmin } = useSession();
  const [tab, setTab] = useState<Tab>("gouvernorats");
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [info, setInfo] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [q, setQ] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [open, setOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [form, setForm] = useState({
    code: "",
    nom: "",
    description: "",
    gouvernorat_id: "",
    delegation_id: "",
    zone_id: "",
    actif: true,
  });

  async function reload() {
    const [z, g, d, v] = await Promise.all([
      fetchZones(token),
      fetchGouvernorats(token),
      fetchDelegations(token),
      fetchVilles(token),
    ]);
    setZones(z);
    setGouv(g);
    setDels(d);
    setVilles(v);
  }

  useEffect(() => {
    if (!canAdmin) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canAdmin]);

  const gouvNom = (id: string) => gouv.find((x) => x.id === id)?.nom ?? id.slice(0, 8);
  const delNom = (id: string) => dels.find((x) => x.id === id)?.nom ?? id.slice(0, 8);
  const zoneNom = (id: string | null | undefined) =>
    id ? zones.find((x) => x.id === id)?.nom ?? id.slice(0, 8) : "—";

  const filteredGouv = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return gouv.filter(
      (r) => !needle || `${r.code} ${r.nom}`.toLowerCase().includes(needle)
    );
  }, [gouv, q]);

  const filteredDels = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return dels.filter((r) => {
      if (gouvF && r.gouvernorat_id !== gouvF) return false;
      if (!needle) return true;
      return `${r.code} ${r.nom} ${gouvNom(r.gouvernorat_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [dels, q, gouvF, gouv]);

  const filteredVilles = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return villes.filter((r) => {
      const del = dels.find((d) => d.id === r.delegation_id);
      if (delF && r.delegation_id !== delF) return false;
      if (gouvF && del && del.gouvernorat_id !== gouvF) return false;
      if (!needle) return true;
      return `${r.code} ${r.nom} ${delNom(r.delegation_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [villes, q, gouvF, delF, dels]);

  const filteredZones = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return zones.filter(
      (r) =>
        !needle ||
        `${r.code} ${r.nom} ${r.description ?? ""}`.toLowerCase().includes(needle)
    );
  }, [zones, q]);

  function resetForm() {
    setForm({
      code: "",
      nom: "",
      description: "",
      gouvernorat_id: gouvF || "",
      delegation_id: delF || "",
      zone_id: zones[0]?.id ?? "",
      actif: true,
    });
    setEditingId(null);
  }

  function openCreate() {
    resetForm();
    setOpen(true);
  }

  function openEditGouv(r: Gouvernorat) {
    setEditingId(r.id);
    setForm((f) => ({ ...f, code: r.code, nom: r.nom }));
    setOpen(true);
  }

  function openEditDel(r: Delegation) {
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      gouvernorat_id: r.gouvernorat_id,
    }));
    setOpen(true);
  }

  function openEditVille(r: Ville) {
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      delegation_id: r.delegation_id,
      zone_id: r.zone_id ?? "",
    }));
    setOpen(true);
  }

  function openEditZone(r: Zone) {
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      description: r.description ?? "",
      actif: r.actif !== false,
    }));
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (tab === "gouvernorats") {
        if (editingId) {
          await patchGouvernorat(token, editingId, {
            code: form.code,
            nom: form.nom,
          });
        } else {
          await createGouvernorat(token, { code: form.code, nom: form.nom });
        }
      } else if (tab === "delegations") {
        if (editingId) {
          await patchDelegation(token, editingId, {
            code: form.code,
            nom: form.nom,
            gouvernorat_id: form.gouvernorat_id,
          });
        } else {
          await createDelegation(token, {
            code: form.code,
            nom: form.nom,
            gouvernorat_id: form.gouvernorat_id,
          });
        }
      } else if (tab === "villes") {
        if (editingId) {
          await patchVille(token, editingId, {
            code: form.code,
            nom: form.nom,
            delegation_id: form.delegation_id,
          });
        } else {
          await createVille(token, {
            code: form.code,
            nom: form.nom,
            delegation_id: form.delegation_id,
            zone_id: form.zone_id,
            motif: "Création admin référentiels",
          });
        }
      } else if (tab === "zones") {
        if (editingId) {
          await patchZone(token, editingId, {
            nom: form.nom,
            description: form.description || null,
            actif: form.actif,
          });
        } else {
          await createZone(token, {
            code: form.code,
            nom: form.nom,
            description: form.description || null,
          });
        }
      }
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(id: string) {
    if (!confirm("Supprimer cet élément ?")) return;
    setError(null);
    try {
      if (tab === "gouvernorats") await deleteGouvernorat(token, id);
      else if (tab === "delegations") await deleteDelegation(token, id);
      else if (tab === "villes") await deleteVille(token, id);
      else await deleteZone(token, id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  async function onSync(scope: "gouvernorats" | "delegations" | "imadas") {
    setBusy(true);
    setError(null);
    setInfo(null);
    try {
      const body: { scope: string; zone_id?: string } = { scope };
      if (scope === "imadas") {
        const zoneActive = zones.find((z) => z.actif !== false) ?? zones[0];
        if (!zoneActive) throw new Error("Créez d'abord une zone commerciale");
        body.zone_id = zoneActive.id;
      }
      const res = await syncTnGeo(token, body);
      setInfo(
        `Sync ${scope} : ${JSON.stringify(res)}`
      );
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Sync tn_geo impossible");
    } finally {
      setBusy(false);
    }
  }

  if (!canAdmin) {
    return (
      <div className="page">
        <p className="error">Accès réservé à l’admin société.</p>
      </div>
    );
  }

  const tabs: { id: Tab; label: string; count: number }[] = [
    { id: "gouvernorats", label: "Gouvernorats", count: gouv.length },
    { id: "delegations", label: "Délégations", count: dels.length },
    { id: "villes", label: "Villes / imadas", count: villes.length },
    { id: "zones", label: "Zones", count: zones.length },
  ];

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Administration</p>
          <h2>Référentiels géographiques</h2>
          <p className="lede">
            CRUD gouvernorats, délégations, villes (tn_geo / INS) et zones commerciales.
          </p>
        </div>
        <div className="row-actions">
          <button
            type="button"
            className="btn-text"
            disabled={busy}
            onClick={() => onSync("gouvernorats")}
          >
            Sync tn_geo gouvernorats
          </button>
          <button
            type="button"
            className="btn-text"
            disabled={busy}
            onClick={() => onSync("delegations")}
          >
            Sync délégations
          </button>
          <button
            type="button"
            className="btn-text"
            disabled={busy}
            onClick={() => onSync("imadas")}
          >
            Sync imadas→villes
          </button>
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau
          </button>
        </div>
      </header>

      {error && <div className="error banner">{error}</div>}
      {info && <div className="banner muted">{info}</div>}

      <div className="tab-bar" role="tablist">
        {tabs.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={tab === t.id}
            className={tab === t.id ? "tab active" : "tab"}
            onClick={() => {
              setTab(t.id);
              setQ("");
              setOpen(false);
            }}
          >
            {t.label} <span className="muted">({t.count})</span>
          </button>
        ))}
      </div>

      <FilterBar
        resultCount={
          tab === "gouvernorats"
            ? filteredGouv.length
            : tab === "delegations"
              ? filteredDels.length
              : tab === "villes"
                ? filteredVilles.length
                : filteredZones.length
        }
        resultLabel={tab}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom…"
          />
        </FilterField>
        {(tab === "delegations" || tab === "villes") && (
          <FilterField label="Gouvernorat">
            <select value={gouvF} onChange={(e) => setGouvF(e.target.value)}>
              <option value="">Tous</option>
              {gouv.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.code} — {g.nom}
                </option>
              ))}
            </select>
          </FilterField>
        )}
        {tab === "villes" && (
          <FilterField label="Délégation">
            <select value={delF} onChange={(e) => setDelF(e.target.value)}>
              <option value="">Toutes</option>
              {dels
                .filter((d) => !gouvF || d.gouvernorat_id === gouvF)
                .map((d) => (
                  <option key={d.id} value={d.id}>
                    {d.code} — {d.nom}
                  </option>
                ))}
            </select>
          </FilterField>
        )}
      </FilterBar>

      <div className="table-wrap">
        {tab === "gouvernorats" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredGouv.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditGouv(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "delegations" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Gouvernorat</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredDels.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{gouvNom(r.gouvernorat_id)}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditDel(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "villes" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Délégation</th>
                <th>Zone</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredVilles.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{delNom(r.delegation_id)}</td>
                  <td>{zoneNom(r.zone_id)}</td>
                  <td className="row-actions">
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => openEditVille(r)}
                    >
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "zones" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Description</th>
                <th>Actif</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredZones.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td className="muted">{r.description ?? "—"}</td>
                  <td>{r.actif === false ? "Non" : "Oui"}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditZone(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>
                {editingId ? "Modifier" : "Créer"} — {tab}
              </h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {(tab !== "zones" || !editingId) && (
              <label>
                Code
                <input
                  required
                  disabled={tab === "zones" && Boolean(editingId)}
                  value={form.code}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              </label>
            )}
            <label>
              Nom
              <input
                required
                value={form.nom}
                onChange={(e) => setForm({ ...form, nom: e.target.value })}
              />
            </label>
            {tab === "delegations" && (
              <label>
                Gouvernorat
                <select
                  required
                  value={form.gouvernorat_id}
                  onChange={(e) => setForm({ ...form, gouvernorat_id: e.target.value })}
                >
                  <option value="">Choisir…</option>
                  {gouv.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.code} — {g.nom}
                    </option>
                  ))}
                </select>
              </label>
            )}
            {tab === "villes" && (
              <>
                <label>
                  Délégation
                  <select
                    required
                    value={form.delegation_id}
                    onChange={(e) => setForm({ ...form, delegation_id: e.target.value })}
                  >
                    <option value="">Choisir…</option>
                    {dels.map((d) => (
                      <option key={d.id} value={d.id}>
                        {d.code} — {d.nom}
                      </option>
                    ))}
                  </select>
                </label>
                {!editingId && (
                  <label>
                    Zone commerciale initiale
                    <select
                      required
                      value={form.zone_id}
                      onChange={(e) => setForm({ ...form, zone_id: e.target.value })}
                    >
                      <option value="">Choisir…</option>
                      {zones.map((z) => (
                        <option key={z.id} value={z.id}>
                          {z.code} — {z.nom}
                        </option>
                      ))}
                    </select>
                  </label>
                )}
              </>
            )}
            {tab === "zones" && (
              <>
                <label>
                  Description
                  <input
                    value={form.description}
                    onChange={(e) => setForm({ ...form, description: e.target.value })}
                  />
                </label>
                {editingId && (
                  <label className="check-row">
                    <input
                      type="checkbox"
                      checked={form.actif}
                      onChange={(e) => setForm({ ...form, actif: e.target.checked })}
                    />
                    Zone active
                  </label>
                )}
              </>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Enregistrer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
