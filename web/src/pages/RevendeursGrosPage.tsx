import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  RevendeurGros,
  createRevendeurGros,
  deleteRevendeurGros,
  fetchRevendeursGros,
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

export function RevendeursGrosPage() {
  const { token, canWriteSociete } = useSession();
  const [rows, setRows] = useState<RevendeurGros[]>([]);
  const [q, setQ] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<RevendeurGros | null>(null);
  const [form, setForm] = useState(empty);

  async function reload() {
    setRows(await fetchRevendeursGros(token));
  }

  useEffect(() => {
    if (!canWriteSociete) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canWriteSociete]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.raison_sociale, r.telephone, r.email]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q]);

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
        <button type="button" className="btn-primary" onClick={openCreate}>
          Nouveau gros
        </button>
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar resultCount={filtered.length} resultLabel="revendeurs">
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Code, nom…" />
        </FilterField>
      </FilterBar>
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Code</th>
              <th>Raison sociale</th>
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
                <td>{r.telephone ?? "—"}</td>
                <td>{r.email ?? "—"}</td>
                <td>{r.actif ? "Actif" : "Inactif"}</td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openEdit(r)}>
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
      </div>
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
