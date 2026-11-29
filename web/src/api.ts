/** Base API : vide = même origine (nginx proxy). Sinon URL absolue (ex. http://localhost:8001). */
function resolveApiBase(): string {
  const raw = import.meta.env.VITE_API_URL;
  if (raw === undefined || raw === null) return "";
  return String(raw).replace(/\/$/, "");
}

export const API_BASE = resolveApiBase();

export type Utilisateur = {
  id: string;
  identifiant: string;
  nom_complet: string;
  profil: string;
};

export type CartePoint = {
  refrigerateur_id: string;
  numero_serie: string;
  etat: string;
  point_vente_id: string;
  point_vente_code: string;
  point_vente_nom: string;
  lon: number;
  lat: number;
  marque?: string;
  modele?: string;
  volume_litres?: number;
};

export type LoginResult = {
  access_token: string;
  utilisateur: Utilisateur;
};

function apiUrl(path: string): string {
  const p = path.startsWith("/") ? path : `/${path}`;
  return `${API_BASE}${p}`;
}

async function readError(r: Response): Promise<string> {
  try {
    const data = await r.json();
    if (typeof data?.detail === "string") return data.detail;
  } catch {
    /* ignore */
  }
  if (r.status === 0 || r.type === "opaque") {
    return "Réseau / CORS : impossible de joindre l'API";
  }
  return `Erreur HTTP ${r.status}`;
}

export async function login(identifiant: string, motDePasse: string): Promise<LoginResult> {
  let r: Response;
  try {
    r = await fetch(apiUrl("/api/auth/login"), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ identifiant, mot_de_passe: motDePasse }),
    });
  } catch {
    throw new Error(
      `Impossible de joindre l'API (${API_BASE || window.location.origin}). Vérifiez le proxy / VITE_API_URL.`
    );
  }
  if (!r.ok) {
    throw new Error(r.status === 401 ? "Identifiants invalides" : await readError(r));
  }
  const data = (await r.json()) as LoginResult;
  if (!data.access_token || !data.utilisateur) {
    throw new Error("Réponse login invalide (token manquant)");
  }
  return data;
}

export async function fetchCarteParc(token: string): Promise<CartePoint[]> {
  let r: Response;
  try {
    r = await fetch(apiUrl("/api/carte/parc"), {
      headers: { Authorization: `Bearer ${token}` },
    });
  } catch {
    throw new Error("Impossible de charger la carte (réseau)");
  }
  if (r.status === 401) throw new Error("Session expirée");
  if (!r.ok) throw new Error(await readError(r));
  return r.json();
}

export function authHeaders(token: string): HeadersInit {
  return { Authorization: `Bearer ${token}` };
}
