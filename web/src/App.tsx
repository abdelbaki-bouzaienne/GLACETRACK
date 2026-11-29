import { BrowserRouter, Navigate, Route, Routes } from "react-router-dom";
import { AppShell } from "./layout/AppShell";
import { AffectationsPage } from "./pages/AffectationsPage";
import { CartePage } from "./pages/CartePage";
import { ClientsPage } from "./pages/ClientsPage";
import { DashboardPage } from "./pages/Dashboard";
import { FrigosPage } from "./pages/FrigosPage";
import { InterventionsPage } from "./pages/InterventionsPage";
import { LoginPage } from "./pages/LoginPage";
import { PointsVentePage } from "./pages/PointsVentePage";
import { ProfilPage } from "./pages/ProfilPage";
import { ReclamationsPage } from "./pages/ReclamationsPage";
import { RevendeursGrosPage } from "./pages/RevendeursGrosPage";
import { TechniciensPage } from "./pages/TechniciensPage";
import { SessionProvider, useSession } from "./session";

function PrivateRoutes() {
  const { connected } = useSession();
  if (!connected) return <Navigate to="/login" replace />;
  return (
    <Routes>
      <Route element={<AppShell />}>
        <Route index element={<DashboardPage />} />
        <Route path="carte" element={<CartePage />} />
        <Route path="clients" element={<ClientsPage />} />
        <Route path="points-vente" element={<PointsVentePage />} />
        <Route path="frigos" element={<FrigosPage />} />
        <Route path="affectations" element={<AffectationsPage />} />
        <Route path="reclamations" element={<ReclamationsPage />} />
        <Route path="revendeurs-gros" element={<RevendeursGrosPage />} />
        <Route path="techniciens" element={<TechniciensPage />} />
        <Route path="interventions" element={<InterventionsPage />} />
        <Route path="profil" element={<ProfilPage />} />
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
