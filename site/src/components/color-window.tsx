import { useLayoutEffect, useRef, useState } from "react";
import { motion, useReducedMotion } from "motion/react";
import { img } from "@/content";
import { cn } from "@/lib/utils";

/**
 * The Color Picker window, as the app draws it (`Kanif --demo-color "#FFD129" <view>
 * --snapshot-window`). Its own tabs work: each one shows the app's picture of that view, and the
 * window takes the new height like the real one. Heights are the snapshots' sizes in points.
 */
const VIEWS = [
  { id: "codes", title: "Codes", height: 420, x: 36, w: 64 },
  { id: "harmonies", title: "Harmonies", height: 358, x: 115.5, w: 84 },
  { id: "tones", title: "Tones", height: 369, x: 193.5, w: 58 },
  { id: "contrast", title: "Contrast", height: 362, x: 265, w: 74 },
  { id: "history", title: "History", height: 287, x: 340.5, w: 62 },
] as const;

const WIDTH = 380;
const TAB_TOP = 51;
const TAB_HEIGHT = 34;

/** With `view`, the window shows that view and its tabs only display it (a scene drives it). */
export function ColorWindow({ view: shownView }: { view?: number } = {}) {
  const [ownView, setView] = useState(0);
  const view = shownView ?? ownView;
  const reduce = useReducedMotion() ?? false;
  const frame = useRef<HTMLDivElement>(null);
  const [scale, setScale] = useState(1);

  useLayoutEffect(() => {
    const el = frame.current;
    if (!el) return;
    const observer = new ResizeObserver(() => setScale(el.offsetWidth / WIDTH));
    observer.observe(el);
    return () => observer.disconnect();
  }, []);

  return (
    <motion.div
      ref={frame}
      className="relative w-[380px] max-w-full overflow-hidden rounded-[10px] bg-white mac-surface"
      initial={false}
      animate={{ height: VIEWS[view].height * scale }}
      style={{ height: VIEWS[0].height * scale }}
      transition={reduce ? { duration: 0 } : { duration: 0.22, ease: [0.22, 1, 0.36, 1] }}
    >
      {VIEWS.map((v, i) => (
        <img
          key={v.id}
          src={img(`shots/color-${v.id}.png`)}
          alt={i === view ? `Kanif's Color Picker window, ${v.title} view` : ""}
          aria-hidden={i !== view}
          width={WIDTH}
          height={v.height}
          draggable={false}
          className={cn(
            "absolute inset-x-0 top-0 w-full transition-opacity duration-150",
            i === view ? "opacity-100" : "opacity-0",
          )}
        />
      ))}
      <div role="tablist" aria-label="Color Picker views">
        {VIEWS.map((v, i) => (
          <button
            key={v.id}
            role="tab"
            aria-selected={i === view}
            onClick={() => shownView === undefined && setView(i)}
            className="absolute cursor-pointer rounded-[6px] transition-colors duration-100 hover:bg-black/[0.035]"
            style={{
              left: `${((v.x - v.w / 2) / WIDTH) * 100}%`,
              width: `${(v.w / WIDTH) * 100}%`,
              top: TAB_TOP * scale,
              height: TAB_HEIGHT * scale,
            }}
          >
            <span className="sr-only">{v.title}</span>
          </button>
        ))}
      </div>
    </motion.div>
  );
}
