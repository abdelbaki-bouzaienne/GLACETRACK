import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  HistoriqueReparation,
  ModeleRefrigerateur,
  Refrigerateur,
  RevendeurGros,
  Ville,
  Zone,
  createRefrigerateur,
  deleteRefrigerateur,
  fetchDelegations,
  fetchGouvernorats,
  fetchHistoriqueFrigo,
  fetchModeles,
  fetchRefrigerateurs,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  frigoQrUrl,
  patchRefrigerateur,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { PhotoSlots, SLOTS_FRIGO } from "../components/PhotoSlots";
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
  const { token, canWriteParc, estGros } = useSession();
  const [rows, setRows] = useState<Refrigerateur[]>([]);
  const [modeles, setModeles] = useState<ModeleRefrigerateur[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gros, setGros] = useState<RevendeurGros[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<Refrigerateur | null>(null);
  const [detail, setDetail] = useState<Refrigerateur | null>(null);
  const [histo, setHisto] = useState<HistoriqueReparation[]>([]);
  const [q, setQ] = useState("");
  const [etatF, setEtatF] = useState("");
  const [modeleF, setModeleF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [grosF, setGrosF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [affecteF, setAffecteF] = useState("");
  const [form, setForm] = useState({
    numero_serie: "",
    modele_id: "",
    date_acquisition: "",
    etat: "FONCTIONNEL",
    revendeur_gros_id: "",
  });

  async function reload() {
    const filters = {
      zone_id: zoneF || undefined,
      revendeur_gros_id: grosF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
      modele_id: modeleF || undefined,
      etat: etatF || undefined,
    };
    const [r, m, z, g, gv, d, v] = await Promise.all([
      fetchRefrigerateurs(token, filters),
      fetchModeles(token),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
      fetchVilles(token).catch(() => [] as Ville[]),
    ]);
    setRows(r);
    setModeles(m);
    setZones(z.filter((x) => x.actif !== false));
    setGros(g.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    setVilles(v);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, zoneF, grosF, gouvF, delF, villeF, modeleF, etatF]);

  const modeleLabel = (r: Refrigerateur) => {
    if (r.marque || r.modele) {
      return `${r.marque ?? ""} ${r.modele ?? ""}`.trim();
    }
    const m = modeles.find((x) => x.id === r.modele_id);
    return m ? `${m.marque} ${m.modele}` : r.modele_id.slice(0, 8);
  };

  const volumeOf = (r: Refrigerateur) => {
    if (r.volume_litres != null) return r.volume_litres;
    return modeles.find((m) => m.id === r.modele_id)?.volume_litres ?? 0;
  };

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return rows.filter((r) => {
      const affecte = Boolean(r.point_vente_id);
      if (affecteF === "oui" && !affecte) return false;
      if (affecteF === "non" && affecte) return false;
      if (!needle) return true;
      return [r.numero_serie, modeleLabel(r), r.etat, String(volumeOf(r))]
        .join(" ")
        .toLowerCase()
        .includes(needle);
    });
  }, [rows, q, modeles, affecteF]);

  const volumeTotal = useMemo(
    () => filtered.reduce((sum, r) => sum + volumeOf(r), 0),
    [filtered, modeles]
  );

  const delsFiltered = useMemo(
    () => dels.filter((d) => !gouvF || d.gouvernorat_id === gouvF),
    [dels, gouvF]
  );
  const villesFiltered = useMemo(
    () =>
      villes.filter((v) => {
        if (villeF && v.id === villeF) return true;
        if (delF && v.delegation_id !== delF) return false;
        if (zoneF && (v.zone_id ?? "") !== zoneF) return false;
        if (gouvF) {
          const del = dels.find((d) => d.id === v.delegation_id);
          if (del && del.gouvernorat_id !== gouvF) return false;
        }
        return true;
      }),
    [villes, dels, gouvF, delF, zoneF, villeF]
  );

  function openCreate() {
    setEditing(null);
    setForm({
      numero_serie: "",
      modele_id: "",
      date_acquisition: "",
      etat: "FONCTIONNEL",
      revendeur_gros_id: "",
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
      revendeur_gros_id: r.revendeur_gros_id ?? "",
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
        const body: Record<string, unknown> = {
          numero_serie: form.numero_serie,
          modele_id: form.modele_id,
          date_acquisition: form.date_acquisition || null,
          etat: form.etat,
        };
        if (!estGros) {
          if (!form.revendeur_gros_id) {
            setError("Sélectionnez le revendeur gros");
            setBusy(false);
            return;
          }
          body.revendeur_gros_id = form.revendeur_gros_id;
        }
        await createRefrigerateur(token, body);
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
    if (!canWriteParc) return;
    if (!confirm(`Supprimer le conservateur ${r.numero_serie} ?`)) return;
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

  const formModeleVolume =
    modeles.find((m) => m.id === form.modele_id)?.volume_litres ?? null;

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Parc</p>
          <h2>Conservateurs</h2>
          <p className="lede">
            Création sans affectation → affectation société → confirmation/livraison gros.
          </p>
        </div>
        {canWriteParc && (
          <button type="button" className="btn-primary" onClick={openCreate}>
            + Nouveau conservateur
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        resultCount={filtered.length}
        resultLabel="conservateurs"
        filtersActive={Boolean(
          q || zoneF || grosF || gouvF || delF || villeF || modeleF || etatF || affecteF,
        )}
        onReset={() => {
          setQ("");
          setZoneF("");
          setGrosF("");
          setGouvF("");
          setDelF("");
          setVilleF("");
          setModeleF("");
          setEtatF("");
          setAffecteF("");
        }}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="N° série, modèle…"
          />
        </FilterField>
        <FilterField label="Zone">
          <select value={zoneF} onChange={(e) => setZoneF(e.target.value)}>
            <option value="">Toutes les zones</option>
            {zones.map((z) => (
              <option key={z.id} value={z.id}>
                {z.code} — {z.nom}
              </option>
            ))}
          </select>
        </FilterField>
        {!estGros && (
          <FilterField label="Revendeur gros">
            <select value={grosF} onChange={(e) => setGrosF(e.target.value)}>
              <option value="">Tous</option>
              {gros.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.code} — {g.raison_sociale}
                </option>
              ))}
            </select>
          </FilterField>
        )}
        <FilterField label="Gouvernorat">
          <select
            value={gouvF}
            onChange={(e) => {
              setGouvF(e.target.value);
              setDelF("");
              setVilleF("");
            }}
          >
            <option value="">Tous les gouvernorats</option>
            {gouv.map((g) => (
              <option key={g.id} value={g.id}>
                {g.code} — {g.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Délégation">
          <select
            value={delF}
            onChange={(e) => {
              setDelF(e.target.value);
              setVilleF("");
            }}
          >
            <option value="">Toutes les délégations</option>
            {delsFiltered.map((d) => (
              <option key={d.id} value={d.id}>
                {d.code} — {d.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Ville">
          <select value={villeF} onChange={(e) => setVilleF(e.target.value)}>
            <option value="">Toutes les villes</option>
            {villesFiltered.map((v) => (
              <option key={v.id} value={v.id}>
                {v.code} — {v.nom}
              </option>
            ))}
          </select>
        </FilterField>
        <FilterField label="Modèle">
          <select value={modeleF} onChange={(e) => setModeleF(e.target.value)}>
            <option value="">Tous</option>
            {modeles.map((m) => (
              <option key={m.id} value={m.id}>
                {m.marque} {m.modele} ({m.volume_litres} L)
              </option>
            ))}
          </select>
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
        <FilterField label="Affecté PdV">
          <select value={affecteF} onChange={(e) => setAffecteF(e.target.value)}>
            <option value="">Tous</option>
            <option value="oui">Oui</option>
            <option value="non">Non</option>
          </select>
        </FilterField>
      </FilterBar>

      <p className="banner muted" style={{ marginTop: 0 }}>
        {filtered.length} conservateur{filtered.length > 1 ? "s" : ""} ·{" "}
        {volumeTotal.toLocaleString("fr-TN")} L
      </p>

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>N° série</th>
              <th>Modèle</th>
              <th>Volume (L)</th>
              <th>Acquisition</th>
              <th>État</th>
              <th>Affecté PdV</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {filtered.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.numero_serie}</td>
                <td>{modeleLabel(r)}</td>
                <td className="mono">{volumeOf(r) || "—"}</td>
                <td>{r.date_acquisition ?? "—"}</td>
                <td>
                  <span className={`badge etat-${r.etat}`}>{etatLabel(r.etat)}</span>
                </td>
                <td>{r.point_vente_id ? "Oui" : "Non"}</td>
                <td className="row-actions">
                  <button type="button" className="btn-link" onClick={() => openDetail(r)}>
                    Fiche / QR
                  </button>
                  {canWriteParc && (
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
        {filtered.length === 0 && <p className="empty-hint padded">Aucun conservateur.</p>}
      </div>

      {detail && (
        <div className="drawer-backdrop" onClick={() => setDetail(null)}>
          <div className="drawer glass drawer-wide" onClick={(e) => e.stopPropagation()}>
            <header className="drawer-head">
              <div>
                <h3>Fiche {detail.numero_serie}</h3>
                <p className="muted">
                  {modeleLabel(detail)} · {volumeOf(detail)} L · {etatLabel(detail.etat)}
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
                <h4>Photos (emplacement / vue / plaque)</h4>
                <PhotoSlots
                  link={{ refrigerateur_id: detail.id }}
                  slots={SLOTS_FRIGO}
                  readOnly={!canWriteParc}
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
                        {" "}
                        — {h.date_ref ? String(h.date_ref).slice(0, 19) : "—"}
                        {h.statut ? ` · ${h.statut}` : ""}
                      </span>
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      )}

      {open && canWriteParc && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le conservateur" : "Nouveau conservateur"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                N° série
                <input
                  required
                  value={form.numero_serie}
                  onChange={(e) => setForm({ ...form, numero_serie: e.target.value })}
                />
              </label>
            )}
            {!editing && !estGros && (
              <label>
                Revendeur gros
                <select
                  required
                  value={form.revendeur_gros_id}
                  onChange={(e) =>
                    setForm({ ...form, revendeur_gros_id: e.target.value })
                  }
                >
                  <option value="">Choisir…</option>
                  {gros.map((g) => (
                    <option key={g.id} value={g.id}>
                      {g.code} — {g.raison_sociale}
                    </option>
                  ))}
                </select>
              </label>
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
              Volume (L)
              <input
                readOnly
                value={formModeleVolume ?? ""}
                placeholder="Selon le modèle"
              />
            </label>
            <label>
              Date d’acquisition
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
            {!editing && (
              <p className="muted">
                Le conservateur est créé non affecté. Créez ensuite une affectation PdV.
              </p>
            )}
            <footer className="drawer-foot">
              <button type="submit" className="btn-primary" disabled={busy}>
                {busy ? "Enregistrement…" : "Enregistrer"}
              </button>
            </footer>
          </form>
        </div>
      )}
    </div>
  );
}
