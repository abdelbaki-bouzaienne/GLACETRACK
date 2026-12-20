import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Affectation,
  PointVente,
  Refrigerateur,
  cloturerAffectation,
  confirmerAffectation,
  createAffectation,
  deleteAffectation,
  executerAffectation,
  fetchAffectations,
  fetchPointsVente,
  fetchRefrigerateurs,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { ItineraireButton } from "../components/ItineraireButton";
import { SearchableSelect } from "../components/SearchableSelect";
import { useSession } from "../session";

function ouiNon(v: string | null | undefined): string {
  return v ? "Oui" : "Non";
}

export function AffectationsPage() {
  const { token, canWriteParc, estGros } = useSession();
  const [rows, setRows] = useState<Affectation[]>([]);
  const [frigos, setFrigos] = useState<Refrigerateur[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [q, setQ] = useState("");
  const [pdvF, setPdvF] = useState("");
  const [duF, setDuF] = useState("");
  const [auF, setAuF] = useState("");
  const [livraisonF, setLivraisonF] = useState("");
  const [activesOnly, setActivesOnly] = useState(true);
  const [form, setForm] = useState({
    refrigerateur_id: "",
    point_vente_id: "",
    date_debut: new Date().toISOString().slice(0, 10),
  });

  async function reload() {
    const [a, f, p] = await Promise.all([
      fetchAffectations(token, activesOnly),
      fetchRefrigerateurs(token),
      fetchPointsVente(token),
    ]);
    setRows(a);
    setFrigos(f);
    setPdvs(p);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, activesOnly]);

  const serie = (id: string) =>
    frigos.find((f) => f.id === id)?.numero_serie ?? id.slice(0, 8);
  const pdvNom = (id: string) => {
    const p = pdvs.find((x) => x.id === id);
    return p ? `${p.nom} — ${p.code}` : id.slice(0, 8);
  };

  /** Conservateurs non affectés (pour création société / gros) */
  const frigosLibres = useMemo(
    () => frigos.filter((f) => !f.point_vente_id),
    [frigos]
  );

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (pdvF && r.point_vente_id !== pdvF) return false;
      const debut = (r.periode_debut ?? "").slice(0, 10);
      const fin = (r.periode_fin ?? "9999-12-31").slice(0, 10);
      if (duF && fin < duF) return false;
      if (auF && debut > auF) return false;
      if (livraisonF === "attente" && r.confirme_le) return false;
      if (livraisonF === "confirme" && (!r.confirme_le || r.execute_le)) return false;
      if (livraisonF === "execute" && !r.execute_le) return false;
      if (!needle) return true;
      return `${serie(r.refrigerateur_id)} ${pdvNom(r.point_vente_id)} ${r.periode_debut}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, pdvF, duF, auF, livraisonF, frigos, pdvs]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createAffectation(token, {
        refrigerateur_id: form.refrigerateur_id,
        point_vente_id: form.point_vente_id,
        date_debut: form.date_debut,
      });
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Affectation impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onCloture(a: Affectation) {
    if (!canWriteParc) return;
    const date_fin = new Date().toISOString().slice(0, 10);
    try {
      await cloturerAffectation(token, a.id, { date_fin, version: a.version });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Clôture impossible");
    }
  }

  async function onDelete(a: Affectation) {
    if (!canWriteParc) return;
    if (!confirm("Supprimer définitivement cette affectation ?")) return;
    try {
      await deleteAffectation(token, a.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  async function onConfirmer(a: Affectation) {
    if (!estGros) return;
    try {
      await confirmerAffectation(token, a.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Confirmation impossible");
    }
  }

  async function onExecuter(a: Affectation) {
    if (!estGros) return;
    try {
      await executerAffectation(token, a.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Exécution impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Parc</p>
          <h2>Affectations</h2>
          <p className="lede">
            Société propose l’affectation → gros confirme / exécute la livraison.
          </p>
        </div>
        {canWriteParc && (
          <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
            Nouvelle affectation
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={filtered.length}
        resultLabel="affectations"
        filtersActive={Boolean(q || pdvF || duF || auF || livraisonF || !activesOnly)}
        onReset={() => {
          setQ("");
          setPdvF("");
          setDuF("");
          setAuF("");
          setLivraisonF("");
          setActivesOnly(true);
        }}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Série, PdV…"
          />
        </FilterField>
        <FilterField label="Point de vente">
          <SearchableSelect
            value={pdvF}
            onChange={setPdvF}
            allowEmpty
            emptyLabel="Tous"
            options={pdvs.map((p) => ({ value: p.id, label: `${p.nom} — ${p.code}` }))}
          />
        </FilterField>
        <FilterField label="Du">
          <input type="date" value={duF} onChange={(e) => setDuF(e.target.value)} />
        </FilterField>
        <FilterField label="Au">
          <input type="date" value={auF} onChange={(e) => setAuF(e.target.value)} />
        </FilterField>
        <FilterField label="Livraison">
          <SearchableSelect
            value={livraisonF}
            onChange={setLivraisonF}
            allowEmpty
            emptyLabel="Toutes"
            options={[
              { value: "attente", label: "En attente" },
              { value: "confirme", label: "Confirmée" },
              { value: "execute", label: "Exécutée" },
            ]}
          />
        </FilterField>
        <FilterField label="Période">
          <SearchableSelect
            value={activesOnly ? "1" : "0"}
            onChange={(v) => setActivesOnly(v === "1")}
            options={[
              { value: "1", label: "Actives" },
              { value: "0", label: "Toutes" },
            ]}
          />
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Conservateur</th>
              <th>Point de vente</th>
              <th>Début</th>
              <th>Fin</th>
              <th>Confirmé</th>
              <th>Exécuté</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{serie(r.refrigerateur_id)}</td>
                <td>
                  <span className="pdv-cell">
                    <span>{pdvNom(r.point_vente_id)}</span>
                    <ItineraireButton pdvId={r.point_vente_id} />
                  </span>
                </td>
                <td>{r.periode_debut}</td>
                <td>{r.periode_fin ?? "—"}</td>
                <td>{ouiNon(r.confirme_le)}</td>
                <td>{ouiNon(r.execute_le)}</td>
                <td className="row-actions">
                  {estGros && !r.periode_fin && !r.confirme_le && (
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => onConfirmer(r)}
                    >
                      Confirmer
                    </button>
                  )}
                  {estGros && !r.periode_fin && !r.execute_le && (
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => onExecuter(r)}
                    >
                      Exécuter
                    </button>
                  )}
                  {canWriteParc && !r.periode_fin && (
                    <>
                      <button type="button" className="btn-link" onClick={() => onCloture(r)}>
                        Clôturer
                      </button>
                      <button
                        type="button"
                        className="btn-link danger"
                        onClick={() => onDelete(r)}
                      >
                        Supprimer
                      </button>
                    </>
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucune affectation.</p>}
      </div>

      {open && canWriteParc && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Affecter un conservateur</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Conservateur (non affecté)
              <SearchableSelect
                required
                value={form.refrigerateur_id}
                onChange={(v) => setForm({ ...form, refrigerateur_id: v })}
                allowEmpty
                emptyLabel="Choisir…"
                options={frigosLibres.map((f) => ({
                  value: f.id,
                  label: `${f.numero_serie} · ${f.etat}`,
                }))}
              />
            </label>
            <label>
              Point de vente
              <SearchableSelect
                required
                value={form.point_vente_id}
                onChange={(v) => setForm({ ...form, point_vente_id: v })}
                allowEmpty
                emptyLabel="Choisir…"
                options={pdvs.map((p) => ({
                  value: p.id,
                  label: `${p.nom} — ${p.code}`,
                }))}
              />
            </label>
            <label>
              Date de début
              <input
                type="date"
                required
                value={form.date_debut}
                onChange={(e) => setForm({ ...form, date_debut: e.target.value })}
              />
            </label>
            {!estGros && (
              <p className="muted">
                Affectation proposée : le revendeur gros confirmera puis exécutera la
                livraison.
              </p>
            )}
            {estGros && (
              <p className="muted">
                Création gros : confirmation et exécution marquées automatiquement.
              </p>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Affecter"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
