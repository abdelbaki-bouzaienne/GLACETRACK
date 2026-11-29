import { NavLink, Outlet } from "react-router-dom";
import { navForRole, profilLabel, scopeHint } from "../auth";
import { useSession } from "../session";

export function AppShell() {
  const { user, logout } = useSession();
  const profil = user?.profil ?? "";
  const nav = navForRole(profil);

  return (
    <div className="shell">
      <aside className="sidebar glass">
        <div className="sidebar-brand">
          <p className="eyebrow">Réseau glacier</p>
          <h1 className="brand">GLACETRACK</h1>
        </div>
        <nav className="sidebar-nav" aria-label="Navigation principale">
          {nav.map((item) => (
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
            <span className="scope-hint">{scopeHint(profil)}</span>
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
