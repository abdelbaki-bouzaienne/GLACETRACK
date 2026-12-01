import { useTheme } from "../theme";

/** Logo horizontal. Sur fond sombre, GLACE reste clair. */
export function BrandLogo({ className }: { className?: string }) {
  const { theme } = useTheme();
  return (
    <img
      className={className}
      src={theme === "dark" ? "/logo-glacetrack-dark.png" : "/logo-glacetrack.png"}
      alt="GLACETRACK — Suivre, gérer, optimiser"
    />
  );
}
