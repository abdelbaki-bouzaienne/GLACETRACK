import { useNavigate } from "react-router-dom";

/** Ouvre la carte et trace l'itinéraire depuis la position GPS vers ce point de vente. */
export function ItineraireButton({ pdvId }: { pdvId: string }) {
  const navigate = useNavigate();
  if (!pdvId) return null;
  return (
    <button
      type="button"
      className="btn-itineraire"
      onClick={(e) => {
        e.stopPropagation();
        navigate(`/carte?vers=${encodeURIComponent(pdvId)}`);
      }}
    >
      Itinéraire
    </button>
  );
}
