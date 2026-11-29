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
  isGros,
  isSociete,
  persistSession,
  readStoredToken,
  readStoredUser,
} from "./auth";

type SessionCtx = {
  token: string;
  user: Utilisateur | null;
  connected: boolean;
  /** CRUD clients / PdV / frigos / affectations (+ validation réclamations) */
  canWriteReseau: boolean;
  /** CRUD revendeurs gros, techniciens, interventions */
  canWriteSociete: boolean;
  estGros: boolean;
  estSociete: boolean;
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
    const societe = isSociete(profil);
    const gros = isGros(profil);
    return {
      token,
      user,
      connected: Boolean(token && user),
      canWriteReseau: societe || gros,
      canWriteSociete: societe,
      estGros: gros,
      estSociete: societe,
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
