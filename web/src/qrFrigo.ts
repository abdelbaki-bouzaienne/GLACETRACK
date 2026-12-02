/** Extrait le n° de série d’un payload QR conservateur. */
export function parseFrigoQrPayload(raw: string): string | null {
  const t = raw.trim();
  if (!t) return null;

  const legacy = /^GLACETRACK:FRIGO:(.+)$/i.exec(t);
  if (legacy) return legacy[1].trim();

  try {
    const u = new URL(t);
    const m = /\/q\/frigo\/([^/]+)\/?$/i.exec(u.pathname);
    if (m) return decodeURIComponent(m[1]).trim();
  } catch {
    /* pas une URL */
  }

  const pathOnly = /(?:^|\/)q\/frigo\/([^/?#]+)/i.exec(t);
  if (pathOnly) {
    try {
      return decodeURIComponent(pathOnly[1]).trim();
    } catch {
      return pathOnly[1].trim();
    }
  }

  return t;
}
