import type { ReactNode } from "react";

type Props = {
  children: ReactNode;
  resultCount?: number;
  resultLabel?: string;
};

/** Barre de filtres multicritères en tête des pages CRUD. */
export function FilterBar({ children, resultCount, resultLabel = "résultats" }: Props) {
  return (
    <div className="filter-bar" role="search">
      <div className="filter-bar-fields">{children}</div>
      {resultCount !== undefined && (
        <span className="filter-bar-count">
          {resultCount} {resultLabel}
        </span>
      )}
    </div>
  );
}

type FieldProps = {
  label: string;
  children: ReactNode;
};

export function FilterField({ label, children }: FieldProps) {
  const search = /recherch/i.test(label);
  return (
    <label className={search ? "filter-field is-search" : "filter-field"}>
      <span>{label}</span>
      {children}
    </label>
  );
}
