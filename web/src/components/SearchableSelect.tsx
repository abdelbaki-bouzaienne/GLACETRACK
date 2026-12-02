import {
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  type KeyboardEvent,
} from "react";

export type SearchableOption = {
  value: string;
  label: string;
};

type Props = {
  value: string;
  onChange: (value: string) => void;
  options: SearchableOption[];
  placeholder?: string;
  /** Affiche une option vide en tête (filtres « Tous », etc.). */
  allowEmpty?: boolean;
  emptyLabel?: string;
  required?: boolean;
  disabled?: boolean;
  className?: string;
  id?: string;
  name?: string;
  /** Sélection auto si un seul résultat correspond exactement à la saisie. */
  autoSelectExact?: boolean;
};

function fold(input: string) {
  return input
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .trim();
}

function matches(label: string, query: string) {
  const q = fold(query);
  if (!q) return true;
  return fold(label).includes(q);
}

/**
 * Combo box saisissable : taper filtre la liste ; Entrée sélectionne
 * s’il ne reste qu’un résultat (ou une correspondance exacte).
 */
export function SearchableSelect({
  value,
  onChange,
  options,
  placeholder = "Taper pour rechercher…",
  allowEmpty = false,
  emptyLabel = "—",
  required = false,
  disabled = false,
  className,
  id,
  name,
  autoSelectExact = true,
}: Props) {
  const listId = useId();
  const rootRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);

  const selectedLabel = useMemo(() => {
    if (!value) return allowEmpty ? emptyLabel : "";
    return options.find((o) => o.value === value)?.label ?? value;
  }, [allowEmpty, emptyLabel, options, value]);

  const filtered = useMemo(() => {
    const base = allowEmpty
      ? [{ value: "", label: emptyLabel }, ...options]
      : options;
    const q = open ? query : "";
    return base.filter((o) => matches(o.label, q));
  }, [allowEmpty, emptyLabel, open, options, query]);

  useEffect(() => {
    if (!open) setQuery(selectedLabel);
  }, [open, selectedLabel]);

  useEffect(() => {
    function onDoc(e: MouseEvent) {
      if (!rootRef.current?.contains(e.target as Node)) setOpen(false);
    }
    document.addEventListener("mousedown", onDoc);
    return () => document.removeEventListener("mousedown", onDoc);
  }, []);

  function commit(next: string) {
    onChange(next);
    const label =
      next === ""
        ? emptyLabel
        : options.find((o) => o.value === next)?.label ?? next;
    setQuery(label);
    setOpen(false);
  }

  function tryAutoSelect(raw: string) {
    if (!autoSelectExact) return;
    const base = allowEmpty
      ? [{ value: "", label: emptyLabel }, ...options]
      : options;
    const shown = base.filter((o) => matches(o.label, raw));
    if (shown.length === 1 && fold(shown[0].label) === fold(raw)) {
      commit(shown[0].value);
    }
  }

  function onInput(raw: string) {
    setQuery(raw);
    setOpen(true);
    setActive(0);
    tryAutoSelect(raw);
  }

  function onKeyDown(e: KeyboardEvent<HTMLInputElement>) {
    if (e.key === "ArrowDown") {
      e.preventDefault();
      setOpen(true);
      setActive((i) => Math.min(i + 1, Math.max(filtered.length - 1, 0)));
      return;
    }
    if (e.key === "ArrowUp") {
      e.preventDefault();
      setActive((i) => Math.max(i - 1, 0));
      return;
    }
    if (e.key === "Escape") {
      setOpen(false);
      setQuery(selectedLabel);
      return;
    }
    if (e.key === "Enter") {
      e.preventDefault();
      if (!open) {
        setOpen(true);
        return;
      }
      if (filtered.length === 1) {
        commit(filtered[0].value);
        return;
      }
      const exact = filtered.filter((o) => fold(o.label) === fold(query));
      if (exact.length === 1) {
        commit(exact[0].value);
        return;
      }
      if (filtered[active]) commit(filtered[active].value);
    }
  }

  return (
    <div
      className={`searchable-select${open ? " is-open" : ""}${className ? ` ${className}` : ""}`}
      ref={rootRef}
    >
      <input type="hidden" name={name} value={value} required={required && !value} />
      <input
        ref={inputRef}
        id={id}
        type="text"
        role="combobox"
        aria-expanded={open}
        aria-controls={listId}
        aria-autocomplete="list"
        autoComplete="off"
        disabled={disabled}
        required={required && !value}
        placeholder={placeholder}
        value={open ? query : selectedLabel}
        onFocus={() => {
          setQuery(selectedLabel);
          setOpen(true);
          setActive(0);
        }}
        onClick={() => setOpen(true)}
        onChange={(e) => onInput(e.target.value)}
        onKeyDown={onKeyDown}
      />
      <button
        type="button"
        className="searchable-select-toggle"
        tabIndex={-1}
        disabled={disabled}
        aria-label="Ouvrir la liste"
        onClick={() => {
          if (open) {
            setOpen(false);
            setQuery(selectedLabel);
          } else {
            inputRef.current?.focus();
            setOpen(true);
          }
        }}
      >
        ▾
      </button>
      {open && !disabled && (
        <ul id={listId} role="listbox" className="searchable-select-menu">
          {filtered.length === 0 ? (
            <li className="is-empty">Aucun résultat</li>
          ) : (
            filtered.map((opt, index) => (
              <li key={`${opt.value}-${opt.label}`}>
                <button
                  type="button"
                  role="option"
                  aria-selected={opt.value === value}
                  className={
                    index === active || opt.value === value ? "is-active" : undefined
                  }
                  onMouseEnter={() => setActive(index)}
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => commit(opt.value)}
                >
                  {opt.label}
                </button>
              </li>
            ))
          )}
        </ul>
      )}
    </div>
  );
}
