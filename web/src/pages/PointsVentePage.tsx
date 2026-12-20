import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  GrosArbrePdv,
  PointVente,
  RevendeurDetaille,
  RevendeurGros,
  Ville,
  Zone,
  createPointVente,
  deletePointVente,
  fetchClients,
  fetchDelegations,
  fetchGouvernorats,
  fetchPointsVente,
  fetchPointsVenteArbre,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  patchPointVente,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { ItineraireButton } from "../components/ItineraireButton";
import { exportXls, ViewSwitch } from "../components/listTools";
import { PdvArbre } from "../components/ReseauTree";
import { PhotoSlots, SLOTS_PDV } from "../components/PhotoSlots";
import { SearchableSelect } from "../components/SearchableSelect";
import { geocodeAdresseTunisie } from "../geocode";
import { useSession } from "../session";

const TYPES = ["EPICERIE", "SUPERETTE", "SUPERMARCHE", "GRANDE_SURFACE", "AUTRE"];

const emptyForm = {
  code: "",
  nom: "",
  type_point_vente: "EPICERIE",
  ville_id: "",
  revendeur_detaille_id: "",
  adresse: "",
  telephone: "",
  contrat_numero: "",
  contrat_date: "",
  lon: "",
  lat: "",
  actif: true,
};

type ViewMode = "table" | "arbre";

export function PointsVentePage() {
  const { token, canWriteReseau, canWriteSociete } = useSession();
  const [rows, setRows] = useState<PointVente[]>([]);
  const [arbre, setArbre] = useState<GrosArbrePdv[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [editing, setEditing] = useState<PointVente | null>(null);
  const [q, setQ] = useState("");
  const [typeF, setTypeF] = useState("");
  const [clientF, setClientF] = useState("");
  const [grosF, setGrosF] = useState("");
  const [actifF, setActifF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [form, setForm] = useState(emptyForm);
  const [geoBusy, setGeoBusy] = useState(false);
  const [geoMsg, setGeoMsg] = useState<string | null>(null);

  const filters = useMemo(
    () => ({
      actif: actifF || undefined,
      type_point_vente: typeF || undefined,
      revendeur_detaille_id: clientF || undefined,
      revendeur_gros_id: grosF || undefined,
      zone_id: zoneF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
    }),
    [actifF, typeF, clientF, grosF, zoneF, gouvF, delF, villeF]
  );

  async function reload() {
    let villesLoadErr: string | null = null;
    const [pv, a, v, c, g, z, gv, d] = await Promise.all([
      fetchPointsVente(token, filters),
      fetchPointsVenteArbre(token, filters).catch(() => [] as GrosArbrePdv[]),
      fetchVilles(token).catch((e) => {
        villesLoadErr =
          e instanceof Error ? e.message : "Chargement des villes impossible";
        return [] as Ville[];
      }),
      fetchClients(token).catch(() => [] as RevendeurDetaille[]),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
    ]);
    setRows(pv);
    setArbre(a);
    setVilles(v);
    setClients(c);
    setGrosList(g.filter((x) => x.actif !== false));
    setZones(z.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    if (villesLoadErr) setError(villesLoadErr);
    else if (v.length === 0) {
      setError(
        "Aucune ville dans votre périmètre — impossible de créer un PdV tant que les zones ne sont pas rattachées."
      );
    }
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, filters]);

  const villeNom = (id: string) => villes.find((v) => v.id === id)?.nom ?? id.slice(0, 8);
  const clientNom = (id: string) =>
    clients.find((c) => c.id === id)?.raison_sociale ?? id.slice(0, 8);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.nom, r.adresse, villeNom(r.ville_id), clientNom(r.revendeur_detaille_id)]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q, villes, clients]);

  const arbreFiltered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return arbre;
    return arbre.filter((pv) =>
      [pv.code, pv.nom].some((v) => v.toLowerCase().includes(needle))
    );
  }, [arbre, q]);

  const totauxFiltres = useMemo(() => {
    const source = view === "arbre" ? arbreFiltered : filtered;
    return {
      n: source.length,
      frigos: source.reduce((s, r) => s + (r.nb_frigos ?? 0), 0),
      litres: source.reduce((s, r) => s + (r.volume_total_litres ?? 0), 0),
    };
  }, [view, filtered, arbreFiltered]);

  const delsFiltered = useMemo(
    () => dels.filter((d) => !gouvF || d.gouvernorat_id === gouvF),
    [dels, gouvF]
  );
  const villesFiltered = useMemo(
    () =>
      villes.filter((v) => {
        if (delF && v.delegation_id !== delF) return false;
        if (zoneF && (v.zone_id ?? "") !== zoneF) return false;
        if (gouvF) {
          const del = dels.find((d) => d.id === v.delegation_id);
          if (del && del.gouvernorat_id !== gouvF) return false;
        }
        return true;
      }),
    [villes, dels, gouvF, delF, zoneF]
  );
  const clientsFiltered = useMemo(
    () => clients.filter((c) => !grosF || c.revendeur_gros_id === grosF),
    [clients, grosF]
  );

  function openCreate() {
    setEditing(null);
    setForm(emptyForm);
    setGeoMsg(null);
    setOpen(true);
  }

  function openEdit(pv: PointVente) {
    setEditing(pv);
    setForm({
      code: pv.code,
      nom: pv.nom,
      type_point_vente: pv.type_point_vente,
      ville_id: pv.ville_id,
      revendeur_detaille_id: pv.revendeur_detaille_id,
      adresse: pv.adresse ?? "",
      telephone: pv.telephone ?? "",
      contrat_numero: pv.contrat_numero ?? "",
      contrat_date: pv.contrat_date ? String(pv.contrat_date).slice(0, 10) : "",
      lon: pv.position?.lon != null ? String(pv.position.lon) : "",
      lat: pv.position?.lat != null ? String(pv.position.lat) : "",
      actif: pv.actif,
    });
    setGeoMsg(null);
    setOpen(true);
  }

  async function localiserAdresse(current = form) {
    const adresse = current.adresse.trim();
    if (!adresse) {
      setGeoMsg("Saisissez une adresse postale pour localiser.");
      return;
    }
    const ville = villes.find((v) => v.id === current.ville_id);
    const del = ville ? dels.find((d) => d.id === ville.delegation_id) : undefined;
    const gov = del ? gouv.find((g) => g.id === del.gouvernorat_id) : undefined;
    setGeoBusy(true);
    setGeoMsg(null);
    try {
      const hit = await geocodeAdresseTunisie({
        adresse,
        ville: ville?.nom,
        gouvernorat: gov?.nom,
      });
      if (!hit) {
        setGeoMsg("Aucune coordonnée trouvée pour cette adresse.");
        return;
      }
      setForm((f) => ({
        ...f,
        lon: hit.lon.toFixed(6),
        lat: hit.lat.toFixed(6),
      }));
      setGeoMsg(`Position trouvée : ${hit.label}`);
    } catch (err) {
      setGeoMsg(err instanceof Error ? err.message : "Géocodage impossible");
    } finally {
      setGeoBusy(false);
    }
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      let lon = form.lon;
      let lat = form.lat;
      if (form.adresse.trim() && (!lon || !lat)) {
        const ville = villes.find((v) => v.id === form.ville_id);
        const del = ville ? dels.find((d) => d.id === ville.delegation_id) : undefined;
        const gov = del ? gouv.find((g) => g.id === del.gouvernorat_id) : undefined;
        try {
          const hit = await geocodeAdresseTunisie({
            adresse: form.adresse,
            ville: ville?.nom,
            gouvernorat: gov?.nom,
          });
          if (hit) {
            lon = hit.lon.toFixed(6);
            lat = hit.lat.toFixed(6);
            setForm((f) => ({ ...f, lon, lat }));
          }
        } catch {
          /* lon/lat restent manuels */
        }
      }
      if (editing) {
        const body: Record<string, unknown> = {
          nom: form.nom,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          contrat_numero: form.contrat_numero || null,
          contrat_date: form.contrat_date || null,
          actif: form.actif,
          version: editing.version,
        };
        if (lon && lat) {
          body.position = { lon: Number(lon), lat: Number(lat) };
        }
        await patchPointVente(token, editing.id, body);
      } else {
        const body: Record<string, unknown> = {
          code: form.code,
          nom: form.nom,
          type_point_vente: form.type_point_vente,
          ville_id: form.ville_id,
          revendeur_detaille_id: form.revendeur_detaille_id,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          contrat_numero: form.contrat_numero || null,
          contrat_date: form.contrat_date || null,
        };
        if (lon && lat) {
          body.position = { lon: Number(lon), lat: Number(lat) };
        }
        await createPointVente(token, body);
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

  async function onDelete(pv: PointVente) {
    if (!canWriteReseau) return;
    if (!confirm(`Supprimer (désactiver) le PdV ${pv.code} ?`)) return;
    try {
      await deletePointVente(token, pv.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Réseau</p>
          <h2>Points de vente</h2>
          <p className="lede">PdV par client — gérés par le revendeur gros.</p>
        </div>
        <div className="row-actions">
          <ViewSwitch
            value={view}
            onChange={(id) => setView(id as ViewMode)}
            options={[
              { id: "table", label: "Tableau", icon: "table" },
              { id: "arbre", label: "Arbre", icon: "tree" },
            ]}
          />
          {canWriteReseau && (
            <button type="button" className="btn-primary" onClick={openCreate}>
              + Nouveau PdV
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        exportName="points-de-vente.xls"
        summary={`${totauxFiltres.n} PdV · ${totauxFiltres.frigos.toLocaleString("fr-TN")} conservateurs · ${totauxFiltres.litres.toLocaleString("fr-TN")} L`}
        filtersActive={Boolean(
          q || typeF || clientF || grosF || actifF || zoneF || gouvF || delF || villeF,
        )}
        onReset={() => {
          setQ("");
          setTypeF("");
          setClientF("");
          setGrosF("");
          setActifF("");
          setZoneF("");
          setGouvF("");
          setDelF("");
          setVilleF("");
        }}
        onExport={() =>
          exportXls(
            "points-de-vente.xls",
            ["Code", "Nom", "Conservateurs", "Volume (L)"],
            (view === "arbre" ? arbreFiltered : filtered).map((r) => [
              r.code,
              "nom" in r ? r.nom : "",
              r.nb_frigos ?? 0,
              r.volume_total_litres ?? 0,
            ]),
          )
        }
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom, ville…"
          />
        </FilterField>
        <FilterField label="Type">
          <SearchableSelect
            value={typeF}
            onChange={setTypeF}
            allowEmpty
            emptyLabel="Tous"
            options={TYPES.map((t) => ({ value: t, label: t }))}
          />
        </FilterField>
        <FilterField label="Actif">
          <SearchableSelect
            value={actifF}
            onChange={setActifF}
            allowEmpty
            emptyLabel="Tous"
            options={[
              { value: "1", label: "Oui" },
              { value: "0", label: "Non" },
            ]}
          />
        </FilterField>
        {canWriteSociete && (
          <FilterField label="Revendeur gros">
            <SearchableSelect
              value={grosF}
              onChange={(v) => {
                setGrosF(v);
                setClientF("");
              }}
              allowEmpty
              emptyLabel="Tous"
              options={grosList.map((g) => ({
                value: g.id,
                label: `${g.raison_sociale} — ${g.code}`,
              }))}
            />
          </FilterField>
        )}
        <FilterField label="Client">
          <SearchableSelect
            value={clientF}
            onChange={setClientF}
            allowEmpty
            emptyLabel="Tous"
            options={clientsFiltered.map((c) => ({
              value: c.id,
              label: c.raison_sociale,
            }))}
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
      </FilterBar>

      {view === "table" ? (
        <div className="table-wrap">
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Type</th>
                <th>Conservateurs</th>
                <th>Volume (L)</th>
                <th>Ville</th>
                <th>Client</th>
                <th>Actif</th>
                <th />
                {canWriteReseau && <th>Actions</th>}
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{r.type_point_vente}</td>
                  <td className="mono">{r.nb_frigos ?? 0}</td>
                  <td className="mono">
                    {(r.volume_total_litres ?? 0).toLocaleString("fr-TN")}
                  </td>
                  <td>{villeNom(r.ville_id)}</td>
                  <td>{clientNom(r.revendeur_detaille_id)}</td>
                  <td>{r.actif ? "Actif" : "Inactif"}</td>
                  <td>
                    <ItineraireButton pdvId={r.id} />
                  </td>
                  {canWriteReseau && (
                    <td className="row-actions">
                      <button type="button" className="btn-link" onClick={() => openEdit(r)}>
                        Modifier
                      </button>
                      <button type="button" className="btn-link danger" onClick={() => onDelete(r)}>
                        Supprimer
                      </button>
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
          {filtered.length === 0 && <p className="empty-hint padded">Aucun point de vente.</p>}
        </div>
      ) : (
        <PdvArbre pdvs={arbreFiltered} empty="Aucun point de vente." />
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le PdV" : "Nouveau point de vente"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <>
                <label>
                  Code
                  <input
                    required
                    value={form.code}
                    onChange={(e) => setForm({ ...form, code: e.target.value })}
                  />
                </label>
                <label>
                  Type
                  <SearchableSelect
                    value={form.type_point_vente}
                    onChange={(v) => setForm({ ...form, type_point_vente: v })}
                    options={TYPES.map((t) => ({ value: t, label: t }))}
                  />
                </label>
                <label>
                  Ville
                  <SearchableSelect
                    required
                    value={form.ville_id}
                    onChange={(v) => setForm({ ...form, ville_id: v })}
                    allowEmpty
                    emptyLabel="Choisir…"
                    noOptionsLabel={
                      villes.length === 0
                        ? "Aucune ville dans votre périmètre — contactez l’admin ou réessayez"
                        : "Aucune ville"
                    }
                    options={villes.map((v) => ({
                      value: v.id,
                      label: `${v.nom} — ${v.code}`,
                    }))}
                  />
                </label>
                {villes.length === 0 && (
                  <p className="muted" style={{ color: "var(--danger, #b00020)" }}>
                    Liste des villes vide.{" "}
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => void reload()}
                    >
                      Recharger
                    </button>
                  </p>
                )}
                <label>
                  Client détaillant
                  <SearchableSelect
                    required
                    value={form.revendeur_detaille_id}
                    onChange={(v) => setForm({ ...form, revendeur_detaille_id: v })}
                    allowEmpty
                    emptyLabel="Choisir…"
                    options={clients.map((c) => ({
                      value: c.id,
                      label: c.raison_sociale,
                    }))}
                  />
                </label>
              </>
            )}
            <label>
              Nom
              <input
                required
                value={form.nom}
                onChange={(e) => setForm({ ...form, nom: e.target.value })}
              />
            </label>
            <label>
              Adresse
              <input
                value={form.adresse}
                onChange={(e) => {
                  setGeoMsg(null);
                  setForm({ ...form, adresse: e.target.value });
                }}
                onBlur={() => {
                  if (form.adresse.trim() && (!form.lon || !form.lat)) {
                    void localiserAdresse();
                  }
                }}
              />
            </label>
            <div className="row-actions" style={{ marginTop: "0.35rem" }}>
              <button
                type="button"
                className="btn-ghost"
                disabled={geoBusy || !form.adresse.trim()}
                onClick={() => void localiserAdresse()}
              >
                {geoBusy ? "Localisation…" : "Localiser depuis l’adresse"}
              </button>
            </div>
            {geoMsg && <p className="muted">{geoMsg}</p>}
            <label>
              Téléphone
              <input
                value={form.telephone}
                onChange={(e) => setForm({ ...form, telephone: e.target.value })}
              />
            </label>
            <label>
              Numéro contrat
              <input
                value={form.contrat_numero}
                onChange={(e) => setForm({ ...form, contrat_numero: e.target.value })}
              />
            </label>
            <label>
              Date contrat
              <input
                type="date"
                value={form.contrat_date}
                onChange={(e) => setForm({ ...form, contrat_date: e.target.value })}
              />
            </label>
            <div className="form-row">
              <label>
                Longitude
                <input
                  value={form.lon}
                  onChange={(e) => setForm({ ...form, lon: e.target.value })}
                />
              </label>
              <label>
                Latitude
                <input
                  value={form.lat}
                  onChange={(e) => setForm({ ...form, lat: e.target.value })}
                />
              </label>
            </div>
            {editing && (
              <label className="check-row">
                <input
                  type="checkbox"
                  checked={form.actif}
                  onChange={(e) => setForm({ ...form, actif: e.target.checked })}
                />
                Actif
              </label>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Créer"}
            </button>
            {editing && (
              <PhotoSlots
                link={{ point_vente_id: editing.id }}
                slots={SLOTS_PDV}
                readOnly={!canWriteReseau}
              />
            )}
          </form>
        </div>
      )}
    </div>
  );
}
