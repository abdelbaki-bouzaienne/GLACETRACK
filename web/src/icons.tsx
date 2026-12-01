import type { ReactNode } from "react";

/** Tuiles d’entités : bleu glacier, coins arrondis, trait unique. */
export function EntityIcon({ name }: { name: string }) {
  return (
    <span className="entity-tile" aria-hidden>
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
        {glyphs[name] ?? glyphs.profil}
      </svg>
    </span>
  );
}

export function BrandMark() {
  return (
    <span className="brand-lockup">
      <span className="brand-mark" aria-hidden>
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round">
          <path d="M12 21s6-5.2 6-10a6 6 0 1 0-12 0c0 4.8 6 10 6 10z" />
          <path d="M12 8.2v2.2M10.2 9.3l1.8 1.1M13.8 9.3 12 10.4M10.2 12.7l1.8-1.1M13.8 12.7 12 11.6" />
        </svg>
      </span>
      <span>
        <strong className="brand">GLACETRACK</strong>
        <p className="brand-tag">Suivre · Gérer · Optimiser</p>
      </span>
    </span>
  );
}

const glyphs: Record<string, ReactNode> = {
  dash: (
    <>
      <rect x="4" y="4" width="6.5" height="6.5" rx="1.5" />
      <rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5" />
      <rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5" />
      <rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5" />
    </>
  ),
  carte: (
    <>
      <path d="M12 21s6-5.1 6-10a6 6 0 1 0-12 0c0 4.9 6 10 6 10z" />
      <circle cx="12" cy="11" r="2" />
    </>
  ),
  clients: (
    <>
      <circle cx="9" cy="8" r="2.2" />
      <circle cx="16" cy="9" r="1.7" />
      <path d="M4.5 18.5c.6-2.6 2.6-4 4.5-4s3.9 1.4 4.5 4" />
      <path d="M14 14.6c1.3-.4 2.6-.2 3.6.8.6.6 1 1.5 1.2 2.6" />
    </>
  ),
  pdv: (
    <>
      <path d="M5 10.5 7 5h10l2 5.5" />
      <path d="M5 10.5h14v8.5H5z" />
      <path d="M10 19v-4h4v4" />
    </>
  ),
  frigos: (
    <>
      <rect x="6" y="3.5" width="12" height="17" rx="2" />
      <path d="M6 9h12" />
      <path d="M9 6.2h.01M9 12.5h.01" />
      <path d="M14.2 13.2a2.2 2.2 0 1 0 2.4 2.4" />
    </>
  ),
  aff: (
    <>
      <path d="M9 12H5.5A2.5 2.5 0 0 1 5.5 7H9" />
      <path d="M15 12h3.5a2.5 2.5 0 0 0 0-5H15" />
      <path d="M8 12h8" />
    </>
  ),
  rec: (
    <>
      <path d="M6 16.5 4.5 20l4-1.5" />
      <path d="M6 16.5A7 7 0 1 1 17.5 8" />
      <path d="M12 8.5v3.2" />
      <path d="M12 14.2h.01" />
    </>
  ),
  gros: (
    <>
      <path d="M4 19V10l8-5 8 5v9" />
      <path d="M4 19h16" />
      <path d="M9 19v-5h6v5" />
    </>
  ),
  tech: (
    <>
      <circle cx="12" cy="7.5" r="2.2" />
      <path d="M8 19.5v-1.2a4 4 0 0 1 4-4 4 4 0 0 1 4 4v1.2" />
      <path d="M16.5 11.5l1.2 1.2M18.2 10.2l.8.8" />
    </>
  ),
  interv: (
    <>
      <path d="M14.5 6.5l3 3" />
      <path d="M8 16.5 14.8 9.7a1.6 1.6 0 0 1 2.3 2.3L10.2 18.8 7 19.5l.7-3.2z" />
      <path d="M6.5 8.5 9 11" />
    </>
  ),
  audits: (
    <>
      <rect x="6" y="3.5" width="12" height="17" rx="2" />
      <path d="M9 8h6M9 12h6M9 16h3" />
    </>
  ),
  contrats: (
    <>
      <path d="M7 3.5h7l4 4V20.5H7z" />
      <path d="M14 3.5v4h4" />
      <path d="M9 14.5h4" />
      <path d="M15.5 16.5l1.2 1.2 2-2.4" />
    </>
  ),
  users: (
    <>
      <path d="M12 3.5l7 2.5v5.2c0 4-2.8 6.6-7 8.3-4.2-1.7-7-4.3-7-8.3V6z" />
      <circle cx="12" cy="11" r="2" />
    </>
  ),
  refs: (
    <>
      <path d="M4 7l8-3 8 3-8 3z" />
      <path d="M4 12l8 3 8-3" />
      <path d="M4 17l8 3 8-3" />
    </>
  ),
  config: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="M12 3.5v2.2M12 18.3v2.2M4.8 6.8l1.6 1.6M17.6 15.6l1.6 1.6M3.5 12h2.2M18.3 12h2.2M4.8 17.2l1.6-1.6M17.6 8.4l1.6-1.6" />
    </>
  ),
  profil: (
    <>
      <circle cx="12" cy="8" r="3" />
      <path d="M6 19.5c.8-3 3-4.5 6-4.5s5.2 1.5 6 4.5" />
    </>
  ),
};
