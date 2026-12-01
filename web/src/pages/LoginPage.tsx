import { FormEvent, useState } from "react";
import { useNavigate } from "react-router-dom";
import { login } from "../api";
import { BrandLogo } from "../components/BrandLogo";
import { ThemeToggle } from "../components/ThemeToggle";
import { useSession } from "../session";

export function LoginPage() {
  const { setSession } = useSession();
  const navigate = useNavigate();
  const [identifiant, setIdentifiant] = useState("resp.rgtun01");
  const [motDePasse, setMotDePasse] = useState("gros123");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setLoading(true);
    setError(null);
    try {
      const data = await login(identifiant, motDePasse);
      setSession(data.access_token, data.utilisateur);
      navigate("/", { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Erreur de connexion");
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="login-shell">
      <form className="login-card glass" onSubmit={onSubmit}>
        <ThemeToggle className="login-theme" />
        <BrandLogo className="login-logo" variant="hero" />
        <p>
          Tableau de bord et gestion du parc — navigation filtrée selon votre rôle métier.
        </p>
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
        <button type="submit" className="btn-primary" disabled={loading}>
          {loading ? "Connexion…" : "Se connecter"}
        </button>
        <p className="login-hint muted">
          Démo : <code>admin</code> · <code>resp.rgtun01</code> · <code>client.rd01</code> ·{" "}
          <code>technicien</code> · <code>auditeur</code> (mdp dans README)
        </p>
      </form>
    </div>
  );
}
