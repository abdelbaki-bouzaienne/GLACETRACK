import { Children, cloneElement, isValidElement, type ReactElement, type ReactNode } from "react";
import { exportVisibleTable, SheetActions } from "./listTools";

type Props = {
  children: ReactNode;
  resultCount?: number;
  resultLabel?: string;
  /** Ligne de synthèse sous les filtres, à la place du compteur. */
  summary?: ReactNode;
  /** Nom du fichier si l'export lit le tableau visible. */
  exportName?: string;
  /** Export des lignes filtrées, y compris en vue arbre. */
  onExport?: () => void;
  /** Au moins un filtre multicritère est actif. */
  filtersActive?: boolean;
  /** Remet tous les filtres à leur valeur par défaut. */
  onReset?: () => void;
};

const STEPS: Record<string, string> = {
  zone: "1. Zone",
  gouvernorat: "2. Gouvernorat",
  délégation: "3. Délégation",
  delegation: "3. Délégation",
  ville: "4. Ville",
};

type FieldProps = {
  label: string;
  variant?: "search" | "status" | "step";
  children: ReactNode;
};

export function FilterField({ label, variant, children }: FieldProps) {
  return (
    <label className={`filter-field${variant ? ` is-${variant}` : ""}`}>
      <span>{label}</span>
      {children}
    </label>
  );
}

function norm(label: string) {
  return label
    .trim()
    .toLowerCase()
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");
}

/** Barre de filtres. Recherche, statut et cascade géo prennent la mise en page feuille. */
export function FilterBar({
  children,
  resultCount,
  resultLabel = "résultats",
  summary,
  exportName = "glacetrack.xls",
  onExport,
  filtersActive = false,
  onReset,
}: Props) {
  const items = Children.toArray(children).filter(isValidElement) as ReactElement<FieldProps>[];
  const search: ReactNode[] = [];
  const status: ReactNode[] = [];
  const steps: ReactNode[] = [];
  const extra: ReactNode[] = [];
  const geoCount = items.filter((el) => norm(String(el.props.label ?? "")) in STEPS).length;

  items.forEach((el, index) => {
    const raw = String(el.props.label ?? "");
    const key = norm(raw);
    if (key.startsWith("recherche")) {
      search.push(cloneElement(el, { key: index, variant: "search" }));
    } else if (key === "actif" || key === "statut") {
      status.push(cloneElement(el, { key: index, variant: "status" }));
    } else if (key in STEPS) {
      steps.push(
        cloneElement(el, {
          key: index,
          label: geoCount >= 2 ? STEPS[key] : raw,
          variant: "step",
        }),
      );
    } else {
      extra.push(cloneElement(el, { key: index }));
    }
  });

  const sheet = search.length > 0 || steps.length > 0;
  const summaryNode =
    summary ??
    (resultCount !== undefined ? (
      <span>
        {resultCount} {resultLabel}
      </span>
    ) : undefined);
  const exportClick =
    onExport ??
    (() => {
      exportVisibleTable(exportName);
    });
  const resetProps = {
    filtersActive: Boolean(filtersActive && onReset),
    onReset,
  };

  if (!sheet) {
    return (
      <div className="filter-bar" role="search">
        <div className="filter-bar-fields">{children}</div>
        {resultCount !== undefined && !summary && (
          <span className="filter-bar-count">
            {resultCount} {resultLabel}
            {resetProps.filtersActive && (
              <>
                {" "}
                <button type="button" className="btn-reset-filters" onClick={onReset}>
                  Réinitialiser
                </button>
              </>
            )}
          </span>
        )}
        <SheetActions summary={summary} onExport={exportClick} {...resetProps} />
      </div>
    );
  }

  return (
    <div className="filter-sheet" role="search">
      {(search.length > 0 || status.length > 0) && (
        <div className="filter-sheet-top">
          <div className="filter-sheet-search">{search}</div>
          {status.length > 0 && <div className="filter-sheet-status">{status}</div>}
        </div>
      )}
      {steps.length > 0 && <div className="filter-sheet-steps">{steps}</div>}
      {extra.length > 0 && <div className="filter-bar-fields">{extra}</div>}
      <SheetActions summary={summaryNode} onExport={exportClick} {...resetProps} />
    </div>
  );
}
