// Which tools the hero's panel shows, and which tab is open. Mirrors the app's ToolboxModel:
// a category with no tool left loses its tab, and the open tab falls back on the first one left.
import { useState } from "react";
import { DEMO_RECENTS, TOOLS, tool, type Category, type Tool } from "@/content";

export const CATEGORIES: { id: Category; title: string; color: string }[] = [
  { id: "capture", title: "Capture", color: "var(--cat-capture)" },
  { id: "pick", title: "Pick", color: "var(--cat-pick)" },
  { id: "media", title: "Media", color: "var(--cat-media)" },
  { id: "system", title: "System", color: "var(--cat-system)" },
];

export type Tab = "recent" | Category;

const WORDS = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten",
  "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen", "Seventeen", "Eighteen", "Nineteen", "Twenty"];

/** The count as the headline writes it: "No", "One" … "Twenty", then digits. */
export const countWord = (n: number) => WORDS[n] ?? String(n);

export interface Toolbox {
  hidden: ReadonlySet<string>;
  visible: Tool[];
  tabs: Tab[];
  tab: Tab;
  setTab(t: Tab): void;
  isShown(id: string): boolean;
  /** `follow` opens the tool's tab, to show where the change happens. Off when the click is in the panel. */
  setShown(id: string, shown: boolean, follow?: boolean): void;
  tilesFor(t: Tab): Tool[];
}

/** Every tool shown, `startTab` open (Capture, as in the app's first launch). */
export function useToolbox(startTab: Tab = "capture"): Toolbox {
  const [hidden, setHidden] = useState<ReadonlySet<string>>(() => new Set());
  const [wanted, setTab] = useState<Tab>(startTab);

  const visible = TOOLS.filter((t) => !hidden.has(t.id));
  const categories = CATEGORIES.filter((c) => visible.some((t) => t.category === c.id)).map((c) => c.id);
  const tabs: Tab[] = visible.length ? ["recent", ...categories] : [];
  const tab: Tab = tabs.includes(wanted) ? wanted : (categories[0] ?? "recent");

  const tilesFor = (t: Tab) =>
    t === "recent"
      ? DEMO_RECENTS.map(tool).filter((x) => !hidden.has(x.id))
      : visible.filter((x) => x.category === t);

  const setShown = (id: string, shown: boolean, follow = true) => {
    setHidden((prev) => {
      const next = new Set(prev);
      if (shown) next.delete(id); else next.add(id);
      return next;
    });
    if (follow) setTab(tool(id).category);
  };

  return { hidden, visible, tabs, tab, setTab, isShown: (id) => !hidden.has(id), setShown, tilesFor };
}

// Heights of the fake panel and screen, in CSS pixels at scale 1. The screen is sized once for
// the biggest category, so adding or removing tools never moves the page around it.
export const PANEL_TOP = 34;
const PANEL_COLUMNS = 3;

export const panelHeight = (rows: number) => 147 + rows * 98;

export const mostRows = (tools: Tool[] = TOOLS) =>
  Math.max(...CATEGORIES.map((c) => Math.ceil(tools.filter((t) => t.category === c.id).length / PANEL_COLUMNS)));

export const screenHeight = (panelScale = 1) =>
  PANEL_TOP + Math.ceil(panelHeight(mostRows()) * panelScale) + 42;
