export type GeocodeResult = {
  lon: number;
  lat: number;
  label: string;
};

/**
 * Géocodage adresse Tunisie via Nominatim (OpenStreetMap).
 * À utiliser côté navigateur uniquement (web).
 */
export async function geocodeAdresseTunisie(parts: {
  adresse?: string | null;
  ville?: string | null;
  gouvernorat?: string | null;
}): Promise<GeocodeResult | null> {
  const chunks = [parts.adresse, parts.ville, parts.gouvernorat, "Tunisie"]
    .map((s) => (s ?? "").trim())
    .filter(Boolean);
  if (chunks.length < 2) return null;

  const q = chunks.join(", ");
  const url =
    "https://nominatim.openstreetmap.org/search?" +
    new URLSearchParams({
      format: "json",
      limit: "1",
      countrycodes: "tn",
      addressdetails: "0",
      q,
    }).toString();

  const res = await fetch(url, {
    headers: {
      Accept: "application/json",
      // Politique Nominatim : identifier l’application
      "User-Agent": "GlaceTrack/1.0 (pdv-geocode)",
    },
  });
  if (!res.ok) {
    throw new Error(`Géocodage indisponible (${res.status})`);
  }
  const data = (await res.json()) as Array<{
    lon: string;
    lat: string;
    display_name?: string;
  }>;
  if (!data.length) return null;
  const hit = data[0];
  const lon = Number(hit.lon);
  const lat = Number(hit.lat);
  if (!Number.isFinite(lon) || !Number.isFinite(lat)) return null;
  return { lon, lat, label: hit.display_name ?? q };
}
