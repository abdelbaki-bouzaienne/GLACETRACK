import { FormEvent, useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import {
  Affectation,
  HistoriqueReparation,
  Intervention,
  PointVente,
  Reclamation,
  Refrigerateur,
  Utilisateur,
  createIntervention,
  deleteIntervention,
  fetchAffectations,
  fetchHistoriqueFrigo,
  fetchInterventions,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  fetchUtilisateurs,
  patchIntervention,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { ItineraireButton } from "../components/ItineraireButton";
import { ViewSwitch } from "../components/listTools";
import { PhotoSlots, SLOTS_INTERVENTION } from "../components/PhotoSlots";
import { StatusAgenda } from "../components/StatusAgenda";
import { useSession } from "../session";

const emptyForm = {
  reclamation_id: "",
  affectation_id: "",
  technicien_id: "",
  type_intervention: "CORRECTIVE",
  date_planifiee: new Date().toISOString().slice(0, 10),
  statut: "PLANIFIEE",
  rapport: "",
};

const TYPES_INTERVENTION = [
  { value: "CORRECTIVE", label: "Corrective" },
  { value: "PREVENTIVE", label: "Préventive" },
  { value: "INSTALLATION", label: "Installation" },
  { value: "RETRAIT", label: "Retrait" },
];

type ViewMode = "table" | "agenda";

export function InterventionsPage() {
  const { token, canWriteSociete, estTechnicien, user } = useSession();
  const [rows, setRows] = useState<Intervention[]>([]);
  const [techs, setTechs] = useState<Utilisateur[]>([]);
  const [affs, setAffs] = useState<Affectation[]>([]);
  const [recs, setRecs] = useState<Reclamation[]>([]);
  const [frigos, setFrigos] = useState<Refrigerateur[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [typeF, setTypeF] = useState("");
  const [techF, setTechF] = useState("");
  const [duF, setDuF] = useState("");
  const [auF, setAuF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Intervention | null>(null);
  const [workspace, setWorkspace] = useState<Intervention | null>(null);
  const [histo, setHisto] = useState<HistoriqueReparation[]>([]);
  const [form, setForm] = useState(emptyForm);
  const [ws, setWs] = useState({
    diagnostic: "",
    pieces_utilisees: "",
    rapport: "",
    statut: "EN_COURS",
    signe_par_nom: "",
  });

  async function reload() {
    const [i, u, a, r, f, p] = await Promise.all([
      fetchInterventions(token),
      fetchUtilisateurs(token).catch(() => [] as Utilisateur[]),
      fetchAffectations(token, true),
      fetchReclamations(token).catch(() => [] as Reclamation[]),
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
    if (!canWriteSociete && !estTechnicien) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canWriteSociete, estTechnicien]);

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
      if (typeF && r.type_intervention !== typeF) return false;
      if (techF && r.technicien_id !== techF) return false;
      const jour = (r.date_planifiee ?? "").slice(0, 10);
      if (duF && jour < duF) return false;
      if (auF && jour > auF) return false;
      if (!needle) return true;
      return `${r.type_intervention} ${r.statut} ${affLabel(r.affectation_id)} ${techNom(r.technicien_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, statutF, typeF, techF, duF, auF, affs, frigos, pdvs, techs]);

  const agendaEvents = useMemo(
    () =>
      filtered.map((r) => ({
        id: r.id,
        date: r.date_planifiee,
        title: r.type_intervention,
        subtitle: affLabel(r.affectation_id),
        statut: r.statut,
      })),
    [filtered, affs, frigos, pdvs]
  );

  function openCreate() {
    setEditing(null);
    setForm({
      ...emptyForm,
      technicien_id: estTechnicien ? user?.id ?? "" : "",
    });
    setOpen(true);
  }

  async function openWorkspace(r: Intervention) {
    setWorkspace(r);
    setWs({
      diagnostic: r.diagnostic ?? "",
      pieces_utilisees: r.pieces_utilisees ?? "",
      rapport: r.rapport ?? "",
      statut: r.statut === "PLANIFIEE" ? "EN_COURS" : r.statut,
      signe_par_nom: r.signe_par_nom ?? user?.nom_complet ?? "",
    });
    const aff = affs.find((a) => a.id === r.affectation_id);
    if (aff) {
      try {
        setHisto(await fetchHistoriqueFrigo(token, aff.refrigerateur_id));
      } catch {
        setHisto([]);
      }
    }
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (!canWriteSociete) return;
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        await patchIntervention(token, editing.id, {
          version: editing.version,
          statut: form.statut,
          rapport: form.rapport || null,
          type_intervention: form.type_intervention,
          date_planifiee: form.date_planifiee,
          technicien_id: form.technicien_id,
        });
      } else {
        await createIntervention(token, {
          reclamation_id: form.reclamation_id || null,
          affectation_id: form.affectation_id,
          technicien_id: form.technicien_id,
          type_intervention: form.type_intervention,
          date_planifiee: form.date_planifiee,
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

  async function saveWorkspace(cloturer: boolean) {
    if (!workspace) return;
    setBusy(true);
    setError(null);
    try {
      const body: Record<string, unknown> = {
        version: workspace.version,
        diagnostic: ws.diagnostic || null,
        pieces_utilisees: ws.pieces_utilisees || null,
        rapport: ws.rapport || null,
        statut: cloturer ? "REALISEE" : ws.statut,
      };
      if (cloturer) {
        body.date_realisation = new Date().toISOString();
        body.signe_par_nom = ws.signe_par_nom || user?.nom_complet || "Technicien";
        body.signe_le = new Date().toISOString();
      }
      const updated = await patchIntervention(token, workspace.id, body);
      setWorkspace(updated);
      await reload();
      if (cloturer) setWorkspace(null);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(r: Intervention) {
    if (!canWriteSociete) return;
    if (!confirm("Supprimer cette intervention ?")) return;
    try {
      await deleteIntervention(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  const frigoId = workspace
    ? affs.find((a) => a.id === workspace.affectation_id)?.refrigerateur_id
    : null;

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">{estTechnicien ? "Terrain tech" : "Société"}</p>
          <h2>Interventions</h2>
          <p className="lede">
            {estTechnicien
              ? "Diagnostic, pièces, photos avant/après, compte rendu et clôture signée. Offline = app mobile (étape suivante)."
              : "Planification et suivi des interventions techniciens."}
          </p>
        </div>
        <div className="row-actions">
          <ViewSwitch
            value={view}
            onChange={(id) => setView(id as typeof view)}
            options={[
              { id: "table", label: "Tableau", icon: "table" },
              { id: "agenda", label: "Agenda", icon: "agenda" },
            ]}
          />
          {estTechnicien && (
            <Link className="btn-text" to="/carte">
              Carte / itinéraire →
            </Link>
          )}
          {canWriteSociete && (
            <button type="button" className="btn-primary" onClick={openCreate}>
              Planifier
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={filtered.length}
        resultLabel="interventions"
        filtersActive={Boolean(q || statutF || typeF || techF || duF || auF)}
        onReset={() => {
          setQ("");
          setStatutF("");
          setTypeF("");
          setTechF("");
          setDuF("");
          setAuF("");
        }}
      >
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Type, PdV…" />
        </FilterField>
        <FilterField label="Du">
          <input type="date" value={duF} onChange={(e) => setDuF(e.target.value)} />
        </FilterField>
        <FilterField label="Au">
          <input type="date" value={auF} onChange={(e) => setAuF(e.target.value)} />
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
        <FilterField label="Type">
          <select value={typeF} onChange={(e) => setTypeF(e.target.value)}>
            <option value="">Tous</option>
            {TYPES_INTERVENTION.map((t) => (
              <option key={t.value} value={t.value}>
                {t.label}
              </option>
            ))}
          </select>
        </FilterField>
        {!estTechnicien && (
          <FilterField label="Technicien">
            <select value={techF} onChange={(e) => setTechF(e.target.value)}>
              <option value="">Tous</option>
              {techs.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.nom_complet}
                </option>
              ))}
            </select>
          </FilterField>
        )}
      </FilterBar>

      {view === "table" ? (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr>
                <th>Type</th>
                <th>Affectation</th>
                <th>Date</th>
                <th>Statut</th>
                {!estTechnicien && <th>Technicien</th>}
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td>{r.type_intervention}</td>
                  <td>
                    <span className="pdv-cell">
                      <span>{affLabel(r.affectation_id)}</span>
                      <ItineraireButton
                        pdvId={affs.find((a) => a.id === r.affectation_id)?.point_vente_id ?? ""}
                      />
                    </span>
                  </td>
                  <td>{r.date_planifiee}</td>
                  <td>{r.statut}</td>
                  {!estTechnicien && <td>{techNom(r.technicien_id)}</td>}
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openWorkspace(r)}>
                      {estTechnicien ? "Ouvrir fiche" : "Détail"}
                    </button>
                    {canWriteSociete && (
                      <button
                        type="button"
                        className="btn-link danger"
                        onClick={() => onDelete(r)}
                      >
                        Supprimer
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {filtered.length === 0 && <p className="empty-hint padded">Aucune intervention.</p>}
        </div>
      ) : (
        <StatusAgenda
          events={agendaEvents}
          emptyHint="Aucune intervention planifiée ce mois."
          onSelect={(id) => {
            const r = rows.find((x) => x.id === id);
            if (r) void openWorkspace(r);
          }}
        />
      )}

      {workspace && (
        <div className="drawer-backdrop" onClick={() => setWorkspace(null)}>
          <div className="drawer glass drawer-wide" onClick={(e) => e.stopPropagation()}>
            <header className="drawer-head">
              <div>
                <h3>
                  Intervention {workspace.type_intervention} · {workspace.statut}
                </h3>
                <p className="muted">
                  {affLabel(workspace.affectation_id)} · planifiée {workspace.date_planifiee}
                </p>
              </div>
              <button type="button" className="btn-ghost" onClick={() => setWorkspace(null)}>
                Fermer
              </button>
            </header>

            <p className="muted">
              Carte &amp; itinéraire :{" "}
              <Link to="/carte">ouvrir la carte</Link>
              {frigoId && (
                <>
                  {" "}
                  · Fiche conservateur : <Link to="/frigos">conservateurs</Link>
                </>
              )}
              {" · "}
              Offline hors-ligne = application mobile (prochaine étape).
            </p>

            <h4>Historique pannes / terrain (conservateur)</h4>
            {histo.length === 0 ? (
              <p className="empty-hint">Aucun historique.</p>
            ) : (
              <ul className="plain-list histo-list">
                {histo.slice(0, 8).map((h) => (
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

            {(estTechnicien || canWriteSociete) && workspace.statut !== "REALISEE" ? (
              <>
                <label>
                  Diagnostic
                  <textarea
                    rows={3}
                    value={ws.diagnostic}
                    onChange={(e) => setWs({ ...ws, diagnostic: e.target.value })}
                  />
                </label>
                <label>
                  Pièces utilisées
                  <textarea
                    rows={2}
                    value={ws.pieces_utilisees}
                    onChange={(e) => setWs({ ...ws, pieces_utilisees: e.target.value })}
                    placeholder="Ex. thermostat, joint porte…"
                  />
                </label>
                <label>
                  Compte rendu
                  <textarea
                    rows={3}
                    value={ws.rapport}
                    onChange={(e) => setWs({ ...ws, rapport: e.target.value })}
                  />
                </label>
                <label>
                  Statut
                  <select
                    value={ws.statut}
                    onChange={(e) => setWs({ ...ws, statut: e.target.value })}
                  >
                    <option value="PLANIFIEE">Planifiée</option>
                    <option value="EN_COURS">En cours</option>
                    <option value="REALISEE">Réalisée</option>
                    <option value="ANNULEE">Annulée</option>
                  </select>
                </label>
                <h4>Photos avant / après</h4>
                <PhotoSlots
                  link={{ intervention_id: workspace.id }}
                  slots={SLOTS_INTERVENTION}
                />
                <label>
                  Signature (nom)
                  <input
                    value={ws.signe_par_nom}
                    onChange={(e) => setWs({ ...ws, signe_par_nom: e.target.value })}
                  />
                </label>
                <div className="row-actions">
                  <button
                    type="button"
                    className="btn-primary"
                    disabled={busy}
                    onClick={() => saveWorkspace(false)}
                  >
                    Enregistrer
                  </button>
                  <button
                    type="button"
                    className="btn-primary"
                    disabled={busy}
                    onClick={() => saveWorkspace(true)}
                  >
                    Signer &amp; clôturer
                  </button>
                </div>
              </>
            ) : (
              <>
                <p>
                  <strong>Diagnostic :</strong> {workspace.diagnostic ?? "—"}
                </p>
                <p>
                  <strong>Pièces :</strong> {workspace.pieces_utilisees ?? "—"}
                </p>
                <p>
                  <strong>Compte rendu :</strong> {workspace.rapport ?? "—"}
                </p>
                <p className="muted">
                  Signé : {workspace.signe_par_nom ?? "—"}{" "}
                  {workspace.signe_le
                    ? `le ${String(workspace.signe_le).slice(0, 19)}`
                    : ""}
                </p>
                <PhotoSlots
                  link={{ intervention_id: workspace.id }}
                  slots={SLOTS_INTERVENTION}
                  readOnly
                />
              </>
            )}
          </div>
        </div>
      )}

      {open && canWriteSociete && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>Planifier une intervention</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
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
              Réclamation (optionnel)
              <select
                value={form.reclamation_id}
                onChange={(e) => setForm({ ...form, reclamation_id: e.target.value })}
              >
                <option value="">—</option>
                {recs.map((r) => (
                  <option key={r.id} value={r.id}>
                    {r.reference}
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
                {TYPES_INTERVENTION.map((t) => (
                  <option key={t.value} value={t.value}>
                    {t.label}
                  </option>
                ))}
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
              Créer
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
