import {
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type CSSProperties,
  type KeyboardEvent,
} from "react";
import { createPortal } from "react-dom";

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
  /** Message si la liste options est vide (ex. villes hors périmètre). */
  noOptionsLabel?: string;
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
 * Menu en portal `position: fixed` pour ne pas être coupé par overflow des drawers.
 */
export function SearchableSelect({
  value,
  onChange,
  options,
  placeholder = "Taper pour rechercher…",
  allowEmpty = false,
  emptyLabel = "—",
  noOptionsLabel = "Aucune option disponible",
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
  const menuRef = useRef<HTMLUListElement>(null);
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const [active, setActive] = useState(0);
  /** true dès que l’utilisateur a modifié le texte (sinon on affiche toute la liste). */
  const [typing, setTyping] = useState(false);
  const [menuStyle, setMenuStyle] = useState<CSSProperties>({});

  const selectedLabel = useMemo(() => {
    if (!value) return allowEmpty ? emptyLabel : "";
    return options.find((o) => o.value === value)?.label ?? value;
  }, [allowEmpty, emptyLabel, options, value]);

  const filtered = useMemo(() => {
    const base = allowEmpty
      ? [{ value: "", label: emptyLabel }, ...options]
      : options;
    if (!open || !typing) return base;
    return base.filter((o) => matches(o.label, query));
  }, [allowEmpty, emptyLabel, open, options, query, typing]);

  useEffect(() => {
    if (!open) {
      setQuery(selectedLabel);
      setTyping(false);
    }
  }, [open, selectedLabel]);

  useLayoutEffect(() => {
    if (!open || !inputRef.current) return;
    function place() {
      const el = inputRef.current;
      if (!el) return;
      const r = el.getBoundingClientRect();
      const spaceBelow = window.innerHeight - r.bottom;
      const maxH = Math.min(224, Math.max(120, spaceBelow - 12));
      const openUp = spaceBelow < 160 && r.top > spaceBelow;
      setMenuStyle({
        position: "fixed",
        left: r.left,
        width: r.width,
        top: openUp ? undefined : r.bottom + 4,
        bottom: openUp ? window.innerHeight - r.top + 4 : undefined,
        maxHeight: openUp ? Math.min(224, r.top - 12) : maxH,
        zIndex: 80,
      });
    }
    place();
    window.addEventListener("resize", place);
    window.addEventListener("scroll", place, true);
    return () => {
      window.removeEventListener("resize", place);
      window.removeEventListener("scroll", place, true);
    };
  }, [open, filtered.length]);

  useEffect(() => {
    function onDoc(e: MouseEvent) {
      const t = e.target as Node;
      if (rootRef.current?.contains(t) || menuRef.current?.contains(t)) return;
      setOpen(false);
    }
    document.addEventListener("mousedown", onDoc);
    return () => document.removeEventListener("mousedown", onDoc);
  }, []);

  function selectAll() {
    const el = inputRef.current;
    if (!el) return;
    requestAnimationFrame(() => {
      el.select();
    });
  }

  function openMenu() {
    setQuery(selectedLabel);
    setTyping(false);
    setOpen(true);
    setActive(0);
    selectAll();
  }

  function commit(next: string) {
    onChange(next);
    const label =
      next === ""
        ? emptyLabel
        : options.find((o) => o.value === next)?.label ?? next;
    setQuery(label);
    setTyping(false);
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
    setTyping(true);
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
      setTyping(false);
      return;
    }
    if (e.key === "Enter") {
      e.preventDefault();
      if (!open) {
        openMenu();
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

  const emptyMsg =
    options.length === 0
      ? noOptionsLabel
      : filtered.length === 0
        ? "Aucun résultat"
        : null;

  const menu =
    open && !disabled
      ? createPortal(
          <ul
            id={listId}
            ref={menuRef}
            role="listbox"
            className="searchable-select-menu searchable-select-menu-fixed"
            style={menuStyle}
          >
            {emptyMsg ? (
              <li className="is-empty">{emptyMsg}</li>
            ) : (
              filtered.map((opt, index) => (
                <li key={`${opt.value}-${opt.label}`}>
                  <button
                    type="button"
                    role="option"
                    aria-selected={opt.value === value}
                    className={
                      index === active || opt.value === value
                        ? "is-active"
                        : undefined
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
          </ul>,
          document.body
        )
      : null;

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
        onFocus={openMenu}
        onClick={openMenu}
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
            setTyping(false);
          } else {
            inputRef.current?.focus();
            openMenu();
          }
        }}
      >
        ▾
      </button>
      {menu}
    </div>
  );
}
