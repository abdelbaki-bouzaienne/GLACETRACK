import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Utilisateur,
  createUtilisateur,
  deleteUtilisateur,
  fetchUtilisateurs,
  patchUtilisateur,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function TechniciensPage() {
  const { token, canWriteSociete } = useSession();
  const [rows, setRows] = useState<Utilisateur[]>([]);
  const [q, setQ] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Utilisateur | null>(null);
  const [form, setForm] = useState({
    identifiant: "",
    nom_complet: "",
    email: "",
    telephone: "",
    mot_de_passe: "",
    actif: true,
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
      [r.identifiant, r.nom_complet, r.email ?? "", r.telephone ?? ""].some((v) =>
        v.toLowerCase().includes(needle)
      )
    );
  }, [rows, q]);

  function openCreate() {
    setEditing(null);
    setForm({
      identifiant: "",
      nom_complet: "",
      email: "",
      telephone: "",
      mot_de_passe: "",
      actif: true,
    });
    setOpen(true);
  }

  function openEdit(r: Utilisateur) {
    setEditing(r);
    setForm({
      identifiant: r.identifiant,
      nom_complet: r.nom_complet,
      email: r.email ?? "",
      telephone: r.telephone ?? "",
      mot_de_passe: "",
      actif: r.actif !== false,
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
          nom_complet: form.nom_complet,
          email: form.email.trim() || null,
          telephone: form.telephone.trim() || null,
          actif: form.actif,
        };
        if (form.mot_de_passe) body.mot_de_passe = form.mot_de_passe;
        await patchUtilisateur(token, editing.id, body);
      } else {
        await createUtilisateur(token, {
          identifiant: form.identifiant,
          nom_complet: form.nom_complet,
          email: form.email.trim() || null,
          telephone: form.telephone.trim() || null,
          profil: "TECHNICIEN",
          mot_de_passe: form.mot_de_passe,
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

  async function onDelete(r: Utilisateur) {
    if (!confirm(`Désactiver le technicien ${r.identifiant} ?`)) return;
    try {
      await deleteUtilisateur(token, r.id);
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
          <h2>Techniciens</h2>
          <p className="lede">
            Comptes techniciens — téléphone et e-mail pour contact et digests.
          </p>
        </div>
        <button type="button" className="btn-primary" onClick={openCreate}>
          Nouveau technicien
        </button>
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar
        resultCount={filtered.length}
        resultLabel="techniciens"
        filtersActive={Boolean(q)}
        onReset={() => setQ("")}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Identifiant, nom, e-mail, tél…"
          />
        </FilterField>
      </FilterBar>
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Identifiant</th>
              <th>Nom</th>
              <th>E-mail</th>
              <th>Téléphone</th>
              <th>Actif</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.identifiant}</td>
                <td>{r.nom_complet}</td>
                <td>{r.email || "—"}</td>
                <td>{r.telephone || "—"}</td>
                <td>{r.actif === false ? "Inactif" : "Actif"}</td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                    Modifier
                  </button>
                  <button
                    type="button"
                    className="btn-link danger"
                    onClick={() => onDelete(r)}
                  >
                    Supprimer
                  </button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucun technicien.</p>}
      </div>
      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le technicien" : "Nouveau technicien"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                Identifiant
                <input
                  required
                  value={form.identifiant}
                  onChange={(e) => setForm({ ...form, identifiant: e.target.value })}
                />
              </label>
            )}
            <label>
              Nom complet
              <input
                required
                value={form.nom_complet}
                onChange={(e) => setForm({ ...form, nom_complet: e.target.value })}
              />
            </label>
            <label>
              E-mail
              <input
                type="email"
                value={form.email}
                onChange={(e) => setForm({ ...form, email: e.target.value })}
                placeholder="tech@exemple.tn"
              />
            </label>
            <label>
              Téléphone
              <input
                type="tel"
                value={form.telephone}
                onChange={(e) => setForm({ ...form, telephone: e.target.value })}
                placeholder="+216…"
              />
            </label>
            <label>
              Mot de passe{editing ? " (laisser vide pour conserver)" : ""}
              <input
                required={!editing}
                type="password"
                value={form.mot_de_passe}
                onChange={(e) => setForm({ ...form, mot_de_passe: e.target.value })}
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
