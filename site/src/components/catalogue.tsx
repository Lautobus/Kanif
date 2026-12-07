// Every tool, by category, as a gallery of cards: one swipe, one click or one arrow key a card.
// Each tool says what it does in the app's own words (its help), then what the site adds; the
// capture tools, as a table. The cards share one height.
import { useEffect, useRef, useState, type KeyboardEvent, type ReactNode } from "react";
import { useReducedMotionConfig } from "motion/react";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { Button } from "@/components/ui/button";
import { CATEGORIES, countWord } from "@/compose/toolbox";
import {
  CAPTURE_MATRIX, CATEGORY_NOTES, SUGGEST_URL, TOOLS, TOOL_DETAILS, img, tool, type Category,
} from "@/content";
import { cn } from "@/lib/utils";

// The strip runs to the window's edges, its first card in line with the page's column (1160 px,
// 24 px of margin on phones, 40 from md).
const EDGE = "px-[max(24px,calc((100vw_-_1160px)/2_+_24px))] scroll-px-[max(24px,calc((100vw_-_1160px)/2_+_24px))] md:px-[max(40px,calc((100vw_-_1160px)/2_+_40px))] md:scroll-px-[max(40px,calc((100vw_-_1160px)/2_+_40px))]";

export function Catalogue() {
  const strip = useRef<HTMLDivElement>(null);
  const reduce = useReducedMotionConfig() ?? false;
  const [edges, setEdges] = useState({ start: true, end: false });

  const measure = () => {
    const el = strip.current;
    if (!el) return;
    const max = el.scrollWidth - el.clientWidth;
    setEdges({ start: el.scrollLeft <= 1, end: max <= 1 || el.scrollLeft >= max - 1 });
  };
  useEffect(() => {
    measure();
    const observer = new ResizeObserver(measure);
    if (strip.current) observer.observe(strip.current);
    return () => observer.disconnect();
  }, []);

  /** One card and the gap after it. */
  const step = () => {
    const el = strip.current!;
    const card = el.querySelector<HTMLElement>("[data-card]");
    const gap = parseFloat(getComputedStyle(el).columnGap) || 20;
    return (card?.offsetWidth ?? 0) + gap;
  };
  const go = (direction: 1 | -1) =>
    strip.current?.scrollBy({ left: direction * step(), behavior: reduce ? "auto" : "smooth" });

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.target !== e.currentTarget) return;
    if (e.key === "ArrowRight" || e.key === "ArrowLeft") {
      e.preventDefault();
      go(e.key === "ArrowRight" ? 1 : -1);
    }
  };

  return (
    <section id="tools" aria-labelledby="tools-title" className="border-t border-border py-20 md:pb-24 md:pt-28">
      <div className="mx-auto flex w-full max-w-[1160px] items-end justify-between gap-6 px-6 md:px-10">
        <h2 id="tools-title" className="text-[32px] font-bold leading-[1.1] tracking-[-0.02em] md:text-[40px]">
          All {countWord(TOOLS.length).toLowerCase()} tools
        </h2>
        <div className="flex shrink-0 gap-2">
          <Button variant="secondary" size="icon" aria-label="Previous" disabled={edges.start} onClick={() => go(-1)}
            className="rounded-full bg-ground">
            <ChevronLeft aria-hidden />
          </Button>
          <Button variant="secondary" size="icon" aria-label="Next" disabled={edges.end} onClick={() => go(1)}
            className="rounded-full bg-ground">
            <ChevronRight aria-hidden />
          </Button>
        </div>
      </div>

      <div
        ref={strip}
        role="region"
        aria-label="All tools, by category"
        tabIndex={0}
        onKeyDown={onKeyDown}
        onScroll={measure}
        className={cn(
          "mt-10 flex snap-x snap-mandatory items-stretch gap-5 overflow-x-auto pb-4 [scrollbar-width:none]",
          "outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[#6B97FF]",
          EDGE,
        )}
      >
        {CATEGORIES.map((c) => (
          <CategoryCard key={c.id} category={c.id} title={c.title} color={c.color}>
            {c.id === "capture" && <CaptureMatrix />}
          </CategoryCard>
        ))}
        <article data-card className="w-[85vw] max-w-[420px] shrink-0 snap-start rounded-[22px] border-2 border-dashed border-border p-6 sm:w-[420px] md:p-7">
          <h3 className="text-[19px] font-semibold tracking-[-0.01em]">More tools to come</h3>
          <p className="mt-2 text-[16px] leading-[1.5] text-ink-2">Kanif grows one small tool at a time. Missing one you’d use?</p>
          <Button asChild variant="secondary" className="mt-5 h-10 rounded-[10px] bg-ground px-4 text-[15px]">
            <a href={SUGGEST_URL}>Suggest a tool</a>
          </Button>
        </article>
      </div>
    </section>
  );
}

function CategoryCard({ category, title, color, children }: {
  category: Category;
  title: string;
  color: string;
  children?: ReactNode;
}) {
  const note = CATEGORY_NOTES[category];
  return (
    <article data-card aria-labelledby={`tools-${category}`}
      className="w-[85vw] max-w-[420px] shrink-0 snap-start rounded-[22px] bg-ground p-6 sm:w-[420px] md:p-7">
      <div className="flex items-center gap-2.5">
        <span aria-hidden className="size-2.5 rounded-full" style={{ background: color }} />
        <h3 id={`tools-${category}`} className="text-[19px] font-semibold tracking-[-0.01em]">{title}</h3>
      </div>
      {note && <p className="mt-2 text-[16px] leading-[1.5] text-ink-2">{note}</p>}
      {children}
      {category !== "capture" && <ul className="mt-5">
        {TOOLS.filter((t) => t.category === category).map((t) => {
          const detail = TOOL_DETAILS[t.id];
          return (
            <li key={t.id} className="flex gap-3.5 border-t border-border py-4 first:border-t-0 first:pt-1">
              <img src={img(`icons/${t.id}.png`)} alt="" width={40} height={40} draggable={false} className="size-10 shrink-0" />
              <div>
                <h4 className="text-[16px] font-semibold">{t.name}</h4>
                <p className="mt-0.5 text-[15px] leading-[1.5] text-ink-2">{t.help}</p>
                {detail && <p className="mt-1 text-[14px] leading-[1.5] text-muted-foreground">{detail}</p>}
              </div>
            </li>
          );
        })}
      </ul>}
    </article>
  );
}

/**
 * The nine capture tools read as a table: what they take, what they make; each icon gives its
 * help on hover. Then the capsule. The card lists them no further: the table and the card's note
 * already say it, and the card stays as tall as the others.
 */
function CaptureMatrix() {
  return (
    <div className="mt-5">
      <table className="w-full border-collapse text-left">
        <caption className="sr-only">The nine capture tools</caption>
        <thead>
          <tr className="text-[13px] text-muted-foreground">
            <td className="w-[22%]" />
            {["To a file", "To the clipboard", "As a video"].map((h) => (
              <th key={h} scope="col" className="pb-2 text-center font-medium leading-tight">{h}</th>
            ))}
          </tr>
        </thead>
        <tbody>
          {CAPTURE_MATRIX.map(({ row, ids }) => (
            <tr key={row}>
              <th scope="row" className="border-t border-border py-2.5 pr-2 text-[15px] font-semibold">{row}</th>
              {ids.map((id) => {
                const t = tool(id);
                return (
                  <td key={id} className="border-t border-border py-2.5 text-center">
                    <img src={img(`icons/${id}.png`)} alt={t.name} title={`${t.name}. ${t.help}`} width={56} height={56} draggable={false} className="mx-auto size-14" />
                  </td>
                );
              })}
            </tr>
          ))}
        </tbody>
      </table>
      <div className="mt-5 flex flex-wrap items-center gap-x-4 gap-y-2">
        <img src={img("shots/recording-hud.png")} alt="The recording capsule: a red dot, the elapsed time and a Stop button"
          width={164} height={39} className="h-[39px] w-[164px] rounded-full" />
        <p className="text-[14px] leading-[1.5] text-muted-foreground">
          Recordings stop from this capsule or from the menu bar. Clicks can show in the video.
        </p>
      </div>
    </div>
  );
}
