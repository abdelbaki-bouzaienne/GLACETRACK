import { Navigate, useParams } from "react-router-dom";
import { useSession } from "../session";

/**
 * Deep-link scanné depuis le QR d’un conservateur.
 * → connexion si besoin, puis fiche Conservateurs filtrée sur le n° série.
 */
export function QrFrigoPage() {
  const { serie: raw } = useParams();
  const { connected } = useSession();
  const serie = raw ? decodeURIComponent(raw).trim() : "";
  const target = serie
    ? `/frigos?serie=${encodeURIComponent(serie)}`
    : "/frigos";

  if (!connected) {
    return (
      <Navigate
        to={`/login?next=${encodeURIComponent(target)}`}
        replace
      />
    );
  }
  return <Navigate to={target} replace />;
}
