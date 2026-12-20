import { useEffect, useState } from "react";
import { API_BASE } from "../api";
import { APP_VERSION, fetchHealth } from "../appVersion";

export function VersionStatus({ compact }: { compact?: boolean }) {
  const [apiVersion, setApiVersion] = useState<string | null>(null);
  const [apiError, setApiError] = useState(false);

  useEffect(() => {
    let cancelled = false;
    fetchHealth(API_BASE)
      .then((h) => {
        if (!cancelled) setApiVersion(h.version ?? null);
      })
      .catch(() => {
        if (!cancelled) setApiError(true);
      });
    return () => {
      cancelled = true;
    };
  }, []);

  const mismatch =
    apiVersion != null && apiVersion !== "" && apiVersion !== APP_VERSION;

  return (
    <div className={compact ? "version-status compact" : "version-status"}>
      <p className="muted version-line">
        Application {APP_VERSION}
        {apiVersion ? ` · API ${apiVersion}` : apiError ? " · API injoignable" : ""}
      </p>
      {mismatch && (
        <p className="error banner version-mismatch">
          Versions différentes : reconstruire l’API, le web et l’APK ensemble
          (voir docs/mise-a-jour.md).
        </p>
      )}
    </div>
  );
}
