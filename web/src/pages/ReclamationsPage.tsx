import { FormEvent, useEffect, useState } from "react";
import {
  Affectation,
  PointVente,
  Reclamation,
  Refrigerateur,
  createReclamation,
  fetchAffectations,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  patchReclamation,
} from "../api";
import { useSession } from "../session";

export function ReclamationsPage() {
  const { token, estGros, canWriteMaster } = useSession();
  const canWrite = estGros || canWriteMaster;
  const [rows, setRows] = useState<Reclamation[]>([]);
  const [affs, setAffs] = useState<Affectation[]>([]);
  const [frigos, setFrigos] = useState<Refrigerateur[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({
    reference: "",
    affectation_id: "",
    description: "",
    priorite: "NORMALE",
  });

  async function reload() {
    const [r, a, f, p] = await Promise.all([
      fetchReclamations(token),
      fetchAffectations(token, true),
      fetchRefrigerateurs(token),
      fetchPointsVente(token),
    ]);
    setRows(r);
    setAffs(a);
    setFrigos(f);
    setPdvs(p);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const affLabel = (id: string) => {
    const a = affs.find((x) => x.id === id);
    if (!a) return id.slice(0, 8);
    const serie = frigos.find((f) => f.id === a.refrigerateur_id)?.numero_serie ?? "?";
    const pv = pdvs.find((p) => p.id === a.point_vente_id);
    return `${serie} @ ${pv?.code ?? "?"}`;
  };

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createReclamation(token, {
        reference: form.reference,
        affectation_id: form.affectation_id,
        description: form.description,
        priorite: form.priorite,
      });
      setOpen(false);
      setForm({
        reference: `R-${Date.now()}`,
        affectation_id: "",
        description: "",
        priorite: "NORMALE",
      });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
    }
  }

  async function setStatut(r: Reclamation, statut: string) {
    try {
      await patchReclamation(token, r.id, { statut, version: r.version });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Terrain</p>
          <h2>Réclamations</h2>
          <p className="lede">
            Suivi des incidents sur le parc{estGros ? " de votre réseau" : ""}.
          </p>
        </div>
        {canWrite && (
          <button
            type="button"
            className="btn-primary"
            onClick={() => {
              setForm((f) => ({
                ...f,
                reference: `R-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-${String(rows.length + 1).padStart(3, "0")}`,
              }));
              setOpen(true);
            }}
          >
            Nouvelle réclamation
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Réf.</th>
              <th>Affectation</th>
              <th>Priorité</th>
              <th>Statut</th>
              <th>Description</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.reference}</td>
                <td>{affLabel(r.affectation_id)}</td>
                <td>
                  <span className={`prio prio-${r.priorite}`}>{r.priorite}</span>
                </td>
                <td>
                  {canWrite && r.statut === "OUVERTE" ? (
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => setStatut(r, "EN_COURS")}
                    >
                      {r.statut} →
                    </button>
                  ) : (
                    r.statut
                  )}
                </td>
                <td className="clamp">{r.description}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 && <p className="empty-hint padded">Aucune réclamation.</p>}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Nouvelle réclamation</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Référence
              <input
                required
                value={form.reference}
                onChange={(e) => setForm({ ...form, reference: e.target.value })}
              />
            </label>
            <label>
              Affectation (frigo @ PdV)
              <select
                required
                value={form.affectation_id}
                onChange={(e) => setForm({ ...form, affectation_id: e.target.value })}
              >
                <option value="">Choisir…</option>
                {affs.map((a) => (
                  <option key={a.id} value={a.id}>
                    {affLabel(a.id)}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Priorité
              <select
                value={form.priorite}
                onChange={(e) => setForm({ ...form, priorite: e.target.value })}
              >
                <option value="BASSE">Basse</option>
                <option value="NORMALE">Normale</option>
                <option value="HAUTE">Haute</option>
                <option value="CRITIQUE">Critique</option>
              </select>
            </label>
            <label>
              Description
              <textarea
                required
                rows={4}
                value={form.description}
                onChange={(e) => setForm({ ...form, description: e.target.value })}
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
