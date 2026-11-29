import { FormEvent, useEffect, useMemo, useState } from "react";
import { Utilisateur, createUtilisateur, fetchUtilisateurs } from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function TechniciensPage() {
  const { token, canWriteSociete } = useSession();
  const [rows, setRows] = useState<Utilisateur[]>([]);
  const [q, setQ] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({
    identifiant: "",
    nom_complet: "",
    mot_de_passe: "",
  });

  async function reload() {
    const all = await fetchUtilisateurs(token);
    setRows(all.filter((u) => u.profil === "TECHNICIEN"));
  }

  useEffect(() => {
    if (!canWriteSociete) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canWriteSociete]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.identifiant, r.nom_complet].some((v) => v.toLowerCase().includes(needle))
    );
  }, [rows, q]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createUtilisateur(token, {
        identifiant: form.identifiant,
        nom_complet: form.nom_complet,
        profil: "TECHNICIEN",
        mot_de_passe: form.mot_de_passe,
      });
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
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
          <h2>Techniciens</h2>
          <p className="lede">Comptes techniciens pour interventions maintenance.</p>
        </div>
        <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
          Nouveau technicien
        </button>
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar resultCount={filtered.length} resultLabel="techniciens">
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Identifiant, nom…" />
        </FilterField>
      </FilterBar>
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Identifiant</th>
              <th>Nom</th>
              <th>Actif</th>
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.identifiant}</td>
                <td>{r.nom_complet}</td>
                <td>{r.actif === false ? "Inactif" : "Actif"}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucun technicien.</p>}
      </div>
      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>Nouveau technicien</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Identifiant
              <input
                required
                value={form.identifiant}
                onChange={(e) => setForm({ ...form, identifiant: e.target.value })}
              />
            </label>
            <label>
              Nom complet
              <input
                required
                value={form.nom_complet}
                onChange={(e) => setForm({ ...form, nom_complet: e.target.value })}
              />
            </label>
            <label>
              Mot de passe
              <input
                required
                type="password"
                value={form.mot_de_passe}
                onChange={(e) => setForm({ ...form, mot_de_passe: e.target.value })}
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
