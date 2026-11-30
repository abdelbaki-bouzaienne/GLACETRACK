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
  revendeur_gros_id?: string | null;
  revendeur_detaille_id?: string | null;
  actif?: boolean;
};

export type Audit = {
  id: string;
  reference: string;
  modele_id: string;
  point_vente_id: string;
  auditeur_id: string;
  date_planifiee: string;
  date_realisation?: string | null;
  statut: string;
  commentaire?: string | null;
  updated_at?: string | null;
  version: number;
};

export type ModeleAudit = {
  id: string;
  code: string;
  nom: string;
  description?: string | null;
  actif: boolean;
};

export type Contrat = {
  id: string;
  reference: string;
  type_contrat: string;
  revendeur_gros_id?: string | null;
  revendeur_detaille_id?: string | null;
  date_signature?: string | null;
  date_fin?: string | null;
  statut: string;
  document_id?: string | null;
  updated_at?: string | null;
  version: number;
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

export type PointVente = {
  id: string;
  code: string;
  nom: string;
  type_point_vente: string;
  adresse?: string | null;
  ville_id: string;
  revendeur_detaille_id: string;
  telephone?: string | null;
  email?: string | null;
  superficie?: number | null;
  actif: boolean;
  position?: { lon: number; lat: number } | null;
  updated_at?: string | null;
  version: number;
};

export type RevendeurDetaille = {
  id: string;
  code: string;
  raison_sociale: string;
  responsable?: string | null;
  adresse?: string | null;
  telephone?: string | null;
  email?: string | null;
  actif: boolean;
  revendeur_gros_id?: string | null;
};

export type RevendeurGros = {
  id: string;
  code: string;
  raison_sociale: string;
  matricule_fiscal?: string | null;
  adresse?: string | null;
  telephone?: string | null;
  email?: string | null;
  actif: boolean;
};

export type Intervention = {
  id: string;
  reclamation_id?: string | null;
  affectation_id: string;
  technicien_id: string;
  type_intervention: string;
  date_planifiee: string;
  date_realisation?: string | null;
  statut: string;
  rapport?: string | null;
  updated_at?: string | null;
  version: number;
};

export type Refrigerateur = {
  id: string;
  numero_serie: string;
  modele_id: string;
  date_acquisition?: string | null;
  etat: string;
  updated_at?: string | null;
  version: number;
  qr_payload?: string | null;
};

export type ModeleRefrigerateur = {
  id: string;
  marque: string;
  modele: string;
  volume_litres: number;
};

export type Affectation = {
  id: string;
  refrigerateur_id: string;
  point_vente_id: string;
  periode_debut: string;
  periode_fin?: string | null;
  updated_at?: string | null;
  version: number;
};

export type Ville = {
  id: string;
  code: string;
  nom: string;
  delegation_id: string;
  zone_id?: string | null;
};

export type Reclamation = {
  id: string;
  reference: string;
  affectation_id: string;
  declaree_par: string;
  date_creation: string;
  description: string;
  priorite: string;
  statut: string;
  date_resolution?: string | null;
  updated_at?: string | null;
  version: number;
  nb_interventions?: number;
  nb_interventions_ouvertes?: number;
  peut_cloturer?: boolean;
};

function apiUrl(path: string): string {
  const p = path.startsWith("/") ? path : `/${path}`;
  return `${API_BASE}${p}`;
}

async function readError(r: Response): Promise<string> {
  try {
    const data = await r.json();
    if (typeof data?.detail === "string") return data.detail;
    if (Array.isArray(data?.detail)) {
      return data.detail.map((d: { msg?: string }) => d.msg ?? JSON.stringify(d)).join("; ");
    }
  } catch {
    /* ignore */
  }
  return `Erreur HTTP ${r.status}`;
}

async function apiFetch<T>(
  path: string,
  token: string,
  init?: RequestInit
): Promise<T> {
  let r: Response;
  try {
    r = await fetch(apiUrl(path), {
      ...init,
      headers: {
        Authorization: `Bearer ${token}`,
        ...(init?.body ? { "Content-Type": "application/json" } : {}),
        ...(init?.headers ?? {}),
      },
    });
  } catch {
    throw new Error(
      `Impossible de joindre l'API (${API_BASE || window.location.origin}).`
    );
  }
  if (r.status === 401) throw new Error("Session expirée");
  if (!r.ok) throw new Error(await readError(r));
  if (r.status === 204) return undefined as T;
  return r.json() as Promise<T>;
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
  return apiFetch("/api/carte/parc", token);
}

export async function fetchCartePointsVente(token: string): Promise<CartePointVente[]> {
  return apiFetch("/api/carte/points-vente", token);
}

export async function fetchPointsVente(token: string): Promise<PointVente[]> {
  return apiFetch("/api/points-vente", token);
}

export async function createPointVente(
  token: string,
  body: Record<string, unknown>
): Promise<PointVente> {
  return apiFetch("/api/points-vente", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchPointVente(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<PointVente> {
  return apiFetch(`/api/points-vente/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deletePointVente(token: string, id: string): Promise<void> {
  return apiFetch(`/api/points-vente/${id}`, token, { method: "DELETE" });
}

export async function fetchClients(token: string): Promise<RevendeurDetaille[]> {
  return apiFetch("/api/revendeurs-detailles", token);
}

export async function createClient(
  token: string,
  body: Record<string, unknown>
): Promise<RevendeurDetaille> {
  return apiFetch("/api/revendeurs-detailles", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchClient(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<RevendeurDetaille> {
  return apiFetch(`/api/revendeurs-detailles/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteClient(token: string, id: string): Promise<void> {
  return apiFetch(`/api/revendeurs-detailles/${id}`, token, { method: "DELETE" });
}

export async function fetchRevendeursGros(token: string): Promise<RevendeurGros[]> {
  return apiFetch("/api/revendeurs-gros", token);
}

export async function createRevendeurGros(
  token: string,
  body: Record<string, unknown>
): Promise<RevendeurGros> {
  return apiFetch("/api/revendeurs-gros", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchRevendeurGros(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<RevendeurGros> {
  return apiFetch(`/api/revendeurs-gros/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteRevendeurGros(token: string, id: string): Promise<void> {
  return apiFetch(`/api/revendeurs-gros/${id}`, token, { method: "DELETE" });
}

export async function fetchUtilisateurs(token: string): Promise<Utilisateur[]> {
  return apiFetch("/api/utilisateurs", token);
}

export async function createUtilisateur(
  token: string,
  body: Record<string, unknown>
): Promise<Utilisateur> {
  return apiFetch("/api/utilisateurs", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchUtilisateur(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Utilisateur> {
  return apiFetch(`/api/utilisateurs/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteUtilisateur(token: string, id: string): Promise<void> {
  return apiFetch(`/api/utilisateurs/${id}`, token, { method: "DELETE" });
}

export async function fetchMe(token: string): Promise<Utilisateur> {
  return apiFetch("/api/auth/me", token);
}

export async function patchMe(
  token: string,
  body: { nom_complet?: string; mot_de_passe?: string }
): Promise<Utilisateur> {
  return apiFetch("/api/auth/me", token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function fetchInterventions(token: string): Promise<Intervention[]> {
  return apiFetch("/api/interventions", token);
}

export async function createIntervention(
  token: string,
  body: Record<string, unknown>
): Promise<Intervention> {
  return apiFetch("/api/interventions", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchIntervention(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Intervention> {
  return apiFetch(`/api/interventions/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteIntervention(token: string, id: string): Promise<void> {
  return apiFetch(`/api/interventions/${id}`, token, { method: "DELETE" });
}

export async function fetchRefrigerateurs(token: string): Promise<Refrigerateur[]> {
  return apiFetch("/api/refrigerateurs", token);
}

export async function createRefrigerateur(
  token: string,
  body: Record<string, unknown>
): Promise<Refrigerateur> {
  return apiFetch("/api/refrigerateurs", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchRefrigerateur(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Refrigerateur> {
  return apiFetch(`/api/refrigerateurs/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteRefrigerateur(token: string, id: string): Promise<void> {
  return apiFetch(`/api/refrigerateurs/${id}`, token, { method: "DELETE" });
}

export async function fetchModeles(token: string): Promise<ModeleRefrigerateur[]> {
  return apiFetch("/api/modeles-refrigerateur", token);
}

export async function fetchAffectations(
  token: string,
  actives = true
): Promise<Affectation[]> {
  return apiFetch(`/api/affectations?actives=${actives}`, token);
}

export async function createAffectation(
  token: string,
  body: Record<string, unknown>
): Promise<Affectation> {
  return apiFetch("/api/affectations", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function cloturerAffectation(
  token: string,
  id: string,
  body: { date_fin: string; version: number }
): Promise<Affectation> {
  return apiFetch(`/api/affectations/${id}/cloturer`, token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function deleteAffectation(token: string, id: string): Promise<void> {
  return apiFetch(`/api/affectations/${id}`, token, { method: "DELETE" });
}

export async function fetchVilles(token: string): Promise<Ville[]> {
  return apiFetch("/api/villes", token);
}

export async function fetchReclamations(token: string): Promise<Reclamation[]> {
  return apiFetch("/api/reclamations", token);
}

export async function fetchAudits(token: string): Promise<Audit[]> {
  return apiFetch("/api/audits", token);
}

export async function fetchModelesAudit(token: string): Promise<ModeleAudit[]> {
  return apiFetch("/api/modeles-audit", token);
}

export async function createAudit(
  token: string,
  body: Record<string, unknown>
): Promise<Audit> {
  return apiFetch("/api/audits", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchAudit(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Audit> {
  return apiFetch(`/api/audits/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteAudit(token: string, id: string): Promise<void> {
  return apiFetch(`/api/audits/${id}`, token, { method: "DELETE" });
}

export async function cloturerReclamation(token: string, id: string): Promise<Reclamation> {
  return apiFetch(`/api/reclamations/${id}/cloturer`, token, { method: "POST" });
}

export async function fetchContrats(token: string): Promise<Contrat[]> {
  return apiFetch("/api/contrats", token);
}

export async function createContrat(
  token: string,
  body: Record<string, unknown>
): Promise<Contrat> {
  return apiFetch("/api/contrats", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchContrat(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Contrat> {
  return apiFetch(`/api/contrats/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteContrat(token: string, id: string): Promise<void> {
  return apiFetch(`/api/contrats/${id}`, token, { method: "DELETE" });
}

export async function createReclamation(
  token: string,
  body: Record<string, unknown>
): Promise<Reclamation> {
  return apiFetch("/api/reclamations", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchReclamation(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Reclamation> {
  return apiFetch(`/api/reclamations/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function validerReclamation(
  token: string,
  id: string,
  motif?: string
): Promise<Reclamation> {
  return apiFetch(`/api/reclamations/${id}/valider`, token, {
    method: "POST",
    body: JSON.stringify({ motif: motif ?? null }),
  });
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
