import { FormEvent, useEffect, useState } from "react";
import {
  Delegation,
  Gouvernorat,
  Ville,
  Zone,
  createZone,
  fetchDelegations,
  fetchGouvernorats,
  fetchVilles,
  fetchZones,
} from "../api";
import { useSession } from "../session";

export function ReferentielsPage() {
  const { token, canAdmin } = useSession();
  const [zones, setZones] = useState<Zone[]>([]);
  const [gouv, setGouv] = useState<Gouvernorat[]>([]);
  const [dels, setDels] = useState<Delegation[]>([]);
  const [villes, setVilles] = useState<Ville[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState({ code: "", nom: "", description: "" });

  async function reload() {
    const [z, g, d, v] = await Promise.all([
      fetchZones(token),
      fetchGouvernorats(token),
      fetchDelegations(token),
      fetchVilles(token),
    ]);
    setZones(z);
    setGouv(g);
    setDels(d);
    setVilles(v);
  }

  useEffect(() => {
    if (!canAdmin) return;
    reload().catch((e) => setError(e instanceof Error ? e.message : "Erreur"));
  }, [token, canAdmin]);

  async function onCreateZone(e: FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await createZone(token, {
        code: form.code,
        nom: form.nom,
        description: form.description || null,
      });
      setForm({ code: "", nom: "", description: "" });
      await reload();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Création impossible");
    } finally {
      setBusy(false);
    }
  }

  if (!canAdmin) {
    return (
      <div className="page">
        <p className="error">Accès réservé à l’admin société.</p>
      </div>
    );
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Administration</p>
          <h2>Référentiels</h2>
          <p className="lede">
            Zones métier et géographie Tunisie (gouvernorats, délégations, villes).
          </p>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}

      <section className="kpi-strip" aria-label="Volumes référentiels">
        <div className="kpi">
          <span className="kpi-label">Zones</span>
          <strong className="kpi-value">{zones.length}</strong>
        </div>
        <div className="kpi">
          <span className="kpi-label">Gouvernorats</span>
          <strong className="kpi-value">{gouv.length}</strong>
        </div>
        <div className="kpi">
          <span className="kpi-label">Délégations</span>
          <strong className="kpi-value">{dels.length}</strong>
        </div>
        <div className="kpi">
          <span className="kpi-label">Villes / imadas</span>
          <strong className="kpi-value">{villes.length}</strong>
        </div>
      </section>

      <div className="dash-grid">
        <section className="panel-block">
          <header className="block-head">
            <h3>Zones métier</h3>
          </header>
          <ul className="plain-list">
            {zones.map((z) => (
              <li key={z.id}>
                <div>
                  <strong>{z.code}</strong>
                  <span className="muted">{z.nom}</span>
                </div>
                <span className="muted">{z.actif === false ? "Inactif" : "Actif"}</span>
              </li>
            ))}
            {zones.length === 0 && <li className="muted">Aucune zone.</li>}
          </ul>
          <form className="inline-form" onSubmit={onCreateZone}>
            <h4>Ajouter une zone</h4>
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
              Description
              <input
                value={form.description}
                onChange={(e) => setForm({ ...form, description: e.target.value })}
              />
            </label>
            <button type="submit" className="btn-primary" disabled={busy}>
              Créer
            </button>
          </form>
        </section>

        <section className="panel-block">
          <header className="block-head">
            <h3>Gouvernorats (extrait)</h3>
          </header>
          <ul className="plain-list">
            {gouv.slice(0, 12).map((g) => (
              <li key={g.id}>
                <strong>{g.code}</strong>
                <span className="muted">{g.nom}</span>
              </li>
            ))}
          </ul>
          <p className="muted">Référentiel géo chargé depuis l’init Tunisie (lecture).</p>
        </section>
      </div>
    </div>
  );
}
