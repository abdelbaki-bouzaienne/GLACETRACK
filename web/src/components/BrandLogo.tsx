/** Icône + textes réels. Les tailles restent lisibles, les couleurs suivent le thème. */
export function BrandLogo({
  className,
  variant = "menu",
}: {
  className?: string;
  variant?: "hero" | "menu" | "bar";
}) {
  return (
    <div className={["brand-lockup", `brand-lockup-${variant}`, className].filter(Boolean).join(" ")}>
      <img className="brand-mark" src="/logo-mark.png" alt="" />
      <div className="brand-words">
        <p className="brand-kicker">Réseau glacier</p>
        <p className="brand-name">
          <span className="brand-glace">GLACE</span>
          <span className="brand-track">TRACK</span>
        </p>
        <p className="brand-slogan">Suivre • Gérer • Optimiser</p>
      </div>
    </div>
  );
}
