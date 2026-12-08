"use client";

/**
 * The packs a product also comes in: soap by the carton of 24 as well as by
 * the bar, sugar by the 50 kg sack as well as by the kilo.  The till sells a
 * pack whole at one click, a delivery can be counted in them, and stock stays
 * counted in the product's own unit.  The same as the phone's product form.
 */

import { Alert } from "@/components/ui";
import type { Pack, PackIn } from "@/lib/api";
import { money, unitLabel } from "@/lib/format";
import { tr } from "@/lib/i18n";
import { lineTotal, packWord } from "@/lib/units";

/** A pack as it is being typed. */
export type PackDraft = {
  id?: string;
  name: string;
  units: string;
  selling_price: string;
  barcode: string;
};

const PACK_WORDS = ["carton", "pack", "dozen", "sack", "box"] as const;

export function draftsOf(packs: Pack[] | undefined): PackDraft[] {
  return (packs ?? []).map((pack) => ({
    id: pack.id,
    name: pack.name,
    units: String(Number(pack.units)),
    selling_price: pack.selling_price ? String(Number(pack.selling_price)) : "",
    barcode: pack.barcode ?? "",
  }));
}

function empty(draft: PackDraft): boolean {
  return !draft.name.trim() && !draft.units.trim() && !draft.selling_price.trim() && !draft.barcode.trim();
}

/** The packs as the server takes them: every one typed into, in order. */
export function packsToSend(drafts: PackDraft[]): PackIn[] {
  return drafts
    .filter((draft) => !empty(draft))
    .map((draft) => ({
      ...(draft.id ? { id: draft.id } : {}),
      name: draft.name.trim(),
      units: draft.units.trim(),
      selling_price: draft.selling_price.trim() || null,
      barcode: draft.barcode.trim() || null,
    }));
}

/** What is wrong with the packs typed, in words, or null when nothing is. */
export function packProblem(drafts: PackDraft[]): string | null {
  for (const draft of drafts) {
    if (empty(draft)) continue;
    const name = draft.name.trim();
    if (!name) return tr("Give each pack a name");
    const units = Number(draft.units);
    if (!draft.units.trim() || !Number.isFinite(units) || units <= 0) {
      return tr("Say how many are in one {name}", { name });
    }
    const price = draft.selling_price.trim();
    if (price && !(Number(price) >= 0)) return tr("Check the numbers");
  }
  return null;
}

export function PacksEditor({
  drafts,
  onChange,
  unit,
  piecePrice,
  currency,
}: {
  drafts: PackDraft[];
  onChange: (drafts: PackDraft[]) => void;
  /** The product's own unit, which a pack holds so many of. */
  unit: string;
  /** The price of one of the product's own unit, for a pack with none of its own. */
  piecePrice: number | null;
  currency: string;
}) {
  const change = (index: number, patch: Partial<PackDraft>) =>
    onChange(drafts.map((draft, at) => (at === index ? { ...draft, ...patch } : draft)));
  const problem = packProblem(drafts);

  return (
    <div className="card">
      <div className="card-title">{tr("Packs")}</div>
      <p className="muted" style={{ marginTop: 0 }}>
        {tr("A carton or a sack of it, bought or sold whole.")}
      </p>
      {drafts.map((draft, index) => {
        const units = Number(draft.units);
        const fromPieces =
          piecePrice !== null && piecePrice > 0 && units > 0 ? money(lineTotal(units, piecePrice), currency) : "";
        return (
          <div key={draft.id ?? `new-${index}`} className="pack-row">
            <div className="grid">
              <label className="field">
                <span>{tr("Pack name")}</span>
                <input
                  value={draft.name}
                  list="pack-words"
                  placeholder={packWord("carton")}
                  onChange={(e) => change(index, { name: e.target.value })}
                />
              </label>
              <label className="field">
                <span>
                  {tr("How many in one?")} <em className="hint">{unitLabel(unit)}</em>
                </span>
                <input
                  value={draft.units}
                  inputMode="decimal"
                  onChange={(e) => change(index, { units: e.target.value })}
                />
              </label>
              <label className="field">
                <span>
                  {tr("Price of one")} <em className="hint">{tr("optional")}</em>
                </span>
                <input
                  value={draft.selling_price}
                  inputMode="decimal"
                  // Without a price of its own it sells for its pieces'.
                  placeholder={fromPieces}
                  onChange={(e) => change(index, { selling_price: e.target.value })}
                />
              </label>
              <label className="field">
                <span>
                  {tr("Barcode of the pack")} <em className="hint">{tr("optional")}</em>
                </span>
                <input value={draft.barcode} onChange={(e) => change(index, { barcode: e.target.value })} />
              </label>
            </div>
            <button
              type="button"
              className="link"
              onClick={() => onChange(drafts.filter((_, at) => at !== index))}
            >
              {tr("Remove")}
            </button>
          </div>
        );
      })}
      <Alert kind="warn">{problem}</Alert>
      <button
        type="button"
        className="secondary"
        onClick={() => onChange([...drafts, { name: "", units: "", selling_price: "", barcode: "" }])}
      >
        {tr("Add a pack")}
      </button>
      <datalist id="pack-words">
        {PACK_WORDS.map((word) => (
          <option key={word} value={packWord(word)} />
        ))}
      </datalist>
    </div>
  );
}

/** Units a small shop sells by, offered as the unit is typed. */
export const UNITS = ["pcs", "kg", "g", "litre", "ml", "m", "bag", "box", "bottle", "sack", "pack", "carton", "dozen", "pair", "roll"];

/** The unit choices, each said in the page's language beside what is stored. */
export function UnitOptions() {
  return (
    <datalist id="unit-names">
      {UNITS.map((unit) => (
        <option key={unit} value={unit}>
          {unitLabel(unit)}
        </option>
      ))}
    </datalist>
  );
}
