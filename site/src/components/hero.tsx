import { useEffect, useRef, useState, type CSSProperties, type Ref } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, motion, useIsPresent, useReducedMotionConfig } from "motion/react";
import { Button } from "@/components/ui/button";
import { ComposePanel, PAGE_SWAP_MS } from "@/components/compose-panel";
import { MacScreen, PopoverArrow } from "@/components/mac-screen";
import { CATEGORIES, countWord, screenHeight, useToolbox, type Toolbox } from "@/compose/toolbox";
import { DOWNLOAD_URL, REPO_URL, TOOLS, VERSION, img, tool } from "@/content";
import { spring } from "@/lib/springs";
import { cn } from "@/lib/utils";

const enter = (i: number) => ({ "--i": i }) as CSSProperties;

/**
 * The top of the page: Kanif as a toolbox the visitor composes. Every tool starts in the panel,
 * as in the app; the tray beside the screen takes them out and puts them back, and so does a
 * click on a tile. The headline counts what is left.
 */
export function Hero() {
  const box = useToolbox();
  return (
    <section aria-labelledby="hero-title" className="mx-auto w-full max-w-[1160px] px-6 pb-20 pt-12 md:px-10 md:pb-24 md:pt-20">
      <Headline count={box.visible.length} />
      <p className="enter mt-6 max-w-[34em] text-[19px] leading-[1.5] text-ink-2 md:text-[20px]" style={enter(1)}>
        Capture and record the screen, pick text and colors, download and convert video and images, keep the Mac
        awake. Turn off what you don’t need: its tile leaves the panel, and its tab when nothing is left in it.
      </p>
      <div className="enter mt-8 flex flex-wrap items-center gap-3" style={enter(2)}>
        <Button asChild variant="primary" className="h-11 rounded-[10px] px-5 text-[16px] leading-6">
          <a href={DOWNLOAD_URL}>Download Kanif {VERSION}</a>
        </Button>
        <Button asChild variant="secondary" className="h-11 rounded-[10px] px-5 text-[16px] leading-6">
          <a href={REPO_URL}>View the source</a>
        </Button>
      </div>
      <p className="enter mt-5 text-[14px] text-muted-foreground" style={enter(3)}>
        Free and open source, for Macs with Apple silicon on macOS 14 or later.
      </p>
      <div className="enter mt-14 md:mt-16" style={enter(4)}>
        <TrayStage box={box} />
      </div>
    </section>
  );
}

/**
 * The count follows the tray. From 640px up the first line never wraps: its size follows the
 * width, so the longest count ("Seventeen tools in your menu bar.", 14.4 times the font size)
 * always fits and the headline keeps two lines whatever the count. Past twenty tools, a longer
 * word would need a smaller factor than 6.8cqi. On phones it breaks after "tools".
 */
function Headline({ count }: { count: number }) {
  const word = countWord(count);
  return (
    <div className="@container">
      <h1 id="hero-title" className="enter text-[38px] font-bold leading-[1.04] tracking-[-0.025em] sm:text-[length:min(68px,6.8cqi)]" style={enter(0)}>
        <span className="sm:whitespace-nowrap">
          <span className="relative inline-grid align-baseline">
            <AnimatePresence initial={false} mode="popLayout">
              <CountWord key={word} word={word} />
            </AnimatePresence>
          </span>{" "}
          {count === 1 ? "tool" : "tools"}
          <br className="sm:hidden" />
          {" "}in your menu bar.
        </span>
        <br />
        <span className="text-[#8b8d92]">Keep the ones you use.</span>
      </h1>
    </div>
  );
}

/** One count word. The word on its way out is hidden from assistive tech, so the title reads once. */
function CountWord({ word, ref }: { word: string; ref?: Ref<HTMLSpanElement> }) {
  const present = useIsPresent();
  return (
    <motion.span
      ref={ref}
      aria-hidden={present ? undefined : true}
      initial={{ opacity: 0, y: "0.35em", filter: "blur(6px)" }}
      animate={{ opacity: 1, y: 0, filter: "blur(0px)" }}
      exit={{ opacity: 0, y: "-0.35em", filter: "blur(6px)", transition: spring.slow.exit }}
      transition={spring.slow}
      className="col-start-1 row-start-1"
    >
      {word}
    </motion.span>
  );
}

// MARK: The tray beside the screen

interface Flight { key: number; id: string; dir: "in" | "out"; from: DOMRect; to: DOMRect }
interface Pending { id: string; dir: "in" | "out"; from: DOMRect; since: number }

const FLIGHT = { duration: 0.62, ease: [0.3, 0.7, 0.2, 1] } as const;
/** How long to wait for a tile to show in the panel before giving up on its flight. */
const LANDING_WAIT_MS = PAGE_SWAP_MS + 200;
let flightKey = 0;

function TrayStage({ box }: { box: Toolbox }) {
  const reduce = useReducedMotionConfig() ?? false;
  const [flights, setFlights] = useState<Flight[]>([]);
  const [pending, setPending] = useState<Pending | null>(null);
  // Tools to take out once their tab shows, each with its own timer.
  const deferred = useRef(new Map<string, ReturnType<typeof setTimeout>>());
  const panelRef = useRef<HTMLDivElement>(null);
  const trayRef = useRef<HTMLDivElement>(null);

  const tileIcon = (id: string) => panelRef.current?.querySelector(`[data-tile="${id}"] [data-tile-icon]`);
  // Where an icon put back lands: its tile on the tab that opens, not on the page fading out
  // (Recent can show the same tool).
  const landingIcon = (id: string) =>
    panelRef.current?.querySelector(`[data-page="${box.tab}"] [data-tile="${id}"] [data-tile-icon]`);
  const slotIcon = (id: string) => trayRef.current?.querySelector(`[data-slot="${id}"] [data-slot-icon]`);

  // Derived from the real state, so a quick second click can never leave a tile or slot blank:
  // a tile is landing only while its tool is in the panel and an icon is on its way to it, and a
  // slot waits empty only while its tool is out and its icon is on its way back.
  const landing = new Set(flights.filter((f) => f.dir === "in" && box.isShown(f.id)).map((f) => f.id));
  if (pending?.dir === "in" && box.isShown(pending.id)) landing.add(pending.id);
  const returning = new Set(flights.filter((f) => f.dir === "out" && !box.isShown(f.id)).map((f) => f.id));
  if (pending?.dir === "out" && !box.isShown(pending.id)) returning.add(pending.id);

  // Once the page shows the change, measure where the icon lands and launch it. A tile on a tab
  // that is switching shows up a little later, so keep looking for a moment.
  useEffect(() => {
    if (!pending) return;
    let raf = 0;
    const look = () => {
      const target = pending.dir === "in" ? landingIcon(pending.id) : slotIcon(pending.id);
      if (target) {
        const to = target.getBoundingClientRect();
        setFlights((all) => [...all, { key: ++flightKey, id: pending.id, dir: pending.dir, from: pending.from, to }]);
        setPending(null);
      } else if (performance.now() - pending.since > LANDING_WAIT_MS) {
        setPending(null); // no flight: the tile simply shows
      } else {
        raf = requestAnimationFrame(look);
      }
    };
    raf = requestAnimationFrame(look);
    return () => cancelAnimationFrame(raf);
  }, [pending]);

  /**
   * Puts a tool in the panel or takes it out. From the tray (`follow`), the panel opens the tool's
   * tab to show where it happens; from the panel, it stays on the tab in view. A tool to take out
   * whose tab is closed waits for its tab to show, then leaves with its flight.
   */
  const toggle = (id: string, follow = true, waited = false) => {
    const waiting = deferred.current.get(id);
    if (waiting !== undefined && !waited) {
      clearTimeout(waiting); // clicked again before it left: it stays
      deferred.current.delete(id);
      return;
    }
    const shown = box.isShown(id);
    if (reduce) {
      box.setShown(id, !shown, follow);
      return;
    }
    const now = performance.now();
    if (shown) {
      const from = tileIcon(id);
      if (from) {
        box.setShown(id, false, follow);
        setPending({ id, dir: "out", from: from.getBoundingClientRect(), since: now });
      } else if (waited) {
        box.setShown(id, false, false); // its tab was closed again meanwhile: no flight
      } else {
        box.setTab(tool(id).category);
        deferred.current.set(id, setTimeout(() => {
          deferred.current.delete(id);
          latestToggle.current(id, true, true);
        }, PAGE_SWAP_MS));
      }
    } else {
      const from = slotIcon(id);
      box.setShown(id, true, follow);
      if (from) setPending({ id, dir: "in", from: from.getBoundingClientRect(), since: now });
    }
  };

  const latestToggle = useRef(toggle);
  latestToggle.current = toggle;
  useEffect(() => {
    const timers = deferred.current;
    return () => timers.forEach(clearTimeout);
  }, []);

  const removeFromPanel = (id: string) => {
    toggle(id, false);
    // The tile goes away: keyboard focus moves to its slot in the tray.
    trayRef.current?.querySelector<HTMLElement>(`[data-slot="${id}"]`)?.focus({ preventScroll: true });
  };

  const screenStyle = { "--screen-h": `${screenHeight(0.8)}px`, "--screen-h-md": `${screenHeight()}px` } as CSSProperties;

  return (
    <div className="grid grid-cols-1 gap-8 md:grid-cols-[minmax(0,2fr)_minmax(0,3fr)] md:items-start lg:gap-12">
      {/* On phones the screen comes first and stays in view while the tray scrolls under it — if
          the window is tall enough to leave the tray some room (72 + 429 px of screen + 160);
          otherwise (a phone held sideways, a short browser) it scrolls away with the page. */}
      <MacScreen
        className="sticky top-[72px] z-10 h-[var(--screen-h)] self-start max-md:[@media(max-height:659.98px)]:static md:relative md:top-0 md:order-2 md:h-[var(--screen-h-md)]"
        style={screenStyle}
      >
        <div
          ref={panelRef}
          className="absolute right-[8px] top-[34px] z-10 origin-top-right max-md:scale-[0.8] sm:right-[34px] md:max-lg:right-[12px] md:max-lg:scale-[0.9]"
        >
          <PopoverArrow />
          <ComposePanel box={box} landing={landing} onRemove={removeFromPanel} />
        </div>
      </MacScreen>

      <div ref={trayRef} className="md:order-1 md:pt-2">
        <p className="text-[15px] font-semibold">Every tool Kanif has</p>
        <p className="mt-1 text-[14px] text-muted-foreground">
          Click one to put it in the panel. Click a tile in the panel to take it out.
        </p>
        <div className="mt-5 flex flex-wrap gap-x-8 gap-y-5">
          {CATEGORIES.map((c) => (
            <div key={c.id}>
              <p className="flex items-center gap-2 text-[13px] font-semibold text-ink-2">
                <span className="size-2 rounded-full" style={{ background: c.color }} />{c.title}
              </p>
              <div className="mt-2.5 flex flex-wrap gap-1.5">
                {TOOLS.filter((t) => t.category === c.id).map((t) => {
                  const inPanel = box.isShown(t.id);
                  return (
                    <button
                      key={t.id}
                      type="button"
                      data-slot={t.id}
                      onClick={() => toggle(t.id)}
                      aria-pressed={inPanel}
                      aria-label={`${t.name}, ${inPanel ? "in the panel" : "not in the panel"}`}
                      title={t.name}
                      className="group relative size-[52px] cursor-pointer rounded-[12px] transition-colors duration-150 hover:bg-black/[0.04]"
                    >
                      <span className={cn(
                        "absolute inset-[5px] rounded-[11px] border-[1.5px] border-dashed border-black/15 transition-opacity duration-150",
                        inPanel ? "opacity-100" : "opacity-0",
                      )} />
                      <img data-slot-icon src={img(`icons/${t.id}.png`)} alt="" width={42} height={42} draggable={false}
                        className={cn("absolute inset-[5px] size-[42px] transition-[opacity,transform] duration-200",
                          returning.has(t.id) ? "opacity-0"
                            : inPanel ? "opacity-[0.16] grayscale"
                              : "opacity-100 group-hover:-translate-y-0.5")} />
                    </button>
                  );
                })}
              </div>
            </div>
          ))}
          {/* Room left in the tray: Kanif keeps growing. */}
          <div>
            <p className="text-[13px] font-semibold text-muted-foreground">More tools to come</p>
            <div aria-hidden className="mt-2.5 size-[52px] p-[5px]">
              <div className="size-full rounded-[11px] border-[1.5px] border-dashed border-black/15" />
            </div>
          </div>
        </div>
      </div>

      {/* Icons flying between the tray and the panel, above everything. */}
      {flights.length > 0 && createPortal(
        <div data-flights aria-hidden className="pointer-events-none fixed inset-0 z-50">
          {flights.map((f) => (
            <motion.img
              key={f.key}
              src={img(`icons/${f.id}.png`)}
              alt=""
              className="absolute left-0 top-0 drop-shadow-[0_10px_18px_rgb(0_0_0/0.3)]"
              initial={{ x: f.from.left, y: f.from.top, width: f.from.width, height: f.from.height, rotate: 0 }}
              animate={{
                x: [f.from.left, (f.from.left + f.to.left) / 2, f.to.left],
                y: [f.from.top, Math.min(f.from.top, f.to.top) - 80, f.to.top],
                width: f.to.width,
                height: f.to.height,
                rotate: [0, f.to.left > f.from.left ? 8 : -8, 0],
              }}
              transition={FLIGHT}
              onAnimationComplete={() => setFlights((all) => all.filter((x) => x.key !== f.key))}
            />
          ))}
        </div>,
        document.body,
      )}
    </div>
  );
}
