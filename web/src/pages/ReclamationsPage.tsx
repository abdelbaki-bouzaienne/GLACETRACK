import { FormEvent, useEffect, useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import {
  Affectation,
  HistoriqueReparation,
  Intervention,
  PointVente,
  Reclamation,
  Refrigerateur,
  RevendeurGros,
  Ville,
  Zone,
  cloturerReclamation,
  confirmerReparation,
  createReclamation,
  fetchAffectations,
  fetchHistoriqueFrigo,
  fetchInterventions,
  fetchPointsVente,
  fetchReclamations,
  fetchRefrigerateurs,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  validerReclamation,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { ItineraireButton } from "../components/ItineraireButton";
import { PhotoSlots, SLOTS_RECLAMATION } from "../components/PhotoSlots";
import { SearchableSelect } from "../components/SearchableSelect";
import { useSession } from "../session";

const ETATS_FRIGO = ["FONCTIONNEL", "EN_MAINTENANCE", "EN_PANNE", "HORS_SERVICE"];

function etatFrigoLabel(etat: string): string {
  if (etat === "FONCTIONNEL") return "Fonctionnel";
  if (etat === "EN_MAINTENANCE") return "Maintenance";
  if (etat === "EN_PANNE") return "En panne";
  if (etat === "HORS_SERVICE") return "Hors service";
  return etat;
}

function statutLabel(statut: string): string {
  if (statut === "OUVERTE") return "Ouverte";
  if (statut === "EN_COURS") return "En cours";
  if (statut === "RESOLUE") return "Résolue";
  if (statut === "CLOTUREE") return "Clôturée";
  return statut;
}

function prioriteLabel(priorite: string): string {
  if (priorite === "BASSE") return "Basse";
  if (priorite === "NORMALE") return "Normale";
  if (priorite === "HAUTE") return "Haute";
  if (priorite === "URGENTE") return "Urgente";
  return priorite;
}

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
  const [zones, setZones] = useState<Zone[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [createdId, setCreatedId] = useState<string | null>(null);
  const [suivi, setSuivi] = useState<Reclamation | null>(null);
  const [histo, setHisto] = useState<HistoriqueReparation[]>([]);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [prioF, setPrioF] = useState("");
  const [duF, setDuF] = useState("");
  const [auF, setAuF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [grosF, setGrosF] = useState("");
  const [pdvF, setPdvF] = useState("");
  const [etatF, setEtatF] = useState("");
  const [form, setForm] = useState({
    reference: "",
    affectation_id: "",
    description: "",
    priorite: "NORMALE",
  });
  const [params] = useSearchParams();
  const prefillPdv = params.get("point_vente");
  const prefilled = useRef(false);

  async function reload() {
    const [r, a, f, p, i, z, g, v] = await Promise.all([
      fetchReclamations(token),
      fetchAffectations(token, false),
      fetchRefrigerateurs(token),
      fetchPointsVente(token),
      fetchInterventions(token).catch(() => [] as Intervention[]),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchVilles(token).catch(() => [] as Ville[]),
    ]);
    setRows(r);
    setAffs(a);
    setFrigos(f);
    setPdvs(p);
    setIntervs(i);
    setZones(z.filter((x) => x.actif !== false));
    setGrosList(g.filter((x) => x.actif !== false));
    setVilles(v);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  useEffect(() => {
    if (prefilled.current || !prefillPdv || !canCreate || affs.length === 0) return;
    const aff = affs.find((a) => a.point_vente_id === prefillPdv);
    if (!aff) return;
    const pv = pdvs.find((p) => p.id === prefillPdv);
    prefilled.current = true;
    setPdvF(prefillPdv);
    setForm({
      reference: `R-CARTE-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}`,
      affectation_id: aff.id,
      description: pv
        ? `Signalement depuis la carte — ${pv.nom} (${pv.code}).`
        : "Signalement depuis la carte.",
      priorite: "HAUTE",
    });
    setOpen(true);
  }, [prefillPdv, canCreate, affs, pdvs]);

  const affLabel = (id: string) => {
    const aff = affs.find((x) => x.id === id);
    if (!aff) return id.slice(0, 8);
    const serie = frigos.find((f) => f.id === aff.refrigerateur_id)?.numero_serie ?? "?";
    const pv = pdvs.find((p) => p.id === aff.point_vente_id);
    return `${serie} @ ${pv?.code ?? "?"}`;
  };

  const ctxOf = (affectationId: string) => {
    const aff = affs.find((x) => x.id === affectationId);
    if (!aff) return null;
    const frigo = frigos.find((f) => f.id === aff.refrigerateur_id);
    const pv = pdvs.find((p) => p.id === aff.point_vente_id);
    const ville = pv ? villes.find((v) => v.id === pv.ville_id) : undefined;
    return { aff, frigo, pv, ville };
  };

  const pdvsFiltered = useMemo(() => {
    return pdvs.filter((p) => {
      if (zoneF) {
        const ville = villes.find((v) => v.id === p.ville_id);
        if ((ville?.zone_id ?? "") !== zoneF) return false;
      }
      if (grosF) {
        const linked = affs.some(
          (a) =>
            a.point_vente_id === p.id &&
            frigos.some((f) => f.id === a.refrigerateur_id && f.revendeur_gros_id === grosF)
        );
        if (!linked) return false;
      }
      return true;
    });
  }, [pdvs, villes, zoneF, grosF, affs, frigos]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (statutF && r.statut !== statutF) return false;
      if (prioF && r.priorite !== prioF) return false;
      const jour = (r.date_creation ?? "").slice(0, 10);
      if (duF && jour < duF) return false;
      if (auF && jour > auF) return false;
      const ctx = ctxOf(r.affectation_id);
      if (pdvF && ctx?.pv?.id !== pdvF) return false;
      if (etatF && ctx?.frigo?.etat !== etatF) return false;
      if (grosF && (ctx?.frigo?.revendeur_gros_id ?? "") !== grosF) return false;
      if (zoneF) {
        const zid = ctx?.ville?.zone_id ?? "";
        if (zid !== zoneF) return false;
      }
      if (!needle) return true;
      return `${r.reference} ${r.description} ${r.statut} ${affLabel(r.affectation_id)} ${jour}`
        .toLowerCase()
        .includes(needle);
    });
  }, [
    rows,
    q,
    statutF,
    prioF,
    duF,
    auF,
    pdvF,
    etatF,
    grosF,
    zoneF,
    affs,
    frigos,
    pdvs,
    villes,
  ]);

  const parStatut = useMemo(() => {
    const n = (statut: string) => filtered.filter((r) => r.statut === statut).length;
    return {
      ouverte: n("OUVERTE"),
      cours: n("EN_COURS"),
      resolue: n("RESOLUE"),
      cloturee: n("CLOTUREE"),
    };
  }, [filtered]);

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

      <FilterBar
        exportName="reclamations.xls"
        filtersActive={Boolean(
          q || statutF || prioF || duF || auF || zoneF || grosF || pdvF || etatF,
        )}
        onReset={() => {
          setQ("");
          setStatutF("");
          setPrioF("");
          setDuF("");
          setAuF("");
          setZoneF("");
          setGrosF("");
          setPdvF("");
          setEtatF("");
        }}
        summary={
          <>
            <span className="statut-OUVERTE">{parStatut.ouverte} ouverte{parStatut.ouverte > 1 ? "s" : ""}</span>
            {" · "}
            <span className="statut-EN_COURS">{parStatut.cours} en cours</span>
            {" · "}
            <span className="statut-RESOLUE">{parStatut.resolue} résolue{parStatut.resolue > 1 ? "s" : ""}</span>
            {" · "}
            <span className="statut-CLOTUREE">{parStatut.cloturee} clôturée{parStatut.cloturee > 1 ? "s" : ""}</span>
          </>
        }
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Réf., description…"
          />
        </FilterField>
        <FilterField label="Du">
          <input type="date" value={duF} onChange={(e) => setDuF(e.target.value)} />
        </FilterField>
        <FilterField label="Au">
          <input type="date" value={auF} onChange={(e) => setAuF(e.target.value)} />
        </FilterField>
        <FilterField label="Statut">
          <SearchableSelect
            value={statutF}
            onChange={setStatutF}
            allowEmpty
            emptyLabel="Tous"
            options={[
              { value: "OUVERTE", label: "Ouverte" },
              { value: "EN_COURS", label: "En cours" },
              { value: "RESOLUE", label: "Résolue" },
              { value: "CLOTUREE", label: "Clôturée" },
            ]}
          />
        </FilterField>
        <FilterField label="Priorité">
          <SearchableSelect
            value={prioF}
            onChange={setPrioF}
            allowEmpty
            emptyLabel="Toutes"
            options={[
              { value: "BASSE", label: "Basse" },
              { value: "NORMALE", label: "Normale" },
              { value: "HAUTE", label: "Haute" },
              { value: "URGENTE", label: "Urgente" },
            ]}
          />
        </FilterField>
        {canWriteSociete && (
          <FilterField label="Revendeur gros">
            <SearchableSelect
              value={grosF}
              onChange={setGrosF}
              allowEmpty
              emptyLabel="Tous"
              options={grosList.map((g) => ({
                value: g.id,
                label: `${g.code} — ${g.raison_sociale}`,
              }))}
            />
          </FilterField>
        )}
        <FilterField label="Zone">
          <SearchableSelect
            value={zoneF}
            onChange={setZoneF}
            allowEmpty
            emptyLabel="Toutes les zones"
            options={zones.map((z) => ({ value: z.id, label: `${z.code} — ${z.nom}` }))}
          />
        </FilterField>
        <FilterField label="Point de vente">
          <SearchableSelect
            value={pdvF}
            onChange={setPdvF}
            allowEmpty
            emptyLabel="Tous"
            options={pdvsFiltered.map((p) => ({
              value: p.id,
              label: `${p.code} — ${p.nom}`,
            }))}
          />
        </FilterField>
        <FilterField label="État conservateur">
          <SearchableSelect
            value={etatF}
            onChange={setEtatF}
            allowEmpty
            emptyLabel="Tous"
            options={ETATS_FRIGO.map((e) => ({ value: e, label: etatFrigoLabel(e) }))}
          />
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Réf.</th>
              <th>Date</th>
              <th>Affectation</th>
              <th>État conservateur</th>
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
                <td className="mono">{(r.date_creation ?? "").slice(0, 10) || "—"}</td>
                <td>
                  <span className="pdv-cell">
                    <span>{affLabel(r.affectation_id)}</span>
                    <ItineraireButton pdvId={ctxOf(r.affectation_id)?.pv?.id ?? ""} />
                  </span>
                </td>
                <td>
                  <span className={`etat-sum etat-${ctxOf(r.affectation_id)?.frigo?.etat ?? ""}`}>
                    {etatFrigoLabel(ctxOf(r.affectation_id)?.frigo?.etat ?? "—")}
                  </span>
                </td>
                <td>
                  <span className={`prio prio-${r.priorite}`}>{prioriteLabel(r.priorite)}</span>
                </td>
                <td>
                  <span className={`statut-sum statut-${r.statut}`}>{statutLabel(r.statut)}</span>
                </td>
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
            <h4>Historique réparations (conservateur)</h4>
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
                  Affectation (conservateur @ PdV)
                  <SearchableSelect
                    required
                    value={form.affectation_id}
                    onChange={(v) => setForm({ ...form, affectation_id: v })}
                    allowEmpty
                    emptyLabel="Choisir…"
                    options={affs
                      .filter((a) => !a.periode_fin)
                      .map((a) => ({ value: a.id, label: affLabel(a.id) }))}
                  />
                </label>
                <label>
                  Priorité
                  <SearchableSelect
                    value={form.priorite}
                    onChange={(v) => setForm({ ...form, priorite: v })}
                    options={[
                      { value: "BASSE", label: "Basse" },
                      { value: "NORMALE", label: "Normale" },
                      { value: "HAUTE", label: "Haute" },
                      { value: "URGENTE", label: "Urgente" },
                    ]}
                  />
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
