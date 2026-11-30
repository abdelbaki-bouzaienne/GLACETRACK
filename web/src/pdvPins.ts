/** Épingles compactes par type de point de vente (sans texte sur le marqueur). */

export type PdvPinType = {
  code: string;
  label: string;
  color: string;
};

export const PDV_PIN_TYPES: PdvPinType[] = [
  { code: "EPICERIE", label: "Épicerie", color: "#1D6FE8" },
  { code: "SUPERETTE", label: "Superette", color: "#1F9D4A" },
  { code: "SUPERMARCHE", label: "Supermarché", color: "#E86A12" },
  { code: "GRANDE_SURFACE", label: "Grande surface", color: "#7A3FF2" },
  { code: "AUTRE", label: "Autre", color: "#667085" },
];

export type PinAlert = "ok" | "maint" | "panne";

export function pinImageId(type: string | null | undefined, alert: PinAlert): string {
  const code = PDV_PIN_TYPES.some((t) => t.code === type) ? type : "AUTRE";
  return `pin-${code}-${alert}`;
}

export function alertForCounts(nbPanne: number, nbMaint: number): PinAlert {
  if (nbPanne > 0) return "panne";
  if (nbMaint > 0) return "maint";
  return "ok";
}

const SCALE = 2;
const W = 36;
const H = 44;

export function drawPdvPin(typeCode: string, alert: PinAlert): ImageData {
  const spec = PDV_PIN_TYPES.find((t) => t.code === typeCode) ?? PDV_PIN_TYPES[4];
  const canvas = document.createElement("canvas");
  canvas.width = W * SCALE;
  canvas.height = H * SCALE;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("canvas");
  ctx.scale(SCALE, SCALE);

  const r = W * 0.38;
  const headX = W / 2;
  const headY = r + 2;

  ctx.save();
  ctx.shadowColor = "rgba(0,0,0,0.28)";
  ctx.shadowBlur = 2;
  ctx.shadowOffsetY = 1;
  ctx.beginPath();
  ctx.arc(headX, headY, r, 0, Math.PI * 2);
  ctx.moveTo(headX - r * 0.46, headY + r * 0.42);
  ctx.lineTo(headX, H - 1);
  ctx.lineTo(headX + r * 0.46, headY + r * 0.42);
  ctx.closePath();
  ctx.fillStyle = spec.color;
  ctx.fill();
  ctx.restore();

  ctx.beginPath();
  ctx.arc(headX, headY, r * 0.68, 0, Math.PI * 2);
  ctx.fillStyle = "#fff";
  ctx.fill();

  ctx.save();
  ctx.translate(headX, headY);
  drawGlyph(ctx, spec.color, spec.code, r * 0.95);
  ctx.restore();

  if (alert !== "ok") {
    const cx = headX + r * 0.72;
    const cy = headY - r * 0.72;
    ctx.beginPath();
    ctx.arc(cx, cy, 4.2, 0, Math.PI * 2);
    ctx.fillStyle = "#fff";
    ctx.fill();
    ctx.beginPath();
    ctx.arc(cx, cy, 3.1, 0, Math.PI * 2);
    ctx.fillStyle = alert === "panne" ? "#B42318" : "#B54708";
    ctx.fill();
  }

  return ctx.getImageData(0, 0, canvas.width, canvas.height);
}

function drawGlyph(ctx: CanvasRenderingContext2D, color: string, code: string, s: number) {
  ctx.strokeStyle = color;
  ctx.fillStyle = color;
  ctx.lineWidth = 1.45;
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  if (code === "EPICERIE") {
    ctx.beginPath();
    ctx.arc(0, -s * 0.22, s * 0.36, Math.PI * 1.12, Math.PI * 1.88);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(-s * 0.42, s * 0.02);
    ctx.lineTo(-s * 0.28, s * 0.42);
    ctx.lineTo(s * 0.28, s * 0.42);
    ctx.lineTo(s * 0.42, s * 0.02);
    ctx.closePath();
    ctx.fill();
    ctx.strokeStyle = "#fff";
    ctx.beginPath();
    ctx.moveTo(-s * 0.34, s * 0.16);
    ctx.lineTo(s * 0.34, s * 0.16);
    ctx.stroke();
    return;
  }
  if (code === "SUPERETTE") {
    ctx.globalAlpha = 0.22;
    roundRect(ctx, -s * 0.4, -s * 0.05, s * 0.8, s * 0.46, 1.2);
    ctx.fill();
    ctx.globalAlpha = 1;
    for (let i = 0; i < 3; i++) {
      ctx.beginPath();
      ctx.arc(-s * 0.28 + i * s * 0.28, -s * 0.16, s * 0.15, Math.PI, 0);
      ctx.closePath();
      ctx.fill();
    }
    roundRect(ctx, -s * 0.11, s * 0.08, s * 0.22, s * 0.24, 1);
    ctx.fill();
    return;
  }
  if (code === "SUPERMARCHE") {
    roundRect(ctx, -s * 0.48, -s * 0.42, s * 0.96, s * 0.34, 1.5);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(-s * 0.36, s * 0.16);
    ctx.lineTo(s * 0.22, s * 0.16);
    ctx.moveTo(-s * 0.22, s * 0.16);
    ctx.lineTo(-s * 0.36, -s * 0.04);
    ctx.moveTo(s * 0.22, s * 0.16);
    ctx.lineTo(s * 0.34, -s * 0.02);
    ctx.stroke();
    ctx.beginPath();
    ctx.arc(-s * 0.18, s * 0.32, 1.7, 0, Math.PI * 2);
    ctx.arc(s * 0.14, s * 0.32, 1.7, 0, Math.PI * 2);
    ctx.fill();
    return;
  }
  if (code === "GRANDE_SURFACE") {
    roundRect(ctx, -s * 0.5, -s * 0.22, s, s * 0.34, 1.5);
    ctx.fill();
    roundRect(ctx, -s * 0.16, -s * 0.42, s * 0.28, s * 0.22, 1);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(-s * 0.34, s * 0.28);
    ctx.lineTo(s * 0.34, s * 0.28);
    ctx.moveTo(-s * 0.34, s * 0.4);
    ctx.lineTo(s * 0.34, s * 0.4);
    ctx.stroke();
    return;
  }
  ctx.beginPath();
  ctx.arc(0, 0, s * 0.4, 0, Math.PI * 2);
  ctx.stroke();
  ctx.beginPath();
  ctx.moveTo(-s * 0.18, 0);
  ctx.lineTo(s * 0.18, 0);
  ctx.moveTo(0, -s * 0.18);
  ctx.lineTo(0, s * 0.18);
  ctx.stroke();
}

function roundRect(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  radius: number
) {
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, radius);
}

export function registerPdvPins(map: { addImage: (id: string, image: ImageData, options?: { pixelRatio?: number }) => void }) {
  for (const spec of PDV_PIN_TYPES) {
    for (const alert of ["ok", "maint", "panne"] as const) {
      map.addImage(pinImageId(spec.code, alert), drawPdvPin(spec.code, alert), { pixelRatio: SCALE });
    }
  }
}
