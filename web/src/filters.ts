import type { CartePointVente } from "./api";

export type MapFilters = {
  zoneId: string;
  villeId: string;
  revendeurId: string;
  etat: string;
  q: string;
};

export const EMPTY_FILTERS: MapFilters = {
  zoneId: "",
  villeId: "",
  revendeurId: "",
  etat: "",
  q: "",
};

export function filterPointsVente(
  items: CartePointVente[],
  f: MapFilters
): CartePointVente[] {
  const q = f.q.trim().toLowerCase();
  return items.filter((pv) => {
    if (f.zoneId && pv.zone_id !== f.zoneId) return false;
    if (f.villeId && pv.ville_id !== f.villeId) return false;
    if (f.revendeurId && pv.revendeur_gros_id !== f.revendeurId) return false;
    if (f.etat) {
      const has =
        f.etat === "FONCTIONNEL"
          ? pv.nb_fonctionnel > 0
          : f.etat === "EN_MAINTENANCE"
            ? pv.nb_maintenance > 0
            : pv.nb_panne > 0;
      if (!has) return false;
    }
    if (q) {
      const hay = [
        pv.code,
        pv.nom,
        pv.ville_nom,
        pv.zone_nom,
        pv.revendeur_gros_nom,
        pv.revendeur_detaille_nom,
        ...pv.refrigerateurs.map((r) => r.numero_serie),
      ]
        .filter(Boolean)
        .join(" ")
        .toLowerCase();
      if (!hay.includes(q)) return false;
    }
    return true;
  });
}

export function uniqueOptions(
  items: CartePointVente[],
  idKey: keyof CartePointVente,
  labelKey: keyof CartePointVente
): { id: string; label: string }[] {
  const map = new Map<string, string>();
  for (const item of items) {
    const id = item[idKey];
    const label = item[labelKey];
    if (typeof id === "string" && id && typeof label === "string" && label) {
      map.set(id, label);
    }
  }
  return [...map.entries()]
    .map(([id, label]) => ({ id, label }))
    .sort((a, b) => a.label.localeCompare(b.label, "fr"));
}
