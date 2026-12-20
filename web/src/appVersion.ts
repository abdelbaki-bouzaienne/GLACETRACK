/** Version produit injectée au build depuis le fichier VERSION. */
export const APP_VERSION = __APP_VERSION__;

export type HealthStatus = {
  status: string;
  service?: string;
  version?: string;
};

export async function fetchHealth(apiBase: string): Promise<HealthStatus> {
  const base = apiBase.replace(/\/$/, "");
  const res = await fetch(`${base}/health`);
  if (!res.ok) throw new Error(`health ${res.status}`);
  return (await res.json()) as HealthStatus;
}
