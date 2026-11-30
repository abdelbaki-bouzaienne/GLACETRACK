import { NavLink, Outlet } from "react-router-dom";
import {
  isNavGroup,
  navForRole,
  profilLabel,
  scopeHint,
  type NavItem,
} from "../auth";
import { useSession } from "../session";

function NavLinks({ items, nested }: { items: NavItem[]; nested?: boolean }) {
  return (
    <>
      {items.map((item) => (
        <NavLink
          key={item.to}
          to={item.to}
          end={item.end}
          className={({ isActive }) =>
            [
              "nav-link",
              nested ? "nav-link-nested" : "",
              isActive ? "active" : "",
            ]
              .filter(Boolean)
              .join(" ")
          }
        >
          {item.label}
        </NavLink>
      ))}
    </>
  );
}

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
          {nav.map((entry) =>
            isNavGroup(entry) ? (
              <div key={entry.label} className="nav-group">
                <p className="nav-group-label">{entry.label}</p>
                <NavLinks items={entry.items} nested />
              </div>
            ) : (
              <NavLinks key={entry.to} items={[entry]} />
            )
          )}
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
