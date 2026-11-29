import { useEffect, useMemo, useState } from "react";
import { Audit, PointVente, fetchAudits, fetchPointsVente } from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

export function AuditsPage() {
  const { token, estAuditeur, canWriteSociete } = useSession();
  const [rows, setRows] = useState<Audit[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
  const [q, setQ] = useState("");
  const [statutF, setStatutF] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    Promise.all([fetchAudits(token), fetchPointsVente(token)])
      .then(([a, p]) => {
        setRows(a);
        setPdvs(p);
      })
      .catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const pdvNom = (id: string) => {
    const p = pdvs.find((x) => x.id === id);
    return p ? `${p.code} — ${p.nom}` : id.slice(0, 8);
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (statutF && r.statut !== statutF) return false;
      if (!needle) return true;
      return `${r.reference} ${r.statut} ${pdvNom(r.point_vente_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, statutF, pdvs]);

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">{estAuditeur ? "Terrain" : "Société"}</p>
          <h2>Audits</h2>
          <p className="lede">
            {estAuditeur
              ? "Vos missions d'audit points de vente."
              : "Audits planifiés sur le réseau (vue pilotage)."}
          </p>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}
      <FilterBar resultCount={filtered.length} resultLabel="audits">
        <FilterField label="Recherche">
          <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Réf., PdV…" />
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
      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Référence</th>
              <th>Point de vente</th>
              <th>Planifié</th>
              <th>Statut</th>
              {canWriteSociete && <th>Auditeur</th>}
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.reference}</td>
                <td>{pdvNom(r.point_vente_id)}</td>
                <td>{r.date_planifiee}</td>
                <td>{r.statut}</td>
                {canWriteSociete && <td className="mono">{r.auditeur_id.slice(0, 8)}…</td>}
              </tr>
            ))}
          </tbody>
        </table>
        {filtered.length === 0 && <p className="empty-hint padded">Aucun audit.</p>}
      </div>
    </div>
  );
}
