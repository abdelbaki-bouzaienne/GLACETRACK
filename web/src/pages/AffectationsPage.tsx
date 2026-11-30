import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Affectation,
  PointVente,
  Refrigerateur,
  cloturerAffectation,
  createAffectation,
  deleteAffectation,
  fetchAffectations,
  fetchPointsVente,
  fetchRefrigerateurs,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function AffectationsPage() {
  const { token, canWriteReseau } = useSession();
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
    return p ? `${p.code} — ${p.nom}` : id.slice(0, 8);
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (pdvF && r.point_vente_id !== pdvF) return false;
      const debut = (r.periode_debut ?? "").slice(0, 10);
      const fin = (r.periode_fin ?? "9999-12-31").slice(0, 10);
      // Chevauchement [Du, Au] avec la période d'affectation
      if (duF && fin < duF) return false;
      if (auF && debut > auF) return false;
      if (!needle) return true;
      return `${serie(r.refrigerateur_id)} ${pdvNom(r.point_vente_id)} ${r.periode_debut}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, pdvF, duF, auF, frigos, pdvs]);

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
    if (!canWriteReseau) return;
    const date_fin = new Date().toISOString().slice(0, 10);
    try {
      await cloturerAffectation(token, a.id, { date_fin, version: a.version });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Clôture impossible");
    }
  }

  async function onDelete(a: Affectation) {
    if (!canWriteReseau) return;
    if (!confirm("Supprimer définitivement cette affectation ?")) return;
    try {
      await deleteAffectation(token, a.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Parc</p>
          <h2>Affectations</h2>
          <p className="lede">Frigo ↔ PdV — gérées par le revendeur gros.</p>
        </div>
        {canWriteReseau && (
          <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
            Nouvelle affectation
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar resultCount={filtered.length} resultLabel="affectations">
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Série, PdV…"
          />
        </FilterField>
        <FilterField label="Point de vente">
          <select value={pdvF} onChange={(e) => setPdvF(e.target.value)}>
            <option value="">Tous</option>
            {pdvs.map((p) => (
              <option key={p.id} value={p.id}>
                {p.code} — {p.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Du">
          <input type="date" value={duF} onChange={(e) => setDuF(e.target.value)} />
        </FilterField>
        <FilterField label="Au">
          <input type="date" value={auF} onChange={(e) => setAuF(e.target.value)} />
        </FilterField>
        <FilterField label="Période">
          <select
            value={activesOnly ? "1" : "0"}
            onChange={(e) => setActivesOnly(e.target.value === "1")}
          >
            <option value="1">Actives</option>
            <option value="0">Toutes</option>
          </select>
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Frigo</th>
              <th>Point de vente</th>
              <th>Début</th>
              <th>Fin</th>
              <th />
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{serie(r.refrigerateur_id)}</td>
                <td>{pdvNom(r.point_vente_id)}</td>
                <td>{r.periode_debut}</td>
                <td>{r.periode_fin ?? "—"}</td>
                <td className="row-actions">
                  {canWriteReseau && !r.periode_fin && (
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

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Affecter un frigo</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Frigo
              <select
                required
                value={form.refrigerateur_id}
                onChange={(e) => setForm({ ...form, refrigerateur_id: e.target.value })}
              >
                <option value="">Choisir…</option>
                {frigos.map((f) => (
                  <option key={f.id} value={f.id}>
                    {f.numero_serie} · {f.etat}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Point de vente
              <select
                required
                value={form.point_vente_id}
                onChange={(e) => setForm({ ...form, point_vente_id: e.target.value })}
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
              Date de début
              <input
                type="date"
                required
                value={form.date_debut}
                onChange={(e) => setForm({ ...form, date_debut: e.target.value })}
              />
            </label>
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Affecter"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
