import { NavLink, Outlet } from "react-router-dom";
import { profilLabel } from "../auth";
import { useSession } from "../session";

const NAV = [
  { to: "/", label: "Dashboard", end: true },
  { to: "/carte", label: "Carte" },
  { to: "/clients", label: "Clients" },
  { to: "/points-vente", label: "Points de vente" },
  { to: "/frigos", label: "Réfrigérateurs" },
  { to: "/affectations", label: "Affectations" },
  { to: "/reclamations", label: "Réclamations" },
];

export function AppShell() {
  const { user, logout, estGros, canWriteMaster } = useSession();

  return (
    <div className="shell">
      <aside className="sidebar glass">
        <div className="sidebar-brand">
          <p className="eyebrow">Réseau glacier</p>
          <h1 className="brand">GLACETRACK</h1>
        </div>
        <nav className="sidebar-nav" aria-label="Navigation principale">
          {NAV.map((item) => (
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
                ? "Périmètre RLS · votre réseau"
                : canWriteMaster
                  ? "Vue société · écriture maître"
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
