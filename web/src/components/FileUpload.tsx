import { useState } from "react";
import { PieceJointe, documentDownloadUrl, fetchPiecesJointes, uploadPieceJointe } from "../api";
import { useSession } from "../session";

type Props = {
  categorie: string;
  link: Record<string, string>;
  label?: string;
  onUploaded?: (pj: PieceJointe) => void;
  readOnly?: boolean;
};

export function FileUpload({
  categorie,
  link,
  label = "Joindre un fichier / photo",
  onUploaded,
  readOnly,
}: Props) {
  const { token } = useSession();
  const [items, setItems] = useState<PieceJointe[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [loaded, setLoaded] = useState(false);

  async function ensureLoaded() {
    if (loaded) return;
    try {
      const list = await fetchPiecesJointes(token, link);
      setItems(list);
      setLoaded(true);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chargement impossible");
    }
  }

  async function onFile(file: File | null) {
    if (!file || readOnly) return;
    setBusy(true);
    setError(null);
    try {
      const pj = await uploadPieceJointe(token, file, { categorie, ...link });
      setItems((prev) => [pj, ...prev]);
      setLoaded(true);
      onUploaded?.(pj);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Upload impossible");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="file-upload" onFocus={ensureLoaded} onMouseEnter={ensureLoaded}>
      {!readOnly && (
        <label className="file-upload-label">
          {busy ? "Envoi…" : label}
          <input
            type="file"
            accept="image/*,application/pdf"
            disabled={busy}
            onChange={(e) => onFile(e.target.files?.[0] ?? null)}
          />
        </label>
      )}
      {error && <p className="error">{error}</p>}
      {items.length > 0 && (
        <ul className="file-list">
          {items.map((p) => (
            <li key={p.id}>
              <a
                href={documentDownloadUrl(p.document_id)}
                target="_blank"
                rel="noreferrer"
                onClick={(e) => {
                  e.preventDefault();
                  fetch(documentDownloadUrl(p.document_id), {
                    headers: { Authorization: `Bearer ${token}` },
                  })
                    .then((r) => r.blob())
                    .then((b) => {
                      const u = URL.createObjectURL(b);
                      window.open(u, "_blank");
                    })
                    .catch(() => setError("Téléchargement impossible"));
                }}
              >
                {p.nom_fichier ?? p.document_id.slice(0, 8)}
              </a>
              <span className="muted"> · {p.categorie}</span>
            </li>
          ))}
        </ul>
      )}
      {loaded && items.length === 0 && <p className="muted">Aucun fichier.</p>}
    </div>
  );
}
