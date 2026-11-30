import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Affectation,
  HistoriqueReparation,
  Intervention,
  PointVente,
  Reclamation,
  Refrigerateur,
  cloturerReclamation,
  confirmerReparation,
  createReclamation,
  fetchAffectations,
  fetchHistoriqueFrigo,
  fetchInterventions,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  validerReclamation,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { PhotoSlots, SLOTS_RECLAMATION } from "../components/PhotoSlots";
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
  const [intervs, setIntervs] = useState<Intervention[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [createdId, setCreatedId] = useState<string | null>(null);
  const [suivi, setSuivi] = useState<Reclamation | null>(null);
  const [histo, setHisto] = useState<HistoriqueReparation[]>([]);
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
    const [r, a, f, p, i] = await Promise.all([
      fetchReclamations(token),
      fetchAffectations(token, true),
      fetchRefrigerateurs(token),
      fetchPointsVente(token),
      fetchInterventions(token).catch(() => [] as Intervention[]),
    ]);
    setRows(r);
    setAffs(a);
    setFrigos(f);
    setPdvs(p);
    setIntervs(i);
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
      const created = await createReclamation(token, {
        reference: form.reference,
        affectation_id: form.affectation_id,
        description: form.description,
        priorite: form.priorite,
      });
      setCreatedId(created.id);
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
    if (!confirm(`Clôturer ${r.reference} ?`)) return;
    try {
      await cloturerReclamation(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Clôture impossible");
    }
  }

  async function onConfirmer(r: Reclamation) {
    if (!estDetaille && !canWriteSociete && !estGros) return;
    if (!confirm(`Confirmer que la réparation de ${r.reference} est OK ?`)) return;
    try {
      await confirmerReparation(token, r.id);
      await reload();
      if (suivi?.id === r.id) {
        const updated = (await fetchReclamations(token)).find((x) => x.id === r.id);
        if (updated) setSuivi(updated);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "Confirmation impossible");
    }
  }

  async function openSuivi(r: Reclamation) {
    setSuivi(r);
    const aff = affs.find((a) => a.id === r.affectation_id);
    if (aff) {
      try {
        setHisto(await fetchHistoriqueFrigo(token, aff.refrigerateur_id));
      } catch {
        setHisto([]);
      }
    } else {
      setHisto([]);
    }
  }

  const intervFor = (recId: string) =>
    intervs.filter((i) => i.reclamation_id === recId);

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">{estDetaille ? "Portail client" : "Terrain"}</p>
          <h2>Réclamations</h2>
          <p className="lede">
            {estDetaille
              ? "Déclaration panne + photos, suivi, historique réparations, confirmation OK."
              : "0, 1 ou N interventions ; clôture si toutes closes."}
          </p>
        </div>
        {canCreate && (
          <button
            type="button"
            className="btn-primary"
            onClick={() => {
              setCreatedId(null);
              setForm((f) => ({
                ...f,
                reference: `R-DET-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-${String(rows.length + 1).padStart(3, "0")}`,
              }));
              setOpen(true);
            }}
          >
            {estDetaille ? "Déclarer une panne" : "Nouvelle réclamation"}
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
            <option value="OUVERTE">Ouverte</option>
            <option value="EN_COURS">En cours</option>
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
              <th>Confirm. OK</th>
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
                  {intervFor(r.id).map((i) => (
                    <div key={i.id} className="muted">
                      {i.date_planifiee} · {i.statut}
                    </div>
                  ))}
                </td>
                <td>{r.confirmation_ok ? "Oui" : "—"}</td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openSuivi(r)}>
                    Suivi
                  </button>
                  {canValider && r.statut === "OUVERTE" && (
                    <button type="button" className="btn-link" onClick={() => onValider(r)}>
                      Valider
                    </button>
                  )}
                  {canCloturer &&
                    r.statut !== "CLOTUREE" &&
                    r.peut_cloturer !== false && (
                      <button type="button" className="btn-link" onClick={() => onCloturer(r)}>
                        Clôturer
                      </button>
                    )}
                  {(estDetaille || canWriteSociete || estGros) &&
                    !r.confirmation_ok &&
                    r.statut !== "OUVERTE" &&
                    (r.nb_interventions_ouvertes ?? 0) === 0 && (
                      <button type="button" className="btn-link" onClick={() => onConfirmer(r)}>
                        Confirmer réparation OK
                      </button>
                    )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucune réclamation.</p>}
      </div>

      {suivi && (
        <div className="drawer-backdrop" onClick={() => setSuivi(null)}>
          <div className="drawer glass drawer-wide" onClick={(e) => e.stopPropagation()}>
            <header className="drawer-head">
              <div>
                <h3>Suivi {suivi.reference}</h3>
                <p className="muted">
                  {suivi.statut} · {affLabel(suivi.affectation_id)}
                  {suivi.confirmation_ok &&
                    ` · Confirmé OK ${String(suivi.confirmation_le ?? "").slice(0, 10)}`}
                </p>
              </div>
              <button type="button" className="btn-ghost" onClick={() => setSuivi(null)}>
                Fermer
              </button>
            </header>
            <p>{suivi.description}</p>
            <h4>Interventions planifiées / réalisées</h4>
            <ul className="plain-list">
              {intervFor(suivi.id).map((i) => (
                <li key={i.id}>
                  <strong>
                    {i.type_intervention} · {i.statut}
                  </strong>
                  <span className="muted">
                    Planifiée {i.date_planifiee}
                    {i.date_realisation
                      ? ` · réalisée ${String(i.date_realisation).slice(0, 19)}`
                      : ""}
                  </span>
                </li>
              ))}
              {intervFor(suivi.id).length === 0 && (
                <li className="muted">Aucune intervention liée.</li>
              )}
            </ul>
            <h4>Photos panne</h4>
            <PhotoSlots
              link={{ reclamation_id: suivi.id }}
              slots={SLOTS_RECLAMATION}
              readOnly={!estDetaille && !canWriteSociete && !estGros}
            />
            <h4>Historique réparations (frigo)</h4>
            {histo.length === 0 ? (
              <p className="empty-hint">Aucun événement.</p>
            ) : (
              <ul className="plain-list histo-list">
                {histo.slice(0, 12).map((h) => (
                  <li key={`${h.kind}-${h.id}`}>
                    <strong>
                      {h.kind} · {h.libelle}
                    </strong>
                    <span className="muted">
                      {h.date_ref ? String(h.date_ref).slice(0, 19) : "—"} · {h.statut ?? "—"}
                    </span>
                  </li>
                ))}
              </ul>
            )}
            {!suivi.confirmation_ok &&
              suivi.statut !== "OUVERTE" &&
              (suivi.nb_interventions_ouvertes ?? 0) === 0 && (
                <button
                  type="button"
                  className="btn-primary"
                  onClick={() => onConfirmer(suivi)}
                >
                  Confirmer réparation OK
                </button>
              )}
          </div>
        </div>
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => !createdId && setOpen(false)}>
          <form
            className="drawer glass drawer-wide"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{createdId ? "Photos de la panne" : "Déclarer une panne"}</h3>
              <button
                type="button"
                className="btn-ghost"
                onClick={() => {
                  setOpen(false);
                  setCreatedId(null);
                }}
              >
                Fermer
              </button>
            </header>
            {!createdId ? (
              <>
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
                  {busy ? "Enregistrement…" : "Créer puis joindre photos"}
                </button>
              </>
            ) : (
              <>
                <p className="muted">Réclamation créée — ajoutez les photos de panne.</p>
                <PhotoSlots link={{ reclamation_id: createdId }} slots={SLOTS_RECLAMATION} />
                <button
                  type="button"
                  className="btn-primary"
                  onClick={() => {
                    setOpen(false);
                    setCreatedId(null);
                  }}
                >
                  Terminer
                </button>
              </>
            )}
          </form>
        </div>
      )}
    </div>
  );
}
