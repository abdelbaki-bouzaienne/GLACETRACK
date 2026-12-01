import type { Utilisateur } from "./api";

export const TOKEN_KEY = "glacetrack_token";
export const USER_KEY = "glacetrack_user";

export type RoleKey =
  | "admin"
  | "responsable"
  | "gros"
  | "detaille"
  | "technicien"
  | "auditeur"
  | "autre";

const ADMIN = new Set(["ADMIN_SOCIETE"]);
const RESPONSABLE = new Set(["RESPONSABLE_SOCIETE"]);
/** Pool société / droits plateforme (admin + responsable). */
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

/** @deprecated préférer isPilotage */
export function isSociete(profil: string): boolean {
  return PILOTAGE.has(profil);
}

/** Admin ou responsable société (pool société). */
export function isPilotage(profil: string): boolean {
  return PILOTAGE.has(profil);
}

export function isAdmin(profil: string): boolean {
  return ADMIN.has(profil);
}

export function isResponsable(profil: string): boolean {
  return RESPONSABLE.has(profil);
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
  if (isAdmin(profil)) return "admin";
  if (isResponsable(profil)) return "responsable";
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
    case "admin":
      return "Utilisateurs · rôles · config · référentiels";
    case "responsable":
      return "Gros · techniciens · contrats · interventions · audits · CRUD conservateurs/affectations";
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
export type NavIconName =
  | "dashboard"
  | "carte"
  | "clients"
  | "pdv"
  | "frigos"
  | "affectations"
  | "reclamations"
  | "audits"
  | "contrats"
  | "profil"
  | "gros"
  | "techniciens"
  | "interventions"
  | "utilisateurs"
  | "referentiels"
  | "config";

export type NavItem = { to: string; label: string; end?: boolean; icon: NavIconName };
export type NavGroup = { label: string; items: NavItem[] };
export type NavEntry = NavItem | NavGroup;

export function isNavGroup(entry: NavEntry): entry is NavGroup {
  return "items" in entry;
}

export function flattenNav(entries: NavEntry[]): NavItem[] {
  return entries.flatMap((e) => (isNavGroup(e) ? e.items : [e]));
}

export function navForRole(profil: string): NavEntry[] {
  const all: Record<string, NavItem> = {
    dash: { to: "/", label: "Dashboard", end: true, icon: "dashboard" },
    carte: { to: "/carte", label: "Carte", icon: "carte" },
    clients: { to: "/clients", label: "Clients", icon: "clients" },
    pdv: { to: "/points-vente", label: "Points de vente", icon: "pdv" },
    frigos: { to: "/frigos", label: "Conservateurs", icon: "frigos" },
    aff: { to: "/affectations", label: "Affectations", icon: "affectations" },
    rec: { to: "/reclamations", label: "Réclamations", icon: "reclamations" },
    gros: { to: "/revendeurs-gros", label: "Revendeurs gros", icon: "gros" },
    tech: { to: "/techniciens", label: "Techniciens", icon: "techniciens" },
    interv: { to: "/interventions", label: "Interventions", icon: "interventions" },
    audits: { to: "/audits", label: "Audits", icon: "audits" },
    contrats: { to: "/contrats", label: "Contrats", icon: "contrats" },
    users: { to: "/utilisateurs", label: "Utilisateurs", icon: "utilisateurs" },
    refs: { to: "/referentiels", label: "Référentiels", icon: "referentiels" },
    config: { to: "/config", label: "Configuration", icon: "config" },
    profil: { to: "/profil", label: "Mon profil", icon: "profil" },
  };

  const reseau: NavGroup = {
    label: "Réseau",
    items: [all.clients, all.pdv, all.frigos, all.aff, all.rec],
  };

  switch (roleKey(profil)) {
    case "admin":
      return [all.dash, all.users, all.refs, all.config, all.profil];
    case "responsable":
      return [
        all.dash,
        all.carte,
        all.gros,
        reseau,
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
  const items = flattenNav(navForRole(profil));
  const path = pathname.replace(/\/$/, "") || "/";
  return items.some((i) => {
    const to = i.to.replace(/\/$/, "") || "/";
    if (i.end || to === "/") return path === "/";
    return path === to || path.startsWith(`${to}/`);
  });
}

export const PROFILS_OPTIONS = [
  { value: "ADMIN_SOCIETE", label: "Admin société" },
  { value: "RESPONSABLE_SOCIETE", label: "Responsable société" },
  { value: "RESPONSABLE_REVENDEUR_GROS", label: "Revendeur gros" },
  { value: "RESPONSABLE_REVENDEUR_DETAILLE", label: "Détaillant" },
  { value: "TECHNICIEN", label: "Technicien" },
  { value: "AUDITEUR", label: "Auditeur" },
] as const;
