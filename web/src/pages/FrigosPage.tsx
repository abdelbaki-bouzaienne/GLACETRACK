import { FormEvent, useEffect, useMemo, useState } from "react";
import { useSearchParams } from "react-router-dom";
import {
  Delegation,
  Gouvernorat,
  HistoriqueReparation,
  ModeleRefrigerateur,
  modeleFamilleLabel,
  PointVente,
  Refrigerateur,
  RevendeurGros,
  Ville,
  Zone,
  createAffectation,
  createRefrigerateur,
  deleteRefrigerateur,
  fetchDelegations,
  fetchGouvernorats,
  fetchHistoriqueFrigo,
  fetchModeles,
  fetchPointsVente,
  fetchRefrigerateurs,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  frigoQrUrl,
  patchRefrigerateur,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { PhotoSlots, SLOTS_FRIGO } from "../components/PhotoSlots";
import { SearchableSelect } from "../components/SearchableSelect";
import { parseFrigoQrPayload } from "../qrFrigo";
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
  const { token, canWriteParc, estGros, estSociete } = useSession();
  const [searchParams, setSearchParams] = useSearchParams();
  const [rows, setRows] = useState<Refrigerateur[]>([]);
  const [modeles, setModeles] = useState<ModeleRefrigerateur[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gros, setGros] = useState<RevendeurGros[]>([]);
  const [pdvs, setPdvs] = useState<PointVente[]>([]);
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
  const [pdvsFiltreGros, setPdvsFiltreGros] = useState<PointVente[] | null>(null);
  const today = () => new Date().toISOString().slice(0, 10);
  const [form, setForm] = useState({
    numero_serie: "",
    modele_id: "",
    volume_litres: "",
    date_acquisition: "",
    etat: "FONCTIONNEL",
    revendeur_gros_id: "",
    point_vente_id: "",
    date_affectation: today(),
  });

  async function loadPdvs(grosId?: string) {
    const list = await fetchPointsVente(
      token,
      grosId && !estGros ? { revendeur_gros_id: grosId } : {}
    );
    return list.filter((x) => x.actif !== false);
  }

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
    const [r, m, z, g, gv, d, v, p] = await Promise.all([
      fetchRefrigerateurs(token, filters),
      fetchModeles(token),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
      fetchVilles(token).catch(() => [] as Ville[]),
      loadPdvs().catch((err) => {
        setError(
          err instanceof Error
            ? `Points de vente indisponibles : ${err.message}`
            : "Points de vente indisponibles"
        );
        return [] as PointVente[];
      }),
    ]);
    setRows(r);
    setModeles(m);
    setZones(z.filter((x) => x.actif !== false));
    setGros(g.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    setVilles(v);
    setPdvs(p);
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

  useEffect(() => {
    if (!open || editing) return;
    let cancelled = false;
    const grosId = !estGros ? form.revendeur_gros_id || undefined : undefined;
    if (!estGros && !grosId) {
      setPdvsFiltreGros(null);
      return;
    }
    loadPdvs(grosId)
      .then((list) => {
        if (cancelled) return;
        if (!estGros && grosId) setPdvsFiltreGros(list);
        else setPdvs(list);
      })
      .catch((err) => {
        if (cancelled) return;
        if (!estGros && grosId) setPdvsFiltreGros([]);
        setError(
          err instanceof Error
            ? `Points de vente indisponibles : ${err.message}`
            : "Points de vente indisponibles"
        );
      });
    return () => {
      cancelled = true;
    };
  }, [open, editing, estGros, form.revendeur_gros_id, token]);

  const pdvOptions = useMemo(() => {
    if (!estGros && form.revendeur_gros_id && pdvsFiltreGros) return pdvsFiltreGros;
    return pdvs;
  }, [estGros, form.revendeur_gros_id, pdvsFiltreGros, pdvs]);

  function openCreate() {
    setEditing(null);
    setError(null);
    setForm({
      numero_serie: "",
      modele_id: "",
      volume_litres: "",
      date_acquisition: "",
      etat: "FONCTIONNEL",
      revendeur_gros_id: "",
      point_vente_id: "",
      date_affectation: today(),
    });
    setOpen(true);
  }

  function openEdit(r: Refrigerateur) {
    setEditing(r);
    setForm({
      numero_serie: r.numero_serie,
      modele_id: r.modele_id,
      volume_litres: r.volume_litres != null ? String(r.volume_litres) : "",
      date_acquisition: r.date_acquisition ?? "",
      etat: r.etat,
      revendeur_gros_id: r.revendeur_gros_id ?? "",
      point_vente_id: "",
      date_affectation: today(),
    });
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        const volume = Number(form.volume_litres);
        if (!form.modele_id || !Number.isFinite(volume)) {
          setError("Choisissez la famille et indiquez la capacité en litres");
          setBusy(false);
          return;
        }
        await patchRefrigerateur(token, editing.id, {
          etat: form.etat,
          modele_id: form.modele_id,
          volume_litres: volume,
          date_acquisition: form.date_acquisition || null,
          version: editing.version,
        });
      } else {
        if (!form.point_vente_id) {
          setError("Sélectionnez le point de vente d’affectation");
          setBusy(false);
          return;
        }
        if (!form.date_affectation) {
          setError("Indiquez la date d’affectation");
          setBusy(false);
          return;
        }
        const volume = Number(form.volume_litres);
        if (!form.modele_id || !Number.isFinite(volume)) {
          setError("Choisissez la famille et indiquez la capacité en litres");
          setBusy(false);
          return;
        }
        const body: Record<string, unknown> = {
          numero_serie: form.numero_serie,
          modele_id: form.modele_id,
          volume_litres: volume,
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
        const created = await createRefrigerateur(token, body);
        await createAffectation(token, {
          refrigerateur_id: created.id,
          point_vente_id: form.point_vente_id,
          date_debut: form.date_affectation,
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

  /** Deep-link QR : /frigos?serie=… ouvre la fiche. */
  useEffect(() => {
    const raw = searchParams.get("serie") || searchParams.get("qr");
    if (!raw || rows.length === 0) return;
    const serie = parseFrigoQrPayload(raw) ?? raw.trim();
    const hit = rows.find(
      (r) => r.numero_serie.toLowerCase() === serie.toLowerCase()
    );
    if (!hit) {
      setError(`Aucun conservateur « ${serie} » dans votre périmètre.`);
      return;
    }
    void openDetail(hit);
    const next = new URLSearchParams(searchParams);
    next.delete("serie");
    next.delete("qr");
    setSearchParams(next, { replace: true });
  }, [rows, searchParams, setSearchParams]);

  const formModele = modeles.find((m) => m.id === form.modele_id);
  const formVolumeMin = formModele?.volume_min_litres ?? formModele?.volume_litres;
  const formVolumeMax = formModele?.volume_max_litres ?? formModele?.volume_litres;
  const modelesFormulaire = modeles.filter(
    (m) => m.catalogue !== false || m.id === form.modele_id
  );

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Parc</p>
          <h2>Conservateurs</h2>
          <p className="lede">
            Création avec affectation PdV intégrée
            {estSociete ? " (proposition à confirmer par le gros)" : ""}.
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
          <SearchableSelect
            value={zoneF}
            onChange={setZoneF}
            allowEmpty
            emptyLabel="Toutes les zones"
            options={zones.map((z) => ({ value: z.id, label: `${z.nom} — ${z.code}` }))}
          />
        </FilterField>
        {!estGros && (
          <FilterField label="Revendeur gros">
            <SearchableSelect
              value={grosF}
              onChange={setGrosF}
              allowEmpty
              emptyLabel="Tous"
              options={gros.map((g) => ({
                value: g.id,
                label: `${g.raison_sociale} — ${g.code}`,
              }))}
            />
          </FilterField>
        )}
        <FilterField label="Gouvernorat">
          <SearchableSelect
            value={gouvF}
            onChange={(v) => {
              setGouvF(v);
              setDelF("");
              setVilleF("");
            }}
            allowEmpty
            emptyLabel="Tous les gouvernorats"
            options={gouv.map((g) => ({ value: g.id, label: `${g.nom} — ${g.code}` }))}
          />
        </FilterField>
        <FilterField label="Délégation">
          <SearchableSelect
            value={delF}
            onChange={(v) => {
              setDelF(v);
              setVilleF("");
            }}
            allowEmpty
            emptyLabel="Toutes les délégations"
            options={delsFiltered.map((d) => ({
              value: d.id,
              label: `${d.nom} — ${d.code}`,
            }))}
          />
        </FilterField>
        <FilterField label="Ville">
          <SearchableSelect
            value={villeF}
            onChange={setVilleF}
            allowEmpty
            emptyLabel="Toutes les villes"
            options={villesFiltered.map((v) => ({
              value: v.id,
              label: `${v.nom} — ${v.code}`,
            }))}
          />
        </FilterField>
        <FilterField label="Modèle">
          <SearchableSelect
            value={modeleF}
            onChange={setModeleF}
            allowEmpty
            emptyLabel="Tous"
            options={modeles.map((m) => ({
              value: m.id,
              label: modeleFamilleLabel(m),
            }))}
          />
        </FilterField>
        <FilterField label="État">
          <SearchableSelect
            value={etatF}
            onChange={setEtatF}
            allowEmpty
            emptyLabel="Tous"
            options={ETATS.map((e) => ({ value: e, label: etatLabel(e) }))}
          />
        </FilterField>
        <FilterField label="Affecté PdV">
          <SearchableSelect
            value={affecteF}
            onChange={setAffecteF}
            allowEmpty
            emptyLabel="Tous"
            options={[
              { value: "oui", label: "Oui" },
              { value: "non", label: "Non" },
            ]}
          />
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
                <p className="mono muted" style={{ wordBreak: "break-all" }}>
                  {`${window.location.origin}/q/frigo/${encodeURIComponent(detail.numero_serie)}`}
                </p>
                <p className="muted">
                  Scannez avec l’appareil photo du téléphone : le lien ouvre cette fiche
                  après connexion. Dans l’app mobile, menu « Scan QR » lit aussi les
                  anciens codes GLACETRACK:FRIGO:…
                </p>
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
                <SearchableSelect
                  required
                  value={form.revendeur_gros_id}
                  onChange={(v) =>
                    setForm({
                      ...form,
                      revendeur_gros_id: v,
                      point_vente_id: "",
                    })
                  }
                  allowEmpty
                  emptyLabel="Choisir…"
                  options={gros.map((g) => ({
                    value: g.id,
                    label: `${g.raison_sociale} — ${g.code}`,
                  }))}
                />
              </label>
            )}
            <label>
              Famille
              <SearchableSelect
                required
                value={form.modele_id}
                onChange={(v) => {
                  const next = modeles.find((m) => m.id === v);
                  const min = next?.volume_min_litres ?? next?.volume_litres;
                  setForm({
                    ...form,
                    modele_id: v,
                    volume_litres:
                      form.volume_litres ||
                      (min != null ? String(min) : ""),
                  });
                }}
                allowEmpty
                emptyLabel="Choisir…"
                options={modelesFormulaire.map((m) => ({
                  value: m.id,
                  label: modeleFamilleLabel(m),
                }))}
              />
            </label>
            <label>
              Capacité (L)
              <input
                required
                type="number"
                min={formVolumeMin ?? 1}
                max={formVolumeMax ?? undefined}
                value={form.volume_litres}
                placeholder={
                  formVolumeMin != null && formVolumeMax != null
                    ? `${formVolumeMin}–${formVolumeMax}`
                    : "Litres"
                }
                onChange={(e) =>
                  setForm({ ...form, volume_litres: e.target.value })
                }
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
              <SearchableSelect
                value={form.etat}
                onChange={(v) => setForm({ ...form, etat: v })}
                options={ETATS.map((e) => ({ value: e, label: etatLabel(e) }))}
              />
            </label>
            {!editing && (
              <>
                <p className="muted" style={{ marginTop: "0.75rem" }}>
                  Affectation à la création
                  {estSociete
                    ? " — proposition envoyée au gros pour confirmation."
                    : " — confirmée et exécutée immédiatement."}
                </p>
                <label>
                  Date d’affectation
                  <input
                    type="date"
                    required
                    value={form.date_affectation}
                    onChange={(e) =>
                      setForm({ ...form, date_affectation: e.target.value })
                    }
                  />
                </label>
                <label>
                  Point de vente
                  <SearchableSelect
                    required
                    value={form.point_vente_id}
                    onChange={(v) => setForm({ ...form, point_vente_id: v })}
                    allowEmpty
                    emptyLabel={
                      !estGros && !form.revendeur_gros_id
                        ? "Choisir d’abord le revendeur gros…"
                        : "Choisir…"
                    }
                    options={pdvOptions.map((p) => ({
                      value: p.id,
                      label: `${p.nom} — ${p.code}`,
                    }))}
                  />
                </label>
                {pdvOptions.length === 0 && (
                  <p className="muted">
                    Liste PdV vide. Ouvrez « Points de vente » : si une erreur
                    s’affiche (ex. HTTP 500), la base doit recevoir les migrations
                    65/66 (ou redémarrer l’API qui les applique au boot).
                  </p>
                )}
              </>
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
