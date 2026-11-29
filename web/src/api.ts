const API_BASE = import.meta.env.VITE_API_URL ?? "";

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

export async function login(identifiant: string, motDePasse: string) {
  const r = await fetch(`${API_BASE}/api/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ identifiant, mot_de_passe: motDePasse }),
  });
  if (!r.ok) throw new Error("Identifiants invalides");
  return r.json() as Promise<{ access_token: string; utilisateur: Utilisateur }>;
}

export async function fetchCarteParc(token: string): Promise<CartePoint[]> {
  const r = await fetch(`${API_BASE}/api/carte/parc`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  if (!r.ok) throw new Error("Impossible de charger la carte");
  return r.json();
}
