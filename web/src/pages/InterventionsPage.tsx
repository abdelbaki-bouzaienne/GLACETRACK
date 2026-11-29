import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Affectation,
  Intervention,
  PointVente,
  Reclamation,
  Refrigerateur,
  Utilisateur,
  createIntervention,
  fetchAffectations,
  fetchInterventions,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  fetchUtilisateurs,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function InterventionsPage() {
  const { token, canWriteSociete } = useSession();
  const [rows, setRows] = useState<Intervention[]>([]);
  const [techs, setTechs] = useState<Utilisateur[]>([]);
  const [affs, setAffs] = useState<Affectation[]>([]);
  const [recs, setRecs] = useState<Reclamation[]>([]);
  const [frigos, setFrigos] = useState<Refrigerateur[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({
    reclamation_id: "",
    affectation_id: "",
    technicien_id: "",
    type_intervention: "CORRECTIVE",
    date_planifiee: new Date().toISOString().slice(0, 10),
  });

  async function reload() {
    const [i, u, a, r, f, p] = await Promise.all([
      fetchInterventions(token),
      fetchUtilisateurs(token),
      fetchAffectations(token, true),
      fetchReclamations(token),
      fetchRefrigerateurs(token),
      fetchPointsVente(token),
    ]);
    setRows(i);
    setTechs(u.filter((x) => x.profil === "TECHNICIEN"));
    setAffs(a);
    setRecs(r.filter((x) => x.statut === "EN_COURS" || x.statut === "OUVERTE"));
    setFrigos(f);
    setPdvs(p);
  }

  useEffect(() => {
    if (!canWriteSociete) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canWriteSociete]);

  const affLabel = (id: string) => {
    const aff = affs.find((x) => x.id === id);
    if (!aff) return id.slice(0, 8);
    const serie = frigos.find((f) => f.id === aff.refrigerateur_id)?.numero_serie ?? "?";
    const pv = pdvs.find((p) => p.id === aff.point_vente_id);
    return `${serie} @ ${pv?.code ?? "?"}`;
  };

  const techNom = (id: string) => techs.find((t) => t.id === id)?.nom_complet ?? id.slice(0, 8);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (statutF && r.statut !== statutF) return false;
      if (!needle) return true;
      return `${r.type_intervention} ${r.statut} ${affLabel(r.affectation_id)} ${techNom(r.technicien_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, statutF, affs, frigos, pdvs, techs]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const rec = recs.find((r) => r.id === form.reclamation_id);
      await createIntervention(token, {
        reclamation_id: form.reclamation_id || null,
        affectation_id: form.affectation_id || rec?.affectation_id,
        technicien_id: form.technicien_id,
        type_intervention: form.type_intervention,
        date_planifiee: form.date_planifiee,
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
          <h2>Interventions</h2>
          <p className="lede">Affectation des techniciens après validation des pannes.</p>
        </div>
        <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
          Planifier
        </button>
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar resultCount={filtered.length} resultLabel="interventions">
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Type, tech, PdV…" />
        </FilterField>
        <FilterField label="Statut">
          <select value={statutF} onChange={(e) => setStatutF(e.target.value)}>
            <option value="">Tous</option>
            <option value="PLANIFIEE">Planifiée</option>
            <option value="EN_COURS">En cours</option>
            <option value="REALISEE">Réalisée</option>
            <option value="ANNULEE">Annulée</option>
          </select>
        </FilterField>
      </FilterBar>
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Type</th>
              <th>Affectation</th>
              <th>Technicien</th>
              <th>Planifiée</th>
              <th>Statut</th>
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td>{r.type_intervention}</td>
                <td>{affLabel(r.affectation_id)}</td>
                <td>{techNom(r.technicien_id)}</td>
                <td>{r.date_planifiee}</td>
                <td>{r.statut}</td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucune intervention.</p>}
      </div>
      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>Planifier une intervention</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Réclamation (optionnel)
              <select
                value={form.reclamation_id}
                onChange={(e) => {
                  const id = e.target.value;
                  const rec = recs.find((r) => r.id === id);
                  setForm({
                    ...form,
                    reclamation_id: id,
                    affectation_id: rec?.affectation_id ?? form.affectation_id,
                  });
                }}
              >
                <option value="">—</option>
                {recs.map((r) => (
                  <option key={r.id} value={r.id}>
                    {r.reference} · {r.statut}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Affectation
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
              Technicien
              <select
                required
                value={form.technicien_id}
                onChange={(e) => setForm({ ...form, technicien_id: e.target.value })}
              >
                <option value="">Choisir…</option>
                {techs.map((t) => (
                  <option key={t.id} value={t.id}>
                    {t.nom_complet}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Type
              <select
                value={form.type_intervention}
                onChange={(e) => setForm({ ...form, type_intervention: e.target.value })}
              >
                <option value="CORRECTIVE">Corrective</option>
                <option value="PREVENTIVE">Préventive</option>
                <option value="INSTALLATION">Installation</option>
                <option value="RETRAIT">Retrait</option>
              </select>
            </label>
            <label>
              Date planifiée
              <input
                type="date"
                required
                value={form.date_planifiee}
                onChange={(e) => setForm({ ...form, date_planifiee: e.target.value })}
              />
            </label>
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Planifier"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
