import { Link } from "react-router-dom";
import { PROFILS_OPTIONS } from "../auth";
import { VersionStatus } from "../components/VersionStatus";
import { useSession } from "../session";

export function ConfigPage() {
  const { canAdmin } = useSession();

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
          <h2>Configuration</h2>
          <p className="lede">
            Paramètres plateforme, matrice des rôles et accès aux référentiels.
          </p>
        </div>
      </header>

      <div className="dash-grid">
        <section className="panel-block">
          <header className="block-head">
            <h3>Version</h3>
          </header>
          <VersionStatus />
          <p className="muted">
            Le web, l’API et l’APK doivent afficher le même numéro. La checklist
            de mise à jour est dans <code>docs/mise-a-jour.md</code>.
          </p>
        </section>

        <section className="panel-block">
          <header className="block-head">
            <h3>Matrice des rôles</h3>
          </header>
          <table className="data-table">
            <thead>
              <tr>
                <th>Profil</th>
                <th>Périmètre UI</th>
              </tr>
            </thead>
            <tbody>
              {PROFILS_OPTIONS.map((p) => (
                <tr key={p.value}>
                  <td>{p.label}</td>
                  <td className="muted">
                    {p.value === "ADMIN_SOCIETE"
                      ? "Utilisateurs, référentiels, config"
                      : p.value === "RESPONSABLE_SOCIETE"
                        ? "CRUD gros & techniciens · contrats · interventions · audits · lecture clients/PdV/conservateurs/affectations"
                        : p.value.includes("GROS")
                          ? "CRUD réseau clients / PdV / conservateurs · audits · contrats"
                          : p.value.includes("DETAILLE")
                            ? "Portail panne + suivi"
                            : p.value === "TECHNICIEN"
                              ? "Interventions terrain"
                              : "Audits"}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </section>

        <section className="panel-block">
          <header className="block-head">
            <h3>Raccourcis admin</h3>
          </header>
          <ul className="plain-list">
            <li>
              <Link to="/utilisateurs" className="btn-text">
                Gérer les utilisateurs →
              </Link>
            </li>
            <li>
              <Link to="/referentiels" className="btn-text">
                Zones &amp; géographie →
              </Link>
            </li>
          </ul>
          <p className="muted" style={{ marginTop: "1rem" }}>
            Stockage fichiers pilote : répertoire local <code>UPLOAD_DIR</code> (MinIO
            hors v1). Auth JWT custom (Keycloak hors v1).
          </p>
          <p className="muted">
            E-mails / digests : socle optionnel via <code>MAIL_ENABLED</code> + SMTP
            (stub journalisé si désactivé). Voir doc digests automatiques.
          </p>
        </section>
      </div>
    </div>
  );
}
