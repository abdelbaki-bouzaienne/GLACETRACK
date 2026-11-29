export type DevicePosition = {
  lon: number;
  lat: number;
  accuracy_m?: number;
};

export class GeolocationError extends Error {
  constructor(
    message: string,
    public readonly code: "unsupported" | "denied" | "unavailable" | "timeout"
  ) {
    super(message);
    this.name = "GeolocationError";
  }
}

/** Position GPS du navigateur (poste / smartphone). */
export function getDevicePosition(timeoutMs = 12_000): Promise<DevicePosition> {
  if (!("geolocation" in navigator)) {
    return Promise.reject(
      new GeolocationError(
        "La géolocalisation n’est pas disponible sur cet appareil / navigateur.",
        "unsupported"
      )
    );
  }

  return new Promise((resolve, reject) => {
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        resolve({
          lon: pos.coords.longitude,
          lat: pos.coords.latitude,
          accuracy_m: pos.coords.accuracy,
        });
      },
      (err) => {
        if (err.code === err.PERMISSION_DENIED) {
          reject(
            new GeolocationError(
              "Géolocalisation refusée. Autorisez la position dans le navigateur pour tracer un itinéraire depuis votre poste.",
              "denied"
            )
          );
          return;
        }
        if (err.code === err.TIMEOUT) {
          reject(
            new GeolocationError(
              "Délai dépassé pour obtenir votre position GPS. Réessayez près d’une fenêtre ou avec un meilleur signal.",
              "timeout"
            )
          );
          return;
        }
        reject(
          new GeolocationError(
            "Position GPS indisponible pour le moment. Vérifiez les réglages de localisation.",
            "unavailable"
          )
        );
      },
      {
        enableHighAccuracy: true,
        timeout: timeoutMs,
        maximumAge: 30_000,
      }
    );
  });
}
