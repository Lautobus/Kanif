import { useLayoutEffect, useRef, useState, type KeyboardEvent } from "react";
import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { spring } from "@/lib/springs";
import { useFluidHover, useRegisterFluidHoverItem } from "@/hooks/use-fluid-hover";
import { FluidHoverHighlight } from "@/components/fluid-hover-highlight";
import { GearGlyph, KanifGlyph } from "@/components/glyphs";
import { DEMO_RECENTS, PANEL_TABS, TOOLS, img, tool, type PanelTab, type Tool } from "@/content";
import { cn } from "@/lib/utils";

/**
 * The menu bar panel, live: same width (380 pt), gray head, text tabs, tiles and status line as
 * the app (Sources/Kanif/ToolsPanel.swift), drawn with the app's own icons. Switching tabs runs
 * the panel's three-step swap: the page fades out in place, the panel takes the new height, the
 * new page fades in. Stay Awake and Hidden Files switch on and off, as in the app.
 */
export function PanelDemo({ onTool }: { onTool: (tool: Tool | null) => void }) {
  const [tab, setTab] = useState<PanelTab>("capture");
  const [on, setOn] = useState<Record<string, boolean>>({});
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);

  const tools = tab === "recent" ? DEMO_RECENTS.map(tool) : TOOLS.filter((t) => t.category === tab);

  const onTabKey = (event: KeyboardEvent, index: number) => {
    const delta = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
    if (!delta) return;
    event.preventDefault();
    const next = (index + delta + PANEL_TABS.length) % PANEL_TABS.length;
    setTab(PANEL_TABS[next].id);
    tabRefs.current[next]?.focus();
  };

  return (
    <div className="w-[380px] max-w-full select-none overflow-hidden rounded-[12px] bg-white text-[#1d1d1f] mac-surface">
      {/* Head: title and gear, then the tabs. */}
      <div className="bg-[#f8f8f8] px-4 pt-3.5">
        <div className="flex items-center justify-between">
          <span className="text-[15px] font-semibold">Kanif</span>
          <GearGlyph className="size-[18px] text-[#3a3d43]" />
        </div>
        <div role="tablist" aria-label="Panel tabs" className="mt-3 flex justify-between pb-3">
          {PANEL_TABS.map((t, i) => (
            <button
              key={t.id}
              ref={(el) => { tabRefs.current[i] = el; }}
              role="tab"
              id={`panel-tab-${t.id}`}
              aria-selected={tab === t.id}
              aria-controls="panel-page"
              tabIndex={tab === t.id ? 0 : -1}
              onClick={() => setTab(t.id)}
              onKeyDown={(e) => onTabKey(e, i)}
              className={cn(
                "cursor-pointer rounded-[4px] text-[15px] transition-colors duration-100",
                tab === t.id ? "font-semibold text-[#1d1d1f]" : "text-[#8b8b90] hover:text-[#5f6066]",
              )}
            >
              {t.title}
            </button>
          ))}
        </div>
      </div>
      <div className="h-px bg-black/10" />

      <PanelPage pageKey={tab}>
        <TileGrid
          tools={tools}
          on={on}
          onToggle={(id) => setOn((s) => ({ ...s, [id]: !s[id] }))}
          onTool={onTool}
        />
      </PanelPage>

      {/* Status line, as on every tools page of the panel. */}
      <div className="h-px bg-black/10" />
      <div className="flex items-center justify-between px-4 py-2.5 text-[13px]">
        <span className="text-[#8b8b90]">Screenshots: Desktop</span>
        <span className="font-medium text-[#1d1d1f]">Show in Finder</span>
      </div>
    </div>
  );
}

/** The page under the tabs: fade out, take the new height, fade in (the app's SettingsSwap). */
function PanelPage({ pageKey, children }: { pageKey: string; children: React.ReactNode }) {
  const reduce = useReducedMotion() ?? false;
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
    <motion.div
      id="panel-page"
      role="tabpanel"
      aria-labelledby={`panel-tab-${pageKey}`}
      className="overflow-hidden"
      initial={false}
      animate={{ height }}
      transition={reduce ? { duration: 0 } : { duration: 0.22, ease: [0.22, 1, 0.36, 1], delay: 0.1 }}
    >
      <div ref={inner}>
        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={pageKey}
            initial={{ opacity: 0 }}
            animate={{ opacity: 1, transition: { duration: 0.15, delay: reduce ? 0 : 0.22 } }}
            exit={{ opacity: 0, transition: { duration: 0.1 } }}
          >
            {children}
          </motion.div>
        </AnimatePresence>
      </div>
    </motion.div>
  );
}

function TileGrid({ tools, on, onToggle, onTool }: {
  tools: Tool[];
  on: Record<string, boolean>;
  onToggle: (id: string) => void;
  onTool: (tool: Tool | null) => void;
}) {
  const container = useRef<HTMLDivElement>(null);
  const hover = useFluidHover(container, { axis: "xy" });

  return (
    <div
      ref={container}
      className="relative grid grid-cols-3 gap-x-1 gap-y-1 px-3 py-3"
      {...hover.handlers}
      onMouseLeave={() => { hover.handlers.onMouseLeave(); onTool(null); }}
    >
      <FluidHoverHighlight hover={hover} className="rounded-[10px]" />
      {tools.map((t, i) => (
        <Tile
          key={t.id}
          tool={t}
          index={i}
          register={hover.registerItem}
          isOn={!!on[t.id]}
          onPress={() => t.states && onToggle(t.id)}
          onShow={() => onTool(t)}
        />
      ))}
    </div>
  );
}

function Tile({ tool, index, register, isOn, onPress, onShow }: {
  tool: Tool;
  index: number;
  register: (index: number, el: HTMLElement | null) => void;
  isOn: boolean;
  onPress: () => void;
  onShow: () => void;
}) {
  const ref = useRef<HTMLButtonElement>(null);
  useRegisterFluidHoverItem(register, index, ref);
  const state = tool.states?.[isOn ? 1 : 0];

  return (
    <motion.button
      ref={ref}
      type="button"
      onClick={onPress}
      onMouseEnter={onShow}
      onFocus={onShow}
      whileTap={{ scale: 0.96 }}
      transition={spring.fast}
      aria-pressed={tool.states ? isOn : undefined}
      aria-label={state ? `${tool.name}, ${state}` : tool.name}
      className="relative z-10 flex cursor-pointer flex-col items-center rounded-[10px] px-1 pb-2 pt-1.5"
    >
      <span className="relative block size-[60px]">
        <img src={img(`icons/${tool.id}.png`)} alt="" width={60} height={60} draggable={false} className="size-[60px]" />
        {/* The app rings an on/off tile while it is on. */}
        <motion.span
          aria-hidden
          initial={false}
          animate={{ opacity: isOn ? 1 : 0, scale: isOn ? 1 : 0.94 }}
          transition={spring.moderate}
          className="absolute inset-[2px] rounded-[15px] ring-2 ring-[var(--cat-system)]"
        />
      </span>
      <span className="mt-0.5 text-[13.5px] leading-[18px] tracking-[-0.005em]">{tool.name}</span>
      {state && <span className="text-[12.5px] leading-[16px] text-[#8b8b90]">{state}</span>}
    </motion.button>
  );
}

/** The slice of menu bar the panel hangs from: Kanif's knife, highlighted while the panel is open. */
export function MenuBarStrip() {
  return (
    <div className="flex h-7 items-center justify-end bg-black/25 pl-4 pr-[34px] text-white/85 sm:pr-[42px]">
      <span className="flex h-[22px] items-center rounded-[5px] bg-white/20 px-2 text-white">
        <KanifGlyph className="size-4" />
      </span>
    </div>
  );
}
