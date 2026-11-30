import { BrowserRouter, Navigate, Outlet, Route, Routes } from "react-router-dom";
import { RoleRoute } from "./components/RoleRoute";
import { AppShell } from "./layout/AppShell";
import { AffectationsPage } from "./pages/AffectationsPage";
import { AuditsPage } from "./pages/AuditsPage";
import { CartePage } from "./pages/CartePage";
import { ClientsPage } from "./pages/ClientsPage";
import { ConfigPage } from "./pages/ConfigPage";
import { ContratsPage } from "./pages/ContratsPage";
import { DashboardPage } from "./pages/Dashboard";
import { FrigosPage } from "./pages/FrigosPage";
import { InterventionsPage } from "./pages/InterventionsPage";
import { LoginPage } from "./pages/LoginPage";
import { PointsVentePage } from "./pages/PointsVentePage";
import { ProfilPage } from "./pages/ProfilPage";
import { ReclamationsPage } from "./pages/ReclamationsPage";
import { ReferentielsPage } from "./pages/ReferentielsPage";
import { RevendeursGrosPage } from "./pages/RevendeursGrosPage";
import { TechniciensPage } from "./pages/TechniciensPage";
import { UtilisateursPage } from "./pages/UtilisateursPage";
import { SessionProvider, useSession } from "./session";

/** Garde auth : layout AppShell uniquement si connecté. */
function RequireAuth() {
  const { connected } = useSession();
  if (!connected) return <Navigate to="/login" replace />;
  return <Outlet />;
}

function PublicLogin() {
  const { connected } = useSession();
  if (connected) return <Navigate to="/" replace />;
  return <LoginPage />;
}

function withRole(page: React.ReactNode) {
  return <RoleRoute>{page}</RoleRoute>;
}

export default function App() {
  return (
    <SessionProvider>
      <BrowserRouter>
        <Routes>
          <Route path="/login" element={<PublicLogin />} />
          <Route path="/" element={<RequireAuth />}>
            <Route element={<AppShell />}>
              <Route index element={withRole(<DashboardPage />)} />
              <Route path="carte" element={withRole(<CartePage />)} />
              <Route path="clients" element={withRole(<ClientsPage />)} />
              <Route path="points-vente" element={withRole(<PointsVentePage />)} />
              <Route path="frigos" element={withRole(<FrigosPage />)} />
              <Route path="affectations" element={withRole(<AffectationsPage />)} />
              <Route path="reclamations" element={withRole(<ReclamationsPage />)} />
              <Route path="revendeurs-gros" element={withRole(<RevendeursGrosPage />)} />
              <Route path="techniciens" element={withRole(<TechniciensPage />)} />
              <Route path="interventions" element={withRole(<InterventionsPage />)} />
              <Route path="audits" element={withRole(<AuditsPage />)} />
              <Route path="contrats" element={withRole(<ContratsPage />)} />
              <Route path="utilisateurs" element={withRole(<UtilisateursPage />)} />
              <Route path="referentiels" element={withRole(<ReferentielsPage />)} />
              <Route path="config" element={withRole(<ConfigPage />)} />
              <Route path="profil" element={withRole(<ProfilPage />)} />
              <Route path="*" element={<Navigate to="/" replace />} />
            </Route>
          </Route>
        </Routes>
      </BrowserRouter>
    </SessionProvider>
  );
}
