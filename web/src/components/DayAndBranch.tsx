"use client";

/**
 * Which day, and which branch: the question at the top of the pages a day is
 * closed with.
 */

import { usePathname, useSearchParams } from "next/navigation";

import { EthiopianDay, Field } from "@/components/ui";
import { tr } from "@/lib/i18n";

/**
 * The day and branch asked for, which stand in the address: coming back to the
 * page from one it leads to, it still shows the day that was chosen. An empty
 * day is the shop's today, which the server knows.
 */
export function useDayAndBranch(): {
  day: string;
  branchId: string;
  /** What stands behind the "?" of a page about the same day and branch. */
  asked: string;
  turnTo: (change: { day?: string; branch?: string }) => void;
} {
  const pathname = usePathname();
  const params = useSearchParams();
  const asked = params.toString();

  function turnTo(change: { day?: string; branch?: string }) {
    const next = new URLSearchParams(asked);
    for (const [name, value] of Object.entries(change)) {
      if (value) next.set(name, value);
      else next.delete(name);
    }
    const said = next.toString();
    window.history.replaceState(null, "", said ? `${pathname}?${said}` : pathname);
  }

  return { day: params.get("day") ?? "", branchId: params.get("branch") ?? "", asked, turnTo };
}

export function DayAndBranch({
  day,
  today,
  branchId,
  branches,
  onTurn,
}: {
  /** The day shown. Left out where only today may be seen. */
  day?: string;
  today?: string;
  branchId: string;
  branches: Array<{ id: string; name: string }>;
  onTurn: (change: { day?: string; branch?: string }) => void;
}) {
  return (
    <div className="card">
      <div className="grid">
        {day !== undefined && (
          <Field label={tr("Day")}>
            <input
              type="date"
              value={day}
              max={today || undefined}
              onChange={(event) => {
                const chosen = event.target.value;
                if (chosen && chosen !== day) onTurn({ day: chosen });
              }}
              aria-label={tr("Day")}
            />
            <EthiopianDay value={day} />
          </Field>
        )}
        {branches.length > 1 && (
          <Field label={tr("Branch")}>
            <select value={branchId} onChange={(event) => onTurn({ branch: event.target.value })}>
              <option value="">{tr("All branches")}</option>
              {branches.map((branch) => (
                <option key={branch.id} value={branch.id}>
                  {branch.name}
                </option>
              ))}
            </select>
          </Field>
        )}
      </div>
    </div>
  );
}
