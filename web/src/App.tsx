import { FormEvent, useEffect, useState } from "react";
import { CartePoint, Utilisateur, fetchCarteParc, login } from "./api";
import { ParcMap } from "./ParcMap";

const TOKEN_KEY = "glacetrack_token";
const USER_KEY = "glacetrack_user";

function persistSession(token: string, user: Utilisateur) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(USER_KEY, JSON.stringify(user));
}

function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(USER_KEY);
}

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
      persistSession(data.access_token, data.utilisateur);
      setToken(data.access_token);
      setUser(data.utilisateur);
      try {
        const parc = await fetchCarteParc(data.access_token);
        setPoints(parc);
      } catch (carteErr) {
        // Login OK : on affiche quand même l'app ; la carte pourra être rechargée
        setPoints([]);
        setError(
          carteErr instanceof Error
            ? `Connecté, mais carte : ${carteErr.message}`
            : "Connecté, mais impossible de charger la carte"
        );
      }
    } catch (err) {
      clearSession();
      setToken("");
      setUser(null);
      setPoints(null);
      setError(err instanceof Error ? err.message : "Erreur de connexion");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    if (!connected || points !== null) return;
    let cancelled = false;
    (async () => {
      try {
        const parc = await fetchCarteParc(token);
        if (!cancelled) setPoints(parc);
      } catch {
        if (!cancelled) {
          setError("Session expirée — reconnectez-vous");
          clearSession();
          setToken("");
          setUser(null);
        }
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [connected, token, points]);

  function logout() {
    clearSession();
    setToken("");
    setUser(null);
    setPoints(null);
    setError(null);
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
      {error && (
        <div className="error" style={{ padding: "0.5rem 1.25rem", margin: 0 }}>
          {error}
        </div>
      )}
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
