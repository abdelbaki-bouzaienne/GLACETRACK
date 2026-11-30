import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  PointVente,
  RevendeurDetaille,
  Ville,
  createPointVente,
  deletePointVente,
  fetchClients,
  fetchPointsVente,
  fetchVilles,
  patchPointVente,
} from "../api";
import { FileUpload } from "../components/FileUpload";
import { FilterBar, FilterField } from "../components/FilterBar";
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

export function PointsVentePage() {
  const { token, canWriteReseau } = useSession();
  const [rows, setRows] = useState<PointVente[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<PointVente | null>(null);
  const [q, setQ] = useState("");
  const [typeF, setTypeF] = useState("");
  const [clientF, setClientF] = useState("");
  const [actifF, setActifF] = useState("");
  const [form, setForm] = useState(emptyForm);

  async function reload() {
    const [pv, v, c] = await Promise.all([
      fetchPointsVente(token),
      fetchVilles(token),
      fetchClients(token),
    ]);
    setRows(pv);
    setVilles(v);
    setClients(c);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const villeNom = (id: string) => villes.find((v) => v.id === id)?.nom ?? id.slice(0, 8);
  const clientNom = (id: string) =>
    clients.find((c) => c.id === id)?.raison_sociale ?? id.slice(0, 8);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (typeF && r.type_point_vente !== typeF) return false;
      if (clientF && r.revendeur_detaille_id !== clientF) return false;
      if (actifF === "1" && !r.actif) return false;
      if (actifF === "0" && r.actif) return false;
      if (!needle) return true;
      return [r.code, r.nom, r.adresse, villeNom(r.ville_id), clientNom(r.revendeur_detaille_id)]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle));
    });
  }, [rows, q, typeF, clientF, actifF, villes, clients]);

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
        {canWriteReseau && (
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau PdV
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar resultCount={filtered.length} resultLabel="PdV">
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
        <FilterField label="Client">
          <select value={clientF} onChange={(e) => setClientF(e.target.value)}>
            <option value="">Tous</option>
            {clients.map((c) => (
              <option key={c.id} value={c.id}>
                {c.raison_sociale}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Actif">
          <select value={actifF} onChange={(e) => setActifF(e.target.value)}>
            <option value="">Tous</option>
            <option value="1">Actifs</option>
            <option value="0">Inactifs</option>
          </select>
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Code</th>
              <th>Nom</th>
              <th>Type</th>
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
                <td>{villeNom(r.ville_id)}</td>
                <td>{clientNom(r.revendeur_detaille_id)}</td>
                <td>{r.actif ? "Actif" : "Inactif"}</td>
                {canWriteReseau && (
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEdit(r)}>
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
              <FileUpload
                categorie="FACADE"
                link={{ point_vente_id: editing.id }}
                label="Photo façade / intérieur"
                readOnly={!canWriteReseau}
              />
            )}
          </form>
        </div>
      )}
    </div>
  );
}
