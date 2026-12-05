import { useEffect, useState } from "react";
import {
  ActionCorrective,
  Audit,
  CritereAudit,
  ResultatAudit,
  createActionCorrective,
  fetchActionsCorrectives,
  fetchCriteresAudit,
  fetchResultatsAudit,
  patchAudit,
  saveResultatAudit,
} from "../api";
import { useSession } from "../session";
import { FileUpload } from "./FileUpload";
import { SearchableSelect } from "./SearchableSelect";

type Props = {
  audit: Audit;
  onClose: () => void;
  onChanged: () => void;
};

export function AuditRealisation({ audit, onClose, onChanged }: Props) {
  const { token, estAuditeur, canWriteSociete, user } = useSession();
  const canSaisir = estAuditeur || canWriteSociete;
  const [criteres, setCriteres] = useState<CritereAudit[]>([]);
  const [resultats, setResultats] = useState<ResultatAudit[]>([]);
  const [actions, setActions] = useState<ActionCorrective[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [drafts, setDrafts] = useState<
    Record<string, { resultat: string; gravite: string; commentaire: string }>
  >({});

  async function reload() {
    const [c, r, a] = await Promise.all([
      fetchCriteresAudit(token, audit.modele_id),
      fetchResultatsAudit(token, audit.id),
      fetchActionsCorrectives(token),
    ]);
    setCriteres(c);
    setResultats(r);
    setActions(a.filter((x) => r.some((res) => res.id === x.resultat_id)));
    const d: typeof drafts = {};
    for (const cr of c) {
      const existing = r.find((x) => x.critere_id === cr.id);
      d[cr.id] = {
        resultat: existing?.resultat ?? "CONFORME",
        gravite: existing?.gravite ?? "MINEURE",
        commentaire: existing?.commentaire ?? "",
      };
    }
    setDrafts(d);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, audit.id]);

  async function saveCritere(critereId: string) {
    if (!canSaisir) return;
    const d = drafts[critereId];
    if (!d) return;
    setBusy(true);
    setError(null);
    try {
      await saveResultatAudit(token, {
        audit_id: audit.id,
        critere_id: critereId,
        resultat: d.resultat,
        gravite: d.resultat === "NON_CONFORME" ? d.gravite : null,
        commentaire: d.commentaire || null,
      });
      await reload();
      onChanged();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function addAction(resultatId: string) {
    if (!canSaisir) return;
    const desc = prompt("Description de l'action corrective ?");
    if (!desc) return;
    const echeance = prompt("Échéance (YYYY-MM-DD) ?", new Date().toISOString().slice(0, 10));
    if (!echeance) return;
    setBusy(true);
    try {
      await createActionCorrective(token, {
        resultat_id: resultatId,
        description: desc,
        echeance,
        responsable_id: user?.id ?? null,
      });
      await reload();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Action impossible");
    } finally {
      setBusy(false);
    }
  }

  async function terminer() {
    if (!canSaisir) return;
    const missing = criteres.filter(
      (c) => c.obligatoire && !resultats.some((r) => r.critere_id === c.id)
    );
    if (missing.length) {
      setError(`Critères obligatoires non saisis : ${missing.map((m) => m.code).join(", ")}`);
      return;
    }
    setBusy(true);
    try {
      await patchAudit(token, audit.id, {
        version: audit.version,
        statut: "TERMINE",
        date_realisation: new Date().toISOString(),
      });
      onChanged();
      onClose();
    } catch (e) {
      setError(e instanceof Error ? e.message : "Clôture impossible");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="drawer-backdrop" onClick={onClose}>
      <div className="drawer glass drawer-wide" onClick={(e) => e.stopPropagation()}>
        <header className="drawer-head">
          <div>
            <h3>Réalisation — {audit.reference}</h3>
            <p className="muted">
              Statut {audit.statut} · critères du modèle · photos si requises
            </p>
          </div>
          <button type="button" className="btn-ghost" onClick={onClose}>
            Fermer
          </button>
        </header>
        {error && <div className="error banner">{error}</div>}

        <div className="audit-criteres">
          {criteres.map((c) => {
            const res = resultats.find((r) => r.critere_id === c.id);
            const d = drafts[c.id] ?? {
              resultat: "CONFORME",
              gravite: "MINEURE",
              commentaire: "",
            };
            return (
              <section key={c.id} className="critere-block">
                <header>
                  <strong>
                    {c.libelle} — {c.code}
                  </strong>
                  {c.obligatoire && <span className="badge">Obligatoire</span>}
                  {c.photo_requise && <span className="badge">Photo</span>}
                </header>
                {canSaisir && audit.statut !== "TERMINE" && audit.statut !== "ANNULE" ? (
                  <>
                    <label>
                      Résultat
                      <SearchableSelect
                        value={d.resultat}
                        onChange={(v) =>
                          setDrafts({
                            ...drafts,
                            [c.id]: { ...d, resultat: v },
                          })
                        }
                        options={[
                          { value: "CONFORME", label: "Conforme" },
                          { value: "NON_CONFORME", label: "Non conforme" },
                          { value: "NON_APPLICABLE", label: "Non applicable" },
                        ]}
                      />
                    </label>
                    {d.resultat === "NON_CONFORME" && (
                      <label>
                        Gravité
                        <SearchableSelect
                          value={d.gravite}
                          onChange={(v) =>
                            setDrafts({
                              ...drafts,
                              [c.id]: { ...d, gravite: v },
                            })
                          }
                          options={[
                            { value: "MINEURE", label: "Mineure" },
                            { value: "MAJEURE", label: "Majeure" },
                            { value: "CRITIQUE", label: "Critique" },
                          ]}
                        />
                      </label>
                    )}
                    <label>
                      Commentaire
                      <textarea
                        rows={2}
                        value={d.commentaire}
                        onChange={(e) =>
                          setDrafts({
                            ...drafts,
                            [c.id]: { ...d, commentaire: e.target.value },
                          })
                        }
                      />
                    </label>
                    <div className="row-actions">
                      <button
                        type="button"
                        className="btn-primary"
                        disabled={busy}
                        onClick={() => saveCritere(c.id)}
                      >
                        Enregistrer critère
                      </button>
                      {res && d.resultat === "NON_CONFORME" && (
                        <button
                          type="button"
                          className="btn-link"
                          onClick={() => addAction(res.id)}
                        >
                          + Action corrective
                        </button>
                      )}
                    </div>
                  </>
                ) : (
                  <p>
                    {res
                      ? `${res.resultat}${res.gravite ? ` (${res.gravite})` : ""} — ${res.commentaire ?? "—"}`
                      : "Non saisi"}
                  </p>
                )}
                {(c.photo_requise || res) && (
                  <FileUpload
                    categorie="AUDIT"
                    link={
                      res
                        ? { resultat_id: res.id }
                        : { audit_id: audit.id }
                    }
                    label="Photo du critère"
                    readOnly={!canSaisir || audit.statut === "TERMINE"}
                  />
                )}
                {res &&
                  actions
                    .filter((a) => a.resultat_id === res.id)
                    .map((a) => (
                      <p key={a.id} className="muted">
                        Action : {a.description} — {a.statut} (éch. {a.echeance})
                      </p>
                    ))}
              </section>
            );
          })}
        </div>

        {canSaisir && audit.statut !== "TERMINE" && audit.statut !== "ANNULE" && (
          <button type="button" className="btn-primary" disabled={busy} onClick={terminer}>
            Clôturer l&apos;audit (TERMINE)
          </button>
        )}
      </div>
    </div>
  );
}
