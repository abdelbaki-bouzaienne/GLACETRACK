const raw = import.meta.glob("./board/*.svg", {
  query: "?raw",
  import: "default",
  eager: true,
}) as Record<string, string>;

function svg(name: string): string {
  const hit = Object.entries(raw).find(([path]) => path.includes(`/${name}.svg`));
  return hit?.[1] ?? svg("profil");
}

/** Illustration de la planche, dans la tuile bleu clair. */
export function EntityIcon({ name }: { name: string }) {
  return (
    <span
      className="entity-tile"
      aria-hidden
      dangerouslySetInnerHTML={{ __html: svg(name) }}
    />
  );
}

export function BrandMark() {
  return (
    <span className="brand-lockup">
      <span
        className="brand-mark"
        aria-hidden
        dangerouslySetInnerHTML={{ __html: svg("brand") }}
      />
      <span>
        <strong className="brand">GLACETRACK</strong>
        <p className="brand-tag">Suivre · Gérer · Optimiser</p>
      </span>
    </span>
  );
}

export function entityNames(): string[] {
  return Object.keys(raw);
}
