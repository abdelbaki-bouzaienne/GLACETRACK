import type { ReactNode } from "react";

function esc(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;");
}

/** Classeur Excel (HTML que Excel ouvre comme .xls), sans dépendance. */
export function exportXls(
  filename: string,
  headers: string[],
  rows: (string | number | null | undefined)[][],
) {
  const head = headers.map((h) => `<th>${esc(h)}</th>`).join("");
  const body = rows
    .map(
      (row) =>
        `<tr>${row
          .map((cell) => `<td>${esc(cell == null ? "" : String(cell))}</td>`)
          .join("")}</tr>`,
    )
    .join("");
  const html = `<html xmlns:o="urn:schemas-microsoft-com:office:office"><head><meta charset="utf-8"></head><body><table><thead><tr>${head}</tr></thead><tbody>${body}</tbody></table></body></html>`;
  const blob = new Blob([html], { type: "application/vnd.ms-excel;charset=utf-8" });
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename.endsWith(".xls") ? filename : `${filename}.xls`;
  a.click();
  URL.revokeObjectURL(url);
}

/** Exporte le tableau visible de la page, sans la colonne Actions. */
export function exportVisibleTable(filename: string) {
  const table = document.querySelector<HTMLTableElement>(".page .data-table");
  if (!table) return false;
  const headers = [...table.querySelectorAll("thead th")]
    .map((th) => th.textContent?.trim() ?? "")
    .filter((h) => h.toLowerCase() !== "actions");
  const rows = [...table.querySelectorAll("tbody tr")].map((tr) =>
    [...tr.querySelectorAll("td")]
      .slice(0, headers.length)
      .map((td) => td.textContent?.replace(/\s+/g, " ").trim() ?? ""),
  );
  exportXls(filename, headers, rows);
  return true;
}

export function ViewSwitch({
  value,
  onChange,
  options,
}: {
  value: string;
  onChange: (value: string) => void;
  options: { id: string; label: string; icon: "table" | "tree" | "agenda" }[];
}) {
  return (
    <div className="tab-bar" role="tablist" aria-label="Vue">
      {options.map((opt) => (
        <button
          key={opt.id}
          type="button"
          role="tab"
          className={value === opt.id ? "tab active" : "tab"}
          aria-selected={value === opt.id}
          onClick={() => onChange(opt.id)}
        >
          <ViewIcon name={opt.icon} />
          {opt.label}
        </button>
      ))}
    </div>
  );
}

function ViewIcon({ name }: { name: "table" | "tree" | "agenda" }) {
  if (name === "tree") {
    return (
      <svg viewBox="0 0 16 16" aria-hidden className="tab-ico">
        <circle cx="3" cy="8" r="1.4" fill="none" stroke="currentColor" strokeWidth="1.4" />
        <circle cx="12" cy="4" r="1.4" fill="none" stroke="currentColor" strokeWidth="1.4" />
        <circle cx="12" cy="12" r="1.4" fill="none" stroke="currentColor" strokeWidth="1.4" />
        <path d="M4.4 8H8M8 4.6V11.4M8 4.6H10.4M8 11.4H10.4" fill="none" stroke="currentColor" strokeWidth="1.4" />
      </svg>
    );
  }
  if (name === "agenda") {
    return (
      <svg viewBox="0 0 16 16" aria-hidden className="tab-ico">
        <rect x="2.2" y="3.2" width="11.6" height="10.4" rx="1.4" fill="none" stroke="currentColor" strokeWidth="1.4" />
        <path d="M2.2 6.4h11.6M5.2 2.2v2.2M10.8 2.2v2.2" fill="none" stroke="currentColor" strokeWidth="1.4" />
      </svg>
    );
  }
  return (
    <svg viewBox="0 0 16 16" aria-hidden className="tab-ico">
      <rect x="2" y="2.2" width="5" height="5" rx="1" fill="none" stroke="currentColor" strokeWidth="1.4" />
      <rect x="9" y="2.2" width="5" height="5" rx="1" fill="none" stroke="currentColor" strokeWidth="1.4" />
      <rect x="2" y="8.8" width="5" height="5" rx="1" fill="none" stroke="currentColor" strokeWidth="1.4" />
      <rect x="9" y="8.8" width="5" height="5" rx="1" fill="none" stroke="currentColor" strokeWidth="1.4" />
    </svg>
  );
}

export function SheetActions({
  summary,
  onExport,
  filtersActive = false,
  onReset,
}: {
  summary?: ReactNode;
  onExport?: () => void;
  filtersActive?: boolean;
  onReset?: () => void;
}) {
  return (
    <div className="filter-sheet-foot">
      <p>
        {summary}
        {filtersActive && onReset && (
          <button type="button" className="btn-reset-filters" onClick={onReset}>
            Réinitialiser
          </button>
        )}
      </p>
      <div className="filter-sheet-actions">
        <button type="button" className="btn-quiet" onClick={onExport}>
          Exporter XLS
        </button>
        <button type="button" className="btn-quiet" onClick={() => window.print()}>
          Imprimer
        </button>
      </div>
    </div>
  );
}
