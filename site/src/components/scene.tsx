// Pieces the stories draw their scenes with, on a fixed 880 × 520 stage. Windows of
// other apps are drawn here, generic and unbranded; what belongs to Kanif comes from its images.
import type { ReactNode } from "react";
import { motion, useTransform, type MotionStyle, type MotionValue } from "motion/react";
import { cn } from "@/lib/utils";

/** The arrow pointer. Place it with its tip at the wrapper's top left. */
export function Pointer() {
  return (
    <svg width="22" height="26" viewBox="0 0 22 26" aria-hidden className="-ml-[2px] -mt-[2px] drop-shadow-[0_2px_3px_rgb(0_0_0/0.35)]">
      <path d="M2 2 L2 21 L7 16.5 L10.5 24 L13.5 22.6 L10 15.2 L17 15.2 Z" fill="black" stroke="white" strokeWidth="1.6" strokeLinejoin="round" />
    </svg>
  );
}

/** How long a click shows, as a share of the story (about 0.6 s of its 14). */
export const CLICK_LENGTH = 0.045;

/** How far into its circle a click is at point `p` of the story (0: no click showing). */
export function clickPhase(p: number, clicks: number[]): number {
  for (const c of clicks) if (p > c && p < c + CLICK_LENGTH) return (p - c) / CLICK_LENGTH;
  return 0;
}

/**
 * The clicks at a point of the stage, after the dark circle macOS draws in a recording when Kanif's
 * "Show clicks in recordings" is on, with a white rim so it shows on dark icons too: it widens a
 * little as it fades out. Place it like `Pointer`.
 */
export function Click({ p, clicks }: { p: MotionValue<number>; clicks: number[] }) {
  const phase = useTransform(p, (v) => clickPhase(v, clicks));
  const opacity = useTransform(phase, (v) => (v > 0 ? 1 - v : 0));
  const scale = useTransform(phase, (v) => 0.6 + 0.5 * v);
  return (
    <motion.span aria-hidden
      className="pointer-events-none absolute -left-[22px] -top-[22px] size-[44px] rounded-full border-2 border-white bg-black/40 shadow-[0_0_0_1px_rgb(0_0_0/0.3)]"
      style={{ opacity, scale }} />
  );
}

/** A picture on the stage, for the loupe to enlarge. */
export interface StageImage { src: string; x: number; y: number; w: number; h: number }

/**
 * The loupe at a point of the stage: the pixels under it, enlarged, with a crosshair. It enlarges
 * `image` where it lies under the point, or shows `color` alone.
 */
export function Loupe({ x, y, image, color = "#ffffff", zoom = 6, className }: {
  x: MotionValue<number>;
  y: MotionValue<number>;
  image?: StageImage;
  color?: string | MotionValue<string>;
  zoom?: number;
  /** Where the loupe sits from the point: beside it by default. */
  className?: string;
}) {
  const bgX = useTransform(x, (v) => `${-(v - (image?.x ?? 0)) * zoom + 44}px`);
  const bgY = useTransform(y, (v) => `${-(v - (image?.y ?? 0)) * zoom + 44}px`);
  return (
    <motion.div
      className={cn("absolute left-[14px] top-[14px] size-[88px] overflow-hidden rounded-full shadow-[0_0_0_2px_white,0_6px_18px_rgb(0_0_0/0.35)]", className)}
      style={image ? {
        backgroundColor: color,
        backgroundImage: `url(${image.src})`,
        backgroundRepeat: "no-repeat",
        backgroundSize: `${image.w * zoom}px ${image.h * zoom}px`,
        backgroundPositionX: bgX,
        backgroundPositionY: bgY,
        imageRendering: "pixelated",
      } : { backgroundColor: color }}
    >
      <span className="absolute left-1/2 top-0 h-full w-px -translate-x-1/2 bg-black/40" />
      <span className="absolute left-0 top-1/2 h-px w-full -translate-y-1/2 bg-black/40" />
    </motion.div>
  );
}

/** A key or shortcut pressed, shown large. */
export function Keycap({ children, className, style }: { children: ReactNode; className?: string; style?: MotionStyle }) {
  return (
    <motion.span
      style={style}
      className={cn("rounded-[10px] bg-[#1d1d1f]/85 px-4 py-2 text-[26px] font-medium text-white shadow-lg backdrop-blur", className)}
    >
      {children}
    </motion.span>
  );
}

/** A window of another app: three gray buttons, a title, a white body. No brand. */
export function GenericWindow({ title, x, y, w, children, className, style }: {
  title: string;
  x: number;
  y: number;
  w: number;
  children?: ReactNode;
  className?: string;
  style?: MotionStyle;
}) {
  return (
    <motion.div
      className={cn("absolute rounded-[12px] bg-white text-[#1d1d1f] mac-surface", className)}
      style={{ left: x, top: y, width: w, ...style }}
    >
      <div className="flex items-center gap-1.5 rounded-t-[12px] border-b border-black/10 bg-[#f6f6f6] px-3 py-2.5">
        <span className="size-[11px] rounded-full bg-black/15" />
        <span className="size-[11px] rounded-full bg-black/15" />
        <span className="size-[11px] rounded-full bg-black/15" />
        <span className="ml-3 truncate text-[13px] font-semibold text-black/55">{title}</span>
      </div>
      {children}
    </motion.div>
  );
}

/** The white flash of a capture, over `rect` or the whole stage. */
export function Flash({ opacity, rect }: {
  opacity: MotionValue<number>;
  rect?: { x: number; y: number; w: number; h: number };
}) {
  return (
    <motion.div
      aria-hidden
      className={cn("pointer-events-none absolute bg-white", !rect && "inset-0")}
      style={{ opacity, ...(rect && { left: rect.x, top: rect.y, width: rect.w, height: rect.h }) }}
    />
  );
}
