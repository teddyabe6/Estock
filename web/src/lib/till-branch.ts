/**
 * Where this computer sells from: the branch its goods come off the shelf of,
 * as it was last chosen at the till.
 */

import type { Branch, Session } from "@/lib/api";

/**
 * The branches this person may sell from: the open ones among their own. A
 * salesperson of one branch has one and is offered no other; the server
 * refuses any other all the same.
 */
export function tillBranchesOf(session: Session | null): Branch[] {
  return (session?.branches ?? []).filter((branch) => branch.is_active);
}

// The choice is kept in this browser for this person in this business only:
// whoever signs in next starts from their own.
const memoryKey = (session: Session) =>
  `estock.till.branch.v1.${session.tenant_id}.${session.user.id}`;

/** The branch this person last sold from in this browser, if any. */
export function rememberedBranch(session: Session | null): string | null {
  try {
    return session && window.localStorage.getItem(memoryKey(session));
  } catch {
    return null;
  }
}

export function rememberBranch(session: Session | null, branchId: string): void {
  try {
    if (session) window.localStorage.setItem(memoryKey(session), branchId);
  } catch {
    // Private mode or a full store: the choice lasts until the page closes.
  }
}

/**
 * The branch chosen, while it is still one of theirs and open; otherwise the
 * main branch, where it is one of theirs; otherwise their first. None with no
 * open branch, and then the server picks this person's own.
 */
export function tillBranchOf(
  session: Session | null,
  chosen: string | null = rememberedBranch(session),
): Branch | undefined {
  const branches = tillBranchesOf(session);
  return (
    branches.find((branch) => branch.id === chosen) ??
    branches.find((branch) => branch.is_default) ??
    branches[0]
  );
}
