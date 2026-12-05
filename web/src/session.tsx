import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import type { Utilisateur } from "./api";
import {
  clearSession,
  isAdmin,
  isAuditeur,
  isDetaille,
  isGros,
  isPilotage,
  isResponsable,
  isTechnicien,
  persistSession,
  readStoredToken,
  readStoredUser,
  roleKey,
  type RoleKey,
} from "./auth";

type SessionCtx = {
  token: string;
  user: Utilisateur | null;
  connected: boolean;
  role: RoleKey;
      /** CRUD clients / PdV — revendeur gros uniquement */
      canWriteReseau: boolean;
      /** CRUD conservateurs + affectations — société ou gros */
      canWriteParc: boolean;
      /** CRUD gros, techniciens, interventions, contrats, audits (responsable société) */
      canWriteSociete: boolean;
  /** Admin : utilisateurs / rôles / référentiels / config */
  canAdmin: boolean;
  /** Création réclamations */
  canCreateReclamation: boolean;
  /** Validation réclamations → société */
  canValiderReclamation: boolean;
  estGros: boolean;
  estSociete: boolean;
  estPilotage: boolean;
  estAdmin: boolean;
  estResponsable: boolean;
  estDetaille: boolean;
  estTechnicien: boolean;
  estAuditeur: boolean;
  setSession: (token: string, user: Utilisateur) => void;
  logout: () => void;
};

const Ctx = createContext<SessionCtx | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const [token, setToken] = useState(readStoredToken);
  const [user, setUser] = useState<Utilisateur | null>(readStoredUser);

  const setSession = useCallback((t: string, u: Utilisateur) => {
    persistSession(t, u);
    setToken(t);
    setUser(u);
  }, []);

  const logout = useCallback(() => {
    clearSession();
    setToken("");
    setUser(null);
  }, []);

  const value = useMemo<SessionCtx>(() => {
    const profil = user?.profil ?? "";
    const admin = isAdmin(profil);
    const responsable = isResponsable(profil);
    const pilotage = isPilotage(profil);
    const gros = isGros(profil);
    const detaille = isDetaille(profil);
    const tech = isTechnicien(profil);
    const audit = isAuditeur(profil);
    return {
      token,
      user,
      connected: Boolean(token && user),
      role: roleKey(profil),
      canWriteReseau: gros,
      canWriteParc: gros || responsable,
      canWriteSociete: responsable,
      canAdmin: admin,
      canCreateReclamation: responsable || gros || detaille,
      canValiderReclamation: responsable || gros,
      estGros: gros,
      estSociete: pilotage,
      estPilotage: pilotage,
      estAdmin: admin,
      estResponsable: responsable,
      estDetaille: detaille,
      estTechnicien: tech,
      estAuditeur: audit,
      setSession,
      logout,
    };
  }, [token, user, setSession, logout]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useSession(): SessionCtx {
  const ctx = useContext(Ctx);
  if (!ctx) throw new Error("useSession hors SessionProvider");
  return ctx;
}
