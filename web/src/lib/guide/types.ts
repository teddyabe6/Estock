/**
 * The guide: how to use Suqe, step by step, for the people of a shop.
 *
 * It is written here as plain data, the English and the Amharic side by side,
 * so a change to one is seen beside the other. Both are for somebody who left
 * school after grade 10: short sentences, everyday words, one thing at a time.
 *
 * Three marks are drawn, and nothing else:
 *
 *   [[Sales]]          a button or a heading in the app, in its own words —
 *                      [[ሽያጭ]] in the Amharic. The reader looks for exactly
 *                      that, so `npm run check:guide` fails on one the app
 *                      does not say.
 *   ((sell|Selling))   a link to another topic, by its address.
 *   {site}             where this site is, for a computer's address bar.
 *
 * The pictures come from the real app (scripts/guide/README.md).
 */

import type { NavIconName } from "@/components/NavIcons";

export type Text = { en: string; am: string };

/** Who a topic is for: what each role may do is decided on the server. */
export type Who = "everyone" | "sells" | "stock" | "manager" | "owner";

/** One thing to do or to know, with the picture that shows it. */
export type Line = Text & { shot?: string };

export type Part = {
  /** Left out where a topic is one thing. */
  title?: Text;
  /** Said before the steps. */
  intro?: Text;
  /** To be done in this order, so they are numbered. */
  steps?: Line[];
  /** To be known, in no order. */
  points?: Line[];
  /** Something that saves time. */
  tip?: Text;
  /** Where money or records can be lost. */
  careful?: Text;
  /** What each kind of worker may do, as a table. */
  roles?: true;
};

export type Topic = {
  /** The end of its address: /guide/sell. The phone app links to some. */
  slug: string;
  icon: NavIconName;
  title: Text;
  /** One sentence: what this is, and why it is worth knowing. */
  lead: Text;
  who: Who;
  parts: Part[];
  /** What is different on a computer, or only there. */
  computer?: Text[];
  /** Where somebody reading this goes next. */
  next: string[];
  /** Other words people type when they are looking for it. */
  words?: string;
};

export type Group = { title: Text; topics: Topic[] };

export type Question = {
  ask: Text;
  answer: Text[];
  /** The topic that says more. */
  topic?: string;
};
