import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  RevendeurDetaille,
  RevendeurGros,
  Utilisateur,
  createUtilisateur,
  deleteUtilisateur,
  fetchClients,
  fetchRevendeursGros,
  fetchUtilisateurs,
  patchUtilisateur,
} from "../api";
import { PROFILS_OPTIONS, profilLabel } from "../auth";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function UtilisateursPage() {
  const { token, canAdmin } = useSession();
  const [rows, setRows] = useState<Utilisateur[]>([]);
  const [gros, setGros] = useState<RevendeurGros[]>([]);
  const [dets, setDets] = useState<RevendeurDetaille[]>([]);
  const [q, setQ] = useState("");
  const [profilF, setProfilF] = useState("");
  const [actifF, setActifF] = useState(""); // "" | "1" | "0"
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Utilisateur | null>(null);
  const [form, setForm] = useState({
    identifiant: "",
    nom_complet: "",
    email: "",
    telephone: "",
    profil: "TECHNICIEN",
    mot_de_passe: "",
    revendeur_gros_id: "",
    revendeur_detaille_id: "",
    actif: true,
  });

  async function reload() {
    const [u, g, d] = await Promise.all([
      fetchUtilisateurs(token),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchClients(token).catch(() => [] as RevendeurDetaille[]),
    ]);
    setRows(u);
    setGros(g);
    setDets(d);
  }

  useEffect(() => {
    if (!canAdmin) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canAdmin]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (profilF && r.profil !== profilF) return false;
      const actif = r.actif !== false;
      if (actifF === "1" && !actif) return false;
      if (actifF === "0" && actif) return false;
      if (!needle) return true;
      return [r.identifiant, r.nom_complet, r.email, r.telephone, r.profil]
        .join(" ")
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, profilF, actifF]);

  function openCreate() {
    setEditing(null);
    setForm({
      identifiant: "",
      nom_complet: "",
      email: "",
      telephone: "",
      profil: "TECHNICIEN",
      mot_de_passe: "",
      revendeur_gros_id: "",
      revendeur_detaille_id: "",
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
      profil: r.profil,
      mot_de_passe: "",
      revendeur_gros_id: r.revendeur_gros_id ?? "",
      revendeur_detaille_id: r.revendeur_detaille_id ?? "",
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
          profil: form.profil,
          actif: form.actif,
          revendeur_gros_id: form.revendeur_gros_id || null,
          revendeur_detaille_id: form.revendeur_detaille_id || null,
        };
        if (form.mot_de_passe) body.mot_de_passe = form.mot_de_passe;
        await patchUtilisateur(token, editing.id, body);
      } else {
        await createUtilisateur(token, {
          identifiant: form.identifiant,
          nom_complet: form.nom_complet,
          email: form.email.trim() || null,
          telephone: form.telephone.trim() || null,
          profil: form.profil,
          mot_de_passe: form.mot_de_passe,
          revendeur_gros_id: form.revendeur_gros_id || null,
          revendeur_detaille_id: form.revendeur_detaille_id || null,
        });
      }
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(r: Utilisateur) {
    if (!confirm(`Désactiver ${r.identifiant} ?`)) return;
    try {
      await deleteUtilisateur(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  if (!canAdmin) {
    return (
      <div className="page">
        <p className="error">Accès réservé à l’admin société.</p>
      </div>
    );
  }

  const needsGros = form.profil === "RESPONSABLE_REVENDEUR_GROS";
  const needsDet = form.profil === "RESPONSABLE_REVENDEUR_DETAILLE";

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Administration</p>
          <h2>Utilisateurs &amp; rôles</h2>
          <p className="lede">Comptes, profils métier et rattachements gros / détaillant.</p>
        </div>
        <button type="button" className="btn-primary" onClick={openCreate}>
          Nouvel utilisateur
        </button>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={filtered.length}
        resultLabel="utilisateurs"
        filtersActive={Boolean(q || profilF || actifF)}
        onReset={() => {
          setQ("");
          setProfilF("");
          setActifF("");
        }}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Identifiant, nom, e-mail…"
          />
        </FilterField>
        <FilterField label="Profil">
          <select value={profilF} onChange={(e) => setProfilF(e.target.value)}>
            <option value="">Tous</option>
            {PROFILS_OPTIONS.map((p) => (
              <option key={p.value} value={p.value}>
                {p.label}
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
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Identifiant</th>
              <th>Nom</th>
              <th>E-mail</th>
              <th>Téléphone</th>
              <th>Profil</th>
              <th>Actif</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.identifiant}</td>
                <td>{r.nom_complet}</td>
                <td>{r.email || "—"}</td>
                <td>{r.telephone || "—"}</td>
                <td>{profilLabel(r.profil)}</td>
                <td>{r.actif === false ? "Non" : "Oui"}</td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                    Modifier
                  </button>
                  <button
                    type="button"
                    className="btn-link danger"
                    onClick={() => onDelete(r)}
                  >
                    Désactiver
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
              <h3>{editing ? "Modifier l’utilisateur" : "Nouvel utilisateur"}</h3>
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
                placeholder="prenom.nom@exemple.tn"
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
              Profil / rôle
              <select
                value={form.profil}
                onChange={(e) => setForm({ ...form, profil: e.target.value })}
              >
                {PROFILS_OPTIONS.map((p) => (
                  <option key={p.value} value={p.value}>
                    {p.label}
                  </option>
                ))}
              </select>
            </label>
            {needsGros && (
              <label>
                Revendeur gros
                <select
                  required
                  value={form.revendeur_gros_id}
                  onChange={(e) => setForm({ ...form, revendeur_gros_id: e.target.value })}
                >
                  <option value="">Choisir…</option>
                  {gros.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.code} — {g.raison_sociale}
                    </option>
                  ))}
                </select>
              </label>
            )}
            {needsDet && (
              <label>
                Revendeur détaillant
                <select
                  required
                  value={form.revendeur_detaille_id}
                  onChange={(e) =>
                    setForm({ ...form, revendeur_detaille_id: e.target.value })
                  }
                >
                  <option value="">Choisir…</option>
                  {dets.map((d) => (
                    <option key={d.id} value={d.id}>
                      {d.code} — {d.raison_sociale}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label>
              Mot de passe{editing ? " (laisser vide = inchangé)" : ""}
              <input
                type="password"
                required={!editing}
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
                Compte actif
              </label>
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
