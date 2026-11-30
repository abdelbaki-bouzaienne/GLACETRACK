import { BrowserRouter, Navigate, Route, Routes } from "react-router-dom";
import { RoleRoute } from "./components/RoleRoute";
import { AppShell } from "./layout/AppShell";
import { AffectationsPage } from "./pages/AffectationsPage";
import { AuditsPage } from "./pages/AuditsPage";
import { CartePage } from "./pages/CartePage";
import { ClientsPage } from "./pages/ClientsPage";
import { ContratsPage } from "./pages/ContratsPage";
import { DashboardPage } from "./pages/Dashboard";
import { FrigosPage } from "./pages/FrigosPage";
import { InterventionsPage } from "./pages/InterventionsPage";
import { LoginPage } from "./pages/LoginPage";
import { PointsVentePage } from "./pages/PointsVentePage";
import { ProfilPage } from "./pages/ProfilPage";
import { ReclamationsPage } from "./pages/ReclamationsPage";
import { RevendeursGrosPage } from "./pages/RevendeursGrosPage";
import { TechniciensPage } from "./pages/TechniciensPage";
import { UtilisateursPage } from "./pages/UtilisateursPage";
import { ReferentielsPage } from "./pages/ReferentielsPage";
import { ConfigPage } from "./pages/ConfigPage";
import { SessionProvider, useSession } from "./session";


function PrivateRoutes() {
  const { connected } = useSession();
  if (!connected) return <Navigate to="/login" replace />;
  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route
          index
          element={
            <RoleRoute>
              <DashboardPage />
            </RoleRoute>
          }
        />
        <Route
          path="carte"
          element={
            <RoleRoute>
              <CartePage />
            </RoleRoute>
          }
        />
        <Route
          path="clients"
          element={
            <RoleRoute>
              <ClientsPage />
            </RoleRoute>
          }
        />
        <Route
          path="points-vente"
          element={
            <RoleRoute>
              <PointsVentePage />
            </RoleRoute>
          }
        />
        <Route
          path="frigos"
          element={
            <RoleRoute>
              <FrigosPage />
            </RoleRoute>
          }
        />
        <Route
          path="affectations"
          element={
            <RoleRoute>
              <AffectationsPage />
            </RoleRoute>
          }
        />
        <Route
          path="reclamations"
          element={
            <RoleRoute>
              <ReclamationsPage />
            </RoleRoute>
          }
        />
        <Route
          path="revendeurs-gros"
          element={
            <RoleRoute>
              <RevendeursGrosPage />
            </RoleRoute>
          }
        />
        <Route
          path="techniciens"
          element={
            <RoleRoute>
              <TechniciensPage />
            </RoleRoute>
          }
        />
        <Route
          path="interventions"
          element={
            <RoleRoute>
              <InterventionsPage />
            </RoleRoute>
          }
        />
        <Route
          path="audits"
          element={
            <RoleRoute>
              <AuditsPage />
            </RoleRoute>
          }
        />
        <Route
          path="contrats"
          element={
            <RoleRoute>
              <ContratsPage />
            </RoleRoute>
          }
        />
        <Route
          path="utilisateurs"
          element={
            <RoleRoute>
              <UtilisateursPage />
            </RoleRoute>
          }
        />
        <Route
          path="referentiels"
          element={
            <RoleRoute>
              <ReferentielsPage />
            </RoleRoute>
          }
        />
        <Route
          path="config"
          element={
            <RoleRoute>
              <ConfigPage />
            </RoleRoute>
          }
        />
        <Route
          path="profil"
          element={
            <RoleRoute>
              <ProfilPage />
            </RoleRoute>
          }
        />
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}

function PublicLogin() {
  const { connected } = useSession();
  if (connected) return <Navigate to="/" replace />;
  return <LoginPage />;
}

export default function App() {
  return (
    <SessionProvider>
      <BrowserRouter>
        <Routes>
          <Route path="/login" element={<PublicLogin />} />
          <Route path="/*" element={<PrivateRoutes />} />
        </Routes>
      </BrowserRouter>
    </SessionProvider>
  );
}
