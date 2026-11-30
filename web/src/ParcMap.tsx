import { useEffect, useMemo, useRef, useState } from "react";
import maplibregl, { GeoJSONSource, LngLatBounds, Map as MapLibreMap, MapMouseEvent } from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import type { CartePointVente } from "./api";
import { fetchRoute } from "./api";
import { EMPTY_FILTERS, filterPointsVente, MapFilters, uniqueOptions } from "./filters";
import { DevicePosition, GeolocationError, getDevicePosition } from "./geolocation";

type Props = {
  pointsVente: CartePointVente[];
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
        // Couleur dominante selon l'état le plus critique
        severity: pv.nb_panne > 0 ? 2 : pv.nb_maintenance > 0 ? 1 : 0,
      },
    })),
  };
}

export function ParcMap({ pointsVente }: Props) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<MapLibreMap | null>(null);
  const [ready, setReady] = useState(false);
  const [filters, setFilters] = useState<MapFilters>(EMPTY_FILTERS);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [userPos, setUserPos] = useState<DevicePosition | null>(null);
  const [routeInfo, setRouteInfo] = useState<string | null>(null);
  const [routeError, setRouteError] = useState<string | null>(null);
  const [routeBusy, setRouteBusy] = useState(false);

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
        },
        layers: [{ id: "osm", type: "raster", source: "osm" }],
      },
      center: [10.3, 36.65],
      zoom: 8.2,
    });
    map.addControl(new maplibregl.NavigationControl({ visualizePitch: false }), "top-right");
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
          "circle-color": [
            "case",
            [">", ["get", "sum_panne"], 0],
            "#a33b2b",
            "#0f6e7c",
          ],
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

      map.addLayer({
        id: "pdv-hit",
        type: "circle",
        source: "pdv",
        filter: ["!", ["has", "point_count"]],
        paint: {
          "circle-radius": 22,
          "circle-color": "#000",
          "circle-opacity": 0,
        },
      });

      map.addLayer({
        id: "pdv-points",
        type: "circle",
        source: "pdv",
        filter: ["!", ["has", "point_count"]],
        paint: {
          "circle-color": [
            "match",
            ["get", "severity"],
            2,
            "#a33b2b",
            1,
            "#b8860b",
            "#2f7d4a",
          ],
          "circle-radius": 14,
          "circle-stroke-width": [
            "case",
            ["boolean", ["feature-state", "selected"], false],
            3,
            2,
          ],
          "circle-stroke-color": [
            "case",
            ["boolean", ["feature-state", "selected"], false],
            "#1a2332",
            "#fff",
          ],
        },
      });

      map.addLayer({
        id: "pdv-labels",
        type: "symbol",
        source: "pdv",
        filter: ["!", ["has", "point_count"]],
        layout: {
          "text-field": ["to-string", ["get", "nb_total"]],
          "text-size": 11,
          "text-allow-overlap": true,
        },
        paint: { "text-color": "#fff" },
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
        layers: ["pdv-hit", "pdv-points"],
      })[0];
      if (!f?.properties?.id) return;
      e.originalEvent.stopPropagation();
      setSelectedId(String(f.properties.id));
    };
    map.on("click", "pdv-hit", onPointClick);
    map.on("click", "pdv-points", onPointClick);
    for (const layer of ["pdv-hit", "pdv-points", "pdv-clusters"]) {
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

    if (filtered.length) {
      const bounds = new LngLatBounds();
      filtered.forEach((p) => bounds.extend([p.lon, p.lat]));
      map.fitBounds(bounds, { padding: 70, maxZoom: 12, duration: 700 });
    }
  }, [filtered, ready]);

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
          placeholder="Rechercher PdV, frigo, ville…"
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
          <option value="">Tous les états frigo</option>
          <option value="FONCTIONNEL">Avec frigo fonctionnel</option>
          <option value="EN_MAINTENANCE">Avec frigo en maintenance</option>
          <option value="EN_PANNE">Avec frigo en panne</option>
        </select>
        {(routeInfo || routeError) && (
          <button type="button" className="btn-route active" onClick={clearRoute}>
            Effacer itinéraire
          </button>
        )}
        <span className="filter-count">
          {totauxFiltres.n} PdV · {totauxFiltres.frigos.toLocaleString("fr-TN")} frigo
          {totauxFiltres.frigos > 1 ? "s" : ""} ·{" "}
          {totauxFiltres.litres.toLocaleString("fr-TN")} L
          {userPos ? " · GPS OK" : ""}
        </span>
      </div>

      <div className="map-body">
        <div ref={containerRef} className="map-canvas" />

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
                <div className="counter ok">
                  <strong>{selected.nb_fonctionnel}</strong>
                  <span>Fonctionnel</span>
                  <span className="counter-litres">
                    {litresParEtats(selected.refrigerateurs, ["FONCTIONNEL"]).toLocaleString(
                      "fr-TN"
                    )}{" "}
                    L
                  </span>
                </div>
                <div className="counter warn">
                  <strong>{selected.nb_maintenance}</strong>
                  <span>Maintenance</span>
                  <span className="counter-litres">
                    {litresParEtats(selected.refrigerateurs, ["EN_MAINTENANCE"]).toLocaleString(
                      "fr-TN"
                    )}{" "}
                    L
                  </span>
                </div>
                <div className="counter bad">
                  <strong>{selected.nb_panne}</strong>
                  <span>Panne</span>
                  <span className="counter-litres">
                    {litresParEtats(selected.refrigerateurs, [
                      "EN_PANNE",
                      "HORS_SERVICE",
                    ]).toLocaleString("fr-TN")}{" "}
                    L
                  </span>
                </div>
              </div>
              <h3>Frigos ({selected.nb_total})</h3>
              <ul className="frigo-list">
                {selected.refrigerateurs.map((f) => (
                  <li key={f.refrigerateur_id}>
                    <div>
                      <strong>{f.numero_serie}</strong>
                      <div className="muted">
                        {f.marque} {f.modele}
                        {f.volume_litres ? ` · ${f.volume_litres} L` : ""}
                      </div>
                    </div>
                    <span className={`badge etat-${f.etat}`}>{etatLabel(f.etat)}</span>
                  </li>
                ))}
              </ul>
              <div className="route-actions">
                <button
                  type="button"
                  disabled={routeBusy}
                  onClick={() => void itineraryToSelected(selected)}
                >
                  {routeBusy ? "Localisation / calcul…" : "Itinéraire depuis ma position"}
                </button>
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
                        {pv.code} · {pv.nb_total} frigo{pv.nb_total > 1 ? "s" : ""}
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
          <span>
            <i className="dot ok" /> OK
          </span>
          <span>
            <i className="dot warn" /> Maint.
          </span>
          <span>
            <i className="dot bad" /> Panne
          </span>
          <span className="legend-note">Chiffre = nb frigos · clusters au zoom arrière</span>
        </div>
      </div>
    </div>
  );
}
