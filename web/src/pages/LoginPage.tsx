import { FormEvent, useMemo, useState } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { login } from "../api";
import { BrandLogo } from "../components/BrandLogo";
import { ThemeToggle } from "../components/ThemeToggle";
import { VersionStatus } from "../components/VersionStatus";
import {
  forgetIdentifiant,
  lastLogin,
  listIdentifiants,
  passwordFor,
  rememberLogin,
} from "../loginMemory";
import { useSession } from "../session";

const DEMO_ID = "resp.rgtun01";
const DEMO_PW = "gros123";

export function LoginPage() {
  const { setSession } = useSession();
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const saved = useMemo(() => lastLogin(), []);
  const [identifiant, setIdentifiant] = useState(saved?.identifiant ?? DEMO_ID);
  const [motDePasse, setMotDePasse] = useState(saved?.motDePasse ?? DEMO_PW);
  const [memoriser, setMemoriser] = useState(true);
  const [historique, setHistorique] = useState(() => listIdentifiants());
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  function applyIdentifiant(value: string) {
    setIdentifiant(value);
    const known = passwordFor(value);
    if (known != null) setMotDePasse(known);
  }

  function oubliCompte() {
    const id = identifiant.trim();
    if (!id) return;
    forgetIdentifiant(id);
    setHistorique(listIdentifiants());
    setMotDePasse("");
  }

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setLoading(true);
    setError(null);
    try {
      const data = await login(identifiant.trim(), motDePasse);
      if (memoriser) {
        rememberLogin(identifiant, motDePasse);
        setHistorique(listIdentifiants());
      }
      setSession(data.access_token, data.utilisateur);
      const next = params.get("next");
      const dest =
        next && next.startsWith("/") && !next.startsWith("//") ? next : "/";
      navigate(dest, { replace: true });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Erreur de connexion");
    } finally {
      setLoading(false);
    }
  }

  return (
    <div className="login-shell">
      <form className="login-card glass" onSubmit={onSubmit} autoComplete="on">
        <ThemeToggle className="login-theme" />
        <BrandLogo className="login-logo" variant="hero" />
        <p>
          Tableau de bord et gestion du parc — navigation filtrée selon votre rôle métier.
        </p>
        {error && <div className="error">{error}</div>}
        <label htmlFor="id">Identifiant</label>
        <input
          id="id"
          name="username"
          list="login-identifiants"
          value={identifiant}
          onChange={(e) => applyIdentifiant(e.target.value)}
          autoComplete="username"
        />
        <datalist id="login-identifiants">
          {historique.map((id) => (
            <option key={id} value={id} />
          ))}
        </datalist>
        <label htmlFor="pw">Mot de passe</label>
        <input
          id="pw"
          name="password"
          type="password"
          value={motDePasse}
          onChange={(e) => setMotDePasse(e.target.value)}
          autoComplete="current-password"
        />
        <label className="login-remember">
          <input
            type="checkbox"
            checked={memoriser}
            onChange={(e) => setMemoriser(e.target.checked)}
          />
          Mémoriser identifiant et mot de passe sur cet appareil
        </label>
        {historique.some((id) => id.toLowerCase() === identifiant.trim().toLowerCase()) && (
          <button type="button" className="btn-link login-forget" onClick={oubliCompte}>
            Oublier ce compte sur cet appareil
          </button>
        )}
        <button type="submit" className="btn-primary" disabled={loading}>
          {loading ? "Connexion…" : "Se connecter"}
        </button>
        <p className="login-hint muted">
          Démo : <code>admin</code> · <code>resp.rgtun01</code> · <code>client.rd01</code> ·{" "}
          <code>technicien</code> · <code>auditeur</code> (mdp dans README)
        </p>
        <VersionStatus />
      </form>
    </div>
  );
}
