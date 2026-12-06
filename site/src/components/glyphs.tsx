import { useId, type SVGProps } from "react";

/**
 * Kanif's mark, redrawn from Sources/Kanif/KanifGlyph.swift (24 × 24 design space, flipped to
 * SVG's y-down): a pocket knife in a Z, a cutting blade out at the top, a saw at the bottom. The
 * gap around the handle and the rivet holes are cut out of the glyph, never out of what it sits on.
 */
export function KanifGlyph(props: SVGProps<SVGSVGElement>) {
  const id = useId().replace(/:/g, "");
  return (
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true" {...props}>
      <defs>
        <mask id={`gap-${id}`} maskUnits="userSpaceOnUse">
          <rect width="24" height="24" fill="white" />
          <rect x="-11.2" y="-3.7" width="22.4" height="7.4" rx="3.7" fill="black" stroke="black" strokeWidth="2.4"
            transform="translate(12 12) rotate(-45)" />
        </mask>
        <mask id={`rivets-${id}`} maskUnits="userSpaceOnUse">
          <rect width="24" height="24" fill="white" />
          <circle cx="17" cy="7" r="1.55" fill="black" />
          <circle cx="7" cy="17" r="1.55" fill="black" />
        </mask>
      </defs>
      <g mask={`url(#gap-${id})`}>
        <path d="M18.5 2.3H6.2C3.4 2.3 1.5 3.7 1.5 5.4C4.6 7.3 8.5 7.9 12 7.9H18.5Z" />
        <path d="M5.5 16.1H19.6L22.7 19.1L21.3 21.5L20.7 19.8L18.9 21.5L18.3 19.8L16.5 21.5L15.9 19.8L14.1 21.5L13.5 19.8L11.7 21.5L11.1 19.8L9.3 21.5H5.5Z" />
      </g>
      {/* The mask goes on a group, not on the turned handle: a mask is read in the coordinates of
          what it is set on, so on the handle itself it would turn with it and cover a quarter. */}
      <g mask={`url(#rivets-${id})`}>
        <rect x="-11.2" y="-3.7" width="22.4" height="7.4" rx="3.7" transform="translate(12 12) rotate(-45)" />
      </g>
    </svg>
  );
}

/** A filled gear like SF Symbols' gearshape.fill: eight teeth and a hole. */
const gearPath = (() => {
  const teeth = 8, outer = 10.4, inner = 7.9, hole = 3.3;
  const step = (Math.PI * 2) / teeth;
  const at = (r: number, a: number) => `${(12 + r * Math.cos(a)).toFixed(2)} ${(12 + r * Math.sin(a)).toFixed(2)}`;
  const points: string[] = [];
  for (let i = 0; i < teeth; i++) {
    const a = i * step - Math.PI / 2;
    points.push(at(inner, a - 0.3), at(outer, a - 0.17), at(outer, a + 0.17), at(inner, a + 0.3));
  }
  const ring = `M${points.join("L")}Z`;
  const h = `M${12 - hole} 12a${hole} ${hole} 0 1 0 ${hole * 2} 0a${hole} ${hole} 0 1 0 ${-hole * 2} 0Z`;
  return ring + h;
})();

export function GearGlyph(props: SVGProps<SVGSVGElement>) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" {...props}>
      <path d={gearPath} fill="currentColor" fillRule="evenodd" stroke="currentColor" strokeWidth="1.1" strokeLinejoin="round" />
    </svg>
  );
}
