// Every tool, by category, as a grid of cards seen at once: Capture, twice as wide, beside Pick;
// then Media, System and the place left for tools to come. The cards of a row share its height.
// Each tool says what it does in the app's own words (its help), then what the site adds; the
// nine capture tools, as a table.
import { Button } from "@/components/ui/button";
import { CATEGORIES, countWord } from "@/compose/toolbox";
import {
  CAPTURE_MATRIX, CATEGORY_NOTES, SUGGEST_URL, TOOLS, TOOL_DETAILS, img, tool, type Category,
} from "@/content";
import { cn } from "@/lib/utils";

const CARD = "rounded-[22px] bg-ground p-6 md:p-7";

export function Catalogue() {
  return (
    <section id="tools" aria-labelledby="tools-title" className="border-t border-border py-20 md:pb-24 md:pt-28">
      <div className="mx-auto w-full max-w-[1160px] px-6 md:px-10">
        <h2 id="tools-title" className="text-[32px] font-bold leading-[1.1] tracking-[-0.02em] md:text-[40px]">
          All {countWord(TOOLS.length).toLowerCase()} tools
        </h2>
        <div className="mt-10 grid gap-5 md:grid-cols-2 lg:grid-cols-3">
          {CATEGORIES.map((c) => c.id === "capture" ? (
            <article key={c.id} data-card aria-labelledby="tools-capture"
              className={cn(CARD, "grid gap-6 md:col-span-2 md:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] md:grid-rows-[auto_1fr] md:gap-x-8")}>
              {/* Stacked: the note, the table, the capsule. Side by side: the table on the right. */}
              <div className="md:col-start-1 md:row-start-1">
                <CategoryHead category={c.id} title={c.title} color={c.color} />
                <p className="mt-2 text-[16px] leading-[1.5] text-ink-2">{CATEGORY_NOTES.capture}</p>
              </div>
              <CaptureMatrix />
              <Capsule />
            </article>
          ) : (
            <article key={c.id} data-card aria-labelledby={`tools-${c.id}`} className={CARD}>
              <CategoryHead category={c.id} title={c.title} color={c.color} />
              {CATEGORY_NOTES[c.id] && <p className="mt-2 text-[16px] leading-[1.5] text-ink-2">{CATEGORY_NOTES[c.id]}</p>}
              <ToolList category={c.id} />
            </article>
          ))}
          {/* The place left for the next tools, as the tray's dashed slot. */}
          <article data-card className="rounded-[22px] border-2 border-dashed border-border p-6 md:p-7">
            <h3 className="text-[19px] font-semibold tracking-[-0.01em]">More tools to come</h3>
            <p className="mt-2 text-[16px] leading-[1.5] text-ink-2">Kanif grows one small tool at a time. Missing one you’d use?</p>
            <Button asChild variant="secondary" className="mt-5 h-10 rounded-[10px] bg-ground px-4 text-[15px]">
              <a href={SUGGEST_URL}>Suggest a tool</a>
            </Button>
          </article>
        </div>
      </div>
    </section>
  );
}

function CategoryHead({ category, title, color }: { category: Category; title: string; color: string }) {
  return (
    <div className="flex items-center gap-2.5">
      <span aria-hidden className="size-2.5 rounded-full" style={{ background: color }} />
      <h3 id={`tools-${category}`} className="text-[19px] font-semibold tracking-[-0.01em]">{title}</h3>
    </div>
  );
}

function ToolList({ category }: { category: Category }) {
  return (
    <ul className="mt-5 space-y-5">
      {TOOLS.filter((t) => t.category === category).map((t) => {
        const detail = TOOL_DETAILS[t.id];
        return (
          <li key={t.id} className="flex gap-3.5">
            <img src={img(`icons/${t.id}.png`)} alt="" width={40} height={40} draggable={false} className="size-10 shrink-0" />
            <div>
              <h4 className="text-[16px] font-semibold">{t.name}</h4>
              <p className="mt-0.5 text-[15px] leading-[1.5] text-ink-2">{t.help}</p>
              {detail && <p className="mt-1 text-[14px] leading-[1.5] text-muted-foreground">{detail}</p>}
            </div>
          </li>
        );
      })}
    </ul>
  );
}

/** The recording capsule, at the foot of the Capture card's text. */
function Capsule() {
  return (
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2 md:col-start-1 md:row-start-2 md:self-end">
      <img src={img("shots/recording-hud.png")} alt="The recording capsule: a red dot, the elapsed time and a Stop button"
        width={164} height={39} className="h-[39px] w-[164px] rounded-full" />
      <p className="text-[14px] leading-[1.5] text-muted-foreground">
        Recordings stop from this capsule or from the menu bar. Clicks can show in the video.
      </p>
    </div>
  );
}

/**
 * The nine capture tools read as a table: what they take, what they make; each icon gives its
 * help on hover. The card lists them no further: the table and the card's note already say it.
 */
function CaptureMatrix() {
  return (
    <table className="w-full table-fixed self-start border-collapse text-left md:col-start-2 md:row-span-2 md:row-start-1">
      <caption className="sr-only">The nine capture tools</caption>
      <thead>
        <tr className="text-[13px] text-muted-foreground">
          <td className="w-[22%]" />
          {["To a file", "To the clipboard", "As a video"].map((h) => (
            <th key={h} scope="col" className="px-1 pb-2 text-center align-bottom font-medium leading-tight">{h}</th>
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
                  <img src={img(`icons/${id}.png`)} alt={t.name} title={`${t.name}. ${t.help}`} width={56} height={56}
                    draggable={false} className="mx-auto size-14" />
                </td>
              );
            })}
          </tr>
        ))}
      </tbody>
    </table>
  );
}
