/** Logo horizontal. Sur fond sombre, GLACE reste clair. */
export function BrandLogo({
  className,
  dark = false,
}: {
  className?: string;
  dark?: boolean;
}) {
  return (
    <img
      className={className}
      src={dark ? "/logo-glacetrack-dark.png" : "/logo-glacetrack.png"}
      alt="GLACETRACK — Suivre, gérer, optimiser"
    />
  );
}
