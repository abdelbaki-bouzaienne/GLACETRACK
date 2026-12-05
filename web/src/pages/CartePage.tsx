import { useEffect, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { CartePointVente, fetchCartePointsVente } from "../api";
import { ParcMap } from "../ParcMap";
import { useSession } from "../session";

export function CartePage() {
  const { token } = useSession();
  const [params] = useSearchParams();
  const versId = params.get("vers");
  const [points, setPoints] = useState<CartePointVente[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const data = await fetchCartePointsVente(token);
        if (!cancelled) setPoints(data);
      } catch (e) {
        if (!cancelled) {
          setError(e instanceof Error ? e.message : "Carte indisponible");
        }
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [token]);

  return (
    <div className="page map-page">
      <header className="page-head compact">
        <div>
          <p className="eyebrow">Terrain</p>
          <h2>Carte du réseau</h2>
        </div>
      </header>
      {error && <div className="error banner">{error}</div>}
      <div className="map-frame">
        {points ? (
          <ParcMap pointsVente={points} versId={versId} />
        ) : (
          <p className="empty-hint padded">Chargement de la carte…</p>
        )}
      </div>
    </div>
  );
}
