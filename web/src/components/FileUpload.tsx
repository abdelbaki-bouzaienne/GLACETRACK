import { useEffect, useState } from "react";
import { PieceJointe, documentDownloadUrl, fetchPiecesJointes, uploadPieceJointe } from "../api";
import { useSession } from "../session";

function isImage(p: PieceJointe): boolean {
  const mime = (p.type_mime ?? "").toLowerCase();
  if (mime.startsWith("image/")) return true;
  return /\.(jpe?g|png|gif|webp|bmp|heic|heif)$/i.test(p.nom_fichier ?? "");
}

function imageBlob(blob: Blob, name: string): Blob {
  if (blob.type.startsWith("image/")) return blob;
  const ext = name.toLowerCase().split(".").pop() ?? "";
  const types: Record<string, string> = {
    jpg: "image/jpeg",
    jpeg: "image/jpeg",
    png: "image/png",
    gif: "image/gif",
    webp: "image/webp",
    bmp: "image/bmp",
  };
  return types[ext] ? new Blob([blob], { type: types[ext] }) : blob;
}

function whenLabel(p: PieceJointe): string {
  return p.prise_le ? String(p.prise_le).slice(0, 19).replace("T", " ") : "—";
}

function PhotoThumb({
  item,
  token,
  onOpen,
}: {
  item: PieceJointe;
  token: string;
  onOpen: (url: string) => void;
}) {
  const [url, setUrl] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    let objectUrl = "";
    fetch(documentDownloadUrl(item.document_id), {
      headers: { Authorization: `Bearer ${token}` },
    })
      .then((r) => {
        if (!r.ok) throw new Error("photo");
        return r.blob();
      })
      .then((blob) => {
        const next = URL.createObjectURL(imageBlob(blob, item.nom_fichier ?? ""));
        if (!alive) {
          URL.revokeObjectURL(next);
          return;
        }
        objectUrl = next;
        setUrl(next);
      })
      .catch(() => {
        if (alive) setUrl(null);
      });
    return () => {
      alive = false;
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [item.document_id, item.nom_fichier, token]);

  return (
    <figure className="photo-card">
      <button
        type="button"
        className="photo-thumb"
        onClick={() => url && onOpen(url)}
        disabled={!url}
        aria-label={`Voir ${item.nom_fichier ?? "la photo"}`}
      >
        {url ? (
          <img src={url} alt={item.nom_fichier ?? "Photo"} />
        ) : (
          <span className="photo-thumb-wait">Chargement…</span>
        )}
      </button>
      <figcaption className="photo-meta">
        {item.nom_fichier ?? "Photo"}
        <br />
        {item.prise_par_nom ?? "—"} · {whenLabel(item)}
      </figcaption>
    </figure>
  );
}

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
  const [preview, setPreview] = useState<{ url: string; item: PieceJointe } | null>(null);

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

  function openDoc(documentId: string, name: string) {
    fetch(documentDownloadUrl(documentId), {
      headers: { Authorization: `Bearer ${token}` },
    })
      .then((r) => r.blob())
      .then((b) => {
        const u = URL.createObjectURL(imageBlob(b, name));
        window.open(u, "_blank");
      })
      .catch(() => setError("Téléchargement impossible"));
  }

  useEffect(() => {
    if (!preview) return;
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") setPreview(null);
    }
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [preview]);

  const photos = items.filter(isImage);
  const files = items.filter((p) => !isImage(p));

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
      {photos.length > 0 && (
        <div className="photo-grid">
          {photos.map((p) => (
            <PhotoThumb
              key={p.id}
              item={p}
              token={token}
              onOpen={(url) => setPreview({ url, item: p })}
            />
          ))}
        </div>
      )}
      {files.length > 0 && (
        <ul className="file-list">
          {files.map((p) => (
            <li key={p.id}>
              <button
                type="button"
                className="btn-link"
                onClick={() => openDoc(p.document_id, p.nom_fichier ?? "")}
              >
                {p.nom_fichier ?? p.document_id.slice(0, 8)}
              </button>
              <span className="muted">
                {" "}
                · {p.prise_par_nom ?? "—"} · {whenLabel(p)}
              </span>
            </li>
          ))}
        </ul>
      )}
      {items.length === 0 && <p className="muted">Aucune photo {categorie.toLowerCase()}.</p>}
      {preview && (
        <div className="photo-lightbox" role="dialog" aria-modal="true" onClick={() => setPreview(null)}>
          <figure className="photo-lightbox-frame" onClick={(e) => e.stopPropagation()}>
            <img src={preview.url} alt={preview.item.nom_fichier ?? "Photo"} />
            <figcaption>
              {preview.item.nom_fichier ?? "Photo"} · {preview.item.prise_par_nom ?? "—"} ·{" "}
              {whenLabel(preview.item)}
            </figcaption>
            <button type="button" className="btn-ghost" onClick={() => setPreview(null)}>
              Fermer
            </button>
          </figure>
        </div>
      )}
    </div>
  );
}
