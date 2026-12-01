import { useEffect, useMemo, useRef, useState } from "react";
import { Link } from "react-router-dom";
import maplibregl, { GeoJSONSource, LngLatBounds, Map as MapLibreMap, MapMouseEvent } from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import type { CartePointVente } from "./api";
import { fetchRoute } from "./api";
import { EMPTY_FILTERS, filterPointsVente, MapFilters, uniqueOptions } from "./filters";
import { DevicePosition, GeolocationError, getDevicePosition } from "./geolocation";
import { alertForCounts, PDV_PIN_TYPES, pinImageId, registerPdvPins } from "./pdvPins";

type Props = {
  pointsVente: CartePointVente[];
  /** Point de vente à rejoindre dès l'ouverture (bouton Itinéraire). */
  versId?: string | null;
};

function etatLabel(etat: string): string {
  if (etat === "FONCTIONNEL") return "Fonctionnel";
  if (etat === "EN_MAINTENANCE") return "Maintenance";
  if (etat === "EN_PANNE") return "En panne";
  if (etat === "HORS_SERVICE") return "Hors service";
  return etat;
}

function formatKm(m: number): string {
  return m >= 1000 ? `${(m / 1000).toFixed(1)} km` : `${Math.round(m)} m`;
}

function formatMin(s: number): string {
  const m = Math.round(s / 60);
  if (m < 60) return `${m} min`;
  return `${Math.floor(m / 60)} h ${m % 60} min`;
}

function etatRank(etat: string): number {
  if (etat === "EN_PANNE") return 0;
  if (etat === "HORS_SERVICE") return 1;
  if (etat === "EN_MAINTENANCE") return 2;
  return 3;
}

function etatCourt(etat: string): string {
  if (etat === "FONCTIONNEL") return "OK";
  if (etat === "EN_MAINTENANCE") return "Maint.";
  if (etat === "EN_PANNE") return "Panne";
  if (etat === "HORS_SERVICE") return "HS";
  return etat;
}

function frigoDansFiltre(etat: string, filtre: string): boolean {
  if (filtre === "EN_PANNE") return etat === "EN_PANNE" || etat === "HORS_SERVICE";
  return etat === filtre;
}

function correspondanceExacte(pv: CartePointVente, q: string): boolean {
  if (pv.code.toLowerCase() === q || pv.nom.toLowerCase() === q) return true;
  return pv.refrigerateurs.some((f) => f.numero_serie.toLowerCase() === q);
}

function telHref(raw: string): string {
  return `tel:${raw.replace(/[^\d+]/g, "")}`;
}

function litresParEtats(
  frigos: { etat: string; volume_litres?: number }[],
  etats: string[]
): number {
  return frigos
    .filter((f) => etats.includes(f.etat))
    .reduce((s, f) => s + (f.volume_litres ?? 0), 0);
}

function toFeatureCollection(items: CartePointVente[]): GeoJSON.FeatureCollection {
  return {
    type: "FeatureCollection",
    features: items.map((pv) => ({
      type: "Feature",
      id: pv.point_vente_id,
      geometry: { type: "Point", coordinates: [pv.lon, pv.lat] },
      properties: {
        id: pv.point_vente_id,
        code: pv.code,
        nom: pv.nom,
        nb_total: pv.nb_total,
        nb_fonctionnel: pv.nb_fonctionnel,
        nb_maintenance: pv.nb_maintenance,
        nb_panne: pv.nb_panne,
        zone_nom: pv.zone_nom ?? "",
        pin: pinImageId(pv.type_point_vente, alertForCounts(pv.nb_panne, pv.nb_maintenance)),
      },
    })),
  };
}

export function ParcMap({ pointsVente, versId }: Props) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<MapLibreMap | null>(null);
  const [ready, setReady] = useState(false);
  const [filters, setFilters] = useState<MapFilters>(EMPTY_FILTERS);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [userPos, setUserPos] = useState<DevicePosition | null>(null);
  const [routeInfo, setRouteInfo] = useState<string | null>(null);
  const [routeError, setRouteError] = useState<string | null>(null);
  const [routeBusy, setRouteBusy] = useState(false);
  const [frigoFiltre, setFrigoFiltre] = useState<string | null>(null);
  const [basemap, setBasemap] = useState<"plan" | "satellite">("plan");
  const [gpsError, setGpsError] = useState<string | null>(null);
  const versLance = useRef<string | null>(null);

  const filtered = useMemo(
    () => filterPointsVente(pointsVente, filters),
    [pointsVente, filters]
  );
  const totauxFiltres = useMemo(() => {
    const frigos = filtered.reduce((n, p) => n + p.nb_total, 0);
    const litres = filtered.reduce(
      (s, p) =>
        s + p.refrigerateurs.reduce((a, f) => a + (f.volume_litres ?? 0), 0),
      0
    );
    return { n: filtered.length, frigos, litres };
  }, [filtered]);
  const selected = useMemo(
    () => filtered.find((p) => p.point_vente_id === selectedId) ?? null,
    [filtered, selectedId]
  );

  const zones = useMemo(
    () => uniqueOptions(pointsVente, "zone_id", "zone_nom"),
    [pointsVente]
  );
  const villes = useMemo(() => {
    const base = filters.zoneId
      ? pointsVente.filter((p) => p.zone_id === filters.zoneId)
      : pointsVente;
    return uniqueOptions(base, "ville_id", "ville_nom");
  }, [pointsVente, filters.zoneId]);
  const revendeurs = useMemo(
    () => uniqueOptions(pointsVente, "revendeur_gros_id", "revendeur_gros_nom"),
    [pointsVente]
  );

  // Init carte
  useEffect(() => {
    if (!containerRef.current || mapRef.current) return;
    const map = new maplibregl.Map({
      container: containerRef.current,
      style: {
        version: 8,
        sources: {
          osm: {
            type: "raster",
            tiles: ["https://tile.openstreetmap.org/{z}/{x}/{y}.png"],
            tileSize: 256,
            attribution: "© OpenStreetMap",
            maxzoom: 19,
          },
          satellite: {
            type: "raster",
            tiles: [
              "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}",
            ],
            tileSize: 256,
            attribution: "© Esri",
            maxzoom: 19,
          },
        },
        layers: [
          { id: "satellite", type: "raster", source: "satellite", layout: { visibility: "none" } },
          { id: "osm", type: "raster", source: "osm" },
        ],
      },
      center: [10.3, 36.65],
      zoom: 8.2,
    });
    map.addControl(new maplibregl.ScaleControl({ maxWidth: 120 }), "bottom-left");

    map.on("load", () => {
      map.addSource("pdv", {
        type: "geojson",
        data: toFeatureCollection([]),
        promoteId: "id",
        cluster: true,
        clusterMaxZoom: 12,
        clusterRadius: 48,
        clusterProperties: {
          sum_total: ["+", ["get", "nb_total"]],
          sum_panne: ["+", ["get", "nb_panne"]],
        },
      });

      map.addLayer({
        id: "pdv-clusters",
        type: "circle",
        source: "pdv",
        filter: ["has", "point_count"],
        paint: {
          "circle-color": "#0f6e7c",
          "circle-radius": ["step", ["get", "point_count"], 18, 3, 22, 6, 28],
          "circle-stroke-width": 2,
          "circle-stroke-color": "#fff",
          "circle-opacity": 0.92,
        },
      });

      map.addLayer({
        id: "pdv-cluster-count",
        type: "symbol",
        source: "pdv",
        filter: ["has", "point_count"],
        layout: {
          "text-field": ["concat", ["to-string", ["get", "point_count"]], " PdV"],
          "text-size": 11,
        },
        paint: { "text-color": "#fff" },
      });

      registerPdvPins(map);

      map.addLayer({
        id: "pdv-hit",
        type: "circle",
        source: "pdv",
        filter: ["!", ["has", "point_count"]],
        paint: {
          "circle-radius": 18,
          "circle-color": "#000",
          "circle-opacity": 0,
        },
      });

      map.addLayer({
        id: "pdv-pins",
        type: "symbol",
        source: "pdv",
        filter: ["!", ["has", "point_count"]],
        layout: {
          "icon-image": ["get", "pin"],
          "icon-anchor": "bottom",
          "icon-allow-overlap": true,
          "icon-ignore-placement": true,
          "icon-size": 1,
        },
      });

      map.addSource("route", {
        type: "geojson",
        data: { type: "FeatureCollection", features: [] },
      });
      map.addLayer({
        id: "route-line",
        type: "line",
        source: "route",
        paint: {
          "line-color": "#0f6e7c",
          "line-width": 4,
          "line-opacity": 0.85,
        },
      });

      map.addSource("user-pos", {
        type: "geojson",
        data: { type: "FeatureCollection", features: [] },
      });
      map.addLayer({
        id: "user-pos-halo",
        type: "circle",
        source: "user-pos",
        paint: {
          "circle-radius": 14,
          "circle-color": "#0f6e7c",
          "circle-opacity": 0.2,
        },
      });
      map.addLayer({
        id: "user-pos-dot",
        type: "circle",
        source: "user-pos",
        paint: {
          "circle-radius": 7,
          "circle-color": "#0f6e7c",
          "circle-stroke-width": 2,
          "circle-stroke-color": "#fff",
        },
      });

      setReady(true);
    });

    map.on("click", "pdv-clusters", async (e) => {
      const features = map.queryRenderedFeatures(e.point, { layers: ["pdv-clusters"] });
      const clusterId = features[0]?.properties?.cluster_id;
      const source = map.getSource("pdv") as GeoJSONSource;
      if (clusterId == null) return;
      const zoom = await source.getClusterExpansionZoom(clusterId);
      const coords = (features[0].geometry as GeoJSON.Point).coordinates as [number, number];
      map.easeTo({ center: coords, zoom });
    });

    const onPointClick = (e: MapMouseEvent) => {
      const f = map.queryRenderedFeatures(e.point, {
        layers: ["pdv-hit", "pdv-pins"],
      })[0];
      if (!f?.properties?.id) return;
      e.originalEvent.stopPropagation();
      setSelectedId(String(f.properties.id));
    };
    map.on("click", "pdv-hit", onPointClick);
    map.on("click", "pdv-pins", onPointClick);
    for (const layer of ["pdv-hit", "pdv-pins", "pdv-clusters"]) {
      map.on("mouseenter", layer, () => {
        map.getCanvas().style.cursor = "pointer";
      });
      map.on("mouseleave", layer, () => {
        map.getCanvas().style.cursor = "";
      });
    }

    mapRef.current = map;
    return () => {
      map.remove();
      mapRef.current = null;
      setReady(false);
    };
  }, []);

  // Mettre à jour les données filtrées
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    const source = map.getSource("pdv") as GeoJSONSource | undefined;
    if (!source) return;
    source.setData(toFeatureCollection(filtered));

    const q = filters.q.trim().toLowerCase();
    const precis =
      q.length >= 3 ? filtered.filter((pv) => correspondanceExacte(pv, q)) : [];
    if (precis.length === 1) {
      const pv = precis[0];
      setSelectedId(pv.point_vente_id);
      map.flyTo({
        center: [pv.lon, pv.lat],
        zoom: Math.max(map.getZoom(), 14),
        duration: 700,
      });
      return;
    }

    if (filtered.length) {
      const bounds = new LngLatBounds();
      filtered.forEach((p) => bounds.extend([p.lon, p.lat]));
      map.fitBounds(bounds, { padding: 70, maxZoom: 12, duration: 700 });
    }
  }, [filtered, ready, filters.q]);

  // Sélection : feature-state (le marqueur reste à sa position GPS)
  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    for (const pv of pointsVente) {
      try {
        map.setFeatureState(
          { source: "pdv", id: pv.point_vente_id },
          { selected: pv.point_vente_id === selectedId }
        );
      } catch {
        /* feature absente du filtre */
      }
    }
  }, [selectedId, pointsVente, ready, filtered]);

  useEffect(() => {
    setFrigoFiltre(null);
  }, [selectedId]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !ready) return;
    map.setLayoutProperty("osm", "visibility", basemap === "plan" ? "visible" : "none");
    map.setLayoutProperty(
      "satellite",
      "visibility",
      basemap === "satellite" ? "visible" : "none"
    );
  }, [basemap, ready]);

  useEffect(() => {
    if (!ready || !versId || versLance.current === versId) return;
    const pv = pointsVente.find((p) => p.point_vente_id === versId);
    if (!pv) return;
    versLance.current = versId;
    setFilters(EMPTY_FILTERS);
    setSelectedId(versId);
    void itineraryToSelected(pv);
  }, [ready, versId, pointsVente]);

  function setUserPosOnMap(pos: DevicePosition) {
    setUserPos(pos);
    const map = mapRef.current;
    if (!map?.getSource("user-pos")) return;
    (map.getSource("user-pos") as GeoJSONSource).setData({
      type: "FeatureCollection",
      features: [
        {
          type: "Feature",
          properties: {},
          geometry: { type: "Point", coordinates: [pos.lon, pos.lat] },
        },
      ],
    });
  }

  /** Départ = GPS appareil, arrivée = PdV sélectionné (OSRM). */
  async function itineraryToSelected(pv: CartePointVente) {
    if (!mapRef.current) return;
    setRouteBusy(true);
    setRouteInfo(null);
    setRouteError(null);
    try {
      const pos = await getDevicePosition();
      setUserPosOnMap(pos);
      const route = await fetchRoute(
        { lon: pos.lon, lat: pos.lat },
        { lon: pv.lon, lat: pv.lat }
      );
      const source = mapRef.current.getSource("route") as GeoJSONSource;
      source.setData({
        type: "FeatureCollection",
        features: [
          {
            type: "Feature",
            properties: {},
            geometry: { type: "LineString", coordinates: route.coordinates },
          },
        ],
      });
      const bounds = new LngLatBounds();
      route.coordinates.forEach((c) => bounds.extend(c as [number, number]));
      mapRef.current.fitBounds(bounds, { padding: 60, duration: 800 });
      const acc =
        pos.accuracy_m != null ? ` (±${Math.round(pos.accuracy_m)} m)` : "";
      setRouteInfo(
        `Ma position${acc} → ${pv.nom} · ${formatKm(route.distance_m)} · ${formatMin(route.duration_s)}`
      );
    } catch (err) {
      const msg =
        err instanceof GeolocationError
          ? err.message
          : err instanceof Error
            ? err.message
            : "Itinéraire impossible";
      setRouteError(msg);
      setRouteInfo(null);
    } finally {
      setRouteBusy(false);
    }
  }

  function clearRoute() {
    setRouteInfo(null);
    setRouteError(null);
    const map = mapRef.current;
    if (map?.getSource("route")) {
      (map.getSource("route") as GeoJSONSource).setData({
        type: "FeatureCollection",
        features: [],
      });
    }
  }

  function fitNetwork() {
    const map = mapRef.current;
    if (!map || !filtered.length) return;
    const bounds = new LngLatBounds();
    filtered.forEach((p) => bounds.extend([p.lon, p.lat]));
    map.fitBounds(bounds, { padding: 70, maxZoom: 12, duration: 700 });
  }

  async function showMyPosition() {
    setGpsError(null);
    try {
      const pos = await getDevicePosition();
      setUserPosOnMap(pos);
      mapRef.current?.flyTo({ center: [pos.lon, pos.lat], zoom: 14, duration: 700 });
    } catch (err) {
      setGpsError(err instanceof Error ? err.message : "Position indisponible");
    }
  }

  function setFilter<K extends keyof MapFilters>(key: K, value: MapFilters[K]) {
    setFilters((prev) => {
      const next = { ...prev, [key]: value };
      if (key === "zoneId") next.villeId = "";
      return next;
    });
  }

  return (
    <div className="map-shell">
      <div className="map-filters">
        <input
          className="filter-search"
          placeholder="Rechercher PdV, conservateur, ville…"
          value={filters.q}
          onChange={(e) => setFilter("q", e.target.value)}
        />
        <select value={filters.zoneId} onChange={(e) => setFilter("zoneId", e.target.value)}>
          <option value="">Toutes les zones</option>
          {zones.map((z) => (
            <option key={z.id} value={z.id}>
              {z.label}
            </option>
          ))}
        </select>
        <select value={filters.villeId} onChange={(e) => setFilter("villeId", e.target.value)}>
          <option value="">Toutes les villes</option>
          {villes.map((v) => (
            <option key={v.id} value={v.id}>
              {v.label}
            </option>
          ))}
        </select>
        <select
          value={filters.revendeurId}
          onChange={(e) => setFilter("revendeurId", e.target.value)}
        >
          <option value="">Tous les revendeurs</option>
          {revendeurs.map((r) => (
            <option key={r.id} value={r.id}>
              {r.label}
            </option>
          ))}
        </select>
        <select value={filters.etat} onChange={(e) => setFilter("etat", e.target.value)}>
          <option value="">Tous les états conservateur</option>
          <option value="FONCTIONNEL">Avec conservateur fonctionnel</option>
          <option value="EN_MAINTENANCE">Avec conservateur en maintenance</option>
          <option value="EN_PANNE">Avec conservateur en panne</option>
        </select>
        {(filters.zoneId || filters.villeId || filters.revendeurId || filters.etat || filters.q) && (
          <button type="button" className="btn-ghost btn-clear" onClick={() => setFilters(EMPTY_FILTERS)}>
            Réinitialiser
          </button>
        )}
        {(routeInfo || routeError) && (
          <button type="button" className="btn-route active" onClick={clearRoute}>
            Effacer itinéraire
          </button>
        )}
        <span className="filter-count">
          {totauxFiltres.n} PdV · {totauxFiltres.frigos.toLocaleString("fr-TN")} conservateur
          {totauxFiltres.frigos > 1 ? "s" : ""} ·{" "}
          {totauxFiltres.litres.toLocaleString("fr-TN")} L
          {userPos ? " · GPS OK" : ""}
        </span>
      </div>

      <div className="map-body">
        <div ref={containerRef} className="map-canvas" />
        <div className="map-tools">
          <button
            type="button"
            className={`map-ctrl map-locate${userPos ? " active" : ""}`}
            onClick={() => void showMyPosition()}
            aria-label="Ma position"
            title="Ma position"
          >
            <svg viewBox="0 0 24 24" aria-hidden>
              <circle cx="12" cy="12" r="3.4" fill="none" stroke="currentColor" strokeWidth="1.7" />
              <circle cx="12" cy="12" r="1.35" fill="currentColor" />
              <path
                d="M12 2.6v3.5M12 17.9v3.5M2.6 12h3.5M17.9 12h3.5"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.7"
                strokeLinecap="round"
              />
            </svg>
          </button>
          <div className="map-zoom" role="group" aria-label="Zoom">
            <button type="button" onClick={() => mapRef.current?.zoomIn()} aria-label="Zoom avant" title="Zoom avant">
              +
            </button>
            <button type="button" onClick={() => mapRef.current?.zoomOut()} aria-label="Zoom arrière" title="Zoom arrière">
              −
            </button>
          </div>
          <button type="button" className="map-ctrl" onClick={fitNetwork} aria-label="Recentrer" title="Recentrer sur le réseau">
            <svg viewBox="0 0 24 24" aria-hidden>
              <path
                d="M4 9V5h4M20 9V5h-4M4 15v4h4M20 15v4h-4"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.7"
                strokeLinecap="round"
                strokeLinejoin="round"
              />
            </svg>
          </button>
          <div className="basemap-switch" role="group" aria-label="Fond de carte">
            <button
              type="button"
              className={basemap === "plan" ? "active" : ""}
              onClick={() => setBasemap("plan")}
            >
              Plan
            </button>
            <button
              type="button"
              className={basemap === "satellite" ? "active" : ""}
              onClick={() => setBasemap("satellite")}
            >
              Satellite
            </button>
          </div>
          {gpsError && <p className="map-tool-error">{gpsError}</p>}
        </div>

        <aside className={`detail-panel ${selected ? "open" : ""}`}>
          {selected ? (
            <>
              <header className="detail-head">
                <div>
                  <div className="detail-code">{selected.code}</div>
                  <h2>{selected.nom}</h2>
                </div>
                <button type="button" className="detail-close" onClick={() => setSelectedId(null)}>
                  ×
                </button>
              </header>
              <p className="detail-meta">
                {selected.ville_nom ?? "—"} · {selected.zone_nom ?? "—"}
                <br />
                {selected.revendeur_gros_nom ?? "Revendeur non rattaché"}
                {selected.adresse ? (
                  <>
                    <br />
                    {selected.adresse}
                  </>
                ) : null}
              </p>
              <div className="counters">
                {(
                  [
                    ["FONCTIONNEL", "ok", selected.nb_fonctionnel, "Fonctionnel", ["FONCTIONNEL"]],
                    ["EN_MAINTENANCE", "warn", selected.nb_maintenance, "Maintenance", ["EN_MAINTENANCE"]],
                    ["EN_PANNE", "bad", selected.nb_panne, "Panne", ["EN_PANNE", "HORS_SERVICE"]],
                  ] as const
                ).map(([code, tone, count, label, etats]) => (
                  <button
                    key={code}
                    type="button"
                    className={`counter ${tone}${frigoFiltre === code ? " active" : ""}`}
                    aria-pressed={frigoFiltre === code}
                    onClick={() => setFrigoFiltre((cur) => (cur === code ? null : code))}
                  >
                    <strong>{count}</strong>
                    <span>{label}</span>
                    <span className="counter-litres">
                      {litresParEtats(selected.refrigerateurs, [...etats]).toLocaleString("fr-TN")} L
                    </span>
                  </button>
                ))}
              </div>
              <h3>
                Conservateurs (
                {frigoFiltre
                  ? selected.refrigerateurs.filter((f) => frigoDansFiltre(f.etat, frigoFiltre)).length
                  : selected.nb_total}
                {frigoFiltre ? ` / ${selected.nb_total}` : ""})
              </h3>
              <ul className="frigo-list">
                {[...selected.refrigerateurs]
                  .filter((f) => !frigoFiltre || frigoDansFiltre(f.etat, frigoFiltre))
                  .sort((a, b) => etatRank(a.etat) - etatRank(b.etat) || a.numero_serie.localeCompare(b.numero_serie))
                  .map((f) => (
                    <li key={f.refrigerateur_id}>
                      <div>
                        <strong>{f.numero_serie}</strong>
                        <div className="muted">
                          {f.marque} {f.modele}
                          {f.volume_litres ? ` · ${f.volume_litres} L` : ""}
                        </div>
                      </div>
                      <span className="frigo-etat" title={etatLabel(f.etat)}>
                        <i className={`etat-dot etat-${f.etat}`} />
                        {etatCourt(f.etat)}
                      </span>
                    </li>
                  ))}
              </ul>
              <div className="route-actions">
                <button
                  type="button"
                  className="btn-primary"
                  disabled={routeBusy}
                  onClick={() => void itineraryToSelected(selected)}
                >
                  {routeBusy ? "Localisation / calcul…" : "Itinéraire depuis ma position"}
                </button>
                <div className="route-secondary">
                  {selected.telephone ? (
                    <a className="btn-ghost" href={telHref(selected.telephone)}>
                      Appeler {selected.responsable ? selected.responsable : "le responsable"}
                    </a>
                  ) : (
                    <button type="button" className="btn-ghost" disabled>
                      Appeler le responsable
                    </button>
                  )}
                  <Link
                    className="btn-ghost"
                    to={`/reclamations?point_vente=${selected.point_vente_id}`}
                  >
                    Créer une réclamation
                  </Link>
                </div>
                <p className="route-hint">
                  Départ = GPS de cet appareil · Arrivée = ce point de vente (OSRM).
                </p>
              </div>
            </>
          ) : (
            <div className="detail-empty">
              <h2>Réseau de points de vente</h2>
              <p>
                Cliquez un marqueur ou une ligne ci-dessous. L’itinéraire part de votre position
                GPS vers le PdV choisi.
              </p>
              <ul className="pdv-quicklist">
                {filtered.slice(0, 12).map((pv) => (
                  <li key={pv.point_vente_id}>
                    <button type="button" onClick={() => setSelectedId(pv.point_vente_id)}>
                      <strong>{pv.nom}</strong>
                      <span className="muted">
                        {pv.code} · {pv.nb_total} conservateur{pv.nb_total > 1 ? "s" : ""}
                        {pv.nb_panne ? ` · ${pv.nb_panne} panne` : ""}
                      </span>
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          )}
          {routeError && <p className="route-error">{routeError}</p>}
          {routeInfo && <p className="route-info">{routeInfo}</p>}
        </aside>

        <div className="legend">
          <strong>Points de vente</strong>
          {PDV_PIN_TYPES.map((t) => (
            <span key={t.code}>
              <i className={`dot type-${t.code}`} /> {t.label}
            </span>
          ))}
          <span className="legend-note">
            Point rouge = panne · orange = maintenance. Le regroupement au zoom arrière compte les points.
          </span>
        </div>
      </div>
    </div>
  );
}
