import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import {
  motion, useAnimationFrame, useInView, useMotionValue, useMotionValueEvent, useReducedMotionConfig,
  type MotionValue,
} from "motion/react";
import { MacScreen } from "@/components/mac-screen";
import { img } from "@/content";
import { cn } from "@/lib/utils";

export interface StoryStep { at: number; title: string; text: string }

/** The stage every scene is drawn on, scaled to the screen it sits in. */
export const STAGE_W = 880;
export const STAGE_H = 520;

/** A story plays like a video: 14 s, its last frame held 3 s, a fade out and in, and again. */
export const PLAY_SECONDS = 14;
export const HOLD_SECONDS = 3;
export const FADE_SECONDS = 0.4;
const CYCLE = PLAY_SECONDS + HOLD_SECONDS + 2 * FADE_SECONDS;

/** Where the video is after `seconds` of playing: its progress (0 to 1) and the scene's opacity. */
export function storyFrame(seconds: number): { progress: number; opacity: number } {
  const t = ((seconds % CYCLE) + CYCLE) % CYCLE;
  if (t < PLAY_SECONDS) return { progress: t / PLAY_SECONDS, opacity: 1 };
  const after = t - PLAY_SECONDS - HOLD_SECONDS;
  if (after < 0) return { progress: 1, opacity: 1 };
  if (after < FADE_SECONDS) return { progress: 1, opacity: 1 - after / FADE_SECONDS };
  return { progress: 0, opacity: (after - FADE_SECONDS) / FADE_SECONDS };
}

// Same on the server and in the first client render; true once the page is live.
function useLive() {
  const [live, setLive] = useState(false);
  useEffect(() => setLive(true), []);
  return live;
}

/**
 * A tool's gesture, played like a video beside its three steps: it plays by itself while it is in
 * view, slowly, the clicks shown, the steps lighting up as it goes, and starts over from the
 * beginning when it comes back into view. With Reduce Motion, and in the prerendered page (read
 * without JavaScript), the scene's last frame is shown as a still.
 */
export function Story({ id, tool, title, steps, renderStage, still }: {
  id: string;
  /** The tool the story is about: its icon, as in the panel, heads the story. */
  tool: string;
  title: string;
  steps: StoryStep[];
  renderStage: (p: MotionValue<number>) => ReactNode;
  still: ReactNode;
}) {
  const ref = useRef<HTMLElement>(null);
  const reduce = useReducedMotionConfig() ?? false;
  const live = useLive();
  const animated = live && !reduce;
  const inView = useInView(ref, { amount: 0.4 });

  const progress = useMotionValue(0);
  const opacity = useMotionValue(1);
  const elapsed = useRef(0);
  useAnimationFrame((_, delta) => {
    if (!animated || !inView) return;
    elapsed.current += delta / 1000;
    const frame = storyFrame(elapsed.current);
    progress.set(frame.progress);
    opacity.set(frame.opacity);
  });
  useEffect(() => {
    if (inView) return;
    elapsed.current = 0;
    progress.set(0);
    opacity.set(1);
  }, [inView, progress, opacity]);

  const stepAt = (p: number) => steps.reduce((s, x, i) => (p >= x.at ? i : s), 0);
  const [step, setStep] = useState(0);
  useMotionValueEvent(progress, "change", (p) => setStep(stepAt(p)));

  return (
    <section ref={ref} id={id} aria-labelledby={`${id}-title`} className="border-t border-border bg-ground py-16 md:py-20">
      <div className="mx-auto grid w-full max-w-[1160px] grid-cols-1 items-center gap-8 px-6 md:px-10 lg:grid-cols-[320px_minmax(0,1fr)] lg:gap-14">
        <div>
          <img data-story-icon src={img(`icons/${tool}.png`)} alt="" width={64} height={64} draggable={false}
            className="mb-3 size-[44px] md:mb-5 md:size-[64px]" />
          <h2 id={`${id}-title`} className="max-w-[16em] text-[28px] font-bold leading-[1.1] tracking-[-0.02em] md:text-[40px]">
            {title}
          </h2>
          <ol className="relative mt-6 space-y-5 border-l border-border pl-6 md:mt-10 md:space-y-6">
            {animated && (
              <motion.span
                aria-hidden
                className="absolute -left-px top-0 h-full w-[2px] origin-top bg-foreground"
                style={{ scaleY: progress }}
              />
            )}
            {steps.map((s, i) => {
              const current = !animated || step === i;
              return (
                <li key={s.title} aria-current={animated && step === i ? "step" : undefined}
                  className={cn("transition-colors duration-200", !current && "text-muted-foreground")}>
                  <p className={cn("text-[17px] font-semibold", current && "text-foreground")}>{s.title}</p>
                  <p className={cn("mt-1 text-[15px] leading-[1.5]", current && "text-ink-2")}>{s.text}</p>
                </li>
              );
            })}
          </ol>
        </div>
        <MacScreen className="aspect-[880/560] w-full" knifeLit={animated && step === 0}>
          <Scaled>
            {animated
              ? <motion.div className="size-full" style={{ opacity }}>{renderStage(progress)}</motion.div>
              : <div data-story-still className="size-full">{still}</div>}
          </Scaled>
        </MacScreen>
      </div>
    </section>
  );
}

/** Scales the fixed-size stage to fit the screen under its menu bar. The scene is a picture: inert. */
function Scaled({ children }: { children: ReactNode }) {
  const box = useRef<HTMLDivElement>(null);
  // Until the page is live the scale comes from CSS (.stage, by steps of the box's size); then
  // it is measured exactly.
  const [scale, setScale] = useState<number | null>(null);
  useLayoutEffect(() => {
    const el = box.current;
    if (!el) return;
    const fit = () => el.clientWidth && setScale(Math.min(el.clientWidth / STAGE_W, el.clientHeight / STAGE_H));
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(el);
    return () => observer.disconnect();
  }, []);
  return (
    <div ref={box} inert aria-hidden className="stage-box absolute inset-x-0 bottom-0 top-[26px] overflow-hidden rounded-b-[12px]">
      <div data-stage className="stage absolute left-1/2 top-1/2"
        style={{ width: STAGE_W, height: STAGE_H, transform: scale === null ? undefined : `translate(-50%, -50%) scale(${scale})` }}>
        {children}
      </div>
    </div>
  );
}
