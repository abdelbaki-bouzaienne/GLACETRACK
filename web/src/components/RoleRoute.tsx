import { Navigate, useLocation } from "react-router-dom";
import { pathAllowed } from "../auth";
import { useSession } from "../session";

/** Bloque l'accès aux routes hors périmètre du rôle. */
export function RoleRoute({ children }: { children: React.ReactNode }) {
  const { user } = useSession();
  const loc = useLocation();
  if (!user) return <Navigate to="/login" replace />;
  if (!pathAllowed(user.profil, loc.pathname)) {
    return <Navigate to="/" replace />;
  }
  return <>{children}</>;
}
