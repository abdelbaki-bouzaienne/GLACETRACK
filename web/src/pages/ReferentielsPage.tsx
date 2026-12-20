import { FormEvent, useEffect, useMemo, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  RevendeurGros,
  Ville,
  Zone,
  createDelegation,
  createGouvernorat,
  createVille,
  createZone,
  deleteDelegation,
  deleteGouvernorat,
  deleteVille,
  deleteZone,
  fetchDelegations,
  fetchGouvernorats,
  fetchRevendeursGros,
  fetchVilles,
  fetchZones,
  patchDelegation,
  patchGouvernorat,
  patchVille,
  patchZone,
} from "../api";
import { FilterBar, FilterField } from "../components/FilterBar";
import { SearchableSelect } from "../components/SearchableSelect";
import { useSession } from "../session";

type Tab = "gouvernorats" | "delegations" | "villes" | "zones";

export function ReferentielsPage() {
  const { token, canAdmin } = useSession();
  const [tab, setTab] = useState<Tab>("gouvernorats");
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [grosList, setGrosList] = useState<RevendeurGros[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [q, setQ] = useState("");
  const [gouvF, setGouvF] = useState("");
  const [delF, setDelF] = useState("");
  const [zoneF, setZoneF] = useState("");
  const [zoneNomF, setZoneNomF] = useState("");
  const [zoneDescF, setZoneDescF] = useState("");
  const [zoneActifF, setZoneActifF] = useState("1"); // défaut : actives seulement
  const [open, setOpen] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [form, setForm] = useState({
    code: "",
    nom: "",
    description: "",
    gouvernorat_id: "",
    delegation_id: "",
    zone_id: "",
    ville_ids: [] as string[],
    villeFilter: "",
    actif: true,
    revendeur_gros_id: "",
    gouvernorat_ids: [] as string[],
    motif: "",
  });

  const zonesActives = useMemo(
    () => zones.filter((z) => z.actif !== false),
    [zones]
  );

  async function reload() {
    const [z, g, d, v, gros] = await Promise.all([
      fetchZones(token),
      fetchGouvernorats(token),
      fetchDelegations(token),
      fetchVilles(token),
      fetchRevendeursGros(token, { actif: "1" }).catch(() => [] as RevendeurGros[]),
    ]);
    setZones(z);
    setGouv(g);
    setDels(d);
    setVilles(v);
    setGrosList(gros);
  }

  useEffect(() => {
    if (!canAdmin) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canAdmin]);

  const gouvNom = (id: string) => gouv.find((x) => x.id === id)?.nom ?? id.slice(0, 8);
  const delNom = (id: string) => dels.find((x) => x.id === id)?.nom ?? id.slice(0, 8);
  const zoneNom = (id: string | null | undefined) =>
    id ? zones.find((x) => x.id === id)?.nom ?? id.slice(0, 8) : "—";

  const filteredGouv = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return gouv.filter(
      (r) => !needle || `${r.code} ${r.nom}`.toLowerCase().includes(needle)
    );
  }, [gouv, q]);

  const filteredDels = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return dels.filter((r) => {
      if (gouvF && r.gouvernorat_id !== gouvF) return false;
      if (!needle) return true;
      return `${r.code} ${r.nom} ${gouvNom(r.gouvernorat_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [dels, q, gouvF, gouv]);

  const filteredVilles = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return villes.filter((r) => {
      const del = dels.find((d) => d.id === r.delegation_id);
      if (delF && r.delegation_id !== delF) return false;
      if (gouvF && del && del.gouvernorat_id !== gouvF) return false;
      if (zoneF && (r.zone_id ?? "") !== zoneF) return false;
      if (!needle) return true;
      return `${r.code} ${r.nom} ${delNom(r.delegation_id)}`
        .toLowerCase()
        .includes(needle);
    });
  }, [villes, q, gouvF, delF, zoneF, dels]);

  const filteredZones = useMemo(() => {
    const needle = q.trim().toLowerCase();
    const nomNeedle = zoneNomF.trim().toLowerCase();
    const descNeedle = zoneDescF.trim().toLowerCase();
    return zones.filter((r) => {
      const actif = r.actif !== false;
      if (zoneActifF === "1" && !actif) return false;
      if (zoneActifF === "0" && actif) return false;
      if (nomNeedle && !`${r.code} ${r.nom}`.toLowerCase().includes(nomNeedle)) {
        return false;
      }
      if (
        descNeedle &&
        !(r.description ?? "").toLowerCase().includes(descNeedle)
      ) {
        return false;
      }
      if (
        needle &&
        !`${r.code} ${r.nom} ${r.description ?? ""}`.toLowerCase().includes(needle)
      ) {
        return false;
      }
      return true;
    });
  }, [zones, q, zoneNomF, zoneDescF, zoneActifF]);

  function resetForm() {
    setForm({
      code: "",
      nom: "",
      description: "",
      gouvernorat_id: gouvF || "",
      delegation_id: delF || "",
      zone_id: zonesActives[0]?.id ?? zones[0]?.id ?? "",
      ville_ids: [],
      villeFilter: "",
      actif: true,
      revendeur_gros_id: "",
      gouvernorat_ids: [],
      motif: "",
    });
    setEditingId(null);
  }

  function openCreate() {
    resetForm();
    setOpen(true);
  }

  function openEditGouv(r: Gouvernorat) {
    setEditingId(r.id);
    setForm((f) => ({ ...f, code: r.code, nom: r.nom }));
    setOpen(true);
  }

  function openEditDel(r: Delegation) {
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      gouvernorat_id: r.gouvernorat_id,
    }));
    setOpen(true);
  }

  function openEditVille(r: Ville) {
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      delegation_id: r.delegation_id,
      zone_id: r.zone_id ?? "",
      ville_ids: [],
      villeFilter: "",
    }));
    setOpen(true);
  }

  function openEditZone(r: Zone) {
    const ids = villes.filter((v) => v.zone_id === r.id).map((v) => v.id);
    setEditingId(r.id);
    setForm((f) => ({
      ...f,
      code: r.code,
      nom: r.nom,
      description: r.description ?? "",
      actif: r.actif !== false,
      ville_ids: ids,
      villeFilter: "",
      revendeur_gros_id: r.revendeur_gros_id ?? "",
      gouvernorat_ids: [],
      motif: "",
    }));
    setOpen(true);
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (tab === "gouvernorats") {
        if (editingId) {
          await patchGouvernorat(token, editingId, {
            code: form.code,
            nom: form.nom,
          });
        } else {
          await createGouvernorat(token, { code: form.code, nom: form.nom });
        }
      } else if (tab === "delegations") {
        if (editingId) {
          await patchDelegation(token, editingId, {
            code: form.code,
            nom: form.nom,
            gouvernorat_id: form.gouvernorat_id,
          });
        } else {
          await createDelegation(token, {
            code: form.code,
            nom: form.nom,
            gouvernorat_id: form.gouvernorat_id,
          });
        }
      } else if (tab === "villes") {
        if (editingId) {
          await patchVille(token, editingId, {
            code: form.code,
            nom: form.nom,
            delegation_id: form.delegation_id,
            zone_id: form.zone_id || null,
            motif: "Réaffectation zone (admin référentiels)",
          });
        } else {
          await createVille(token, {
            code: form.code,
            nom: form.nom,
            delegation_id: form.delegation_id,
            zone_id: form.zone_id,
            motif: "Création admin référentiels",
          });
        }
      } else if (tab === "zones") {
        if (editingId) {
          const body: Record<string, unknown> = {
            nom: form.nom,
            description: form.description || null,
            actif: form.actif,
            ville_ids: form.ville_ids,
          };
          if (form.gouvernorat_ids.length) {
            body.gouvernorat_ids = form.gouvernorat_ids;
          }
          if (form.revendeur_gros_id) {
            body.revendeur_gros_id = form.revendeur_gros_id;
          }
          if (form.motif.trim()) {
            body.motif = form.motif.trim();
          }
          await patchZone(token, editingId, body);
        } else {
          await createZone(token, {
            code: form.code,
            nom: form.nom,
            description: form.description || null,
            ...(form.revendeur_gros_id
              ? {
                  revendeur_gros_id: form.revendeur_gros_id,
                  motif: form.motif.trim() || "Affectation zone gros (création)",
                }
              : {}),
          });
        }
      }
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Enregistrement impossible");
    } finally {
      setBusy(false);
    }
  }

  async function onDelete(id: string) {
    if (tab === "zones") {
      const z = zones.find((x) => x.id === id);
      const msg =
        z && z.actif === false
          ? `Purger définitivement la zone « ${z.code} » ? (déjà inactive — suppression irréversible)`
          : `Désactiver la zone « ${z?.code ?? ""} » ? (soft-delete ; un 2ᵉ clic purgera si plus aucune ville active)`;
      if (!confirm(msg)) return;
    } else if (!confirm("Supprimer cet élément ?")) {
      return;
    }
    setError(null);
    try {
      if (tab === "gouvernorats") await deleteGouvernorat(token, id);
      else if (tab === "delegations") await deleteDelegation(token, id);
      else if (tab === "villes") await deleteVille(token, id);
      else await deleteZone(token, id);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Suppression impossible");
    }
  }

  if (!canAdmin) {
    return (
      <div className="page">
        <p className="error">Accès réservé à l’admin société.</p>
      </div>
    );
  }

  const tabs: { id: Tab; label: string; count: number }[] = [
    { id: "gouvernorats", label: "Gouvernorats", count: gouv.length },
    { id: "delegations", label: "Délégations", count: dels.length },
    { id: "villes", label: "Villes / imadas", count: villes.length },
    {
      id: "zones",
      label: "Zones",
      count: zonesActives.length,
    },
  ];

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Administration</p>
          <h2>Référentiels géographiques</h2>
          <p className="lede">
            CRUD gouvernorats, délégations, villes (tn_geo / INS) et zones commerciales.
          </p>
        </div>
        <div className="row-actions">
          <button type="button" className="btn-primary" onClick={openCreate}>
            Nouveau
          </button>
        </div>
      </header>

      {error && <div className="error banner">{error}</div>}

      <div className="tab-bar" role="tablist">
        {tabs.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={tab === t.id}
            className={tab === t.id ? "tab active" : "tab"}
            onClick={() => {
              setTab(t.id);
              setQ("");
              setZoneF("");
              setZoneNomF("");
              setZoneDescF("");
              setZoneActifF(t.id === "zones" ? "1" : "");
              setOpen(false);
            }}
          >
            {t.label} <span className="muted">({t.count})</span>
          </button>
        ))}
      </div>

      <FilterBar
        resultCount={
          tab === "gouvernorats"
            ? filteredGouv.length
            : tab === "delegations"
              ? filteredDels.length
              : tab === "villes"
                ? filteredVilles.length
                : filteredZones.length
        }
        resultLabel={tab}
        filtersActive={Boolean(
          q ||
            gouvF ||
            delF ||
            zoneF ||
            zoneNomF ||
            zoneDescF ||
            (tab === "zones" ? zoneActifF !== "1" : zoneActifF),
        )}
        onReset={() => {
          setQ("");
          setGouvF("");
          setDelF("");
          setZoneF("");
          setZoneNomF("");
          setZoneDescF("");
          setZoneActifF(tab === "zones" ? "1" : "");
        }}
      >
        <FilterField label="Recherche">
          <input
            value={q}
            onChange={(e) => setQ(e.target.value)}
            placeholder="Code, nom…"
          />
        </FilterField>
        {(tab === "delegations" || tab === "villes") && (
          <FilterField label="Gouvernorat">
            <SearchableSelect
              value={gouvF}
              onChange={setGouvF}
              allowEmpty
              emptyLabel="Tous"
              options={gouv.map((g) => ({ value: g.id, label: `${g.nom} — ${g.code}` }))}
            />
          </FilterField>
        )}
        {tab === "zones" && (
          <>
            <FilterField label="Nom / code">
              <input
                value={zoneNomF}
                onChange={(e) => setZoneNomF(e.target.value)}
                placeholder="Ex. Nord-Est, Z-CAP…"
              />
            </FilterField>
            <FilterField label="Description">
              <input
                value={zoneDescF}
                onChange={(e) => setZoneDescF(e.target.value)}
                placeholder="Ex. Tunis, Sfax…"
              />
            </FilterField>
            <FilterField label="Actif">
              <SearchableSelect
                value={zoneActifF}
                onChange={setZoneActifF}
                allowEmpty
                emptyLabel="Tous"
                options={[
                  { value: "1", label: "Actives" },
                  { value: "0", label: "Inactives" },
                ]}
              />
            </FilterField>
          </>
        )}
        {tab === "villes" && (
          <>
            <FilterField label="Délégation">
              <SearchableSelect
                value={delF}
                onChange={setDelF}
                allowEmpty
                emptyLabel="Toutes"
                options={dels
                  .filter((d) => !gouvF || d.gouvernorat_id === gouvF)
                  .map((d) => ({ value: d.id, label: `${d.nom} — ${d.code}` }))}
              />
            </FilterField>
            <FilterField label="Zone">
              <SearchableSelect
                value={zoneF}
                onChange={setZoneF}
                allowEmpty
                emptyLabel="Toutes"
                options={zonesActives.map((z) => ({
                  value: z.id,
                  label: `${z.nom} — ${z.code}`,
                }))}
              />
            </FilterField>
          </>
        )}
      </FilterBar>

      <div className="table-wrap">
        {tab === "gouvernorats" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredGouv.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditGouv(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "delegations" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Gouvernorat</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredDels.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{gouvNom(r.gouvernorat_id)}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditDel(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "villes" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Délégation</th>
                <th>Zone</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredVilles.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td>{delNom(r.delegation_id)}</td>
                  <td>{zoneNom(r.zone_id)}</td>
                  <td className="row-actions">
                    <button
                      type="button"
                      className="btn-link"
                      onClick={() => openEditVille(r)}
                    >
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}

        {tab === "zones" && (
          <table className="data-table">
            <thead>
              <tr>
                <th>Code</th>
                <th>Nom</th>
                <th>Description</th>
                <th>Revendeur gros</th>
                <th>Actif</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {filteredZones.map((r) => (
                <tr key={r.id}>
                  <td className="mono">{r.code}</td>
                  <td>{r.nom}</td>
                  <td className="muted">{r.description ?? "—"}</td>
                  <td>
                    {r.revendeur_gros_code
                      ? `${r.revendeur_gros_code} — ${r.revendeur_gros_nom ?? ""}`
                      : "—"}
                  </td>
                  <td>{r.actif === false ? "Non" : "Oui"}</td>
                  <td className="row-actions">
                    <button type="button" className="btn-link" onClick={() => openEditZone(r)}>
                      Modifier
                    </button>
                    <button
                      type="button"
                      className="btn-link danger"
                      onClick={() => onDelete(r.id)}
                    >
                      Supprimer
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form className="drawer glass" onClick={(e) => e.stopPropagation()} onSubmit={onSubmit}>
            <header className="drawer-head">
              <h3>
                {editingId ? "Modifier" : "Créer"} — {tab}
              </h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            {(tab !== "zones" || !editingId) && (
              <label>
                Code
                <input
                  required
                  disabled={tab === "zones" && Boolean(editingId)}
                  value={form.code}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              </label>
            )}
            <label>
              Nom
              <input
                required
                value={form.nom}
                onChange={(e) => setForm({ ...form, nom: e.target.value })}
              />
            </label>
            {tab === "delegations" && (
              <label>
                Gouvernorat
                <SearchableSelect
                  required
                  value={form.gouvernorat_id}
                  onChange={(v) => setForm({ ...form, gouvernorat_id: v })}
                  allowEmpty
                  emptyLabel="Choisir…"
                  options={gouv.map((g) => ({
                    value: g.id,
                    label: `${g.nom} — ${g.code}`,
                  }))}
                />
              </label>
            )}
            {tab === "villes" && (
              <>
                <label>
                  Délégation
                  <SearchableSelect
                    required
                    value={form.delegation_id}
                    onChange={(v) => setForm({ ...form, delegation_id: v })}
                    allowEmpty
                    emptyLabel="Choisir…"
                    options={dels.map((d) => ({
                      value: d.id,
                      label: `${d.nom} — ${d.code}`,
                    }))}
                  />
                </label>
                <label>
                  Zone commerciale
                  <SearchableSelect
                    required
                    value={form.zone_id}
                    onChange={(v) => setForm({ ...form, zone_id: v })}
                    allowEmpty
                    emptyLabel="Choisir…"
                    options={[
                      ...zonesActives.map((z) => ({
                        value: z.id,
                        label: `${z.nom} — ${z.code}`,
                      })),
                      // garder la zone actuelle même si inactive
                      ...(form.zone_id &&
                      !zonesActives.some((z) => z.id === form.zone_id)
                        ? zones
                            .filter((z) => z.id === form.zone_id)
                            .map((z) => ({
                              value: z.id,
                              label: `${z.nom} — ${z.code} (inactive)`,
                            }))
                        : []),
                    ]}
                  />
                </label>
              </>
            )}
            {tab === "zones" && (
              <>
                <label>
                  Description
                  <input
                    value={form.description}
                    onChange={(e) => setForm({ ...form, description: e.target.value })}
                  />
                </label>
                <label>
                  Revendeur gros
                  <SearchableSelect
                    value={form.revendeur_gros_id}
                    onChange={(v) => setForm({ ...form, revendeur_gros_id: v })}
                    allowEmpty
                    emptyLabel="— aucun —"
                    placeholder="Choisir un revendeur gros…"
                    options={grosList.map((g) => ({
                      value: g.id,
                      label: `${g.code} — ${g.raison_sociale}`,
                    }))}
                  />
                </label>
                <label>
                  Motif (obligatoire pour changer le gros / les gouvernorats)
                  <input
                    value={form.motif}
                    onChange={(e) => setForm({ ...form, motif: e.target.value })}
                    placeholder="Ex. Affectation Nord-Ouest → RG-NC-01"
                  />
                </label>
                {editingId && (
                  <>
                    <label className="check-row">
                      <input
                        type="checkbox"
                        checked={form.actif}
                        onChange={(e) => setForm({ ...form, actif: e.target.checked })}
                      />
                      Zone active
                    </label>
                    <label>
                      Ajouter toutes les villes de gouvernorats
                      <select
                        multiple
                        size={6}
                        value={form.gouvernorat_ids}
                        onChange={(e) =>
                          setForm({
                            ...form,
                            gouvernorat_ids: Array.from(
                              e.target.selectedOptions,
                              (o) => o.value
                            ),
                          })
                        }
                      >
                        {gouv.map((g) => (
                          <option key={g.id} value={g.id}>
                            {g.nom} — {g.code}
                          </option>
                        ))}
                      </select>
                      <span className="muted">
                        Ctrl/Cmd+clic. Toutes les villes de ces gouvernorats sont
                        rattachées à la zone à l’enregistrement.
                      </span>
                    </label>
                    <label>
                      Villes de la zone ({form.ville_ids.length} sélectionnée
                      {form.ville_ids.length > 1 ? "s" : ""})
                      <input
                        type="search"
                        placeholder="Filtrer code / nom…"
                        value={form.villeFilter}
                        onChange={(e) =>
                          setForm({ ...form, villeFilter: e.target.value })
                        }
                      />
                      <select
                        multiple
                        size={10}
                        value={form.ville_ids}
                        onChange={(e) => {
                          const options = Array.from(e.target.options);
                          const visibleIds = new Set(
                            options.map((o) => o.value)
                          );
                          const selectedVisible = Array.from(
                            e.target.selectedOptions,
                            (o) => o.value
                          );
                          const keptHidden = form.ville_ids.filter(
                            (id) => !visibleIds.has(id)
                          );
                          setForm({
                            ...form,
                            ville_ids: [...keptHidden, ...selectedVisible],
                          });
                        }}
                      >
                        {(() => {
                          const needle = form.villeFilter.trim().toLowerCase();
                          const matched = villes.filter((v) => {
                            if (!needle) {
                              return (
                                form.ville_ids.includes(v.id) ||
                                villes.indexOf(v) < 80
                              );
                            }
                            return `${v.code} ${v.nom}`
                              .toLowerCase()
                              .includes(needle);
                          });
                          return matched.slice(0, 300).map((v) => (
                            <option key={v.id} value={v.id}>
                              {v.nom} — {v.code}
                              {v.zone_id && v.zone_id !== editingId
                                ? ` (${zoneNom(v.zone_id)})`
                                : ""}
                            </option>
                          ));
                        })()}
                      </select>
                      <span className="muted">
                        Ctrl/Cmd+clic pour (dé)sélectionner. Les villes cochées sont
                        réaffectées à cette zone à l’enregistrement.
                      </span>
                    </label>
                  </>
                )}
              </>
            )}
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Enregistrer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
