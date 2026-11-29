import { useEffect, useRef } from "react";
import maplibregl from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import type { CartePoint } from "./api";

function colorForEtat(etat: string): string {
  if (etat === "FONCTIONNEL") return "#2f7d4a";
  if (etat === "EN_MAINTENANCE") return "#b8860b";
  return "#a33b2b";
}

export function ParcMap({ points }: { points: CartePoint[] }) {
  const containerRef = useRef<HTMLDivElement | null>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);

  useEffect(() => {
    if (!containerRef.current || mapRef.current) return;

    const map = new maplibregl.Map({
      container: containerRef.current,
      style: "https://demotiles.maplibre.org/style.json",
      center: [10.3, 36.65],
      zoom: 8.2,
    });
    map.addControl(new maplibregl.NavigationControl({ visualizePitch: false }), "top-right");
    mapRef.current = map;

    return () => {
      map.remove();
      mapRef.current = null;
    };
  }, []);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;

    const markers: maplibregl.Marker[] = [];
    const add = () => {
      for (const p of points) {
        const el = document.createElement("div");
        el.style.width = "14px";
        el.style.height = "14px";
        el.style.borderRadius = "50%";
        el.style.background = colorForEtat(p.etat);
        el.style.border = "2px solid #fff";
        el.style.boxShadow = "0 2px 6px rgba(0,0,0,0.25)";
        el.style.cursor = "pointer";
        el.style.transition = "transform 0.2s ease";
        el.onmouseenter = () => {
          el.style.transform = "scale(1.35)";
        };
        el.onmouseleave = () => {
          el.style.transform = "scale(1)";
        };

        const popup = new maplibregl.Popup({ offset: 12 }).setHTML(
          `<strong>${p.numero_serie}</strong><br/>${p.point_vente_nom}<br/>` +
            `${p.marque ?? ""} ${p.modele ?? ""} · ${p.volume_litres ?? "?"} L<br/>` +
            `<em>${p.etat}</em>`
        );
        markers.push(
          new maplibregl.Marker({ element: el }).setLngLat([p.lon, p.lat]).setPopup(popup).addTo(map)
        );
      }
      if (points.length) {
        const bounds = new maplibregl.LngLatBounds();
        points.forEach((p) => bounds.extend([p.lon, p.lat]));
        map.fitBounds(bounds, { padding: 60, maxZoom: 12, duration: 900 });
      }
    };

    if (map.isStyleLoaded()) add();
    else map.once("load", add);

    return () => {
      markers.forEach((m) => m.remove());
    };
  }, [points]);

  return <div ref={containerRef} style={{ position: "absolute", inset: 0 }} />;
}
