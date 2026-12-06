# Kanif website · design

The site shows the app as it is: its real icons, its real windows (drawn by the app, see `scripts/render-images.sh`), its panel replayed in HTML. It follows the base of Kanif's windows (`../DESIGN.md`): neutral, sober, one thing that shines per screen. All visible text is in English.

## Tone

- The title names the category ("A menu bar toolbox for the Mac"), not a promise.
- A verifiable fact on the first screen: 17 tools, Apple silicon, macOS 14, free and open source.
- The tools' descriptions are the app's own (`Sources/Kanif/Tools.swift`), word for word. Nothing made up: no testimonials, usage figures or filler text.
- Buttons are verb + object ("Download Kanif 2.0.0", "View the source"). One solid button per screen.
- Typographic quotes and apostrophes (’ “ ”).

## Colors

| Role | Value |
|---|---|
| Text | `#23272f` (ink), `#3d424b` (ink-2), `#676b72` (secondary) |
| Background | white; alternating sections `#f8f8f8` (ground, the app's gray head) |
| Hairlines | `rgb(35 39 47 / .12)` |
| Desk (scenes) | gradient `#2d3548 → #161a23`, the one of Kanif's icon |
| Focus | `#0a6fe0`, 2 px outline offset by 2 px |

The category colors (red, yellow, turquoise, green) live only in the icons and in the ring of a switch that is on. No cream background, no gradient text, no decorative glass.

## Typography

The system font (SF Pro on a Mac), like the app. Body 17 px / 1.55, never under 16 px for running text. Tight headings (`-0.022em` for h1, `-0.02em` for h2), `text-wrap: balance` on headings and `pretty` on paragraphs. No eyebrow above headings.

## Components

| Piece | Origin | Role |
|---|---|---|
| `PanelDemo` | own | The menu bar panel, clickable: tabs (arrow keys), tiles, switches, help on hover |
| `ColorWindow` | own | The Color Picker's five views, pictures from the app; its tabs work |
| `ToolDock` | Magic UI Dock (modified: `padding`) | The three tool apps in a Dock that magnifies on hover |
| Gliding hover | Fluid Functionalism (`use-fluid-hover`, `fluid-hover-highlight`) | The background that glides from one tile to the next, like `GlideList` in the app |
| `Button`, `InputCopy` | Fluid Functionalism | Buttons and commands to copy |
| `KanifGlyph` | own | The menu bar knife, redrawn from `KanifGlyph.swift` |

A scene ("desk") is a piece of dark desktop with a real window on it. At most one per section.

## Motion

Kanif's three springs (`src/lib/springs.ts`): `fast` 0.08 s (hover, press), `moderate` 0.16 s (state change), `slow` 0.24 s with 0.12 bounce (size, color). Changing a panel tab happens in three steps, like `SettingsSwap`: the page fades out, the panel takes the new height, the new page fades in.

On arrival only: the top of the page rises 12 px while fading in (staggered by 60 ms per element), the panel drops down from the menu bar. No reveal on scroll, no parallax, no exaggerated bounce. With Reduce Motion, everything becomes a 200 ms fade and heights change at once.

## Technique

- Vite + React + TypeScript + Tailwind v4; components installed with the shadcn CLI (`components.json`) from the Fluid Functionalism and Magic UI registries.
- The page is prerendered at build time (`src/entry-server.tsx`, `scripts/prerender.mjs`): the content reads without JavaScript, then React hydrates it.
- Relative paths (`./img/…`, `base: "./"`): the site works at a domain's root as well as under `/Kanif/` (GitHub Pages).
- The version is read from `../VERSION` at build time.
