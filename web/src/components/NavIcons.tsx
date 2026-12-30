/**
 * The icons for the phone's bottom tab bar, the sidebar and the guide.
 *
 * Drawn here rather than pulled from an icon package: a few small outlines do
 * not justify a dependency, and a bar that waits on a sprite or an icon font
 * shows its labels jumping about on a slow connection — which is most of them.
 *
 * Each one is a 24×24 stroke in currentColor, so the tab the visitor is on
 * needs no second copy of the icon in the brand colour.
 */

import type { ReactNode } from "react";

export type NavIconName =
  | "home"
  | "sales"
  | "products"
  | "stock"
  | "shop"
  | "reports"
  | "more"
  | "customers"
  | "credit"
  | "bell"
  | "settings"
  | "plus"
  | "purchases"
  | "expenses"
  | "cash"
  | "guide"
  | "computer"
  | "phone"
  | "message"
  | "offline"
  | "lock"
  | "team"
  | "count"
  | "five"
  | "basket"
  | "search"
  | "tip"
  | "careful"
  | "back"
  | "next"
  | "moon"
  | "eye"
  | "clock"
  | "check"
  | "right"
  | "look"
  | "info"
  | "unknown"
  | "waiting"
  | "send"
  | "world"
  | "price"
  | "pencil"
  | "pause";

const PATHS: Record<NavIconName, ReactNode> = {
  home: (
    <>
      <path d="M3 10.6 12 3.4l9 7.2" />
      <path d="M5.4 9.4V20.6h13.2V9.4" />
      <path d="M10 20.6v-5.2h4v5.2" />
    </>
  ),
  // A receipt, torn off at the bottom.
  sales: (
    <>
      <path d="M6.5 3.4h11v17.2l-2.2-1.6-2.3 1.6-2.3-1.6-2.2 1.6V3.4Z" />
      <path d="M9.6 8.4h4.8M9.6 12h4.8" />
    </>
  ),
  products: (
    <>
      <path d="M20.5 12.4 12.4 20.5a1.6 1.6 0 0 1-2.3 0L3.5 13.9V3.5h10.4l6.6 6.6a1.6 1.6 0 0 1 0 2.3Z" />
      <circle cx="7.7" cy="7.7" r="1.2" />
    </>
  ),
  // A carton, seen from the corner.
  stock: (
    <>
      <path d="M12 3.6 20.4 8v8L12 20.4 3.6 16V8Z" />
      <path d="m3.6 8 8.4 4.4L20.4 8" />
      <path d="M12 12.4v8" />
    </>
  ),
  // A shopfront under its awning.
  shop: (
    <>
      <path d="M3.8 9.2h16.4l-1.3-5.4H5.1L3.8 9.2Z" />
      <path d="M5.4 9.2v11.4h13.2V9.2" />
      <path d="M10 20.6v-5.4h4v5.4" />
    </>
  ),
  reports: <path d="M5.4 20.6V11M12 20.6V4.4M18.6 20.6v-6.4" />,
  // Two people, one behind the other.
  customers: (
    <>
      <circle cx="9.4" cy="8.4" r="3.4" />
      <path d="M3.4 19.8c.6-3.4 3-5.4 6-5.4s5.4 2 6 5.4" />
      <path d="M15.6 5.2a3.2 3.2 0 0 1 0 6.2M17.8 14.6c1.6.7 2.6 2.4 2.9 5.2" />
    </>
  ),
  // A wallet, the money owed folded inside it.
  credit: (
    <>
      <path d="M4 7.4h14.6a1.8 1.8 0 0 1 1.8 1.8v9.6a1.8 1.8 0 0 1-1.8 1.8H5.8A1.8 1.8 0 0 1 4 18.8V7.4Z" />
      <path d="M4 7.4 15.6 3.8l1 3.6" />
      <path d="M16 14.2h2.2" />
    </>
  ),
  bell: (
    <>
      <path d="M6.2 16.6V11a5.8 5.8 0 0 1 11.6 0v5.6l1.6 1.8H4.6l1.6-1.8Z" />
      <path d="M10 20.6a2.2 2.2 0 0 0 4 0" />
    </>
  ),
  settings: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="M12 2.8v2.6M12 18.6v2.6M21.2 12h-2.6M5.4 12H2.8M18.5 5.5l-1.8 1.8M7.3 16.7l-1.8 1.8M18.5 18.5l-1.8-1.8M7.3 7.3 5.5 5.5" />
    </>
  ),
  plus: <path d="M12 5v14M5 12h14" />,
  // A delivery truck: goods bought, on their way to the shelf.
  purchases: (
    <>
      <path d="M2.8 6.2h10.8v10.4H2.8Z" />
      <path d="M13.6 9.6h3.9l2.9 3.4v3.6h-6.8" />
      <circle cx="7" cy="17.6" r="1.6" />
      <circle cx="17" cy="17.6" r="1.6" />
    </>
  ),
  // A banknote going out: money spent that bought no stock.
  expenses: (
    <>
      <path d="M3.2 7.4h17.6v10.2H3.2Z" />
      <circle cx="12" cy="12.5" r="2.4" />
      <path d="M6.2 10.2v4.6M17.8 10.2v4.6" />
    </>
  ),
  // A till drawer, open: the money counted at the end of the day.
  cash: (
    <>
      <path d="M3.2 10.4h17.6v8.4H3.2Z" />
      <path d="M5.4 10.4 7 5.6h10l1.6 4.8" />
      <path d="M9.4 14.6h5.2" />
    </>
  ),
  // An open book: how to use Suqe.
  guide: (
    <>
      <path d="M12 6.4C10.2 5 7.4 4.4 3.6 4.6v13.2c3.8-.2 6.6.4 8.4 1.8 1.8-1.4 4.6-2 8.4-1.8V4.6C16.6 4.4 13.8 5 12 6.4Z" />
      <path d="M12 6.4v13.2" />
    </>
  ),
  computer: (
    <>
      <path d="M3.4 4.8h17.2v11.4H3.4Z" />
      <path d="M8.6 20h6.8M12 16.2V20" />
    </>
  ),
  phone: (
    <>
      <path d="M7.2 2.8h9.6v18.4H7.2Z" />
      <path d="M10.8 18.2h2.4" />
    </>
  ),
  // The bank's message, that the money is in.
  message: (
    <>
      <path d="M3.6 4.8h16.8v11.6h-9.2L6.8 20.4v-4H3.6Z" />
      <path d="m8.6 10.8 2.4 2.4 4.4-4.8" />
    </>
  ),
  // A cloud, crossed out: no internet.
  offline: (
    <>
      <path d="M7.2 18.4h9.6a3.9 3.9 0 0 0 1.4-7.5A6 6 0 0 0 7 9.3a4.6 4.6 0 0 0 .2 9.1Z" />
      <path d="m4 4 16 16" />
    </>
  ),
  lock: (
    <>
      <path d="M5.6 10.6h12.8v9.6H5.6Z" />
      <path d="M8.2 10.6V7.8a3.8 3.8 0 0 1 7.6 0v2.8" />
      <path d="M12 14.4v2.2" />
    </>
  ),
  // A worker's badge.
  team: (
    <>
      <path d="M5 6.2h14v14H5Z" />
      <path d="M9.6 3.6h4.8v2.6H9.6Z" />
      <circle cx="12" cy="11.6" r="2" />
      <path d="M8.6 17.4c.5-1.9 1.8-2.8 3.4-2.8s2.9.9 3.4 2.8" />
    </>
  ),
  // A list on a board, ticked off.
  count: (
    <>
      <path d="M5.6 5.4h12.8v15H5.6Z" />
      <path d="M9.4 3.4h5.2v3.4H9.4Z" />
      <path d="m9 13.6 2.2 2.2 4-4.2" />
    </>
  ),
  // Five of the shop's goods.
  five: (
    <>
      <path d="M4 4h16v16H4Z" />
      <path d="M14.4 7.8H10v3.7c2.7-.8 4.7.2 4.7 2.3s-2.4 3.1-5 1.8" />
    </>
  ),
  basket: (
    <>
      <path d="M3.4 9.4h17.2l-1.8 10.4H5.2L3.4 9.4Z" />
      <path d="m8.2 9.4 2.6-5M15.8 9.4l-2.6-5" />
    </>
  ),
  search: (
    <>
      <circle cx="10.8" cy="10.8" r="6.4" />
      <path d="m15.6 15.6 4.8 4.8" />
    </>
  ),
  tip: (
    <>
      <path d="M9.4 17.2c-.2-1.6-2.6-3-2.6-6.2a5.2 5.2 0 0 1 10.4 0c0 3.2-2.4 4.6-2.6 6.2Z" />
      <path d="M9.8 20.4h4.4" />
    </>
  ),
  careful: (
    <>
      <path d="M12 4 21 19.6H3L12 4Z" />
      <path d="M12 10v4.4M12 17v.2" />
    </>
  ),
  back: <path d="m14.4 5.6-6.4 6.4 6.4 6.4" />,
  next: <path d="m9.6 5.6 6.4 6.4-6.4 6.4" />,
  // The evening: how the day went.
  moon: <path d="M20 14.2A8.4 8.4 0 0 1 9.8 4 8.4 8.4 0 1 0 20 14.2Z" />,
  eye: (
    <>
      <path d="M2.8 12C5 7.9 8.3 5.8 12 5.8s7 2.1 9.2 6.2c-2.2 4.1-5.5 6.2-9.2 6.2S5 16.1 2.8 12Z" />
      <circle cx="12" cy="12" r="2.8" />
    </>
  ),
  clock: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="M12 7.2V12l3.2 2" />
    </>
  ),
  check: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="m8.2 12.2 2.6 2.6 5-5.4" />
    </>
  ),
  right: <path d="m5.6 12.6 4.2 4.2 8.6-9.2" />,
  look: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="M12 7.6v5.2M12 16.2v.2" />
    </>
  ),
  info: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="M12 11.2v5.2M12 7.8v.2" />
    </>
  ),
  // Not looked at, so nobody can say.
  unknown: <circle cx="12" cy="12" r="7.6" />,
  // An hourglass: somebody waits.
  waiting: (
    <>
      <path d="M6.6 3.6h10.8M6.6 20.4h10.8" />
      <path d="M7.8 3.6v3.2c0 2.6 4.2 3.8 4.2 5.2s-4.2 2.6-4.2 5.2v3.2M16.2 3.6v3.2c0 2.6-4.2 3.8-4.2 5.2s4.2 2.6 4.2 5.2v3.2" />
    </>
  ),
  // Telegram's paper plane.
  send: <path d="M20.8 4 3.4 10.8l5.8 2.2M20.8 4l-3 15.2-8.6-6.2M20.8 4 9.2 13v6l3.2-3.6" />,
  // A price tag, and the price on it going up.
  price: (
    <>
      <path d="M12.2 20.6 3.4 11.8V3.6h8.2l8.8 8.8a1.6 1.6 0 0 1 0 2.2l-6 6a1.6 1.6 0 0 1-2.2 0Z" />
      <path d="m9.4 13.4 4.2-4.2M10.4 9.2h3.2v3.2" />
    </>
  ),
  pencil: (
    <>
      <path d="M4.4 19.6 5.6 15 16 4.6a1.6 1.6 0 0 1 2.2 0l1.2 1.2a1.6 1.6 0 0 1 0 2.2L9 18.4Z" />
      <path d="m14 6.6 3.4 3.4" />
    </>
  ),
  pause: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="M9.9 9v6M14.1 9v6" />
    </>
  ),
  world: (
    <>
      <circle cx="12" cy="12" r="8.6" />
      <path d="M3.4 12h17.2M12 3.4c2.4 2.4 3.6 5.3 3.6 8.6s-1.2 6.2-3.6 8.6c-2.4-2.4-3.6-5.3-3.6-8.6S9.6 5.8 12 3.4Z" />
    </>
  ),
  more: (
    <>
      <circle cx="5.2" cy="12" r="1.5" fill="currentColor" stroke="none" />
      <circle cx="12" cy="12" r="1.5" fill="currentColor" stroke="none" />
      <circle cx="18.8" cy="12" r="1.5" fill="currentColor" stroke="none" />
    </>
  ),
};

export function NavIcon({ name }: { name: NavIconName }) {
  return (
    <svg
      viewBox="0 0 24 24"
      width="24"
      height="24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.7"
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
    >
      {PATHS[name]}
    </svg>
  );
}
