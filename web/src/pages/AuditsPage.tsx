import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Audit,
  AuditComparaison,
  ModeleAudit,
  PointVente,
  Utilisateur,
  comparerAudits,
  createAudit,
  deleteAudit,
  fetchAudits,
  fetchModelesAudit,
  fetchPointsVente,
  fetchUtilisateurs,
  patchAudit,
} from "../api";
import { AuditRealisation } from "../components/AuditRealisation";
import { FilterBar, FilterField } from "../components/FilterBar";
import { ItineraireButton } from "../components/ItineraireButton";
import { ViewSwitch } from "../components/listTools";
import { StatusAgenda } from "../components/StatusAgenda";
import { useSession } from "../session";

type ViewMode = "table" | "agenda";

export function AuditsPage() {
  const { token, estAuditeur, canWriteSociete, canWriteReseau, estGros } = useSession();
  const canPlan = canWriteSociete || estGros;
  const canRealiser = estAuditeur || canWriteSociete;
  const [rows, setRows] = useState<Audit[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [modeles, setModeles] = useState<ModeleAudit[]>([]);
  const [auditeurs, setAuditeurs] = useState<Utilisateur[]>([]);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [duF, setDuF] = useState("");
  const [auF, setAuF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Audit | null>(null);
  const [realising, setRealising] = useState<Audit | null>(null);
  const [cmpA, setCmpA] = useState("");
  const [cmpB, setCmpB] = useState("");
  const [cmp, setCmp] = useState<AuditComparaison | null>(null);
  const [form, setForm] = useState({
    reference: "",
    modele_id: "",
    point_vente_id: "",
    auditeur_id: "",
    date_planifiee: new Date().toISOString().slice(0, 10),
    statut: "PLANIFIE",
    commentaire: "",
  });

  async function reload() {
    const [a, p, m] = await Promise.all([
      fetchAudits(token),
      fetchPointsVente(token),
      fetchModelesAudit(token),
    ]);
    setRows(a);
    setPdvs(p);
    setModeles(m);
    if (canPlan) {
      const u = await fetchUtilisateurs(token);
      setAuditeurs(u.filter((x) => x.profil === "AUDITEUR"));
    }
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const pdvNom = (id: string) => {
    const p = pdvs.find((x) => x.id === id);
    return p ? `${p.code} — ${p.nom}` : id.slice(0, 8);
  };
  const auditeurNom = (id: string) =>
    auditeurs.find((a) => a.id === id)?.nom_complet ?? id.slice(0, 8);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (statutF && r.statut !== statutF) return false;
      const jour = (r.date_planifiee ?? "").slice(0, 10);
      if (duF && jour < duF) return false;
      if (auF && jour > auF) return false;
      if (!needle) return true;
      return `${r.reference} ${r.statut} ${pdvNom(r.point_vente_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, statutF, duF, auF, pdvs]);

  const agendaEvents = useMemo(
    () =>
      filtered.map((r) => ({
        id: r.id,
        date: r.date_planifiee,
        title: r.reference,
        subtitle: pdvNom(r.point_vente_id),
        statut: r.statut,
      })),
    [filtered, pdvs]
  );

  function openCreate() {
    setEditing(null);
    setForm({
      reference: `AUD-${new Date().toISOString().slice(0, 10).replace(/-/g, "")}-001`,
      modele_id: modeles[0]?.id ?? "",
      point_vente_id: "",
      auditeur_id: "",
      date_planifiee: new Date().toISOString().slice(0, 10),
      statut: "PLANIFIE",
      commentaire: "",
    });
    setOpen(true);
  }

  function openEdit(r: Audit) {
    setEditing(r);
    setForm({
      reference: r.reference,
      modele_id: r.modele_id,
      point_vente_id: r.point_vente_id,
      auditeur_id: r.auditeur_id,
      date_planifiee: r.date_planifiee,
      statut: r.statut,
      commentaire: r.commentaire ?? "",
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
          version: editing.version,
          statut: form.statut,
          commentaire: form.commentaire || null,
        };
        if (canPlan) {
          body.date_planifiee = form.date_planifiee;
          body.auditeur_id = form.auditeur_id;
          body.point_vente_id = form.point_vente_id;
        }
        if (form.statut === "TERMINE") {
          body.date_realisation = new Date().toISOString();
        }
        await patchAudit(token, editing.id, body);
      } else {
        await createAudit(token, {
          reference: form.reference,
          modele_id: form.modele_id,
          point_vente_id: form.point_vente_id,
          auditeur_id: form.auditeur_id,
          date_planifiee: form.date_planifiee,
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

  async function onDelete(r: Audit) {
    if (!canPlan) return;
    if (!confirm(`Supprimer l'audit planifié ${r.reference} ?`)) return;
    try {
      await deleteAudit(token, r.id);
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
            {estAuditeur ? "Terrain" : estGros ? "Réseau" : "Société"}
          </p>
          <h2>Audits</h2>
          <p className="lede">
            {canPlan
              ? "Planification des audits PdV par le revendeur gros (ou la société)."
              : "Vos missions d'audit points de vente."}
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
          {canPlan && (
            <button type="button" className="btn-primary" onClick={openCreate}>
              Planifier un audit
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      {(canPlan || canRealiser) && rows.length >= 2 && (
        <section className="panel-block" style={{ marginBottom: "1rem" }}>
          <header className="block-head">
            <h3>Comparer deux audits</h3>
          </header>
          <div className="row-actions" style={{ flexWrap: "wrap", gap: "0.75rem" }}>
            <select value={cmpA} onChange={(e) => setCmpA(e.target.value)}>
              <option value="">Audit A…</option>
              {rows.map((r) => (
                <option key={r.id} value={r.id}>
                  {r.reference}
                </option>
              ))}
            </select>
            <select value={cmpB} onChange={(e) => setCmpB(e.target.value)}>
              <option value="">Audit B…</option>
              {rows.map((r) => (
                <option key={r.id} value={r.id}>
                  {r.reference}
                </option>
              ))}
            </select>
            <button
              type="button"
              className="btn-primary"
              disabled={!cmpA || !cmpB || cmpA === cmpB}
              onClick={() => {
                comparerAudits(token, cmpA, cmpB)
                  .then(setCmp)
                  .catch((e) =>
                    setError(e instanceof Error ? e.message : "Comparaison impossible")
                  );
              }}
            >
              Comparer
            </button>
          </div>
          {cmp && (
            <div className="table-wrap" style={{ marginTop: "0.75rem" }}>
              <p className="muted">
                {cmp.reference_a} ({String(cmp.date_a ?? "").slice(0, 10)}) vs{" "}
                {cmp.reference_b} ({String(cmp.date_b ?? "").slice(0, 10)})
              </p>
              <table className="data-table">
                <thead>
                  <tr>
                    <th>Critère</th>
                    <th>{cmp.reference_a}</th>
                    <th>{cmp.reference_b}</th>
                    <th>Δ</th>
                  </tr>
                </thead>
                <tbody>
                  {cmp.criteres.map((c) => (
                    <tr key={c.critere_id}>
                      <td>
                        {c.code} — {c.libelle}
                      </td>
                      <td>
                        {c.resultat_a ?? "—"}
                        {c.gravite_a ? ` (${c.gravite_a})` : ""}
                      </td>
                      <td>
                        {c.resultat_b ?? "—"}
                        {c.gravite_b ? ` (${c.gravite_b})` : ""}
                      </td>
                      <td>{c.change ? "Oui" : "—"}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
      )}

      <FilterBar
        resultCount={filtered.length}
        resultLabel="audits"
        filtersActive={Boolean(q || statutF || duF || auF)}
        onReset={() => {
          setQ("");
          setStatutF("");
          setDuF("");
          setAuF("");
        }}
      >
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Réf., PdV…" />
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
            <option value="PLANIFIE">Planifié</option>
            <option value="EN_COURS">En cours</option>
            <option value="TERMINE">Terminé</option>
            <option value="ANNULE">Annulé</option>
          </select>
        </FilterField>
      </FilterBar>
      {view === "table" ? (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr>
                <th>Référence</th>
                <th>Point de vente</th>
                <th>Planifié</th>
                <th>Statut</th>
                {(canPlan || canWriteReseau) && <th>Auditeur</th>}
                {(canPlan || estAuditeur) && <th>Actions</th>}
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.reference}</td>
                  <td>
                    <span className="pdv-cell">
                      <span>{pdvNom(r.point_vente_id)}</span>
                      <ItineraireButton pdvId={r.point_vente_id} />
                    </span>
                  </td>
                  <td>{r.date_planifiee}</td>
                  <td>{r.statut}</td>
                  {(canPlan || canWriteReseau) && (
                    <td>{auditeurNom(r.auditeur_id)}</td>
                  )}
                  {(canPlan || estAuditeur) && (
                    <td className="row-actions">
                      {canRealiser && r.statut !== "ANNULE" && (
                        <button
                          type="button"
                          className="btn-link"
                          onClick={() => setRealising(r)}
                        >
                          {r.statut === "TERMINE" ? "Voir résultats" : "Réaliser"}
                        </button>
                      )}
                      <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                        Modifier
                      </button>
                      {canPlan && r.statut === "PLANIFIE" && (
                        <button
                          type="button"
                          className="btn-link danger"
                          onClick={() => onDelete(r)}
                        >
                          Supprimer
                        </button>
                      )}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
          {filtered.length === 0 && <p className="empty-hint padded">Aucun audit.</p>}
        </div>
      ) : (
        <StatusAgenda
          events={agendaEvents}
          emptyHint="Aucun audit planifié ce mois."
          onSelect={(id) => {
            const r = rows.find((x) => x.id === id);
            if (r) openEdit(r);
          }}
        />
      )}

      {realising && (
        <AuditRealisation
          audit={realising}
          onClose={() => setRealising(null)}
          onChanged={() => {
            reload().catch(() => undefined);
          }}
        />
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>{editing ? "Modifier l'audit" : "Planifier un audit"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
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
                  Modèle
                  <select
                    required
                    value={form.modele_id}
                    onChange={(e) => setForm({ ...form, modele_id: e.target.value })}
                  >
                    <option value="">Choisir…</option>
                    {modeles.map((m) => (
                      <option key={m.id} value={m.id}>
                        {m.code} — {m.nom}
                      </option>
                    ))}
                  </select>
                </label>
              </>
            )}
            {(canPlan || !editing) && (
              <>
                <label>
                  Point de vente
                  <select
                    required
                    value={form.point_vente_id}
                    onChange={(e) => setForm({ ...form, point_vente_id: e.target.value })}
                    disabled={Boolean(editing) && !canPlan}
                  >
                    <option value="">Choisir…</option>
                    {pdvs.map((p) => (
                      <option key={p.id} value={p.id}>
                        {p.code} — {p.nom}
                      </option>
                    ))}
                  </select>
                </label>
                <label>
                  Auditeur
                  <select
                    required
                    value={form.auditeur_id}
                    onChange={(e) => setForm({ ...form, auditeur_id: e.target.value })}
                    disabled={Boolean(editing) && !canPlan}
                  >
                    <option value="">Choisir…</option>
                    {auditeurs.map((a) => (
                      <option key={a.id} value={a.id}>
                        {a.nom_complet}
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
                    disabled={Boolean(editing) && !canPlan}
                  />
                </label>
              </>
            )}
            {editing && (
              <>
                <label>
                  Statut
                  <select
                    value={form.statut}
                    onChange={(e) => setForm({ ...form, statut: e.target.value })}
                  >
                    <option value="PLANIFIE">Planifié</option>
                    <option value="EN_COURS">En cours</option>
                    <option value="TERMINE">Terminé</option>
                    <option value="ANNULE">Annulé</option>
                  </select>
                </label>
                <label>
                  Commentaire
                  <textarea
                    rows={3}
                    value={form.commentaire}
                    onChange={(e) => setForm({ ...form, commentaire: e.target.value })}
                  />
                </label>
              </>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Planifier"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
