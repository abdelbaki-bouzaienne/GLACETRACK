import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Contrat,
  RevendeurDetaille,
  RevendeurGros,
  createContrat,
  deleteContrat,
  fetchClients,
  fetchContrats,
  fetchRevendeursGros,
  patchContrat,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

const TYPES = [
  { value: "EQUIPEMENT", label: "Engagement équipements (PdV)" },
  { value: "REVENDEUR_DETAILLE", label: "Contrat détaillant" },
  { value: "REVENDEUR_GROS", label: "Contrat revendeur gros" },
  { value: "AUTRE", label: "Autre" },
];

export function ContratsPage() {
  const { token, canWriteSociete, estGros, estDetaille, user } = useSession();
  const canWrite = canWriteSociete || estGros;
  const [rows, setRows] = useState<Contrat[]>([]);
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [q, setQ] = useState("");
  const [typeF, setTypeF] = useState("");
  const [statutF, setStatutF] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Contrat | null>(null);
  const [form, setForm] = useState({
    reference: "",
    type_contrat: "EQUIPEMENT",
    cible: "detaille" as "detaille" | "gros",
    revendeur_detaille_id: "",
    revendeur_gros_id: "",
    date_signature: "",
    date_fin: "",
    statut: "BROUILLON",
  });

  async function reload() {
    const c = await fetchContrats(token);
    setRows(c);
    if (canWrite) {
      const [cli, g] = await Promise.all([
        fetchClients(token),
        canWriteSociete ? fetchRevendeursGros(token) : Promise.resolve([] as RevendeurGros[]),
      ]);
      setClients(cli);
      setGrosList(g);
    }
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const clientNom = (id: string | null | undefined) =>
    clients.find((c) => c.id === id)?.raison_sociale ?? (id ? id.slice(0, 8) : "—");
  const grosNom = (id: string | null | undefined) => {
    if (!id) return "—";
    const g = grosList.find((x) => x.id === id);
    if (g) return g.raison_sociale;
    if (estGros && user?.revendeur_gros_id === id) return "Mon réseau (contrat cadre)";
    return id.slice(0, 8);
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (typeF && r.type_contrat !== typeF) return false;
      if (statutF && r.statut !== statutF) return false;
      if (!needle) return true;
      return `${r.reference} ${r.type_contrat} ${r.statut}`.toLowerCase().includes(needle);
    });
  }, [rows, q, typeF, statutF]);

  function openCreate() {
    setEditing(null);
    setForm({
      reference: `ENG-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-001`,
      type_contrat: "EQUIPEMENT",
      cible: "detaille",
      revendeur_detaille_id: "",
      revendeur_gros_id: "",
      date_signature: "",
      date_fin: "",
      statut: "BROUILLON",
    });
    setOpen(true);
  }

  function openEdit(r: Contrat) {
    setEditing(r);
    setForm({
      reference: r.reference,
      type_contrat: r.type_contrat,
      cible: r.revendeur_detaille_id ? "detaille" : "gros",
      revendeur_detaille_id: r.revendeur_detaille_id ?? "",
      revendeur_gros_id: r.revendeur_gros_id ?? "",
      date_signature: r.date_signature ?? "",
      date_fin: r.date_fin ?? "",
      statut: r.statut,
    });
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        await patchContrat(token, editing.id, {
          type_contrat: form.type_contrat,
          date_signature: form.date_signature || null,
          date_fin: form.date_fin || null,
          statut: form.statut,
          version: editing.version,
        });
      } else {
        const body: Record<string, unknown> = {
          reference: form.reference,
          type_contrat: form.type_contrat,
          date_signature: form.date_signature || null,
          date_fin: form.date_fin || null,
          statut: form.statut,
        };
        if (form.cible === "detaille") {
          body.revendeur_detaille_id = form.revendeur_detaille_id;
          body.revendeur_gros_id = null;
        } else {
          body.revendeur_gros_id = form.revendeur_gros_id;
          body.revendeur_detaille_id = null;
        }
        await createContrat(token, body);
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

  async function onDelete(r: Contrat) {
    if (!canWrite) return;
    if (!confirm(`Résilier le contrat ${r.reference} ?`)) return;
    try {
      await deleteContrat(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">
            {estDetaille ? "Engagements" : estGros ? "Réseau" : "Société"}
          </p>
          <h2>Contrats d&apos;engagement</h2>
          <p className="lede">
            {estDetaille
              ? "Vos engagements pour les frigos à disposition des PdV."
              : "Engagements équipements (responsable PdV) et contrats cadre — CRUD gros / société."}
          </p>
        </div>
        {canWrite && (
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau contrat
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar resultCount={filtered.length} resultLabel="contrats">
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Réf., type…" />
        </FilterField>
        <FilterField label="Type">
          <select value={typeF} onChange={(e) => setTypeF(e.target.value)}>
            <option value="">Tous</option>
            {TYPES.map((t) => (
              <option key={t.value} value={t.value}>
                {t.label}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Statut">
          <select value={statutF} onChange={(e) => setStatutF(e.target.value)}>
            <option value="">Tous</option>
            <option value="BROUILLON">Brouillon</option>
            <option value="ACTIF">Actif</option>
            <option value="EXPIRE">Expiré</option>
            <option value="RESILIE">Résilié</option>
          </select>
        </FilterField>
      </FilterBar>
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Référence</th>
              <th>Type</th>
              <th>Partie</th>
              <th>Signature</th>
              <th>Fin</th>
              <th>Statut</th>
              {canWrite && <th>Actions</th>}
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.reference}</td>
                <td>
                  {TYPES.find((t) => t.value === r.type_contrat)?.label ?? r.type_contrat}
                </td>
                <td>
                  {r.revendeur_detaille_id
                    ? clientNom(r.revendeur_detaille_id)
                    : grosNom(r.revendeur_gros_id)}
                </td>
                <td>{r.date_signature ?? "—"}</td>
                <td>{r.date_fin ?? "—"}</td>
                <td>{r.statut}</td>
                {canWrite && (
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r)}
                    >
                      Résilier
                    </button>
                  </td>
                )}
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucun contrat.</p>}
      </div>

      {open && canWrite && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>{editing ? "Modifier le contrat" : "Nouveau contrat / engagement"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                Référence
                <input
                  required
                  value={form.reference}
                  onChange={(e) => setForm({ ...form, reference: e.target.value })}
                />
              </label>
            )}
            <label>
              Type
              <select
                value={form.type_contrat}
                onChange={(e) => {
                  const type_contrat = e.target.value;
                  setForm({
                    ...form,
                    type_contrat,
                    cible:
                      type_contrat === "REVENDEUR_GROS"
                        ? "gros"
                        : type_contrat === "EQUIPEMENT" || type_contrat === "REVENDEUR_DETAILLE"
                          ? "detaille"
                          : form.cible,
                  });
                }}
              >
                {TYPES.filter((t) => canWriteSociete || t.value !== "REVENDEUR_GROS").map(
                  (t) => (
                    <option key={t.value} value={t.value}>
                      {t.label}
                    </option>
                  )
                )}
              </select>
            </label>
            {!editing && form.cible === "detaille" && (
              <label>
                Détaillant (responsable PdV)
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
                      {c.code} — {c.raison_sociale}
                    </option>
                  ))}
                </select>
              </label>
            )}
            {!editing && form.cible === "gros" && canWriteSociete && (
              <label>
                Revendeur gros
                <select
                  required
                  value={form.revendeur_gros_id}
                  onChange={(e) => setForm({ ...form, revendeur_gros_id: e.target.value })}
                >
                  <option value="">Choisir…</option>
                  {grosList.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.code} — {g.raison_sociale}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label>
              Date de signature
              <input
                type="date"
                value={form.date_signature}
                onChange={(e) => setForm({ ...form, date_signature: e.target.value })}
              />
            </label>
            <label>
              Date de fin
              <input
                type="date"
                value={form.date_fin}
                onChange={(e) => setForm({ ...form, date_fin: e.target.value })}
              />
            </label>
            <label>
              Statut
              <select
                value={form.statut}
                onChange={(e) => setForm({ ...form, statut: e.target.value })}
              >
                <option value="BROUILLON">Brouillon</option>
                <option value="ACTIF">Actif</option>
                <option value="EXPIRE">Expiré</option>
                <option value="RESILIE">Résilié</option>
              </select>
            </label>
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
