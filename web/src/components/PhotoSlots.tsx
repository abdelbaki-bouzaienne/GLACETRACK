import { FileUpload } from "./FileUpload";

export type PhotoSlot = { categorie: string; label: string };

type Props = {
  link: Record<string, string>;
  slots: PhotoSlot[];
  readOnly?: boolean;
};

/** Emplacements photo typés (façade, intérieur, conservateur, plaque, avant/après…). */
export function PhotoSlots({ link, slots, readOnly }: Props) {
  return (
    <div className="photo-slots">
      {slots.map((s) => (
        <div key={s.categorie} className="photo-slot">
          <h5>{s.label}</h5>
          <FileUpload
            categorie={s.categorie}
            link={link}
            label={`Ajouter — ${s.label}`}
            readOnly={readOnly}
          />
        </div>
      ))}
    </div>
  );
}

export const SLOTS_PDV: PhotoSlot[] = [
  { categorie: "FACADE", label: "Façade" },
  { categorie: "INTERIEUR", label: "Vue intérieure" },
  { categorie: "CONTRAT", label: "Scan contrat" },
];

export const SLOTS_FRIGO: PhotoSlot[] = [
  { categorie: "EMPLACEMENT", label: "Emplacement conservateur" },
  { categorie: "REFRIGERATEUR", label: "Vue du conservateur" },
  { categorie: "PLAQUE", label: "Plaque signalétique" },
];

export const SLOTS_RECLAMATION: PhotoSlot[] = [
  { categorie: "REPARATION", label: "Photo panne" },
  { categorie: "REFRIGERATEUR", label: "Vue conservateur concerné" },
];

export const SLOTS_INTERVENTION: PhotoSlot[] = [
  { categorie: "AVANT", label: "Photo avant" },
  { categorie: "APRES", label: "Photo après" },
  { categorie: "PLAQUE", label: "Plaque / pièce" },
];
