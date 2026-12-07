import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";
import {
  motion, useMotionValueEvent, useReducedMotionConfig, useScroll, type MotionValue,
} from "motion/react";
import { MacScreen } from "@/components/mac-screen";
import { img } from "@/content";
import { cn } from "@/lib/utils";

export interface StoryStep { at: number; title: string; text: string }

/** The stage every scene is drawn on, scaled to the screen it sits in. */
export const STAGE_W = 880;
export const STAGE_H = 520;

// Same on the server and in the first client render; true once the page is live.
function useLive() {
  const [live, setLive] = useState(false);
  useEffect(() => setLive(true), []);
  return live;
}

/**
 * A tool's gesture, told by scrolling: the section is about 3.4 screens tall, the scene stays put
 * under the navigation bar, and the scroll alone plays it, backwards too. The steps on the left
 * light up as it goes. With Reduce Motion, and in the prerendered page (read without JavaScript),
 * the scene's last frame is shown as a still beside the three steps.
 */
export function ScrollStory({ id, tool, title, steps, renderStage, still }: {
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
  const { scrollYProgress } = useScroll({ target: ref, offset: ["start start", "end end"] });

  const stepAt = (p: number) => steps.reduce((s, x, i) => (p >= x.at ? i : s), 0);
  const [step, setStep] = useState(0);
  useMotionValueEvent(scrollYProgress, "change", (p) => setStep(stepAt(p)));

  // The section grows once the page is live: keep a link to an anchor below it on its target.
  useLayoutEffect(() => {
    if (!animated) return;
    setStep(stepAt(scrollYProgress.get()));
    const target = location.hash && document.getElementById(decodeURIComponent(location.hash.slice(1)));
    if (target && ref.current && target.compareDocumentPosition(ref.current) & Node.DOCUMENT_POSITION_PRECEDING) {
      target.scrollIntoView();
    }
  }, [animated]);

  return (
    <section
      ref={ref}
      id={id}
      aria-labelledby={`${id}-title`}
      className={cn("relative border-t border-border bg-ground", animated && "h-[340vh]")}
    >
      <div className={cn("flex items-center", animated ? "sticky top-16 h-[calc(100svh-4rem)] py-6" : "py-20 md:py-24")}>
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
                  style={{ scaleY: scrollYProgress }}
                />
              )}
              {steps.map((s, i) => {
                const current = !animated || step === i;
                return (
                  <li key={s.title} aria-current={animated && step === i ? "step" : undefined}
                    className={cn("transition-colors duration-200", current ? "" : "text-[#9a9ca1]")}>
                    <p className={cn("text-[17px] font-semibold", current && "text-foreground")}>{s.title}</p>
                    <p className={cn("mt-1 text-[15px] leading-[1.5]", current && "text-ink-2")}>{s.text}</p>
                  </li>
                );
              })}
            </ol>
          </div>
          <MacScreen
            className="aspect-[880/560] max-h-[min(560px,calc(100svh-8rem))] w-full"
            knifeLit={animated && step === 0}
          >
            <Scaled>{animated ? renderStage(scrollYProgress) : <div data-story-still className="size-full">{still}</div>}</Scaled>
          </MacScreen>
        </div>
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
