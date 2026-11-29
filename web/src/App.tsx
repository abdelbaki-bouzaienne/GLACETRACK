import { FormEvent, useEffect, useState } from "react";
import {
  CartePointVente,
  Utilisateur,
  fetchCartePointsVente,
  login,
} from "./api";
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
  const [pointsVente, setPointsVente] = useState<CartePointVente[] | null>(null);

  const connected = Boolean(token && user);

  async function loadCarte(accessToken: string) {
    const data = await fetchCartePointsVente(accessToken);
    setPointsVente(data);
  }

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
        await loadCarte(data.access_token);
      } catch (carteErr) {
        setPointsVente([]);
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
      setPointsVente(null);
      setError(err instanceof Error ? err.message : "Erreur de connexion");
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    if (!connected || pointsVente !== null) return;
    let cancelled = false;
    (async () => {
      try {
        await loadCarte(token);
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
  }, [connected, token, pointsVente]);

  function logout() {
    clearSession();
    setToken("");
    setUser(null);
    setPointsVente(null);
    setError(null);
  }

  if (!connected) {
    return (
      <div className="login-shell">
        <form className="login-card" onSubmit={onSubmit}>
          <h1 className="brand">GLACETRACK</h1>
          <p>Cartographie du réseau de points de vente et du parc de réfrigérateurs.</p>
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

  const nbFrigos = pointsVente?.reduce((n, p) => n + p.nb_total, 0) ?? 0;

  return (
    <div className="app-shell">
      <header className="toolbar">
        <div>
          <h1 className="brand">GLACETRACK</h1>
          <div className="meta">
            {user?.nom_complet} · {pointsVente?.length ?? "…"} points de vente · {nbFrigos}{" "}
            réfrigérateurs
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
        {pointsVente ? (
          <ParcMap pointsVente={pointsVente} />
        ) : (
          <p style={{ padding: "1rem" }}>Chargement de la carte…</p>
        )}
      </div>
    </div>
  );
}
