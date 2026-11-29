import { FormEvent, useEffect, useState } from "react";
import { RevendeurDetaille, createClient, fetchClients } from "../api";
import { useSession } from "../session";

const empty = {
  code: "",
  raison_sociale: "",
  responsable: "",
  adresse: "",
  telephone: "",
  email: "",
};

export function ClientsPage() {
  const { token, canWriteMaster } = useSession();
  const [rows, setRows] = useState<RevendeurDetaille[]>([]);
  const [form, setForm] = useState(empty);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function reload() {
    setRows(await fetchClients(token));
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createClient(token, {
        code: form.code,
        raison_sociale: form.raison_sociale,
        responsable: form.responsable || null,
        adresse: form.adresse || null,
        telephone: form.telephone || null,
        email: form.email || null,
      });
      setForm(empty);
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Clients</p>
          <h2>Revendeurs détaillants</h2>
          <p className="lede">Commerces rattachés aux points de vente de votre périmètre.</p>
        </div>
        {canWriteMaster && (
          <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
            Nouveau client
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}
      {!canWriteMaster && (
        <p className="hint-bar">Lecture seule — création réservée à la société (RLS).</p>
      )}

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Code</th>
              <th>Raison sociale</th>
              <th>Responsable</th>
              <th>Téléphone</th>
              <th>Statut</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.code}</td>
                <td>{r.raison_sociale}</td>
                <td>{r.responsable ?? "—"}</td>
                <td>{r.telephone ?? "—"}</td>
                <td>{r.actif ? "Actif" : "Inactif"}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 && <p className="empty-hint padded">Aucun client.</p>}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Nouveau client</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Code
              <input
                required
                value={form.code}
                onChange={(e) => setForm({ ...form, code: e.target.value })}
              />
            </label>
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
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
