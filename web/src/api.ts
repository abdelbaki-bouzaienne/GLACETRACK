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

export type CarteFrigo = {
  refrigerateur_id: string;
  numero_serie: string;
  etat: string;
  marque?: string;
  modele?: string;
  volume_litres?: number;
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
  zone_id?: string | null;
  zone_code?: string | null;
  zone_nom?: string | null;
  ville_id?: string | null;
  ville_nom?: string | null;
  revendeur_gros_id?: string | null;
  revendeur_gros_code?: string | null;
  revendeur_gros_nom?: string | null;
  revendeur_detaille_id?: string | null;
  revendeur_detaille_nom?: string | null;
};

export type CartePointVente = {
  point_vente_id: string;
  code: string;
  nom: string;
  type_point_vente?: string | null;
  adresse?: string | null;
  lon: number;
  lat: number;
  zone_id?: string | null;
  zone_code?: string | null;
  zone_nom?: string | null;
  ville_id?: string | null;
  ville_nom?: string | null;
  revendeur_gros_id?: string | null;
  revendeur_gros_code?: string | null;
  revendeur_gros_nom?: string | null;
  revendeur_detaille_id?: string | null;
  revendeur_detaille_nom?: string | null;
  nb_fonctionnel: number;
  nb_maintenance: number;
  nb_panne: number;
  nb_total: number;
  refrigerateurs: CarteFrigo[];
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
  const r = await fetch(apiUrl("/api/carte/parc"), {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (r.status === 401) throw new Error("Session expirée");
  if (!r.ok) throw new Error(await readError(r));
  return r.json();
}

export async function fetchCartePointsVente(token: string): Promise<CartePointVente[]> {
  const r = await fetch(apiUrl("/api/carte/points-vente"), {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (r.status === 401) throw new Error("Session expirée");
  if (!r.ok) throw new Error(await readError(r));
  return r.json();
}

/** Itinéraire voiture via OSRM public (open). */
export async function fetchRoute(
  from: { lon: number; lat: number },
  to: { lon: number; lat: number }
): Promise<{ coordinates: [number, number][]; distance_m: number; duration_s: number }> {
  const url =
    `https://router.project-osrm.org/route/v1/driving/` +
    `${from.lon},${from.lat};${to.lon},${to.lat}` +
    `?overview=full&geometries=geojson`;
  const r = await fetch(url);
  if (!r.ok) throw new Error("Itinéraire OSRM indisponible");
  const data = await r.json();
  const route = data.routes?.[0];
  if (!route?.geometry?.coordinates?.length) {
    throw new Error("Aucun itinéraire trouvé");
  }
  return {
    coordinates: route.geometry.coordinates as [number, number][],
    distance_m: route.distance,
    duration_s: route.duration,
  };
}

export function authHeaders(token: string): HeadersInit {
  return { Authorization: `Bearer ${token}` };
}
