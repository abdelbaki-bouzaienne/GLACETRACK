import { FormEvent, useEffect, useMemo, useState } from "react";
import { digestsForProfil, fetchMe, patchMe } from "../api";
import { profilLabel } from "../auth";
import { useSession } from "../session";

export function ProfilPage() {
  const { token, user, setSession } = useSession();
  const [nom, setNom] = useState(user?.nom_complet ?? "");
  const [email, setEmail] = useState(user?.email ?? "");
  const [telephone, setTelephone] = useState(user?.telephone ?? "");
  const [digestsActifs, setDigestsActifs] = useState(user?.email_digests_actifs !== false);
  const [emailFormat, setEmailFormat] = useState(user?.email_format === "text" ? "text" : "html");
  const [prefs, setPrefs] = useState<Record<string, boolean>>(user?.email_prefs ?? {});
  const [password, setPassword] = useState("");
  const [password2, setPassword2] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [ok, setOk] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const digestOptions = useMemo(
    () => digestsForProfil(user?.profil),
    [user?.profil],
  );

  useEffect(() => {
    fetchMe(token)
      .then((u) => {
        setNom(u.nom_complet);
        setEmail(u.email ?? "");
        setTelephone(u.telephone ?? "");
        setDigestsActifs(u.email_digests_actifs !== false);
        setEmailFormat(u.email_format === "text" ? "text" : "html");
        setPrefs(u.email_prefs ?? {});
        setSession(token, u);
      })
      .catch((e) => setError(e instanceof Error ? e.message : "Erreur profil"));
  }, [token]);

  function prefEnabled(id: string): boolean {
    return prefs[id] !== false;
  }

  function togglePref(id: string, enabled: boolean) {
    setPrefs((prev) => ({ ...prev, [id]: enabled }));
  }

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
      // Ne persister que les prefs des digests du rôle (évite de « cocher » le reste)
      const scopedPrefs: Record<string, boolean> = { ...prefs };
      for (const d of digestOptions) {
        if (!(d.id in scopedPrefs)) scopedPrefs[d.id] = true;
      }
      const body: Parameters<typeof patchMe>[1] = {
        nom_complet: nom.trim(),
        email: email.trim() || null,
        telephone: telephone.trim() || null,
        email_digests_actifs: digestsActifs,
        email_format: emailFormat,
        email_prefs: scopedPrefs,
      };
      if (password) body.mot_de_passe = password;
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
            Coordonnées et préférences des digests e-mail (HTML ou texte).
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
          Téléphone
          <input
            type="tel"
            value={telephone}
            onChange={(e) => setTelephone(e.target.value)}
            placeholder="+216…"
            autoComplete="tel"
          />
        </label>

        <fieldset className="prefs-block">
          <legend>Digests e-mail</legend>
          <label className="check-row">
            <input
              type="checkbox"
              checked={digestsActifs}
              onChange={(e) => setDigestsActifs(e.target.checked)}
            />
            Recevoir les digests périodiques
          </label>
          <label>
            Format
            <select
              value={emailFormat}
              onChange={(e) => setEmailFormat(e.target.value)}
              disabled={!digestsActifs}
            >
              <option value="html">HTML</option>
              <option value="text">Texte</option>
            </select>
          </label>
          <p className="muted" style={{ marginBottom: "0.5rem" }}>
            Uniquement les digests de votre rôle. Désactivez ceux non souhaités
            (opt-out). File Redis hors v1 — envoi synchrone via cron/CLI.
          </p>
          {digestOptions.length === 0 ? (
            <p className="muted">Aucun digest e-mail pour ce profil.</p>
          ) : (
            <ul className="plain-list digest-prefs-list">
              {digestOptions.map((d) => (
                <li key={d.id}>
                  <label className="check-row">
                    <input
                      type="checkbox"
                      checked={prefEnabled(d.id)}
                      disabled={!digestsActifs}
                      onChange={(e) => togglePref(d.id, e.target.checked)}
                    />
                    <span className="digest-pref-label">{d.label}</span>
                    <span className="digest-cadence muted" title={d.cadence}>
                      {d.cadenceLabel}
                    </span>
                  </label>
                </li>
              ))}
            </ul>
          )}
        </fieldset>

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
