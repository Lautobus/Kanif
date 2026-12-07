import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { AnimatePresence, motion, useReducedMotionConfig } from "motion/react";
import { GearGlyph } from "@/components/glyphs";
import { img, type Tool } from "@/content";
import { CATEGORIES, type Tab, type Toolbox } from "@/compose/toolbox";
import { spring } from "@/lib/springs";
import { cn } from "@/lib/utils";

// The app's PageSwapTiming (Sources/Kanif/KanifUI.swift): the page fades out, the panel takes the
// new page's height while the fade ends, the new page fades in.
const FADE_OUT = { duration: 0.12, ease: "easeOut" } as const;
const FADE_IN = { duration: 0.18, ease: "easeOut" } as const;
const RESIZE = { duration: 0.25, ease: "easeInOut" } as const;
const SWAP_AT_MS = 90; // fadeOut 0.12 − resizeLead 0.03
/** How long a tab switch takes until the new page shows (340 ms). */
export const PAGE_SWAP_MS = SWAP_AT_MS + RESIZE.duration * 1000;

const tabTitle = (t: Tab) => (t === "recent" ? "Recent" : CATEGORIES.find((c) => c.id === t)!.title);

/**
 * The app's PageSwap, as state: `visible` drops at once and `shownKey` takes the new key at
 * 90 ms. If `resizes(from, to)` says the panel changes height there, `resizing` goes on and the
 * page shows at 340 ms; otherwise it fades in at 90 ms. A new key mid-way cancels: if the page
 * is already hidden, the swap happens at once. When `isGone` says the page on screen has gone
 * (its tab disappeared), the new one shows at once, without a fade, as in the app.
 */
export function usePageSwap<K>(
  key: K,
  isGone?: (shown: K) => boolean,
  resizes: (from: K, to: K) => boolean = () => true,
) {
  const [state, setState] = useState({ shownKey: key, visible: true, resizing: false });
  const latest = useRef({ state, isGone, resizes });
  latest.current = { state, isGone, resizes };

  useEffect(() => {
    const settled = { shownKey: key, visible: true, resizing: false };
    const { state: now, isGone: gone } = latest.current;
    if (Object.is(key, now.shownKey) || gone?.(now.shownKey)) {
      setState((s) => (Object.is(s.shownKey, key) && s.visible && !s.resizing ? s : settled));
      return;
    }
    let show: ReturnType<typeof setTimeout> | undefined;
    const swap = () => {
      if (latest.current.resizes(latest.current.state.shownKey, key)) {
        setState({ shownKey: key, visible: false, resizing: true });
        show = setTimeout(() => setState(settled), RESIZE.duration * 1000);
      } else {
        setState(settled);
      }
    };
    let pause: ReturnType<typeof setTimeout> | undefined;
    if (now.visible) {
      setState((s) => ({ ...s, visible: false }));
      pause = setTimeout(swap, SWAP_AT_MS);
    } else {
      swap();
    }
    return () => {
      clearTimeout(pause);
      clearTimeout(show);
    };
  }, [key]);

  return state;
}

/**
 * The menu bar panel, made of the visitor's own choice of tools: tabs come and go with their
 * category. Same width (380 pt), gray head, text tabs, tiles and status line as the app
 * (Sources/Kanif/ToolsPanel.swift). Switching tabs runs the app's page swap; tiles that come and
 * go within a page pop in and out while the others make room (the site's own touch).
 *
 * `landing` keeps tiles invisible while their icon is still flying in, `highlight` lights one
 * tile, and `onRemove` makes each tile a button that takes its tool out of the panel.
 */
export function ComposePanel({ box, landing, highlight, onRemove, className }: {
  box: Toolbox;
  landing?: ReadonlySet<string>;
  highlight?: string;
  onRemove?: (id: string) => void;
  className?: string;
}) {
  const reduce = useReducedMotionConfig() ?? false;
  const tabRefs = useRef(new Map<Tab, HTMLButtonElement>());
  // The panel changes height when the next page has another number of rows (an empty page's
  // message is its own height); with Reduce Motion it never resizes, as in the app.
  const rows = (t: Tab) => {
    const n = box.tilesFor(t).length;
    return n ? Math.ceil(n / 3) : 0;
  };
  const swap = usePageSwap(box.tab, (shown) => !box.tabs.includes(shown), (from, to) => !reduce && rows(from) !== rows(to));
  // The page on screen: the one the swap shows, unless its tab is already gone.
  const page = box.tabs.includes(swap.shownKey) ? swap.shownKey : box.tab;
  const tiles = box.tilesFor(page);

  const onTabKey = (event: KeyboardEvent, index: number) => {
    const delta = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
    if (!delta) return;
    event.preventDefault();
    const next = box.tabs[(index + delta + box.tabs.length) % box.tabs.length];
    box.setTab(next);
    tabRefs.current.get(next)?.focus();
  };

  // The page area takes its content's height: over the swap's 250 ms when the page changes, with
  // the site's spring when tiles come and go, at once with Reduce Motion.
  const inner = useRef<HTMLDivElement>(null);
  const [height, setHeight] = useState<number | "auto">("auto");
  useLayoutEffect(() => {
    const el = inner.current;
    if (!el) return;
    const observer = new ResizeObserver(() => setHeight(el.offsetHeight));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  return (
    <div className={cn("w-[380px] select-none rounded-[12px] bg-white text-[#1d1d1f] mac-surface", className)}>
      <div className="rounded-t-[12px] bg-[#f8f8f8] px-4 pt-3.5">
        <div className="flex items-center justify-between">
          <span className="text-[15px] font-semibold">Kanif</span>
          <GearGlyph className="size-[18px] text-[#3a3d43]" />
        </div>
        <div role="tablist" aria-label="Panel tabs" className="mt-3 flex min-h-[22px] gap-x-5 pb-3">
          <AnimatePresence initial={false} mode="popLayout">
            {box.tabs.map((t, i) => {
              const active = box.tab === t;
              return (
                <motion.button
                  layout="position"
                  key={t}
                  ref={(el: HTMLButtonElement | null) => {
                    if (el) tabRefs.current.set(t, el); else tabRefs.current.delete(t);
                  }}
                  type="button"
                  role="tab"
                  id={`compose-tab-${t}`}
                  aria-selected={active}
                  aria-controls="compose-page"
                  tabIndex={active ? 0 : -1}
                  onClick={() => box.setTab(t)}
                  onKeyDown={(e) => onTabKey(e, i)}
                  initial={{ opacity: 0, y: -4 }}
                  animate={{ opacity: 1, y: 0, color: active ? "#1d1d1f" : "#8b8b90" }}
                  whileHover={active ? undefined : { color: "#1d1d1f" }}
                  exit={{ opacity: 0, transition: spring.moderate.exit }}
                  transition={{ ...spring.moderate, color: spring.fast }}
                  className="relative cursor-pointer rounded-[4px] text-[15px]"
                >
                  {/* The app's TabTitleButton: a hidden semibold copy sizes the tab, so tabs keep
                      their place when one opens; the title shows over it. */}
                  <span aria-hidden="true" className="invisible font-semibold">{tabTitle(t)}</span>
                  <span className={cn("absolute inset-0 text-center", active && "font-semibold")}>{tabTitle(t)}</span>
                </motion.button>
              );
            })}
          </AnimatePresence>
        </div>
      </div>
      <div className="h-px bg-black/10" />

      <motion.div
        id="compose-page"
        role="tabpanel"
        aria-labelledby={box.tabs.length ? `compose-tab-${page}` : undefined}
        aria-busy={!swap.visible}
        className="overflow-hidden"
        initial={false}
        animate={{ height }}
        transition={reduce ? { duration: 0 } : swap.resizing ? RESIZE : spring.slow}
      >
        <motion.div
          ref={inner}
          initial={false}
          animate={{ opacity: swap.visible ? 1 : 0 }}
          transition={swap.visible ? FADE_IN : FADE_OUT}
        >
          {!box.tabs.length ? (
            <p className="px-6 py-7 text-center text-[13px] text-[#8b8b90]">No tools in the panel.</p>
          ) : tiles.length ? (
            // Keyed by page, so a swap replaces the grid instead of popping every tile out.
            <div key={page} data-page={page} className="relative grid grid-cols-3 items-start gap-1 px-3 py-3">
              <AnimatePresence initial={false} mode="popLayout">
                {tiles.map((t) => (
                  <ComposeTile key={t.id} tool={t} landing={landing} lit={highlight === t.id} onRemove={onRemove} />
                ))}
              </AnimatePresence>
            </div>
          ) : (
            <p className="px-6 py-7 text-center text-[13px] text-[#8b8b90]">
              The tools you use show up here, most recent first.
            </p>
          )}
        </motion.div>
      </motion.div>

      <div className="h-px bg-black/10" />
      <div className="flex items-center justify-between px-4 py-2.5 text-[13px]">
        <span className="text-[#8b8b90]">Screenshots: Desktop</span>
        <span className="font-medium text-[#1d1d1f]">Show in Finder</span>
      </div>
    </div>
  );
}

function ComposeTile({ tool, landing, lit, onRemove }: {
  tool: Tool;
  landing?: ReadonlySet<string>;
  lit?: boolean;
  onRemove?: (id: string) => void;
}) {
  const state = tool.states?.[0];
  const Tile = onRemove ? motion.button : motion.div;
  const inFlight = landing?.has(tool.id) ?? false;
  return (
    <Tile
      layout
      data-tile={tool.id}
      {...(onRemove && {
        type: "button" as const,
        onClick: () => onRemove(tool.id),
        "aria-label": `Remove ${tool.name} from the panel`,
        title: `Remove ${tool.name}`,
      })}
      // A tile whose icon is flying in starts at full size, so the icon is measured where it lands.
      initial={{ opacity: 0, scale: inFlight ? 1 : 0.6 }}
      animate={{ opacity: inFlight ? 0 : 1, scale: 1 }}
      exit={{ opacity: 0, scale: 0.6 }}
      // The icon lands on its spot: the tile shows at once under it.
      transition={{ ...spring.moderate, layout: spring.slow, ...(landing && { opacity: { duration: 0 } }) }}
      className={cn(
        // The app's hover: 7 % of the label color, with no fade.
        "group relative flex flex-col items-center rounded-[10px] px-1 pb-2 pt-1.5 outline-offset-2",
        lit ? "bg-black/[0.07]" : "hover:bg-black/[0.07]",
        onRemove && "cursor-pointer",
      )}
    >
      <span className="relative">
        <img data-tile-icon src={img(`icons/${tool.id}.png`)} alt="" width={60} height={60} draggable={false} className="size-[60px]" />
        {/* The remove badge, as in macOS's edit modes: shown on hover and keyboard focus. */}
        {onRemove && (
          <span aria-hidden className="absolute -left-1 -top-1 flex size-[20px] scale-75 items-center justify-center rounded-full bg-[#6e6e73] text-white opacity-0 shadow-[0_1px_2px_rgb(0_0_0/0.3)] transition-[opacity,transform] duration-150 group-hover:scale-100 group-hover:opacity-100 group-focus-visible:scale-100 group-focus-visible:opacity-100">
            <svg viewBox="0 0 10 2" className="w-[9px]"><rect width="10" height="2" rx="1" fill="currentColor" /></svg>
          </span>
        )}
      </span>
      <span className="mt-0.5 text-center text-[13.5px] leading-[18px] tracking-[-0.005em]">{tool.name}</span>
      {state && <span className="text-[12.5px] leading-[16px] text-[#8b8b90]">{state}</span>}
    </Tile>
  );
}
