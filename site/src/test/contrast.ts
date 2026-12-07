// WCAG contrast of an element's text, read from its Tailwind class (an arbitrary hex or one of
// the site's color tokens in index.css), walking up to the class it inherits.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";

// The stylesheet as written (a ?raw import goes through Tailwind). Tests run from site/.
const css = readFileSync(resolve(process.cwd(), "src/index.css"), "utf8");

export const token = (name: string) => {
  const hex = css.match(new RegExp(`--${name}:\\s*(#[0-9a-fA-F]{6})`))?.[1];
  if (!hex) throw new Error(`no hex token --${name}`);
  return hex;
};

const COLOR = /(?:^|\s)text-(?:\[(#[0-9a-fA-F]{6})\]|(foreground|ink-2|muted-foreground))(?=\s|$)/;

export function textColor(el: Element): string {
  for (let e: Element | null = el; e; e = e.parentElement) {
    const m = (e.getAttribute("class") ?? "").match(COLOR);
    if (m) return m[1] ?? token(m[2]);
  }
  return token("foreground");
}

const luminance = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((i) => {
    const c = parseInt(hex.slice(i, i + 2), 16) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};

export function contrast(a: string, b: string) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}
