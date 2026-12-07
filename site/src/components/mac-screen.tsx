import { useLayoutEffect, useRef, useState, type CSSProperties, type ReactNode } from "react";
import { KanifGlyph } from "@/components/glyphs";
import { cn } from "@/lib/utils";

/**
 * A Mac screen: a wallpaper with its menu bar, Kanif's knife lit while the panel is open. The
 * wallpaper is clipped to the screen's corners on its own layer, so what sits above it (the
 * panel, a window) is never cut.
 */
export function MacScreen({ children, className, style, knifeLit = true, menu = "Finder" }: {
  children?: ReactNode;
  className?: string;
  style?: CSSProperties;
  knifeLit?: boolean;
  menu?: string;
}) {
  return (
    <div className={cn("relative rounded-[18px] p-[7px] bezel", className)} style={style}>
      <div className="absolute inset-[7px] overflow-hidden rounded-[12px] wallpaper" aria-hidden />
      <div className="relative h-full">
        <div aria-hidden className="relative z-20 flex h-[26px] items-center justify-between rounded-t-[12px] bg-black/30 px-4 text-[12.5px] text-white/90 backdrop-blur-md">
          <div className="flex items-center gap-[18px]">
            <span className="size-[11px] rounded-full bg-white/85" />
            <span className="font-semibold">{menu}</span>
            <span className="hidden sm:inline">File</span>
            <span className="hidden sm:inline">Edit</span>
            <span className="hidden md:inline">View</span>
            <span className="hidden md:inline">Window</span>
            <span className="hidden md:inline">Help</span>
          </div>
          <div className="flex items-center gap-3.5">
            <span data-knife className={cn("flex h-[20px] items-center rounded-[5px] px-1.5", knifeLit && "bg-white/25")}>
              <KanifGlyph className="size-[15px]" />
            </span>
            <WifiGlyph className="hidden h-[11px] sm:block" />
            <span className="tabular-nums">Mon 9:41</span>
          </div>
        </div>
        {children}
      </div>
    </div>
  );
}

/**
 * The popover's arrow, under the knife. Put it in the panel's positioned parent: it measures the
 * knife of the screen it sits in, allowing for any scale on the way, and follows the screen's size.
 */
export function PopoverArrow() {
  const ref = useRef<SVGSVGElement>(null);
  const [left, setLeft] = useState<number | null>(null);
  useLayoutEffect(() => {
    const arrow = ref.current;
    const panel = arrow?.parentElement;
    const screen = arrow?.closest<HTMLElement>(".bezel");
    const knife = screen?.querySelector("[data-knife]");
    if (!panel || !screen || !knife) return;
    const place = () => {
      const p = panel.getBoundingClientRect();
      const k = knife.getBoundingClientRect();
      if (!panel.offsetWidth) return;
      const scale = p.width / panel.offsetWidth || 1;
      setLeft((k.left + k.width / 2 - p.left) / scale - 10);
    };
    place();
    const observer = new ResizeObserver(place);
    observer.observe(screen);
    return () => observer.disconnect();
  }, []);
  return (
    <svg ref={ref} aria-hidden viewBox="0 0 20 10" style={left === null ? { right: 22 } : { left }}
      className="absolute -top-[9px] z-10 h-[10px] w-5 text-[#f8f8f8]">
      <path d="M0 10 L8.6 1.2 Q10 0 11.4 1.2 L20 10 Z" fill="currentColor" />
    </svg>
  );
}

function WifiGlyph({ className }: { className?: string }) {
  return (
    <svg viewBox="0 0 16 12" className={className} fill="currentColor" aria-hidden>
      <path d="M8 2.2c2.4 0 4.6.9 6.2 2.5l1.2-1.2A10.4 10.4 0 0 0 8 .5 10.4 10.4 0 0 0 .6 3.5l1.2 1.2A8.7 8.7 0 0 1 8 2.2Zm0 3.3c1.5 0 2.9.6 3.9 1.6l1.2-1.2A7.2 7.2 0 0 0 8 3.8 7.2 7.2 0 0 0 2.9 5.9l1.2 1.2c1-1 2.4-1.6 3.9-1.6Zm0 3.3c.6 0 1.2.2 1.6.7L8 11.1 6.4 9.5c.4-.5 1-.7 1.6-.7Z" />
    </svg>
  );
}
