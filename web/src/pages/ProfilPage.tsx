import { FormEvent, useEffect, useState } from "react";
import { fetchMe, patchMe } from "../api";
import { profilLabel } from "../auth";
import { useSession } from "../session";

export function ProfilPage() {
  const { token, user, setSession } = useSession();
  const [nom, setNom] = useState(user?.nom_complet ?? "");
  const [email, setEmail] = useState(user?.email ?? "");
  const [password, setPassword] = useState("");
  const [password2, setPassword2] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    fetchMe(token)
      .then((u) => {
        setNom(u.nom_complet);
        setEmail(u.email ?? "");
        setSession(token, u);
      })
      .catch((e) => setError(e instanceof Error ? e.message : "Erreur profil"));
  }, [token]);

  async function onSubmit(e: FormEvent) {
    e.preventDefault();
    setError(null);
    setOk(null);
    if (password && password !== password2) {
      setError("Les mots de passe ne correspondent pas");
      return;
    }
    setBusy(true);
    try {
      const body: {
        nom_complet?: string;
        email?: string | null;
        mot_de_passe?: string;
      } = {};
      if (nom.trim() && nom.trim() !== user?.nom_complet) body.nom_complet = nom.trim();
      const nextEmail = email.trim();
      if (nextEmail !== (user?.email ?? "")) body.email = nextEmail || null;
      if (password) body.mot_de_passe = password;
      if (!body.nom_complet && body.email === undefined && !body.mot_de_passe) {
        setError("Aucune modification");
        return;
      }
      const updated = await patchMe(token, body);
      setSession(token, updated);
      setPassword("");
      setPassword2("");
      setOk("Profil mis à jour");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="page">
      <header className="page-head">
        <div>
          <p className="eyebrow">Compte</p>
          <h2>Mon profil</h2>
          <p className="lede">
            Informations personnelles et e-mail pour les digests / alertes.
          </p>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}
      {ok && <div className="ok banner">{ok}</div>}

      <form className="profil-card glass" onSubmit={onSubmit}>
        <dl className="profil-meta">
          <div>
            <dt>Identifiant</dt>
            <dd className="mono">{user?.identifiant}</dd>
          </div>
          <div>
            <dt>Profil</dt>
            <dd>{user ? profilLabel(user.profil) : "—"}</dd>
          </div>
          <div>
            <dt>Statut</dt>
            <dd>{user?.actif === false ? "Inactif" : "Actif"}</dd>
          </div>
        </dl>

        <label>
          Nom complet
          <input required value={nom} onChange={(e) => setNom(e.target.value)} />
        </label>
        <label>
          E-mail
          <input
            type="email"
            value={email}
            onChange={(e) => setEmail(e.target.value)}
            placeholder="prenom.nom@exemple.tn"
            autoComplete="email"
          />
        </label>
        <label>
          Nouveau mot de passe
          <input
            type="password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            placeholder="Laisser vide pour conserver"
            autoComplete="new-password"
          />
        </label>
        <label>
          Confirmer le mot de passe
          <input
            type="password"
            value={password2}
            onChange={(e) => setPassword2(e.target.value)}
            autoComplete="new-password"
          />
        </label>
        <button type="submit" className="btn-primary" disabled={busy}>
          {busy ? "Enregistrement…" : "Enregistrer"}
        </button>
      </form>
    </div>
  );
}
