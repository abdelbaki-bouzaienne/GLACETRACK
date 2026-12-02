import { FormEvent, useEffect, useMemo, useState } from "react";
import { digestsForProfil, fetchMe, patchMe } from "../api";
import { profilLabel } from "../auth";
import { SearchableSelect } from "../components/SearchableSelect";
import { useSession } from "../session";

type ProfilTab = "identification" | "digests" | "password";

const TABS: { id: ProfilTab; label: string }[] = [
  { id: "identification", label: "Identification" },
  { id: "digests", label: "Digest e-mail" },
  { id: "password", label: "Mot de passe" },
];

export function ProfilPage() {
  const { token, user, setSession } = useSession();
  const [tab, setTab] = useState<ProfilTab>("identification");
  const [nom, setNom] = useState(user?.nom_complet ?? "");
  const [email, setEmail] = useState(user?.email ?? "");
  const [telephone, setTelephone] = useState(user?.telephone ?? "");
  const [digestsActifs, setDigestsActifs] = useState(user?.email_digests_actifs !== false);
  const [emailFormat, setEmailFormat] = useState(user?.email_format === "text" ? "text" : "html");
  const [prefs, setPrefs] = useState<Record<string, boolean>>(user?.email_prefs ?? {});
  const [passwordActuel, setPasswordActuel] = useState("");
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

  function switchTab(next: ProfilTab) {
    setTab(next);
    setError(null);
    setOk(null);
  }

  async function saveIdentification(e: FormEvent) {
    e.preventDefault();
    setError(null);
    setOk(null);
    setBusy(true);
    try {
      const updated = await patchMe(token, {
        nom_complet: nom.trim(),
        email: email.trim() || null,
        telephone: telephone.trim() || null,
      });
      setSession(token, updated);
      setOk("Identification mise à jour");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    } finally {
      setBusy(false);
    }
  }

  async function saveDigests(e: FormEvent) {
    e.preventDefault();
    setError(null);
    setOk(null);
    setBusy(true);
    try {
      const scopedPrefs: Record<string, boolean> = { ...prefs };
      for (const d of digestOptions) {
        if (!(d.id in scopedPrefs)) scopedPrefs[d.id] = true;
      }
      const updated = await patchMe(token, {
        email_digests_actifs: digestsActifs,
        email_format: emailFormat,
        email_prefs: scopedPrefs,
      });
      setSession(token, updated);
      setOk("Préférences digests enregistrées");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Mise à jour impossible");
    } finally {
      setBusy(false);
    }
  }

  async function savePassword(e: FormEvent) {
    e.preventDefault();
    setError(null);
    setOk(null);
    if (!passwordActuel.trim()) {
      setError("Indiquez votre mot de passe actuel");
      return;
    }
    if (!password) {
      setError("Indiquez le nouveau mot de passe");
      return;
    }
    if (password.length < 6) {
      setError("Le nouveau mot de passe doit faire au moins 6 caractères");
      return;
    }
    if (password !== password2) {
      setError("Les mots de passe ne correspondent pas");
      return;
    }
    setBusy(true);
    try {
      const updated = await patchMe(token, {
        mot_de_passe_actuel: passwordActuel,
        mot_de_passe: password,
      });
      setSession(token, updated);
      setPasswordActuel("");
      setPassword("");
      setPassword2("");
      setOk("Mot de passe modifié");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Changement impossible");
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
            Identification, digests e-mail et changement de mot de passe.
          </p>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}
      {ok && <div className="ok banner">{ok}</div>}

      <div className="tab-bar" role="tablist" aria-label="Sections du profil">
        {TABS.map((t) => (
          <button
            key={t.id}
            type="button"
            role="tab"
            aria-selected={tab === t.id}
            className={tab === t.id ? "tab active" : "tab"}
            onClick={() => switchTab(t.id)}
          >
            {t.label}
          </button>
        ))}
      </div>

      {tab === "identification" && (
        <form className="profil-card glass" onSubmit={saveIdentification}>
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
          <button type="submit" className="btn-primary" disabled={busy}>
            {busy ? "Enregistrement…" : "Enregistrer"}
          </button>
        </form>
      )}

      {tab === "digests" && (
        <form className="profil-card glass" onSubmit={saveDigests}>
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
            <SearchableSelect
              value={emailFormat}
              onChange={(v) => setEmailFormat(v === "text" ? "text" : "html")}
              disabled={!digestsActifs}
              options={[
                { value: "html", label: "HTML" },
                { value: "text", label: "Texte" },
              ]}
            />
          </label>
          <p className="muted" style={{ marginBottom: "0.25rem" }}>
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
          <button type="submit" className="btn-primary" disabled={busy}>
            {busy ? "Enregistrement…" : "Enregistrer"}
          </button>
        </form>
      )}

      {tab === "password" && (
        <form className="profil-card glass" onSubmit={savePassword}>
          <label>
            Mot de passe actuel
            <input
              type="password"
              required
              value={passwordActuel}
              onChange={(e) => setPasswordActuel(e.target.value)}
              autoComplete="current-password"
            />
          </label>
          <label>
            Nouveau mot de passe
            <input
              type="password"
              required
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              placeholder="Au moins 6 caractères"
              autoComplete="new-password"
            />
          </label>
          <label>
            Confirmer le mot de passe
            <input
              type="password"
              required
              value={password2}
              onChange={(e) => setPassword2(e.target.value)}
              autoComplete="new-password"
            />
          </label>
          <button type="submit" className="btn-primary" disabled={busy}>
            {busy ? "Enregistrement…" : "Changer le mot de passe"}
          </button>
        </form>
      )}
    </div>
  );
}
