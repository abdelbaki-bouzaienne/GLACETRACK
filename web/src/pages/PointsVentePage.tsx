import { FormEvent, useEffect, useState } from "react";
import {
  PointVente,
  RevendeurDetaille,
  Ville,
  createPointVente,
  fetchClients,
  fetchPointsVente,
  fetchVilles,
  patchPointVente,
} from "../api";
import { useSession } from "../session";

const TYPES = ["EPICERIE", "SUPERETTE", "SUPERMARCHE", "CAFE", "AUTRE"];

export function PointsVentePage() {
  const { token, canWriteMaster } = useSession();
  const [rows, setRows] = useState<PointVente[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [clients, setClients] = useState<RevendeurDetaille[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({
    code: "",
    nom: "",
    type_point_vente: "EPICERIE",
    ville_id: "",
    revendeur_detaille_id: "",
    adresse: "",
    telephone: "",
    lon: "",
    lat: "",
  });

  async function reload() {
    const [pv, v, c] = await Promise.all([
      fetchPointsVente(token),
      fetchVilles(token),
      fetchClients(token),
    ]);
    setRows(pv);
    setVilles(v);
    setClients(c);
  }

  useEffect(() => {
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token]);

  const villeNom = (id: string) => villes.find((v) => v.id === id)?.nom ?? id.slice(0, 8);
  const clientNom = (id: string) =>
    clients.find((c) => c.id === id)?.raison_sociale ?? id.slice(0, 8);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const body: Record<string, unknown> = {
        code: form.code,
        nom: form.nom,
        type_point_vente: form.type_point_vente,
        ville_id: form.ville_id,
        revendeur_detaille_id: form.revendeur_detaille_id,
        adresse: form.adresse || null,
        telephone: form.telephone || null,
      };
      if (form.lon && form.lat) {
        body.position = { lon: Number(form.lon), lat: Number(form.lat) };
      }
      await createPointVente(token, body);
      setOpen(false);
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
    }
  }

  async function toggleActif(pv: PointVente) {
    if (!canWriteMaster) return;
    try {
      await patchPointVente(token, pv.id, {
        actif: !pv.actif,
        version: pv.version,
      });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Réseau</p>
          <h2>Points de vente</h2>
          <p className="lede">PdV visibles selon votre périmètre RLS.</p>
        </div>
        {canWriteMaster && (
          <button type="button" className="btn-primary" onClick={() => setOpen(true)}>
            Nouveau PdV
          </button>
        )}
      </header>
      {error && <div className="error banner">{error}</div>}
      {!canWriteMaster && (
        <p className="hint-bar">Lecture seule — création / édition réservées à la société.</p>
      )}

      <div className="table-wrap">
        <table className="data-table">
          <thead>
            <tr>
              <th>Code</th>
              <th>Nom</th>
              <th>Type</th>
              <th>Ville</th>
              <th>Client</th>
              <th>Actif</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((r) => (
              <tr key={r.id}>
                <td className="mono">{r.code}</td>
                <td>{r.nom}</td>
                <td>{r.type_point_vente}</td>
                <td>{villeNom(r.ville_id)}</td>
                <td>{clientNom(r.revendeur_detaille_id)}</td>
                <td>
                  {canWriteMaster ? (
                    <button type="button" className="btn-link" onClick={() => toggleActif(r)}>
                      {r.actif ? "Actif" : "Inactif"}
                    </button>
                  ) : r.actif ? (
                    "Actif"
                  ) : (
                    "Inactif"
                  )}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        {rows.length === 0 && <p className="empty-hint padded">Aucun point de vente.</p>}
      </div>

      {open && (
        <div className="drawer-backdrop" onClick={() => setOpen(false)}>
          <form
            className="drawer glass"
            onClick={(e) => e.stopPropagation()}
            onSubmit={onSubmit}
          >
            <header className="drawer-head">
              <h3>Nouveau point de vente</h3>
              <button type="button" className="btn-ghost" onClick={() => setOpen(false)}>
                Fermer
              </button>
            </header>
            <label>
              Code
              <input
                required
                value={form.code}
                onChange={(e) => setForm({ ...form, code: e.target.value })}
              />
            </label>
            <label>
              Nom
              <input
                required
                value={form.nom}
                onChange={(e) => setForm({ ...form, nom: e.target.value })}
              />
            </label>
            <label>
              Type
              <select
                value={form.type_point_vente}
                onChange={(e) => setForm({ ...form, type_point_vente: e.target.value })}
              >
                {TYPES.map((t) => (
                  <option key={t} value={t}>
                    {t}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Ville
              <select
                required
                value={form.ville_id}
                onChange={(e) => setForm({ ...form, ville_id: e.target.value })}
              >
                <option value="">Choisir…</option>
                {villes.map((v) => (
                  <option key={v.id} value={v.id}>
                    {v.nom} ({v.code})
                  </option>
                ))}
              </select>
            </label>
            <label>
              Client détaillant
              <select
                required
                value={form.revendeur_detaille_id}
                onChange={(e) =>
                  setForm({ ...form, revendeur_detaille_id: e.target.value })
                }
              >
                <option value="">Choisir…</option>
                {clients.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.raison_sociale}
                  </option>
                ))}
              </select>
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
            <button type="submit" className="btn-primary" disabled={busy}>
              {busy ? "Enregistrement…" : "Créer"}
            </button>
          </form>
        </div>
      )}
    </div>
  );
}
