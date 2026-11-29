import { FormEvent, useEffect, useState } from "react";
import { CartePoint, Utilisateur, fetchCarteParc, login } from "./api";
import { ParcMap } from "./ParcMap";

const TOKEN_KEY = "glacetrack_token";
const USER_KEY = "glacetrack_user";

export default function App() {
  const [token, setToken] = useState(() => localStorage.getItem(TOKEN_KEY) ?? "");
  const [user, setUser] = useState<Utilisateur | null>(() => {
    const raw = localStorage.getItem(USER_KEY);
    return raw ? (JSON.parse(raw) as Utilisateur) : null;
  });
  const [identifiant, setIdentifiant] = useState("admin");
  const [motDePasse, setMotDePasse] = useState("admin123");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [points, setPoints] = useState<CartePoint[] | null>(null);

  const connected = Boolean(token && user);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setLoading(true);
    setError(null);
    try {
      const data = await login(identifiant, motDePasse);
      localStorage.setItem(TOKEN_KEY, data.access_token);
      localStorage.setItem(USER_KEY, JSON.stringify(data.utilisateur));
      setToken(data.access_token);
      setUser(data.utilisateur);
      const parc = await fetchCarteParc(data.access_token);
      setPoints(parc);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Erreur de connexion");
    } finally {
      setLoading(false);
    }
  }

  async function ensureParc() {
    if (!token || points) return;
    const parc = await fetchCarteParc(token);
    setPoints(parc);
  }

  useEffect(() => {
    if (connected) void ensureParc().catch(() => setError("Session expirée — reconnectez-vous"));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [connected]);

  function logout() {
    localStorage.removeItem(TOKEN_KEY);
    localStorage.removeItem(USER_KEY);
    setToken("");
    setUser(null);
    setPoints(null);
  }

  if (!connected) {
    return (
      <div className="login-shell">
        <form className="login-card" onSubmit={onSubmit}>
          <h1 className="brand">GLACETRACK</h1>
          <p>Cartographie du parc de réfrigérateurs prêtés aux points de vente.</p>
          {error && <div className="error">{error}</div>}
          <label htmlFor="id">Identifiant</label>
          <input
            id="id"
            value={identifiant}
            onChange={(e) => setIdentifiant(e.target.value)}
            autoComplete="username"
          />
          <label htmlFor="pw">Mot de passe</label>
          <input
            id="pw"
            type="password"
            value={motDePasse}
            onChange={(e) => setMotDePasse(e.target.value)}
            autoComplete="current-password"
          />
          <button type="submit" disabled={loading}>
            {loading ? "Connexion…" : "Se connecter"}
          </button>
        </form>
      </div>
    );
  }

  return (
    <div className="app-shell">
      <header className="toolbar">
        <div>
          <h1 className="brand">GLACETRACK</h1>
          <div className="meta">
            {user?.nom_complet} · {points?.length ?? "…"} équipements cartographiés
          </div>
        </div>
        <button type="button" onClick={logout}>
          Déconnexion
        </button>
      </header>
      <div className="map-wrap">
        {points ? <ParcMap points={points} /> : <p style={{ padding: "1rem" }}>Chargement de la carte…</p>}
        <div className="legend">
          <strong>État du parc</strong>
          <span><i className="dot ok" /> Fonctionnel</span>
          <span><i className="dot warn" /> Maintenance</span>
          <span><i className="dot bad" /> Panne / hors service</span>
        </div>
      </div>
    </div>
  );
}
