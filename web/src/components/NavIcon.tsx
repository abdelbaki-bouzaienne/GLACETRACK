import type { NavIconName } from "../auth";

/** Icônes de menu, même trait pour tous les rôles. */
export function NavIcon({ name }: { name: NavIconName }) {
  return (
    <svg className="nav-ico" viewBox="0 0 24 24" aria-hidden>
      {paths(name)}
    </svg>
  );
}

function paths(name: NavIconName) {
  switch (name) {
    case "dashboard":
      return (
        <>
          <rect x="3.5" y="3.5" width="7" height="7" rx="1.5" />
          <rect x="13.5" y="3.5" width="7" height="7" rx="1.5" />
          <rect x="3.5" y="13.5" width="7" height="7" rx="1.5" />
          <rect x="13.5" y="13.5" width="7" height="7" rx="1.5" />
        </>
      );
    case "carte":
      return (
        <>
          <path d="M12 21s6.5-5.6 6.5-10.2a6.5 6.5 0 1 0-13 0C5.5 15.4 12 21 12 21z" />
          <circle cx="12" cy="10.6" r="2" />
        </>
      );
    case "clients":
      return (
        <>
          <circle cx="12" cy="8" r="3" />
          <path d="M5.8 19.2c1.3-2.8 3.4-4.2 6.2-4.2s4.9 1.4 6.2 4.2" />
        </>
      );
    case "pdv":
      return (
        <>
          <path d="M4 10.5h16V19a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1v-8.5z" />
          <path d="M3.5 10.5 5 5.5h14l1.5 5" />
          <path d="M9 20v-5.5h6V20" />
        </>
      );
    case "frigos":
      return (
        <>
          <rect x="6" y="3" width="12" height="18" rx="2" />
          <path d="M6 11h12" />
          <path d="M9 7.2h.1M9 14.8h.1" />
        </>
      );
    case "affectations":
      return (
        <>
          <path d="M4 8h12" />
          <path d="M13 5l3 3-3 3" />
          <path d="M20 16H8" />
          <path d="M11 13l-3 3 3 3" />
        </>
      );
    case "reclamations":
      return (
        <>
          <circle cx="12" cy="12" r="8" />
          <path d="M12 8v5" />
          <path d="M12 16.2h.1" />
        </>
      );
    case "audits":
      return (
        <>
          <rect x="6" y="3.5" width="12" height="17" rx="1.8" />
          <path d="M9 3.5h6v3H9z" />
          <path d="M9 13l2 2 4-4" />
        </>
      );
    case "contrats":
      return (
        <>
          <path d="M7 3.5h7l4 4V20a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4.5a1 1 0 0 1 1-1z" />
          <path d="M14 3.5V8h4" />
          <path d="M9 12.5h6M9 16h4" />
        </>
      );
    case "profil":
      return (
        <>
          <circle cx="12" cy="12" r="8" />
          <circle cx="12" cy="10" r="2.2" />
          <path d="M8.2 16.4c.7-1.5 2-2.3 3.8-2.3s3.1.8 3.8 2.3" />
        </>
      );
    case "gros":
      return (
        <>
          <path d="M3 20V9.5L12 4l9 5.5V20" />
          <path d="M9 20v-6h6v6" />
        </>
      );
    case "techniciens":
      return (
        <>
          <path d="M14.7 6.3a3.6 3.6 0 0 0-5 5L5 16.2 7.8 19l4.8-4.8a3.6 3.6 0 0 0 5-5L15.2 11l-2.4-2.4z" />
        </>
      );
    case "interventions":
      return (
        <>
          <path d="M14.5 5.5l4 4-9 9H5.5v-4z" />
          <path d="M12.5 7.5l4 4" />
        </>
      );
    case "utilisateurs":
      return (
        <>
          <circle cx="9" cy="8.5" r="2.4" />
          <circle cx="16" cy="9.2" r="1.9" />
          <path d="M4.6 18c.9-2.3 2.5-3.4 4.4-3.4s3.5 1.1 4.4 3.4" />
          <path d="M14 15.2c1.2-.4 2.4 0 3.3 1.1.5.7.9 1.5 1.1 2.2" />
        </>
      );
    case "referentiels":
      return (
        <>
          <path d="M4 7h16M4 12h16M4 17h10" />
        </>
      );
    case "config":
      return (
        <>
          <circle cx="12" cy="12" r="3" />
          <path d="M12 3.5v2.3M12 18.2v2.3M3.5 12h2.3M18.2 12h2.3M6.1 6.1l1.6 1.6M16.3 16.3l1.6 1.6M17.9 6.1l-1.6 1.6M7.7 16.3l-1.6 1.6" />
        </>
      );
  }
}
