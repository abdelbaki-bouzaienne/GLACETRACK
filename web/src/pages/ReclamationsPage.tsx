import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Affectation,
  PointVente,
  Reclamation,
  Refrigerateur,
  cloturerReclamation,
  createReclamation,
  fetchAffectations,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  validerReclamation,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function ReclamationsPage() {
  const {
    token,
    canCreateReclamation,
    canValiderReclamation,
    canWriteSociete,
    estDetaille,
    estGros,
  } = useSession();
  const canCreate = canCreateReclamation;
  const canValider = canValiderReclamation;
  const canCloturer = canWriteSociete || estGros;
  const [rows, setRows] = useState<Reclamation[]>([]);
  const [affs, setAffs] = useState<Affectation[]>([]);
  const [frigos, setFrigos] = useState<Refrigerateur[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [prioF, setPrioF] = useState("");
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
    const aff = affs.find((x) => x.id === id);
    if (!aff) return id.slice(0, 8);
    const serie = frigos.find((f) => f.id === aff.refrigerateur_id)?.numero_serie ?? "?";
    const pv = pdvs.find((p) => p.id === aff.point_vente_id);
    return `${serie} @ ${pv?.code ?? "?"}`;
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (statutF && r.statut !== statutF) return false;
      if (prioF && r.priorite !== prioF) return false;
      if (!needle) return true;
      return `${r.reference} ${r.description} ${r.statut} ${affLabel(r.affectation_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, statutF, prioF, affs, frigos, pdvs]);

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
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onValider(r: Reclamation) {
    if (!canValider) return;
    try {
      await validerReclamation(token, r.id, "Validée — transmission société pour intervention");
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Validation impossible");
    }
  }

  async function onCloturer(r: Reclamation) {
    if (!canCloturer) return;
    if (
      !confirm(
        `Clôturer ${r.reference} ? (${r.nb_interventions ?? 0} intervention(s), ` +
          `${r.nb_interventions_ouvertes ?? 0} ouverte(s))`
      )
    ) {
      return;
    }
    try {
      await cloturerReclamation(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Clôture impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Terrain</p>
          <h2>Réclamations</h2>
          <p className="lede">
            {estDetaille
              ? "Déclarez une panne sur vos frigos — validation par le revendeur gros."
              : "0, 1 ou N interventions possibles ; clôture seulement si toutes sont closes."}
          </p>
        </div>
        {canCreate && (
          <button
            type="button"
            className="btn-primary"
            onClick={() => {
              setForm((f) => ({
                ...f,
                reference: `R-DET-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-${String(rows.length + 1).padStart(3, "0")}`,
              }));
              setOpen(true);
            }}
          >
            {estDetaille ? "Nouvelle réclamation" : "Simuler réclamation détaillant"}
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar resultCount={filtered.length} resultLabel="réclamations">
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Réf., description…"
          />
        </FilterField>
        <FilterField label="Statut">
          <select value={statutF} onChange={(e) => setStatutF(e.target.value)}>
            <option value="">Tous</option>
            <option value="OUVERTE">Ouverte (à valider)</option>
            <option value="EN_COURS">Validée / en cours</option>
            <option value="RESOLUE">Résolue</option>
            <option value="CLOTUREE">Clôturée</option>
          </select>
        </FilterField>
        <FilterField label="Priorité">
          <select value={prioF} onChange={(e) => setPrioF(e.target.value)}>
            <option value="">Toutes</option>
            <option value="BASSE">Basse</option>
            <option value="NORMALE">Normale</option>
            <option value="HAUTE">Haute</option>
            <option value="URGENTE">Urgente</option>
          </select>
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Réf.</th>
              <th>Affectation</th>
              <th>Priorité</th>
              <th>Statut</th>
              <th>Interventions</th>
              <th>Description</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.reference}</td>
                <td>{affLabel(r.affectation_id)}</td>
                <td>
                  <span className={`prio prio-${r.priorite}`}>{r.priorite}</span>
                </td>
                <td>{r.statut}</td>
                <td>
                  {r.nb_interventions ?? 0}
                  {(r.nb_interventions_ouvertes ?? 0) > 0 && (
                    <span className="muted"> ({r.nb_interventions_ouvertes} ouv.)</span>
                  )}
                </td>
                <td className="clamp">{r.description}</td>
                <td className="row-actions">
                  {canValider && r.statut === "OUVERTE" && (
                    <button type="button" className="btn-link" onClick={() => onValider(r)}>
                      Valider → société
                    </button>
                  )}
                  {canCloturer &&
                    r.statut !== "CLOTUREE" &&
                    r.statut !== "RESOLUE" &&
                    r.peut_cloturer !== false && (
                      <button type="button" className="btn-link" onClick={() => onCloturer(r)}>
                        Clôturer
                      </button>
                    )}
                  {canCloturer &&
                    r.statut !== "CLOTUREE" &&
                    r.peut_cloturer === false && (
                      <span className="muted" title="Interventions encore ouvertes">
                        Clôture bloquée
                      </span>
                    )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucune réclamation.</p>}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Réclamation (detaillant)</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <p className="muted">
              Portail détaillant hors scope UI — endpoint API prêt ; simulation ici.
            </p>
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
                <option value="URGENTE">Urgente</option>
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
              {busy ? "Enregistrement…" : "Créer (statut OUVERTE)"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
