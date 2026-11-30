import type { Utilisateur } from "./api";

export const TOKEN_KEY = "glacetrack_token";
export const USER_KEY = "glacetrack_user";

export type RoleKey =
  | "pilotage"
  | "gros"
  | "detaille"
  | "technicien"
  | "auditeur"
  | "autre";

const PILOTAGE = new Set(["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"]);
const GROS = new Set(["RESPONSABLE_REVENDEUR_GROS"]);
const DETAILLE = new Set(["RESPONSABLE_REVENDEUR_DETAILLE"]);
const TECH = new Set(["TECHNICIEN"]);
const AUDIT = new Set(["AUDITEUR"]);

export function persistSession(token: string, user: Utilisateur) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(USER_KEY, JSON.stringify(user));
}

export function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(USER_KEY);
}

export function readStoredToken(): string {
  return localStorage.getItem(TOKEN_KEY) ?? "";
}

export function readStoredUser(): Utilisateur | null {
  const raw = localStorage.getItem(USER_KEY);
  return raw ? (JSON.parse(raw) as Utilisateur) : null;
}

/** @deprecated préférer isPilotage — tech/auditeur/détaillant ne sont plus « société écriture » */
export function isSociete(profil: string): boolean {
  return PILOTAGE.has(profil);
}

export function isPilotage(profil: string): boolean {
  return PILOTAGE.has(profil);
}

export function isGros(profil: string): boolean {
  return GROS.has(profil);
}

export function isDetaille(profil: string): boolean {
  return DETAILLE.has(profil);
}

export function isTechnicien(profil: string): boolean {
  return TECH.has(profil);
}

export function isAuditeur(profil: string): boolean {
  return AUDIT.has(profil);
}

export function roleKey(profil: string): RoleKey {
  if (isPilotage(profil)) return "pilotage";
  if (isGros(profil)) return "gros";
  if (isDetaille(profil)) return "detaille";
  if (isTechnicien(profil)) return "technicien";
  if (isAuditeur(profil)) return "auditeur";
  return "autre";
}

export function profilLabel(profil: string): string {
  const map: Record<string, string> = {
    ADMIN_SOCIETE: "Admin société",
    RESPONSABLE_SOCIETE: "Responsable société",
    RESPONSABLE_REVENDEUR_GROS: "Responsable revendeur gros",
    RESPONSABLE_REVENDEUR_DETAILLE: "Revendeur détaillant",
    AUDITEUR: "Auditeur",
    TECHNICIEN: "Technicien",
  };
  return map[profil] ?? profil;
}

export function scopeHint(profil: string): string {
  switch (roleKey(profil)) {
    case "pilotage":
      return "Société · gros, tech, interventions";
    case "gros":
      return "CRUD réseau · validation pannes";
    case "detaille":
      return "Portail client · panne + suivi";
    case "technicien":
      return "Interventions · diagnostic · photos";
    case "auditeur":
      return "Mes audits points de vente";
    default:
      return "Lecture";
  }
}

/** Matrice navigation métier — pages visibles par rôle */
export type NavItem = { to: string; label: string; end?: boolean };

export function navForRole(profil: string): NavItem[] {
  const all: Record<string, NavItem> = {
    dash: { to: "/", label: "Dashboard", end: true },
    carte: { to: "/carte", label: "Carte" },
    clients: { to: "/clients", label: "Clients" },
    pdv: { to: "/points-vente", label: "Points de vente" },
    frigos: { to: "/frigos", label: "Réfrigérateurs" },
    aff: { to: "/affectations", label: "Affectations" },
    rec: { to: "/reclamations", label: "Réclamations" },
    gros: { to: "/revendeurs-gros", label: "Revendeurs gros" },
    tech: { to: "/techniciens", label: "Techniciens" },
    interv: { to: "/interventions", label: "Interventions" },
    audits: { to: "/audits", label: "Audits" },
    contrats: { to: "/contrats", label: "Contrats" },
    profil: { to: "/profil", label: "Mon profil" },
  };

  switch (roleKey(profil)) {
    case "pilotage":
      return [
        all.dash,
        all.carte,
        all.clients,
        all.pdv,
        all.frigos,
        all.aff,
        all.rec,
        all.gros,
        all.tech,
        all.interv,
        all.audits,
        all.contrats,
        all.profil,
      ];
    case "gros":
      return [
        all.dash,
        all.carte,
        all.clients,
        all.pdv,
        all.frigos,
        all.aff,
        all.rec,
        all.audits,
        all.contrats,
        all.profil,
      ];
    case "detaille":
      return [
        all.dash,
        all.carte,
        all.pdv,
        all.frigos,
        all.rec,
        all.contrats,
        all.profil,
      ];
    case "technicien":
      return [all.dash, all.carte, all.frigos, all.interv, all.profil];
    case "auditeur":
      return [all.dash, all.carte, all.audits, all.profil];
    default:
      return [all.dash, all.profil];
  }
}

export function pathAllowed(profil: string, pathname: string): boolean {
  const items = navForRole(profil);
  const path = pathname.replace(/\/$/, "") || "/";
  return items.some((i) => {
    if (i.end) return path === "/" || path === "";
    return path === i.to || path.startsWith(i.to + "/");
  });
}
