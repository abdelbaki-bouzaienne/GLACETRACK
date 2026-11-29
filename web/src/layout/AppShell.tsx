import { NavLink, Outlet } from "react-router-dom";
import { profilLabel } from "../auth";
import { useSession } from "../session";

export function AppShell() {
  const { user, logout, estGros, canWriteSociete, canWriteReseau } = useSession();

  const nav = [
    { to: "/", label: "Dashboard", end: true, show: true },
    { to: "/carte", label: "Carte", show: true },
    { to: "/clients", label: "Clients", show: true },
    { to: "/points-vente", label: "Points de vente", show: true },
    { to: "/frigos", label: "Réfrigérateurs", show: true },
    { to: "/affectations", label: "Affectations", show: true },
    { to: "/reclamations", label: "Réclamations", show: true },
    { to: "/revendeurs-gros", label: "Revendeurs gros", show: canWriteSociete },
    { to: "/techniciens", label: "Techniciens", show: canWriteSociete },
    { to: "/interventions", label: "Interventions", show: canWriteSociete },
    { to: "/profil", label: "Mon profil", show: true },
  ];

  return (
    <div className="shell">
      <aside className="sidebar glass">
        <div className="sidebar-brand">
          <p className="eyebrow">Réseau glacier</p>
          <h1 className="brand">GLACETRACK</h1>
        </div>
        <nav className="sidebar-nav" aria-label="Navigation principale">
          {nav
            .filter((item) => item.show)
            .map((item) => (
              <NavLink
                key={item.to}
                to={item.to}
                end={item.end}
                className={({ isActive }) =>
                  isActive ? "nav-link active" : "nav-link"
                }
              >
                {item.label}
              </NavLink>
            ))}
        </nav>
        <div className="sidebar-foot">
          <div className="user-chip">
            <strong>{user?.nom_complet}</strong>
            <span>{user ? profilLabel(user.profil) : ""}</span>
            <span className="scope-hint">
              {estGros
                ? "CRUD réseau · validation pannes"
                : canWriteSociete
                  ? "Société · gros, tech, interventions"
                  : canWriteReseau
                    ? "Gestion réseau"
                    : "Lecture"}
            </span>
          </div>
          <button type="button" className="btn-ghost" onClick={logout}>
            Déconnexion
          </button>
        </div>
      </aside>
      <main className="main-pane">
        <Outlet />
      </main>
    </div>
  );
}
