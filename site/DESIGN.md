# Kanif website · design

The site shows the app as it is: its real icons, its real windows (drawn by the app, see `scripts/render-images.sh`), its panel replayed in HTML. It follows the base of Kanif's windows (`../DESIGN.md`): neutral, sober, one thing that shines per screen. All visible text is in English.

## Tone

- The h1 counts the tools ("Seventeen tools in your menu bar.", the number in words, generated from `TOOLS`), then "Keep the ones you use." in gray. The category ("A menu bar toolbox for the Mac") stays in `<title>`, the meta description and the link preview.
- A verifiable fact on the first screen: 17 tools, Apple silicon, macOS 14, free and open source.
- The tools' descriptions are the app's own (`Sources/Kanif/Tools.swift`), word for word. Nothing made up: no testimonials, usage figures or filler text.
- Buttons are verb + object ("Download Kanif 2.0.0", "View the source"). One solid button per screen.
- Typographic quotes and apostrophes (’ “ ”).

## Colors

| Role | Value |
|---|---|
| Text | `#23272f` (ink), `#3d424b` (ink-2), `#676b72` (secondary, also the story steps not reached yet: 5:1 on the ground); the h1's second line `#8b8d92` (3.3:1 on white, large text) |
| Background | white; alternating sections `#f8f8f8` (ground, the app's gray head) |
| Hairlines | `rgb(35 39 47 / .12)` |
| Wallpaper (Mac screen) | gradient `#2d3548 → #161a23`, the one of Kanif's icon, with two soft halos |
| Focus | `#0a6fe0`, 2 px outline offset by 2 px |

The category colors (red, yellow, turquoise, green) live in the icons, in what the app itself tints (the open tab of the panel, the ring of a switch that is on, Download Video's progress line) and in a dot beside a category's name (tray, catalogue). No cream background, no gradient text, no decorative glass.

## Typography

The system font (SF Pro on a Mac), like the app. Body 17 px / 1.55, never under 16 px for running text. Tight headings (`-0.022em` for h1, `-0.02em` for h2), `text-wrap: balance` on headings and `pretty` on paragraphs. No eyebrow above headings.

## Components

| Piece | Origin | Role |
|---|---|---|
| `Hero` (tray) | own | Every tool's icon, by category: a click puts it in the panel or takes it out, and the icon flies between the tray and its tile |
| `MacScreen` | own | A Mac's screen: bezel, wallpaper, menu bar with the knife; `PopoverArrow` points the panel at the knife |
| `ComposePanel` | own | The menu bar panel in HTML, as in the app: tabs (arrow keys), tiles, the three-step tab change; fed by `useToolbox` |
| `ScrollStory` | own | A tool's gesture told by scrolling: steps on the left, a sticky 880 × 520 scene on the right (`scene.tsx`: pointer, loupe, keycap, generic windows), a still with Reduce Motion and in the prerendered page; headed by the tool's icon |
| `ColorWindow` | own | The Color Picker's five views, pictures from the app; its tabs work, or it shows the `view` it is given |
| `DownloadRow` | own | A download as Download Video lists it (`JobRowView`): looking, downloading, saved |
| `Catalogue` | own | Every tool by category, all seen at once in a grid of cards (no slider): Capture, twice as wide, beside Pick; then Media, System and a dashed card for the tools to come. The cards of a row share its height. The nine capture tools appear once, as a table (what they take, what they make), each icon giving its help on hover |
| `Button`, `InputCopy` | Fluid Functionalism | Buttons and commands to copy |
| `KanifGlyph` | own | The menu bar knife, redrawn from `KanifGlyph.swift` |

A scene is a Mac screen with real windows on it; other apps' windows are generic and unbranded. One per section.

## Motion

Kanif's three springs (`src/lib/springs.ts`): `fast` 0.08 s (hover, press), `moderate` 0.16 s (state change), `slow` 0.24 s with 0.12 bounce (size, color). Changing a panel tab happens in three steps, like the app's `PageSwap`: the page fades out (0.12 s), the panel takes the new height (0.25 s) if the new page has another number of rows, the new page fades in (0.18 s) — at 90 ms when the height stays, and with Reduce Motion, where the height never animates. Tab titles keep their width when they turn semibold, as the app's `TabTitleButton` does.

On arrival only: the top of the page rises 12 px while fading in (staggered by 60 ms per element), the panel drops down from the menu bar. An icon moving between the tray and the panel flies along an arc (0.62 s); the count word of the h1 changes with a fade, a blur and a slight slide.

The scroll drives only the product's gestures, in the three stories: native scrolling (never hijacked), a sticky scene, forwards and backwards. On wide windows a story comes in after the same margin as any section (112 px), then its scene stops in the middle of the window, whatever the window's height. No fade-in on each section, no decorative parallax, no exaggerated bounce. With Reduce Motion the stories are stills, icons don't fly, everything else becomes a 200 ms fade and heights change at once. On phones a story shows one step at a time above its screen, which takes the height left; a window too short for the scene (a phone held sideways, under 540 px stacked, under 580 px side by side) gets the still, and the top of the page's screen stops following the tray under 660 px.

## Technique

- Vite + React + TypeScript + Tailwind v4; components installed with the shadcn CLI (`components.json`) from the Fluid Functionalism and Magic UI registries.
- The page is prerendered at build time (`src/entry-server.tsx`, `scripts/prerender.mjs`): the content reads without JavaScript, then React hydrates it. The stories show their still until then; CSS fits the stage to its screen (`.stage`, container query steps) before JavaScript measures it.
- Tests: Vitest with jsdom (`npm test`), on the components and on the prerendered page.
- Relative paths (`./img/…`, `base: "./"`): the site works at a domain's root as well as under `/Kanif/` (GitHub Pages).
- The version is read from `../VERSION` at build time.
