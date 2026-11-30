import { useEffect, useState } from "react";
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

  async function reload() {
    try {
      const list = await fetchPiecesJointes(token, link);
      setItems(list.filter((p) => p.categorie === categorie));
    } catch (e) {
      setError(e instanceof Error ? e.message : "Chargement impossible");
    }
  }

  useEffect(() => {
    reload().catch(() => undefined);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [token, categorie, JSON.stringify(link)]);

  async function onFile(file: File | null) {
    if (!file || readOnly) return;
    setBusy(true);
    setError(null);
    try {
      const pj = await uploadPieceJointe(token, file, { categorie, ...link });
      setItems((prev) => [pj, ...prev]);
      onUploaded?.(pj);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Upload impossible");
    } finally {
      setBusy(false);
    }
  }

  function openDoc(documentId: string) {
    fetch(documentDownloadUrl(documentId), {
      headers: { Authorization: `Bearer ${token}` },
    })
      .then((r) => r.blob())
      .then((b) => {
        const u = URL.createObjectURL(b);
        window.open(u, "_blank");
      })
      .catch(() => setError("Téléchargement impossible"));
  }

  return (
    <div className="file-upload">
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
              <button type="button" className="btn-link" onClick={() => openDoc(p.document_id)}>
                {p.nom_fichier ?? p.document_id.slice(0, 8)}
              </button>
              <span className="muted">
                {" "}
                · {p.prise_par_nom ?? "—"} ·{" "}
                {p.prise_le ? String(p.prise_le).slice(0, 19).replace("T", " ") : "—"}
              </span>
            </li>
          ))}
        </ul>
      )}
      {items.length === 0 && <p className="muted">Aucune photo {categorie.toLowerCase()}.</p>}
    </div>
  );
}
