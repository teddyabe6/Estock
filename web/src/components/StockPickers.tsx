"use client";

/**
 * Pickers shared by the pages that move stock: the Stock page's jobs, and a
 * purchase on the Purchases page.
 */

import { useEffect, useMemo, useState } from "react";

import { Field, Pick, PickList } from "@/components/ui";
import { api, type Product, type StockLocation } from "@/lib/api";
import { quantity } from "@/lib/format";
import { nameOf } from "@/lib/goods";
import { useSession } from "@/lib/session";
import { tr } from "@/lib/i18n";

/** The shop's stock locations, the main branch's first so it is the default. */
export function useLocations() {
  const { session } = useSession();
  const [locations, setLocations] = useState<StockLocation[]>([]);
  useEffect(() => {
    api.locations().then(setLocations).catch(() => setLocations([]));
  }, []);
  // The business's main branch first, so it is the default everywhere below.
  const mainBranch = session?.branches.find((b) => b.is_default)?.id;
  return useMemo(
    () =>
      [...locations].sort((a, b) => {
        if (a.branch_id === mainBranch && b.branch_id !== mainBranch) return -1;
        if (b.branch_id === mainBranch && a.branch_id !== mainBranch) return 1;
        return a.name.localeCompare(b.name);
      }),
    [locations, mainBranch],
  );
}

export function ProductPicker({
  onPick,
  label = tr("Find a product"),
}: {
  onPick: (product: Product) => void;
  label?: string;
}) {
  const [search, setSearch] = useState("");
  const [results, setResults] = useState<Product[]>([]);

  useEffect(() => {
    setResults([]);
    if (!search.trim()) return;
    let stale = false;
    const timer = setTimeout(() => {
      api
        .products({ q: search, limit: 8 })
        .then((page) => {
          if (!stale) setResults(page.items);
        })
        .catch(() => setResults([]));
    }, 200);
    return () => {
      stale = true;
      clearTimeout(timer);
    };
  }, [search]);

  function take(product: Product) {
    onPick(product);
    setSearch("");
    setResults([]);
  }

  return (
    <div>
      <Field label={label} hint={tr("name, SKU or barcode")}>
        <input
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          onKeyDown={(e) => {
            // A scanner types fast and finishes with Enter, and Enter in a
            // search box should never submit the form around it.
            if (e.key !== "Enter") return;
            e.preventDefault();
            if (results[0]) take(results[0]);
          }}
          placeholder={tr("Start typing…")}
        />
      </Field>
      {results.length > 0 && (
        <PickList>
          {results.map((product) => (
            <Pick
              key={product.id}
              onPick={() => take(product)}
              name={nameOf(product)}
              meta={
                product.track_stock
                  ? `· ${tr("{quantity} on hand", { quantity: quantity(product.quantity_on_hand) })}`
                  : `· ${tr("not stocked")}`
              }
            />
          ))}
        </PickList>
      )}
    </div>
  );
}
