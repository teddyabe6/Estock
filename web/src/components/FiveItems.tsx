"use client";

/** The way to the day's five items, and how they stand (docs/five-items.md). */

import { useEffect, useState } from "react";

import { WayCard } from "@/components/ui";
import { api, type Dashboard, type FiveItems } from "@/lib/api";
import { howTheyStand, sayLeft, seesFiveItems } from "@/lib/five-items";
import { tr } from "@/lib/i18n";
import { useSession } from "@/lib/session";
import { tillBranchOf } from "@/lib/till-branch";

/** The hour from which a shop begins to close its day. */
const EVENING = 17;

/**
 * On the first page: today's items, while they are not counted yet at the
 * branch this computer sells from. The server names only the branches where
 * this person counts them, and before the evening nobody is reminded to begin.
 */
export function FiveItemsWaiting({ data }: { data: Dashboard }) {
  const { session } = useSession();
  const here = (session?.branches.length ?? 0) > 1 ? tillBranchOf(session)?.id : null;
  const row = (data.to_count ?? []).find((one) => !here || one.branch_id === here);
  if (!row || (!row.is_started && new Date().getHours() < EVENING)) return null;
  return (
    <WayCard
      href="/stock/five"
      icon="five"
      title={tr("Count five items")}
      tone="muted"
      lines={[row.is_started ? sayLeft(row.left) : tr("Two minutes a day. The app picks them.")]}
    />
  );
}

/**
 * How the day's items stand, on the page that closes the day. Nothing at all
 * while it cannot be asked: the day's figures stand without it.
 */
export function FiveItemsOfDay({ day, branchId }: { day: string; branchId: string }) {
  const { can, canWrite } = useSession();
  const sees = seesFiveItems(can, canWrite);
  const [data, setData] = useState<FiveItems | null>(null);

  useEffect(() => {
    if (!sees) return;
    let gone = false;
    api
      .fiveItems(day, branchId || undefined)
      .then((answer) => {
        if (!gone) setData(answer);
      })
      .catch(() => undefined);
    return () => {
      gone = true;
    };
  }, [day, branchId, sees]);

  const stand = data && howTheyStand(data);
  if (!stand) return null;
  return (
    <div style={{ marginTop: 16 }}>
      <WayCard
        href={`/stock/five?day=${day}&branch=${branchId || "all"}`}
        icon="five"
        title={tr("Count five items")}
        tone={stand.tone}
        lines={stand.lines}
      />
    </div>
  );
}
