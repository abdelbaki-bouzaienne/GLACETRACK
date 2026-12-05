import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  GrosArbreClient,
  RevendeurDetaille,
  RevendeurGros,
  Ville,
  Zone,
  createClient,
  createPointVente,
  deleteClient,
  fetchClients,
  fetchClientsArbre,
  fetchDelegations,
  fetchGouvernorats,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  patchClient,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { exportXls, ViewSwitch } from "../components/listTools";
import { ClientArbres } from "../components/ReseauTree";
import { SearchableSelect } from "../components/SearchableSelect";
import { geocodeAdresseTunisie } from "../geocode";
import { useSession } from "../session";

const TYPES_PDV = ["EPICERIE", "SUPERETTE", "SUPERMARCHE", "GRANDE_SURFACE", "AUTRE"];

const empty = {
  code: "",
  raison_sociale: "",
  responsable: "",
  adresse: "",
  telephone: "",
  email: "",
  actif: true,
};

const emptyPdv = {
  avecPdv: true,
  code: "",
  type_point_vente: "EPICERIE",
  ville_id: "",
  contrat_numero: "",
  contrat_date: "",
  lon: "",
  lat: "",
};

type ViewMode = "table" | "arbre";

export function ClientsPage() {
  const { token, canWriteReseau, canWriteSociete, user, estGros } = useSession();
  const [rows, setRows] = useState<RevendeurDetaille[]>([]);
  const [arbre, setArbre] = useState<GrosArbreClient[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [q, setQ] = useState("");
  const [actif, setActif] = useState("");
  const [grosF, setGrosF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [villeF, setVilleF] = useState("");
  const [view, setView] = useState<ViewMode>("table");
  const [form, setForm] = useState(empty);
  const [pdvForm, setPdvForm] = useState(emptyPdv);
  const [editing, setEditing] = useState<RevendeurDetaille | null>(null);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [villesWarn, setVillesWarn] = useState<string | null>(null);
  const [geoBusy, setGeoBusy] = useState(false);
  const [geoMsg, setGeoMsg] = useState<string | null>(null);
  const [pdvGouvF, setPdvGouvF] = useState("");
  const [pdvDelF, setPdvDelF] = useState("");

  const filters = useMemo(
    () => ({
      actif: actif || undefined,
      revendeur_gros_id: grosF || undefined,
      zone_id: zoneF || undefined,
      gouvernorat_id: gouvF || undefined,
      delegation_id: delF || undefined,
      ville_id: villeF || undefined,
    }),
    [actif, grosF, zoneF, gouvF, delF, villeF]
  );

  async function reload() {
    let villesErr: string | null = null;
    const [r, a, g, z, gv, d, v] = await Promise.all([
      fetchClients(token, filters),
      fetchClientsArbre(token, filters),
      fetchRevendeursGros(token).catch(() => [] as RevendeurGros[]),
      fetchZones(token).catch(() => [] as Zone[]),
      fetchGouvernorats(token).catch(() => [] as Gouvernorat[]),
      fetchDelegations(token).catch(() => [] as Delegation[]),
      fetchVilles(token).catch((e) => {
        villesErr = e instanceof Error ? e.message : "Chargement des villes impossible";
        return [] as Ville[];
      }),
    ]);
    setRows(r);
    setArbre(a);
    setGrosList(g.filter((x) => x.actif !== false));
    setZones(z.filter((x) => x.actif !== false));
    setGouv(gv);
    setDels(d);
    setVilles(v);
    if (villesErr) {
      setVillesWarn(villesErr);
    } else if (v.length === 0) {
      setVillesWarn(
        "Aucune ville dans votre périmètre. Vérifiez les zones du revendeur gros (admin) ou réessayez."
      );
    } else {
      setVillesWarn(null);
    }
  }

  // Gouvernorats / délégations dérivés des villes du périmètre (pas toute la TN) :
  // sinon on sélectionne Siliana/Kesra alors qu’aucune ville n’est autorisée → liste vide.
  const pdvDelIdsInScope = useMemo(() => {
    const ids = new Set<string>();
    for (const v of villes) {
      const id = v.delegation_id?.toString();
      if (id) ids.add(id);
    }
    return ids;
  }, [villes]);

  const pdvGouv = useMemo(() => {
    const gouvIds = new Set<string>();
    for (const d of dels) {
      if (pdvDelIdsInScope.has(d.id)) gouvIds.add(d.gouvernorat_id);
    }
    return gouv.filter((g) => gouvIds.has(g.id));
  }, [gouv, dels, pdvDelIdsInScope]);

  const pdvDels = useMemo(
    () =>
      dels.filter((d) => {
        if (!pdvDelIdsInScope.has(d.id)) return false;
        if (pdvGouvF) return d.gouvernorat_id === pdvGouvF;
        return true;
      }),
    [dels, pdvDelIdsInScope, pdvGouvF]
  );

  const pdvVilles = useMemo(
    () =>
      villes.filter((v) => {
        const delId = v.delegation_id?.toString() ?? "";
        if (pdvDelF) return delId === pdvDelF;
        if (pdvGouvF) {
          const del = dels.find((d) => d.id === delId);
          return del?.gouvernorat_id === pdvGouvF;
        }
        return true;
      }),
    [villes, dels, pdvGouvF, pdvDelF]
  );

  async function localiserPdv() {
    const ville = villes.find((x) => x.id === pdvForm.ville_id);
    const adresse = form.adresse.trim();
    if (!adresse) {
      setGeoMsg("Saisissez l’adresse du client pour localiser le PdV.");
      return;
    }
    setGeoBusy(true);
    setGeoMsg(null);
    try {
      const hit = await geocodeAdresseTunisie({
        adresse,
        ville: ville?.nom,
      });
      if (!hit) {
        setGeoMsg("Adresse introuvable — saisissez lon/lat à la main.");
        return;
      }
      setPdvForm((f) => ({
        ...f,
        lon: hit.lon.toFixed(6),
        lat: hit.lat.toFixed(6),
      }));
      setGeoMsg(`Localisé : ${hit.label}`);
    } catch (e) {
      setGeoMsg(e instanceof Error ? e.message : "Géocodage impossible");
    } finally {
      setGeoBusy(false);
    }
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, filters]);

  // Si un ancien filtre hors périmètre reste sélectionné, on le nettoie.
  useEffect(() => {
    if (pdvGouvF && !pdvGouv.some((g) => g.id === pdvGouvF)) {
      setPdvGouvF("");
      setPdvDelF("");
    } else if (pdvDelF && !pdvDels.some((d) => d.id === pdvDelF)) {
      setPdvDelF("");
    }
  }, [pdvGouv, pdvDels, pdvGouvF, pdvDelF]);

  const filtered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return rows;
    return rows.filter((r) =>
      [r.code, r.raison_sociale, r.responsable, r.telephone, r.email]
        .filter(Boolean)
        .some((v) => String(v).toLowerCase().includes(needle))
    );
  }, [rows, q]);

  const clientBanner = useMemo(() => {
    const id = grosF || user?.revendeur_gros_id || "";
    const g =
      grosList.find((x) => x.id === id) ?? (grosList.length === 1 ? grosList[0] : undefined);
    if (!g) return undefined;
    const title =
      estGros && user?.nom_complet ? `${user.nom_complet} — ${g.raison_sociale}` : g.raison_sociale;
    return { kicker: "Revendeur gros principal", title };
  }, [grosF, grosList, user, estGros]);

  const arbreFiltered = useMemo(() => {
    const needle = q.trim().toLowerCase();
    if (!needle) return arbre;
    return arbre.filter((c) =>
      [c.code, c.raison_sociale].some((v) => v.toLowerCase().includes(needle))
    );
  }, [arbre, q]);

  const totauxFiltres = useMemo(() => {
    const source = view === "arbre" ? arbreFiltered : filtered;
    return {
      n: source.length,
      pdv: source.reduce((s, r) => s + (r.nb_pdv ?? 0), 0),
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

  function openCreate() {
    setEditing(null);
    setForm(empty);
    setPdvForm(emptyPdv);
    setOpen(true);
  }

  function openEdit(r: RevendeurDetaille) {
    setEditing(r);
    setForm({
      code: r.code,
      raison_sociale: r.raison_sociale,
      responsable: r.responsable ?? "",
      adresse: r.adresse ?? "",
      telephone: r.telephone ?? "",
      email: r.email ?? "",
      actif: r.actif,
    });
    setPdvForm(emptyPdv);
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    if (!editing && pdvForm.avecPdv && !pdvForm.ville_id) {
      setError("Choisissez la ville du point de vente principal");
      return;
    }
    setBusy(true);
    setError(null);
    try {
      if (editing) {
        await patchClient(token, editing.id, {
          raison_sociale: form.raison_sociale,
          responsable: form.responsable || null,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          email: form.email || null,
          actif: form.actif,
        });
      } else {
        const created = await createClient(token, {
          code: form.code,
          raison_sociale: form.raison_sociale,
          responsable: form.responsable || null,
          adresse: form.adresse || null,
          telephone: form.telephone || null,
          email: form.email || null,
        });
        if (pdvForm.avecPdv) {
          const pdvCode = (pdvForm.code.trim() || `${form.code}-PV`).slice(0, 30);
          let lon = pdvForm.lon;
          let lat = pdvForm.lat;
          if (form.adresse.trim() && (!lon || !lat)) {
            const ville = villes.find((x) => x.id === pdvForm.ville_id);
            try {
              const hit = await geocodeAdresseTunisie({
                adresse: form.adresse,
                ville: ville?.nom,
              });
              if (hit) {
                lon = hit.lon.toFixed(6);
                lat = hit.lat.toFixed(6);
              }
            } catch {
              /* lon/lat manuels */
            }
          }
          const body: Parameters<typeof createPointVente>[1] = {
            code: pdvCode,
            nom: form.raison_sociale,
            type_point_vente: pdvForm.type_point_vente,
            ville_id: pdvForm.ville_id,
            revendeur_detaille_id: created.id,
            adresse: form.adresse || null,
            telephone: form.telephone || null,
            contrat_numero: pdvForm.contrat_numero || null,
            contrat_date: pdvForm.contrat_date || null,
          };
          if (lon && lat) {
            body.position = { lon: Number(lon), lat: Number(lat) };
          }
          await createPointVente(token, body);
        }
      }
      setForm(empty);
      setPdvForm(emptyPdv);
      setEditing(null);
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(r: RevendeurDetaille) {
    if (!canWriteReseau) return;
    if (!confirm(`Supprimer (désactiver) le client ${r.code} ?`)) return;
    try {
      await deleteClient(token, r.id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Clients</p>
          <h2>Revendeurs détaillants</h2>
          <p className="lede">
            Clients du réseau — écriture revendeur gros ; lecture seule pour le responsable société.
          </p>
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
              + Nouveau client
            </button>
          )}
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <FilterBar
        exportName="clients.xls"
        summary={`${totauxFiltres.n} client${totauxFiltres.n > 1 ? "s" : ""} · ${totauxFiltres.pdv.toLocaleString("fr-TN")} PdV · ${totauxFiltres.frigos.toLocaleString("fr-TN")} conservateurs · ${totauxFiltres.litres.toLocaleString("fr-TN")} L`}
        filtersActive={Boolean(q || actif || grosF || zoneF || gouvF || delF || villeF)}
        onReset={() => {
          setQ("");
          setActif("");
          setGrosF("");
          setZoneF("");
          setGouvF("");
          setDelF("");
          setVilleF("");
        }}
        onExport={() =>
          exportXls(
            "clients.xls",
            ["Code", "Raison sociale", "PdV", "Conservateurs", "Volume (L)", "Responsable", "Téléphone", "Statut"],
            (view === "arbre" ? arbreFiltered : filtered).map((r) => [
              r.code,
              r.raison_sociale,
              r.nb_pdv ?? 0,
              r.nb_frigos ?? 0,
              r.volume_total_litres ?? 0,
              "responsable" in r ? r.responsable : "",
              "telephone" in r ? r.telephone : "",
              r.actif ? "Actif" : "Inactif",
            ]),
          )
        }
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom, responsable…"
          />
        </FilterField>
        <FilterField label="Actif">
          <SearchableSelect
            value={actif}
            onChange={setActif}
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
              onChange={setGrosF}
              allowEmpty
              emptyLabel="Tous"
              options={grosList.map((g) => ({
                value: g.id,
                label: `${g.raison_sociale} — ${g.code}`,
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
                <th>Raison sociale</th>
                <th>PdV</th>
                <th>Conservateurs</th>
                <th>Volume (L)</th>
                <th>Responsable</th>
                <th>Téléphone</th>
                <th>Statut</th>
                {canWriteReseau && <th>Actions</th>}
              </tr>
            </thead>
            <tbody>
              {filtered.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.raison_sociale}</td>
                  <td className="mono">{r.nb_pdv ?? 0}</td>
                  <td className="mono">{r.nb_frigos ?? 0}</td>
                  <td className="mono">
                    {(r.volume_total_litres ?? 0).toLocaleString("fr-TN")}
                  </td>
                  <td>{r.responsable ?? "—"}</td>
                  <td>{r.telephone ?? "—"}</td>
                  <td>{r.actif ? "Actif" : "Inactif"}</td>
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
          {filtered.length === 0 && <p className="empty-hint padded">Aucun client.</p>}
        </div>
      ) : (
        <ClientArbres
          groups={[{ id: "reseau", banner: clientBanner, clients: arbreFiltered }]}
          empty="Aucun client."
        />
      )}

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>{editing ? "Modifier le client" : "Nouveau client"}</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {!editing && (
              <label>
                Code
                <input
                  required
                  value={form.code}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              </label>
            )}
            <label>
              Raison sociale
              <input
                required
                value={form.raison_sociale}
                onChange={(e) => setForm({ ...form, raison_sociale: e.target.value })}
              />
            </label>
            <label>
              Responsable
              <input
                value={form.responsable}
                onChange={(e) => setForm({ ...form, responsable: e.target.value })}
              />
            </label>
            <label>
              Adresse
              <input
                value={form.adresse}
                onChange={(e) => setForm({ ...form, adresse: e.target.value })}
              />
            </label>
            <label>
              Téléphone
              <input
                value={form.telephone}
                onChange={(e) => setForm({ ...form, telephone: e.target.value })}
              />
            </label>
            <label>
              Email
              <input
                type="email"
                value={form.email}
                onChange={(e) => setForm({ ...form, email: e.target.value })}
              />
            </label>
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
            {!editing && (
              <>
                <label className="check-row">
                  <input
                    type="checkbox"
                    checked={pdvForm.avecPdv}
                    onChange={(e) =>
                      setPdvForm({ ...pdvForm, avecPdv: e.target.checked })
                    }
                  />
                  Créer aussi le point de vente principal
                </label>
                {pdvForm.avecPdv && (
                  <>
                    <p className="muted" style={{ margin: "0.25rem 0 0" }}>
                      Nom, adresse et téléphone repris du client. Il restera possible
                      d’ajouter d’autres PdV ensuite.
                    </p>
                    <label>
                      Code PdV
                      <input
                        value={pdvForm.code}
                        placeholder={`${form.code || "CODE"}-PV`}
                        onChange={(e) =>
                          setPdvForm({ ...pdvForm, code: e.target.value })
                        }
                      />
                    </label>
                    <label>
                      Type
                      <SearchableSelect
                        value={pdvForm.type_point_vente}
                        onChange={(v) =>
                          setPdvForm({ ...pdvForm, type_point_vente: v })
                        }
                        options={TYPES_PDV.map((t) => ({ value: t, label: t }))}
                      />
                    </label>
                    <label>
                      Gouvernorat (filtre)
                      <SearchableSelect
                        value={pdvGouvF}
                        onChange={(v) => {
                          setPdvGouvF(v);
                          setPdvDelF("");
                          setPdvForm({ ...pdvForm, ville_id: "" });
                        }}
                        allowEmpty
                        emptyLabel="Tous les gouvernorats"
                        noOptionsLabel="Aucun gouvernorat dans votre périmètre"
                        options={pdvGouv.map((g) => ({
                          value: g.id,
                          label: `${g.nom} — ${g.code}`,
                        }))}
                      />
                    </label>
                    <label>
                      Délégation (filtre)
                      <SearchableSelect
                        value={pdvDelF}
                        onChange={(v) => {
                          setPdvDelF(v);
                          setPdvForm({ ...pdvForm, ville_id: "" });
                        }}
                        allowEmpty
                        emptyLabel="Toutes les délégations"
                        noOptionsLabel="Aucune délégation dans votre périmètre"
                        options={pdvDels.map((d) => ({
                          value: d.id,
                          label: `${d.nom} — ${d.code}`,
                        }))}
                      />
                    </label>
                    <label>
                      Ville
                      <SearchableSelect
                        required
                        value={pdvForm.ville_id}
                        onChange={(v) => setPdvForm({ ...pdvForm, ville_id: v })}
                        allowEmpty
                        emptyLabel="Choisir…"
                        noOptionsLabel={
                          villesWarn ??
                          (pdvDelF || pdvGouvF
                            ? "Aucune ville pour ce filtre dans votre périmètre — choisissez « Tous »"
                            : "Aucune ville — synchronisez ou contactez l’admin")
                        }
                        options={pdvVilles.map((v) => ({
                          value: v.id,
                          label: `${v.nom} — ${v.code}`,
                        }))}
                      />
                    </label>
                    {villes.length > 0 && pdvVilles.length === 0 && (pdvDelF || pdvGouvF) && (
                      <p className="muted">
                        Filtre trop étroit : vos villes autorisées ne sont pas dans
                        cette délégation. Remettez « Tous les gouvernorats » ou
                        choisissez un gouvernorat de votre zone.
                      </p>
                    )}
                    {villesWarn && (
                      <p className="muted" style={{ color: "var(--danger, #b00020)" }}>
                        {villesWarn}{" "}
                        <button
                          type="button"
                          className="btn-link"
                          onClick={() => void reload()}
                        >
                          Réessayer
                        </button>
                      </p>
                    )}
                    <label>
                      Numéro contrat
                      <input
                        value={pdvForm.contrat_numero}
                        onChange={(e) =>
                          setPdvForm({ ...pdvForm, contrat_numero: e.target.value })
                        }
                      />
                    </label>
                    <label>
                      Date contrat
                      <input
                        type="date"
                        value={pdvForm.contrat_date}
                        onChange={(e) =>
                          setPdvForm({ ...pdvForm, contrat_date: e.target.value })
                        }
                      />
                    </label>
                    <div className="row-actions" style={{ marginTop: "0.35rem" }}>
                      <button
                        type="button"
                        className="btn-ghost"
                        disabled={geoBusy || !form.adresse.trim()}
                        onClick={() => void localiserPdv()}
                      >
                        {geoBusy ? "Localisation…" : "Localiser depuis l’adresse"}
                      </button>
                    </div>
                    {geoMsg && <p className="muted">{geoMsg}</p>}
                    <div className="form-row">
                      <label>
                        Longitude
                        <input
                          value={pdvForm.lon}
                          onChange={(e) =>
                            setPdvForm({ ...pdvForm, lon: e.target.value })
                          }
                        />
                      </label>
                      <label>
                        Latitude
                        <input
                          value={pdvForm.lat}
                          onChange={(e) =>
                            setPdvForm({ ...pdvForm, lat: e.target.value })
                          }
                        />
                      </label>
                    </div>
                  </>
                )}
              </>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : editing ? "Enregistrer" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
