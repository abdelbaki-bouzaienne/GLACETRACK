/** Historique local des connexions réussies (identifiant + mot de passe). */

const STORAGE_KEY = "glacetrack_login_memory";
const MAX_ENTRIES = 12;

export type LoginEntry = {
  identifiant: string;
  motDePasse: string;
  derniere: number;
};

type Store = {
  entries: LoginEntry[];
};

function readStore(): Store {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return { entries: [] };
    const parsed = JSON.parse(raw) as Store;
    if (!Array.isArray(parsed.entries)) return { entries: [] };
    return {
      entries: parsed.entries
        .filter(
          (e) =>
            e &&
            typeof e.identifiant === "string" &&
            e.identifiant.trim() &&
            typeof e.motDePasse === "string",
        )
        .map((e) => ({
          identifiant: e.identifiant.trim(),
          motDePasse: e.motDePasse,
          derniere: typeof e.derniere === "number" ? e.derniere : 0,
        })),
    };
  } catch {
    return { entries: [] };
  }
}

function writeStore(store: Store) {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(store));
}

/** Identifiants du plus récent au plus ancien. */
export function listIdentifiants(): string[] {
  return [...readStore().entries]
    .sort((a, b) => b.derniere - a.derniere)
    .map((e) => e.identifiant);
}

export function passwordFor(identifiant: string): string | null {
  const id = identifiant.trim();
  if (!id) return null;
  const hit = readStore().entries.find(
    (e) => e.identifiant.toLowerCase() === id.toLowerCase(),
  );
  return hit?.motDePasse ?? null;
}

/** Dernière connexion réussie, ou null. */
export function lastLogin(): LoginEntry | null {
  const entries = [...readStore().entries].sort((a, b) => b.derniere - a.derniere);
  return entries[0] ?? null;
}

export function rememberLogin(identifiant: string, motDePasse: string) {
  const id = identifiant.trim();
  if (!id) return;
  const now = Date.now();
  const others = readStore().entries.filter(
    (e) => e.identifiant.toLowerCase() !== id.toLowerCase(),
  );
  const entries = [{ identifiant: id, motDePasse, derniere: now }, ...others].slice(
    0,
    MAX_ENTRIES,
  );
  writeStore({ entries });
}

export function forgetIdentifiant(identifiant: string) {
  const id = identifiant.trim().toLowerCase();
  writeStore({
    entries: readStore().entries.filter((e) => e.identifiant.toLowerCase() !== id),
  });
}
