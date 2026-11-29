import type { Utilisateur } from "./api";

export const TOKEN_KEY = "glacetrack_token";
export const USER_KEY = "glacetrack_user";

const PROFILS_SOCIETE = new Set([
  "ADMIN_SOCIETE",
  "RESPONSABLE_SOCIETE",
  "AUDITEUR",
  "TECHNICIEN",
]);
const PROFILS_GROS = new Set(["RESPONSABLE_REVENDEUR_GROS"]);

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

export function isSociete(profil: string): boolean {
  return PROFILS_SOCIETE.has(profil);
}

export function isGros(profil: string): boolean {
  return PROFILS_GROS.has(profil);
}

export function profilLabel(profil: string): string {
  const map: Record<string, string> = {
    ADMIN_SOCIETE: "Admin société",
    RESPONSABLE_SOCIETE: "Responsable société",
    RESPONSABLE_REVENDEUR_GROS: "Responsable revendeur gros",
    AUDITEUR: "Auditeur",
    TECHNICIEN: "Technicien",
  };
  return map[profil] ?? profil;
}
