import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  HistoriqueReparation,
  ModeleRefrigerateur,
  Refrigerateur,
  createRefrigerateur,
  deleteRefrigerateur,
  fetchHistoriqueFrigo,
  fetchModeles,
  fetchRefrigerateurs,
  frigoQrUrl,
  patchRefrigerateur,
} from "../api";
import { FileUpload } from "../components/FileUpload";
import { FilterBar, FilterField } from "../components/FilterBar";
import { useSession } from "../session";

function etatLabel(etat: string): string {
  if (etat === "FONCTIONNEL") return "Fonctionnel";
  if (etat === "EN_MAINTENANCE") return "Maintenance";
  if (etat === "EN_PANNE") return "En panne";
  if (etat === "HORS_SERVICE") return "Hors service";
  return etat;
}

const ETATS = ["FONCTIONNEL", "EN_MAINTENANCE", "EN_PANNE", "HORS_SERVICE"];

export function FrigosPage() {
  const { token, canWriteReseau } = useSession();
  const [rows, setRows] = useState<Refrigerateur[]>([]);
  const [modeles, setModeles] = useState<ModeleRefrigerateur[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Refrigerateur | null>(null);
  const [detail, setDetail] = useState<Refrigerateur | null>(null);
  const [histo, setHisto] = useState<HistoriqueReparation[]>([]);
  const [q, setQ] = useState("");
  const [etatF, setEtatF] = useState("");
  const [modeleF, setModeleF] = useState("");
  const [form, setForm] = useState({
    numero_serie: "",
    modele_id: "",
    date_acquisition: "",
    etat: "FONCTIONNEL",
  });

  async function reload() {
    const [r, m] = await Promise.all([
      fetchRefrigerateurs(token),
      fetchModeles(token),
    ]);
    setRows(r);
    setModeles(m);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const modeleLabel = (id: string) => {
    const m = modeles.find((x) => x.id === id);
    return m ? `${m.marque} ${m.modele}` : id.slice(0, 8);
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      if (etatF && r.etat !== etatF) return false;
      if (modeleF && r.modele_id !== modeleF) return false;
      if (!needle) return true;
      return [r.numero_serie, modeleLabel(r.modele_id), r.etat]
        .join(" ")
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, etatF, modeleF, modeles]);

  function openCreate() {
    setEditing(null);
    setForm({
      numero_serie: "",
      modele_id: "",
      date_acquisition: "",
      etat: "FONCTIONNEL",
    });
    setOpen(true);
  }

  function openEdit(r: Refrigerateur) {
    setEditing(r);
    setForm({
      numero_serie: r.numero_serie,
      modele_id: r.modele_id,
      date_acquisition: r.date_acquisition ?? "",
      etat: r.etat,
    });
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        await patchRefrigerateur(token, editing.id, {
          etat: form.etat,
          modele_id: form.modele_id,
          date_acquisition: form.date_acquisition || null,
          version: editing.version,
        });
      } else {
        await createRefrigerateur(token, {
          numero_serie: form.numero_serie,
          modele_id: form.modele_id,
          date_acquisition: form.date_acquisition || null,
          etat: form.etat,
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

  async function onDelete(r: Refrigerateur) {
    if (!canWriteReseau) return;
    if (!confirm(`Supprimer le frigo ${r.numero_serie} ?`)) return;
    try {
      await deleteRefrigerateur(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  async function openDetail(r: Refrigerateur) {
    setDetail(r);
    try {
      setHisto(await fetchHistoriqueFrigo(token, r.id));
    } catch (err) {
      setError(err instanceof Error ? err.message : "Historique impossible");
      setHisto([]);
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Parc</p>
          <h2>Réfrigérateurs</h2>
          <p className="lede">Frigos du réseau — CRUD revendeur gros, affectés aux PdV.</p>
        </div>
        {canWriteReseau && (
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau frigo
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar resultCount={filtered.length} resultLabel="frigos">
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="N° série, modèle…"
          />
        </FilterField>
        <FilterField label="État">
          <select value={etatF} onChange={(e) => setEtatF(e.target.value)}>
            <option value="">Tous</option>
            {ETATS.map((e) => (
              <option key={e} value={e}>
                {etatLabel(e)}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Modèle">
          <select value={modeleF} onChange={(e) => setModeleF(e.target.value)}>
            <option value="">Tous</option>
            {modeles.map((m) => (
              <option key={m.id} value={m.id}>
                {m.marque} {m.modele}
              </option>
            ))}
          </select>
        </FilterField>
      </FilterBar>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>N° série</th>
              <th>Modèle</th>
              <th>Acquisition</th>
              <th>État</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.numero_serie}</td>
                <td>{modeleLabel(r.modele_id)}</td>
                <td>{r.date_acquisition ?? "—"}</td>
                <td>
                  <span className={`badge etat-${r.etat}`}>{etatLabel(r.etat)}</span>
                </td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openDetail(r)}>
                    Fiche / QR
                  </button>
                  {canWriteReseau && (
                    <>
                      <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                        Modifier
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
        {filtered.length === 0 && <p className="empty-hint padded">Aucun réfrigérateur.</p>}
      </div>

      {detail && (
        <div className="drawer-backdrop" onClick={() => setDetail(null)}>
          <div className="drawer glass drawer-wide" onClick={(e) => e.stopPropagation()}>
            <header className="drawer-head">
              <div>
                <h3>Fiche {detail.numero_serie}</h3>
                <p className="muted">
                  {modeleLabel(detail.modele_id)} · {etatLabel(detail.etat)}
                </p>
              </div>
              <button type="button" className="btn-ghost" onClick={() => setDetail(null)}>
                Fermer
              </button>
            </header>
            <div className="frigo-detail-grid">
              <div>
                <h4>QR code</h4>
                <img
                  className="qr-preview"
                  src={`${frigoQrUrl(detail.id)}?t=${token.slice(0, 8)}`}
                  alt={`QR ${detail.numero_serie}`}
                  onError={(e) => {
                    const img = e.currentTarget;
                    fetch(frigoQrUrl(detail.id), {
                      headers: { Authorization: `Bearer ${token}` },
                    })
                      .then((r) => r.blob())
                      .then((b) => {
                        img.src = URL.createObjectURL(b);
                      })
                      .catch(() => undefined);
                  }}
                />
                <p className="mono muted">GLACETRACK:FRIGO:{detail.numero_serie}</p>
              </div>
              <div>
                <h4>Photos équipement</h4>
                <FileUpload
                  categorie="REFRIGERATEUR"
                  link={{ refrigerateur_id: detail.id }}
                  label="Ajouter une photo"
                  readOnly={!canWriteReseau}
                />
              </div>
            </div>
            <h4>Historique réparations / terrain</h4>
            {histo.length === 0 ? (
              <p className="empty-hint">Aucun événement.</p>
            ) : (
              <ul className="plain-list histo-list">
                {histo.map((h) => (
                  <li key={`${h.kind}-${h.id}`}>
                    <div>
                      <strong>
                        {h.kind} · {h.libelle}
                      </strong>
                      <span className="muted">
                        {h.date_ref ? String(h.date_ref).slice(0, 19) : "—"} · {h.statut ?? "—"}
                      </span>
                      {h.detail && <span className="muted">{h.detail.slice(0, 120)}</span>}
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le frigo" : "Nouveau réfrigérateur"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                N° de série
                <input
                  required
                  value={form.numero_serie}
                  onChange={(e) => setForm({ ...form, numero_serie: e.target.value })}
                />
              </label>
            )}
            {editing && (
              <p className="mono muted">N° série : {editing.numero_serie}</p>
            )}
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
                    {m.marque} {m.modele} ({m.volume_litres} L)
                  </option>
                ))}
              </select>
            </label>
            <label>
              Date d&apos;acquisition
              <input
                type="date"
                value={form.date_acquisition}
                onChange={(e) => setForm({ ...form, date_acquisition: e.target.value })}
              />
            </label>
            <label>
              État
              <select
                value={form.etat}
                onChange={(e) => setForm({ ...form, etat: e.target.value })}
              >
                {ETATS.map((e) => (
                  <option key={e} value={e}>
                    {etatLabel(e)}
                  </option>
                ))}
              </select>
            </label>
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
