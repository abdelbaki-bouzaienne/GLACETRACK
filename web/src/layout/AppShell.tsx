import { useEffect, useState } from "react";
import { NavLink, Outlet, useLocation } from "react-router-dom";
import {
  isNavGroup,
  navForRole,
  profilLabel,
  scopeHint,
  type NavItem,
} from "../auth";
import { useSession } from "../session";

function NavLinks({
  items,
  nested,
  onNavigate,
}: {
  items: NavItem[];
  nested?: boolean;
  onNavigate?: () => void;
}) {
  return (
    <>
      {items.map((item) => (
        <NavLink
          key={item.to}
          to={item.to}
          end={item.end}
          onClick={onNavigate}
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
  const location = useLocation();
  const [navOpen, setNavOpen] = useState(false);

  useEffect(() => {
    setNavOpen(false);
  }, [location.pathname]);

  useEffect(() => {
    if (!navOpen) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") setNavOpen(false);
    };
    window.addEventListener("keydown", onKey);
    document.body.classList.add("nav-lock");
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.classList.remove("nav-lock");
    };
  }, [navOpen]);

  const closeNav = () => setNavOpen(false);

  return (
    <div className={`shell${navOpen ? " nav-open" : ""}`}>
      <header className="mobile-topbar">
        <button
          type="button"
          className="nav-toggle"
          aria-expanded={navOpen}
          aria-controls="app-sidebar"
          onClick={() => setNavOpen((v) => !v)}
        >
          <span className="nav-toggle-bars" aria-hidden />
          <span className="sr-only">{navOpen ? "Fermer le menu" : "Ouvrir le menu"}</span>
        </button>
        <div className="mobile-topbar-brand">
          <span className="eyebrow">Réseau glacier</span>
          <strong className="brand">GLACETRACK</strong>
        </div>
        <button type="button" className="btn-ghost mobile-logout" onClick={logout}>
          Sortir
        </button>
      </header>

      <div
        className="nav-backdrop"
        hidden={!navOpen}
        onClick={closeNav}
        aria-hidden
      />

      <aside id="app-sidebar" className="sidebar glass">
        <div className="sidebar-brand">
          <p className="eyebrow">Réseau glacier</p>
          <h1 className="brand">GLACETRACK</h1>
        </div>
        <nav className="sidebar-nav" aria-label="Navigation principale">
          {nav.map((entry) =>
            isNavGroup(entry) ? (
              <div key={entry.label} className="nav-group">
                <p className="nav-group-label">{entry.label}</p>
                <NavLinks items={entry.items} nested onNavigate={closeNav} />
              </div>
            ) : (
              <NavLinks key={entry.to} items={[entry]} onNavigate={closeNav} />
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
