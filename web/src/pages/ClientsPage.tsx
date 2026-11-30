import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  RevendeurDetaille,
  createClient,
  deleteClient,
  fetchClients,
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

export function ClientsPage() {
  const { token, canWriteReseau } = useSession();
  const [rows, setRows] = useState<RevendeurDetaille[]>([]);
  const [q, setQ] = useState("");
  const [actif, setActif] = useState("");
  const [form, setForm] = useState(empty);
  const [editing, setEditing] = useState<RevendeurDetaille | null>(null);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function reload() {
    setRows(await fetchClients(token));
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (actif === "1" && !r.actif) return false;
      if (actif === "0" && r.actif) return false;
      if (!needle) return true;
      return [r.code, r.raison_sociale, r.responsable, r.telephone, r.email]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle));
    });
  }, [rows, q, actif]);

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
        {canWriteReseau && (
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau client
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar resultCount={filtered.length} resultLabel="clients">
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom, responsable…"
          />
        </FilterField>
        <FilterField label="Statut">
          <select value={actif} onChange={(e) => setActif(e.target.value)}>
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
              <th>Raison sociale</th>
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
                <td>{r.responsable ?? "—"}</td>
                <td>{r.telephone ?? "—"}</td>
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
        {filtered.length === 0 && <p className="empty-hint padded">Aucun client.</p>}
      </div>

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
