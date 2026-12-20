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
  email?: string | null;
  telephone?: string | null;
  profil: string;
  revendeur_gros_id?: string | null;
  revendeur_detaille_id?: string | null;
  actif?: boolean;
  email_digests_actifs?: boolean;
  email_format?: "html" | "text" | string;
  email_prefs?: Record<string, boolean>;
};

/** Digests connus (alignés sur backend/app/digests.py) — filtrés par profil UI. */
export const DIGEST_PREF_OPTIONS: {
  id: string;
  label: string;
  cadence: "daily" | "weekly";
  cadenceLabel: string;
  /** Profils destinataires (même logique que digests.py) */
  profils: string[];
}[] = [
  {
    id: "contrats_expirer",
    label: "Contrats à expirer",
    cadence: "daily",
    cadenceLabel: "Quotidien",
    profils: ["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"],
  },
  {
    id: "interventions_tech",
    label: "Interventions technicien",
    cadence: "daily",
    cadenceLabel: "Quotidien",
    profils: ["TECHNICIEN"],
  },
  {
    id: "audits_auditeur",
    label: "Audits auditeur",
    cadence: "daily",
    cadenceLabel: "Quotidien",
    profils: ["AUDITEUR"],
  },
  {
    id: "reclamations",
    label: "Réclamations",
    cadence: "daily",
    cadenceLabel: "Quotidien",
    profils: ["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE", "RESPONSABLE_REVENDEUR_GROS"],
  },
  {
    id: "affectations_livraison",
    label: "Affectations à confirmer / exécuter",
    cadence: "daily",
    cadenceLabel: "Quotidien",
    profils: ["RESPONSABLE_REVENDEUR_GROS"],
  },
  {
    id: "synthese_reseau",
    label: "Synthèse réseau",
    cadence: "weekly",
    cadenceLabel: "Hebdomadaire",
    profils: ["ADMIN_SOCIETE", "RESPONSABLE_SOCIETE"],
  },
  {
    id: "detaille_reclamations",
    label: "Suivi réclamations / interventions",
    cadence: "weekly",
    cadenceLabel: "Hebdomadaire",
    profils: ["RESPONSABLE_REVENDEUR_DETAILLE"],
  },
];

export function digestsForProfil(profil: string | undefined | null) {
  if (!profil) return [];
  return DIGEST_PREF_OPTIONS.filter((d) => d.profils.includes(profil));
}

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

export type CritereAudit = {
  id: string;
  modele_id: string;
  code: string;
  libelle: string;
  ordre: number;
  obligatoire: boolean;
  photo_requise: boolean;
};

export type ResultatAudit = {
  id: string;
  audit_id: string;
  modele_id: string;
  critere_id: string;
  resultat: string;
  gravite?: string | null;
  commentaire?: string | null;
  updated_at?: string | null;
  version: number;
};

export type ActionCorrective = {
  id: string;
  resultat_id: string;
  description: string;
  responsable_id?: string | null;
  echeance: string;
  statut: string;
  date_realisation?: string | null;
  verifiee_par?: string | null;
  commentaire?: string | null;
  version: number;
};

export type PieceJointe = {
  id: string;
  document_id: string;
  categorie: string;
  nom_fichier?: string | null;
  type_mime?: string | null;
  taille_octets?: number | null;
  prise_le?: string | null;
  prise_par?: string | null;
  prise_par_nom?: string | null;
};

export type HistoriqueReparation = {
  kind: string;
  id: string;
  date_ref?: string | null;
  statut?: string | null;
  libelle: string;
  detail?: string | null;
  reclamation_id?: string | null;
  intervention_id?: string | null;
};

export type ContratSignature = {
  id: string;
  contrat_id: string;
  partie: string;
  signataire_nom: string;
  fonction?: string | null;
  signe_le: string;
  mode_signature: string;
  document_id?: string | null;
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
  affectation_id?: string | null;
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
  telephone?: string | null;
  responsable?: string | null;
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
  contrat_numero?: string | null;
  contrat_date?: string | null;
  actif: boolean;
  position?: { lon: number; lat: number } | null;
  updated_at?: string | null;
  version: number;
  nb_frigos?: number;
  volume_total_litres?: number;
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
  nb_pdv?: number;
  nb_frigos?: number;
  volume_total_litres?: number;
};

export type ReseauFilters = {
  actif?: string; // "1" | "0"
  zone_id?: string;
  gouvernorat_id?: string;
  delegation_id?: string;
  ville_id?: string;
  revendeur_gros_id?: string;
  revendeur_detaille_id?: string;
  type_point_vente?: string;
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
  nb_clients?: number;
  nb_pdv?: number;
  nb_frigos?: number;
  volume_total_litres?: number;
};

export type RevendeurGrosFilters = {
  actif?: string; // "1" | "0"
  zone_id?: string;
  gouvernorat_id?: string;
  delegation_id?: string;
  ville_id?: string;
};

export type GrosArbreFrigo = {
  id: string;
  numero_serie: string;
  etat: string;
  volume_litres?: number | null;
};

export type GrosArbrePdv = {
  id: string;
  code: string;
  nom: string;
  ville_id?: string | null;
  adresse?: string | null;
  ville_nom?: string | null;
  nb_frigos: number;
  volume_total_litres: number;
  frigos: GrosArbreFrigo[];
};

export type GrosArbreClient = {
  id: string;
  code: string;
  raison_sociale: string;
  actif: boolean;
  responsable?: string | null;
  telephone?: string | null;
  nb_pdv: number;
  nb_frigos: number;
  volume_total_litres: number;
  points_vente: GrosArbrePdv[];
};

export type GrosArbreNode = {
  id: string;
  code: string;
  raison_sociale: string;
  actif: boolean;
  nb_clients: number;
  nb_pdv: number;
  nb_frigos: number;
  volume_total_litres: number;
  clients: GrosArbreClient[];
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
  diagnostic?: string | null;
  pieces_utilisees?: string | null;
  signe_par_nom?: string | null;
  signe_le?: string | null;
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
  revendeur_gros_id?: string | null;
  volume_litres?: number | null;
  marque?: string | null;
  modele?: string | null;
  zone_id?: string | null;
  ville_id?: string | null;
  delegation_id?: string | null;
  gouvernorat_id?: string | null;
  point_vente_id?: string | null;
};

export type RefrigerateurFilters = {
  zone_id?: string;
  revendeur_gros_id?: string;
  gouvernorat_id?: string;
  delegation_id?: string;
  ville_id?: string;
  modele_id?: string;
  etat?: string;
};

export type ModeleRefrigerateur = {
  id: string;
  marque: string;
  modele: string;
  volume_litres: number;
  volume_min_litres?: number | null;
  volume_max_litres?: number | null;
  catalogue?: boolean;
};

export function modeleFamilleLabel(m: ModeleRefrigerateur): string {
  const name = `${m.marque ?? ""} ${m.modele ?? ""}`.trim();
  const min = m.volume_min_litres ?? m.volume_litres;
  const max = m.volume_max_litres ?? m.volume_litres;
  if (min !== max) return `${name} (${min}–${max} L)`;
  return `${name} (${m.volume_litres} L)`;
}

export type Affectation = {
  id: string;
  refrigerateur_id: string;
  point_vente_id: string;
  periode_debut: string;
  periode_fin?: string | null;
  updated_at?: string | null;
  version: number;
  confirme_le?: string | null;
  confirme_par?: string | null;
  execute_le?: string | null;
  execute_par?: string | null;
};

export type Ville = {
  id: string;
  code: string;
  nom: string;
  delegation_id: string;
  zone_id?: string | null;
};

export type Zone = {
  id: string;
  code: string;
  nom: string;
  description?: string | null;
  actif?: boolean;
  revendeur_gros_id?: string | null;
  revendeur_gros_code?: string | null;
  revendeur_gros_nom?: string | null;
};

export type Gouvernorat = {
  id: string;
  code: string;
  nom: string;
};

export type Delegation = {
  id: string;
  code: string;
  nom: string;
  gouvernorat_id: string;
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
  confirmation_ok?: boolean | null;
  confirmation_le?: string | null;
  confirmation_par?: string | null;
};

export type AuditComparaison = {
  audit_a_id: string;
  audit_b_id: string;
  reference_a: string;
  reference_b: string;
  date_a?: string | null;
  date_b?: string | null;
  criteres: Array<{
    critere_id: string;
    code: string;
    libelle: string;
    resultat_a?: string | null;
    gravite_a?: string | null;
    resultat_b?: string | null;
    gravite_b?: string | null;
    change: boolean;
  }>;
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

function reseauFilterQuery(filters: ReseauFilters = {}): string {
  const qs = new URLSearchParams();
  if (filters.actif === "1") qs.set("actif", "true");
  if (filters.actif === "0") qs.set("actif", "false");
  if (filters.zone_id) qs.set("zone_id", filters.zone_id);
  if (filters.gouvernorat_id) qs.set("gouvernorat_id", filters.gouvernorat_id);
  if (filters.delegation_id) qs.set("delegation_id", filters.delegation_id);
  if (filters.ville_id) qs.set("ville_id", filters.ville_id);
  if (filters.revendeur_gros_id) qs.set("revendeur_gros_id", filters.revendeur_gros_id);
  if (filters.revendeur_detaille_id) qs.set("revendeur_detaille_id", filters.revendeur_detaille_id);
  if (filters.type_point_vente) qs.set("type_point_vente", filters.type_point_vente);
  const q = qs.toString();
  return q ? `?${q}` : "";
}

export async function fetchPointsVente(
  token: string,
  filters: ReseauFilters = {}
): Promise<PointVente[]> {
  return apiFetch(`/api/points-vente${reseauFilterQuery(filters)}`, token);
}

export async function fetchPointsVenteArbre(
  token: string,
  filters: ReseauFilters = {}
): Promise<GrosArbrePdv[]> {
  return apiFetch(`/api/points-vente/arbre${reseauFilterQuery(filters)}`, token);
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

export async function fetchClients(
  token: string,
  filters: ReseauFilters = {}
): Promise<RevendeurDetaille[]> {
  return apiFetch(`/api/revendeurs-detailles${reseauFilterQuery(filters)}`, token);
}

export async function fetchClientsArbre(
  token: string,
  filters: ReseauFilters = {}
): Promise<GrosArbreClient[]> {
  return apiFetch(`/api/revendeurs-detailles/arbre${reseauFilterQuery(filters)}`, token);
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

function grosFilterQuery(filters: RevendeurGrosFilters = {}): string {
  const qs = new URLSearchParams();
  if (filters.actif === "1") qs.set("actif", "true");
  if (filters.actif === "0") qs.set("actif", "false");
  if (filters.zone_id) qs.set("zone_id", filters.zone_id);
  if (filters.gouvernorat_id) qs.set("gouvernorat_id", filters.gouvernorat_id);
  if (filters.delegation_id) qs.set("delegation_id", filters.delegation_id);
  if (filters.ville_id) qs.set("ville_id", filters.ville_id);
  const q = qs.toString();
  return q ? `?${q}` : "";
}

export async function fetchRevendeursGros(
  token: string,
  filters: RevendeurGrosFilters = {}
): Promise<RevendeurGros[]> {
  return apiFetch(`/api/revendeurs-gros${grosFilterQuery(filters)}`, token);
}

export async function fetchRevendeursGrosArbre(
  token: string,
  filters: RevendeurGrosFilters = {}
): Promise<GrosArbreNode[]> {
  return apiFetch(`/api/revendeurs-gros/arbre${grosFilterQuery(filters)}`, token);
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
  body: {
    nom_complet?: string;
    email?: string | null;
    telephone?: string | null;
    mot_de_passe?: string;
    mot_de_passe_actuel?: string;
    email_digests_actifs?: boolean;
    email_format?: string;
    email_prefs?: Record<string, boolean>;
  }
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

export async function fetchRefrigerateurs(
  token: string,
  filters: RefrigerateurFilters = {}
): Promise<Refrigerateur[]> {
  const qs = new URLSearchParams();
  for (const [k, v] of Object.entries(filters)) {
    if (v) qs.set(k, v);
  }
  const q = qs.toString();
  return apiFetch(`/api/refrigerateurs${q ? `?${q}` : ""}`, token);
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

export async function confirmerAffectation(
  token: string,
  id: string
): Promise<Affectation> {
  return apiFetch(`/api/affectations/${id}/confirmer`, token, { method: "POST" });
}

export async function executerAffectation(
  token: string,
  id: string
): Promise<Affectation> {
  return apiFetch(`/api/affectations/${id}/executer`, token, { method: "POST" });
}

export async function deleteAffectation(token: string, id: string): Promise<void> {
  return apiFetch(`/api/affectations/${id}`, token, { method: "DELETE" });
}

export async function fetchVilles(
  token: string,
  params?: { delegation_id?: string; gouvernorat_id?: string }
): Promise<Ville[]> {
  const q = new URLSearchParams();
  if (params?.delegation_id) q.set("delegation_id", params.delegation_id);
  if (params?.gouvernorat_id) q.set("gouvernorat_id", params.gouvernorat_id);
  const qs = q.toString();
  return apiFetch(`/api/villes${qs ? `?${qs}` : ""}`, token);
}

export async function createVille(
  token: string,
  body: Record<string, unknown>
): Promise<Ville> {
  return apiFetch("/api/villes", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchVille(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Ville> {
  return apiFetch(`/api/villes/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteVille(token: string, id: string): Promise<void> {
  return apiFetch(`/api/villes/${id}`, token, { method: "DELETE" });
}

export async function fetchZones(token: string): Promise<Zone[]> {
  return apiFetch("/api/zones", token);
}

export async function createZone(
  token: string,
  body: Record<string, unknown>
): Promise<Zone> {
  return apiFetch("/api/zones", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchZone(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Zone> {
  return apiFetch(`/api/zones/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteZone(token: string, id: string): Promise<void> {
  return apiFetch(`/api/zones/${id}`, token, { method: "DELETE" });
}

export async function fetchGouvernorats(token: string): Promise<Gouvernorat[]> {
  return apiFetch("/api/gouvernorats", token);
}

export async function createGouvernorat(
  token: string,
  body: Record<string, unknown>
): Promise<Gouvernorat> {
  return apiFetch("/api/gouvernorats", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchGouvernorat(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Gouvernorat> {
  return apiFetch(`/api/gouvernorats/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteGouvernorat(token: string, id: string): Promise<void> {
  return apiFetch(`/api/gouvernorats/${id}`, token, { method: "DELETE" });
}

export async function fetchDelegations(
  token: string,
  gouvernoratId?: string
): Promise<Delegation[]> {
  const qs = gouvernoratId ? `?gouvernorat_id=${gouvernoratId}` : "";
  return apiFetch(`/api/delegations${qs}`, token);
}

export async function createDelegation(
  token: string,
  body: Record<string, unknown>
): Promise<Delegation> {
  return apiFetch("/api/delegations", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchDelegation(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<Delegation> {
  return apiFetch(`/api/delegations/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function deleteDelegation(token: string, id: string): Promise<void> {
  return apiFetch(`/api/delegations/${id}`, token, { method: "DELETE" });
}

export async function syncTnGeo(
  token: string,
  body: { scope: string; zone_id?: string | null; motif?: string }
): Promise<Record<string, unknown>> {
  return apiFetch("/api/referentiels/sync-tn-geo", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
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

export async function fetchCriteresAudit(
  token: string,
  modeleId: string
): Promise<CritereAudit[]> {
  return apiFetch(`/api/modeles-audit/${modeleId}/criteres`, token);
}

export async function fetchResultatsAudit(
  token: string,
  auditId: string
): Promise<ResultatAudit[]> {
  return apiFetch(`/api/audits/${auditId}/resultats`, token);
}

export async function saveResultatAudit(
  token: string,
  body: Record<string, unknown>
): Promise<ResultatAudit> {
  return apiFetch("/api/resultats-audit", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function fetchActionsCorrectives(token: string): Promise<ActionCorrective[]> {
  return apiFetch("/api/actions-correctives", token);
}

export async function createActionCorrective(
  token: string,
  body: Record<string, unknown>
): Promise<ActionCorrective> {
  return apiFetch("/api/actions-correctives", token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function patchActionCorrective(
  token: string,
  id: string,
  body: Record<string, unknown>
): Promise<ActionCorrective> {
  return apiFetch(`/api/actions-correctives/${id}`, token, {
    method: "PATCH",
    body: JSON.stringify(body),
  });
}

export async function uploadPieceJointe(
  token: string,
  file: File,
  fields: Record<string, string>
): Promise<PieceJointe> {
  const fd = new FormData();
  fd.append("file", file);
  for (const [k, v] of Object.entries(fields)) {
    if (v) fd.append(k, v);
  }
  const r = await fetch(apiUrl("/api/documents/upload"), {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: fd,
  });
  if (!r.ok) throw new Error(await readError(r));
  return r.json();
}

export async function fetchPiecesJointes(
  token: string,
  filter: Record<string, string>
): Promise<PieceJointe[]> {
  const q = new URLSearchParams(filter).toString();
  return apiFetch(`/api/pieces-jointes?${q}`, token);
}

export function documentDownloadUrl(documentId: string): string {
  return apiUrl(`/api/documents/${documentId}/download`);
}

export async function fetchHistoriqueFrigo(
  token: string,
  frigoId: string
): Promise<HistoriqueReparation[]> {
  return apiFetch(`/api/refrigerateurs/${frigoId}/historique`, token);
}

export function frigoQrUrl(frigoId: string): string {
  return apiUrl(`/api/refrigerateurs/${frigoId}/qr.png`);
}

export async function fetchContratSignatures(
  token: string,
  contratId: string
): Promise<ContratSignature[]> {
  return apiFetch(`/api/contrats/${contratId}/signatures`, token);
}

export async function addContratSignature(
  token: string,
  contratId: string,
  body: Record<string, unknown>
): Promise<ContratSignature> {
  return apiFetch(`/api/contrats/${contratId}/signatures`, token, {
    method: "POST",
    body: JSON.stringify(body),
  });
}

export async function genererContratPdf(token: string, contratId: string): Promise<Contrat> {
  return apiFetch(`/api/contrats/${contratId}/generer-pdf`, token, { method: "POST" });
}

export function contratPdfUrl(contratId: string): string {
  return apiUrl(`/api/contrats/${contratId}/pdf`);
}

export async function confirmerReparation(token: string, id: string): Promise<Reclamation> {
  return apiFetch(`/api/reclamations/${id}/confirmer-reparation`, token, { method: "POST" });
}

export async function comparerAudits(
  token: string,
  auditA: string,
  auditB: string
): Promise<AuditComparaison> {
  return apiFetch(`/api/audits/comparer?audit_a=${auditA}&audit_b=${auditB}`, token);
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
