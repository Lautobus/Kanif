import { useState } from "react";
import { easeInOut, motion, useMotionValue, useMotionValueEvent, useTransform, type MotionStyle, type MotionValue } from "motion/react";
import { ComposePanel } from "@/components/compose-panel";
import { Click, GenericWindow, Keycap, Pointer } from "@/components/scene";
import { Story, type StoryStep } from "@/components/story";
import { useToolbox } from "@/compose/toolbox";
import { img, tool } from "@/content";
import { cn } from "@/lib/utils";

const LINK = "https://example.com/video";
const VIDEO = "A short film";
// The page the link is copied from, on the 880 × 520 stage.
const BROWSER = { x: 36, y: 34, w: 500 };
// The Download Video window (its picture, empty, is 380 × 350 points; its head strip is the top 96).
const WIN = { x: 452, y: 64, w: 380, h: 350, head: 96 };
// Where the pointer goes: the address, the Download Video tile, the window's « Paste from the
// Clipboard » link (measured on the picture), the row's magnifier.
const ADDRESS = { x: 200, y: 94 };
const TILE = { x: 552, y: 144 };
const PASTE = { x: WIN.x + 190, y: WIN.y + 287 };
const LOUPE = { x: WIN.x + WIN.w - 23, y: WIN.y + WIN.head + 8 + 28 };
// The Finder window the magnifier opens.
const FINDER = { x: 150, y: 214, w: 470 };

const STEPS: StoryStep[] = [
  { at: 0, title: "Copy the link of a page", text: "From the browser’s address bar." },
  { at: 0.3, title: "Paste it in Download Video", text: tool("download-video").help },
  { at: 0.7, title: "Find it in the Finder", text: "Show in Finder selects the file." },
];

export function DownloadVideoStory() {
  return (
    <Story
      id="download-video"
      tool="download-video"
      title="Download a video from its link"
      steps={STEPS}
      renderStage={(p) => <Stage p={p} />}
      still={<Still />}
    />
  );
}

type RowState = "resolving" | "running" | "done";

/** The row's state and progress at a point of the story. */
function rowAt(p: number): { state: RowState; progress: number } {
  if (p >= 0.68) return { state: "done", progress: 1 };
  if (p >= 0.45) return { state: "running", progress: Math.min(1, (p - 0.45) / 0.2) };
  return { state: "resolving", progress: 0 };
}

function Stage({ p }: { p: MotionValue<number> }) {
  const box = useToolbox("media");
  const at = (input: number[], output: number[]) => useTransform(p, input, output, { clamp: true, ease: easeInOut });

  // Step 1: the address is selected and copied; the panel opens, the pointer goes to Download Video.
  const selected = at([0.05, 0.06], [0, 1]);
  const keyOpacity = at([0.09, 0.11, 0.17, 0.19], [0, 1, 1, 0]);
  const panelOpacity = at([0.19, 0.21, 0.28, 0.3], [0, 1, 1, 0]);
  // Step 2: the window opens, « Paste from the Clipboard », the row goes from resolving to done.
  const windowOpacity = at([0.3, 0.33], [0, 1]);
  const windowY = at([0.3, 0.34], [16, 0]);
  const empty = at([0.39, 0.4], [1, 0]);
  const atWork = at([0.39, 0.4], [0, 1]);
  const [row, setRow] = useState(() => rowAt(p.get()));
  useMotionValueEvent(p, "change", (v) => {
    const next = rowAt(v);
    setRow((r) => (r.state === next.state && r.progress === next.progress ? r : next));
  });
  const [hover, setHover] = useState(() => p.get() >= 0.7);
  useMotionValueEvent(p, "change", (v) => setHover(v >= 0.7 && v < 0.78));
  // Step 3: the magnifier, then the Finder with the file selected.
  const finderOpacity = at([0.74, 0.78], [0, 1]);
  const finderY = at([0.74, 0.79], [16, 0]);

  const pointerX = at([0.005, 0.04, 0.2, 0.27, 0.32, 0.37, 0.66, 0.71], [300, ADDRESS.x, ADDRESS.x, TILE.x, TILE.x, PASTE.x, PASTE.x, LOUPE.x]);
  const pointerY = at([0.005, 0.04, 0.2, 0.27, 0.32, 0.37, 0.66, 0.71], [330, ADDRESS.y, ADDRESS.y, TILE.y, TILE.y, PASTE.y, PASTE.y, LOUPE.y]);
  // A short press at each click: the address, the tile, the link, the magnifier.
  const pointerScale = at(
    [0.04, 0.05, 0.06, 0.27, 0.275, 0.28, 0.37, 0.38, 0.39, 0.72, 0.73, 0.74],
    [1, 0.85, 1, 1, 0.85, 1, 1, 0.85, 1, 1, 0.85, 1],
  );
  const pointerOpacity = at([0.76, 0.8], [1, 0]);

  return (
    <div className="relative size-full">
      <Browser selected={selected} />
      <Keycap className="absolute left-[240px] top-[300px] -translate-x-1/2" style={{ opacity: keyOpacity }}>⌘C</Keycap>

      <motion.div className="absolute right-[18px] top-[10px]" style={{ opacity: panelOpacity }}>
        <ComposePanel box={box} highlight="download-video" />
      </motion.div>

      <motion.div className="absolute" style={{ left: WIN.x, top: WIN.y, opacity: windowOpacity, y: windowY }}>
        <motion.img src={img("shots/download-video.png")} alt="" width={WIN.w} height={WIN.h}
          className="absolute left-0 top-0 rounded-[10px] mac-surface" style={{ opacity: empty }} />
        <motion.div className="absolute left-0 top-0" style={{ opacity: atWork }}>
          <DownloadWindow state={row.state} progress={row.progress} hover={hover} />
        </motion.div>
      </motion.div>

      <Finder className="absolute" style={{ opacity: finderOpacity, y: finderY }} />

      <motion.div className="pointer-events-none absolute"
        style={{ left: pointerX, top: pointerY, scale: pointerScale, opacity: pointerOpacity, transformOrigin: "0 0" }}>
        <Click p={p} clicks={[0.045, 0.272, 0.375, 0.725]} />
        <Pointer />
      </motion.div>
    </div>
  );
}

/** A browser window, generic: the address, and a page with a video on it. */
function Browser({ selected }: { selected?: MotionValue<number> }) {
  const none = useMotionValue(0);
  const selection = useTransform(selected ?? none, (v) => `rgb(179 215 255 / ${v})`);
  return (
    <GenericWindow title={VIDEO} x={BROWSER.x} y={BROWSER.y} w={BROWSER.w}>
      <div className="border-b border-black/10 bg-[#f6f6f6] px-3 pb-2.5">
        <div className="flex h-[28px] items-center rounded-[7px] bg-black/[0.06] px-3 text-[13px] text-black/70">
          <motion.span className="rounded-[3px] px-0.5 -mx-0.5"
            style={{ backgroundColor: selection }}>
            {LINK}
          </motion.span>
        </div>
      </div>
      <div className="space-y-3 px-6 pb-6 pt-5">
        <div className="relative grid aspect-video place-items-center rounded-[6px] bg-[#d9dadd]">
          <svg width="44" height="44" viewBox="0 0 44 44" aria-hidden>
            <circle cx="22" cy="22" r="22" fill="rgb(0 0 0 / 0.35)" />
            <path d="M17 13 L32 22 L17 31 Z" fill="white" />
          </svg>
        </div>
        <div className="h-[12px] w-[52%] rounded-full bg-black/[0.16]" />
        <div className="h-[8px] w-[86%] rounded-full bg-black/[0.08]" />
      </div>
    </GenericWindow>
  );
}

/** Download Video with one link at work: its head strip from the picture, the list, the status line. */
function DownloadWindow({ state, progress, hover }: { state: RowState; progress?: number; hover?: boolean }) {
  const status = state === "done" ? "1 video · saved to Downloads"
    : state === "running" ? "1 video · 1 downloading" : "1 video · 1 waiting";
  return (
    <div className="overflow-hidden rounded-[10px] bg-white text-black/85 mac-surface" style={{ width: WIN.w }}>
      <div style={{
        height: WIN.head,
        backgroundImage: `url(${img("shots/download-video.png")})`,
        backgroundSize: `${WIN.w}px ${WIN.h}px`,
      }} />
      <div className="px-[6px] py-2">
        <div className={cn("rounded-[8px] px-[10px]", hover && "bg-black/[0.05]")}>
          <DownloadRow state={state} progress={progress} hover={hover} />
        </div>
      </div>
      <p className="border-t border-[#e6e6ea] px-4 py-[9px] text-[12px] tabular-nums text-black/50">{status}</p>
    </div>
  );
}

/**
 * One download, as Download Video lists it (JobRowView in KanifUI.swift): a neutral thumbnail, the
 * title, the status, the line. Done, it offers the magnifier, « Show in Finder », on hover.
 */
export function DownloadRow({ state, progress = 0, hover = true }: {
  state: RowState;
  progress?: number;
  /** The pointer over the row: the action shows. */
  hover?: boolean;
}) {
  // While the link resolves the row is titled with its host, then with the video's own title.
  const title = state === "resolving" ? new URL(LINK).host : VIDEO;
  return (
    <div className="flex min-h-[56px] items-center gap-3">
      <div className="h-[36px] w-[56px] shrink-0 rounded-[6px] bg-black/[0.06] shadow-[inset_0_0_0_1px_rgb(0_0_0/0.08)]" />
      <div className="min-w-0 flex-1 space-y-[3px]">
        <p className="truncate text-[13px] font-medium text-black/85">{title}</p>
        <p className="flex items-center gap-[5px] text-[12px] tabular-nums">
          {state === "done" ? (
            <>
              <svg width="10" height="10" viewBox="0 0 10 10" aria-hidden>
                <path d="M1.5 5.2 L4 7.7 L8.5 2.3" fill="none" stroke="#28cd41" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              <span className="text-black/85">Saved to Downloads</span>
            </>
          ) : state === "running" ? (
            <>
              <span className="text-black/50">Downloading ·</span>
              <span className="text-black/85">{Math.round(progress * 100)} %</span>
            </>
          ) : (
            <span className="text-black/50">Looking for the video…</span>
          )}
        </p>
        {state !== "done" && (
          <div className="relative h-[3px] overflow-hidden rounded-full bg-[#e6e6ea]">
            {state === "running" ? (
              <div className="h-full rounded-full bg-cat-media"
                style={{ width: `max(3px, ${Math.min(Math.max(progress, 0), 1) * 100}%)` }} />
            ) : (
              <div className="sweep h-full w-[30%] rounded-full bg-cat-media/80" />
            )}
          </div>
        )}
      </div>
      {state === "done" && (
        <button type="button" aria-label="Show in Finder" title="Show in Finder" tabIndex={-1}
          className={cn("grid size-[22px] shrink-0 place-items-center text-black/30", hover ? "opacity-100" : "opacity-0")}>
          <svg width="14" height="14" viewBox="0 0 14 14" aria-hidden>
            <circle cx="5.8" cy="5.8" r="4.3" fill="none" stroke="currentColor" strokeWidth="1.6" />
            <path d="M9 9 L12.6 12.6" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
          </svg>
        </button>
      )}
    </div>
  );
}

/** The Finder's Downloads folder, as a list, the video selected. Neutral file names. */
function Finder({ className, style }: { className?: string; style?: MotionStyle }) {
  const files = [
    { name: "Invoice March.pdf", size: "84 KB" },
    { name: `${VIDEO}.mp4`, size: "48.2 MB", selected: true },
    { name: "Notes.txt", size: "2 KB" },
    { name: "Photos.zip", size: "12.6 MB" },
  ];
  return (
    <GenericWindow title="Downloads" x={FINDER.x} y={FINDER.y} w={FINDER.w} className={className} style={style}>
      <div className="px-2 pb-3 pt-1.5 text-[13px]">
        <div className="flex px-2 pb-1 text-[11px] font-medium text-black/45">
          <span className="flex-1">Name</span><span className="w-[72px] text-right">Size</span>
        </div>
        {files.map((f) => (
          <div key={f.name}
            className={cn("flex h-[26px] items-center gap-2 rounded-[5px] px-2", f.selected ? "bg-[#0a6fe0] text-white" : "text-black/85")}>
            <span className={cn("h-[16px] w-[13px] rounded-[2px]", f.selected ? "bg-white/80" : "bg-black/15")} />
            <span className="flex-1 truncate">{f.name}</span>
            <span className={cn("w-[72px] text-right tabular-nums", f.selected ? "text-white/85" : "text-black/45")}>{f.size}</span>
          </div>
        ))}
      </div>
    </GenericWindow>
  );
}

/** The story's last frame: the video saved, in the Download Video window. */
function Still() {
  return (
    <div className="relative size-full">
      <Browser />
      <div className="absolute" style={{ left: WIN.x, top: WIN.y }}>
        <DownloadWindow state="done" hover />
      </div>
    </div>
  );
}
