import { useMemo, useState } from "react";

export type AgendaEvent = {
  id: string;
  date: string; // YYYY-MM-DD
  title: string;
  subtitle?: string;
  statut: string;
};

type Props = {
  events: AgendaEvent[];
  onSelect?: (id: string) => void;
  emptyHint?: string;
};

const WEEKDAYS = ["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"];

function statutTone(statut: string): string {
  const s = statut.toUpperCase();
  if (s.includes("REALIS") || s.includes("TERMIN") || s === "RESOLUE" || s === "CLOTUREE") {
    return "ok";
  }
  if (s.includes("COURS") || s.includes("VALID")) return "warn";
  if (s.includes("ANNUL") || s.includes("PANNE") || s.includes("HORS")) return "bad";
  if (s.includes("PLANIF")) return "plan";
  return "muted";
}

function startOfMonth(d: Date): Date {
  return new Date(d.getFullYear(), d.getMonth(), 1);
}

function addMonths(d: Date, n: number): Date {
  return new Date(d.getFullYear(), d.getMonth() + n, 1);
}

function ymd(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
}

function monthLabel(d: Date): string {
  return d.toLocaleDateString("fr-TN", { month: "long", year: "numeric" });
}

/** Lundi = 0 … Dimanche = 6 */
function mondayIndex(d: Date): number {
  return (d.getDay() + 6) % 7;
}

export function StatusAgenda({ events, onSelect, emptyHint }: Props) {
  const [cursor, setCursor] = useState(() => startOfMonth(new Date()));

  const byDay = useMemo(() => {
    const map = new Map<string, AgendaEvent[]>();
    for (const ev of events) {
      const key = (ev.date ?? "").slice(0, 10);
      if (!key) continue;
      const list = map.get(key) ?? [];
      list.push(ev);
      map.set(key, list);
    }
    return map;
  }, [events]);

  const cells = useMemo(() => {
    const first = startOfMonth(cursor);
    const startPad = mondayIndex(first);
    const daysInMonth = new Date(cursor.getFullYear(), cursor.getMonth() + 1, 0).getDate();
    const total = Math.ceil((startPad + daysInMonth) / 7) * 7;
    const out: Array<{ date: Date | null; key: string }> = [];
    for (let i = 0; i < total; i++) {
      const dayNum = i - startPad + 1;
      if (dayNum < 1 || dayNum > daysInMonth) {
        out.push({ date: null, key: `pad-${i}` });
      } else {
        const d = new Date(cursor.getFullYear(), cursor.getMonth(), dayNum);
        out.push({ date: d, key: ymd(d) });
      }
    }
    return out;
  }, [cursor]);

  const today = ymd(new Date());
  const monthEvents = events.filter((e) => {
    const d = (e.date ?? "").slice(0, 10);
    return d.startsWith(
      `${cursor.getFullYear()}-${String(cursor.getMonth() + 1).padStart(2, "0")}`
    );
  });

  return (
    <div className="agenda">
      <div className="agenda-toolbar">
        <button
          type="button"
          className="btn-ghost"
          onClick={() => setCursor((c) => addMonths(c, -1))}
          aria-label="Mois précédent"
        >
          ‹
        </button>
        <h3 className="agenda-month">{monthLabel(cursor)}</h3>
        <button
          type="button"
          className="btn-ghost"
          onClick={() => setCursor((c) => addMonths(c, 1))}
          aria-label="Mois suivant"
        >
          ›
        </button>
        <button
          type="button"
          className="btn-text"
          onClick={() => setCursor(startOfMonth(new Date()))}
        >
          Aujourd’hui
        </button>
        <span className="muted agenda-count">
          {monthEvents.length} événement{monthEvents.length > 1 ? "s" : ""}
        </span>
      </div>

      <div className="agenda-legend">
        <span className="agenda-chip tone-plan">Planifié</span>
        <span className="agenda-chip tone-warn">En cours</span>
        <span className="agenda-chip tone-ok">Réalisé / terminé</span>
        <span className="agenda-chip tone-bad">Annulé</span>
      </div>

      <div className="agenda-grid" role="grid" aria-label="Agenda mensuel">
        {WEEKDAYS.map((d) => (
          <div key={d} className="agenda-weekday" role="columnheader">
            {d}
          </div>
        ))}
        {cells.map((cell) => {
          if (!cell.date) {
            return <div key={cell.key} className="agenda-cell pad" />;
          }
          const key = cell.key;
          const dayEvents = byDay.get(key) ?? [];
          const isToday = key === today;
          return (
            <div
              key={key}
              className={`agenda-cell${isToday ? " today" : ""}`}
              role="gridcell"
            >
              <div className="agenda-daynum">{cell.date.getDate()}</div>
              <ul className="agenda-events">
                {dayEvents.map((ev) => (
                  <li key={ev.id}>
                    <button
                      type="button"
                      className={`agenda-event tone-${statutTone(ev.statut)}`}
                      title={`${ev.title} · ${ev.statut}${ev.subtitle ? ` · ${ev.subtitle}` : ""}`}
                      onClick={() => onSelect?.(ev.id)}
                    >
                      <span className="agenda-event-title">{ev.title}</span>
                      {ev.subtitle ? (
                        <span className="agenda-event-sub">{ev.subtitle}</span>
                      ) : null}
                    </button>
                  </li>
                ))}
              </ul>
            </div>
          );
        })}
      </div>

      {monthEvents.length === 0 && (
        <p className="empty-hint padded">{emptyHint ?? "Aucun événement ce mois."}</p>
      )}
    </div>
  );
}
