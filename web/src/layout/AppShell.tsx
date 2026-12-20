import { useEffect, useState } from "react";
import { NavLink, Outlet, useLocation } from "react-router-dom";
import { fetchReclamations } from "../api";
import {
  flattenNav,
  isNavGroup,
  navForRole,
  profilLabel,
  scopeHint,
  type NavItem,
} from "../auth";
import { BrandLogo } from "../components/BrandLogo";
import { NavIcon } from "../components/NavIcon";
import { ThemeToggle } from "../components/ThemeToggle";
import { VersionStatus } from "../components/VersionStatus";
import { useSession } from "../session";

function NavLinks({
  items,
  nested,
  onNavigate,
  badges,
}: {
  items: NavItem[];
  nested?: boolean;
  onNavigate?: () => void;
  badges?: Record<string, number>;
}) {
  return (
    <>
      {items.map((item) => {
        const count = badges?.[item.to] ?? 0;
        return (
          <NavLink
            key={item.to}
            to={item.to}
            end={item.end}
            onClick={onNavigate}
            className={({ isActive }) =>
              ["nav-link", nested ? "nav-link-nested" : "", isActive ? "active" : ""]
                .filter(Boolean)
                .join(" ")
            }
          >
            {({ isActive }) => (
              <>
                <span className="nav-link-main">
                  <NavIcon name={item.icon} />
                  <span>{item.label}</span>
                </span>
                {count > 0 ? (
                  <span className="nav-badge" aria-label={`${count} à traiter`}>
                    {count}
                  </span>
                ) : isActive ? (
                  <span className="nav-active-dot" aria-hidden />
                ) : null}
              </>
            )}
          </NavLink>
        );
      })}
    </>
  );
}

export function AppShell() {
  const { user, logout, token } = useSession();
  const profil = user?.profil ?? "";
  const nav = navForRole(profil);
  const location = useLocation();
  const [openRecs, setOpenRecs] = useState(0);
  const voitReclamations = flattenNav(nav).some((item) => item.to === "/reclamations");

  useEffect(() => {
    if (!token || !voitReclamations) return;
    let cancelled = false;
    fetchReclamations(token)
      .then((rows) => {
        if (cancelled) return;
        setOpenRecs(rows.filter((r) => r.statut === "OUVERTE" || r.statut === "EN_COURS").length);
      })
      .catch(() => {
        if (!cancelled) setOpenRecs(0);
      });
    return () => {
      cancelled = true;
    };
  }, [token, voitReclamations, location.pathname]);

  const badges = openRecs > 0 ? { "/reclamations": openRecs } : undefined;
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
          <BrandLogo className="topbar-logo" variant="bar" />
        </div>
        <ThemeToggle />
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
          <BrandLogo className="sidebar-logo" />
        </div>
        <nav className="sidebar-nav" aria-label="Navigation principale">
          {nav.map((entry) =>
            isNavGroup(entry) ? (
              <div key={entry.label} className="nav-group">
                <p className="nav-group-label">{entry.label}</p>
                <NavLinks items={entry.items} nested onNavigate={closeNav} badges={badges} />
              </div>
            ) : (
              <NavLinks key={entry.to} items={[entry]} onNavigate={closeNav} badges={badges} />
            )
          )}
        </nav>
        <div className="sidebar-foot">
          <div className="user-chip">
            <strong>{user?.nom_complet}</strong>
            <span>{user ? profilLabel(user.profil) : ""}</span>
            <span className="scope-hint">{scopeHint(profil)}</span>
          </div>
          <div className="sidebar-actions">
            <ThemeToggle />
            <button type="button" className="btn-ghost" onClick={logout}>
              Déconnexion
            </button>
          </div>
          <VersionStatus compact />
        </div>
      </aside>
      <main className="main-pane">
        <Outlet />
      </main>
    </div>
  );
}
