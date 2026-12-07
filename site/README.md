# Kanif website

Kanif's presentation page, in English. A single static page: Vite, React, Tailwind, with components from Fluid Functionalism and Magic UI. Design rules: [DESIGN.md](DESIGN.md).

## Work on it

```bash
cd site
npm install
npm run dev
```

Opens http://localhost:5173. The texts and the list of tools are in `src/content.ts`, the sections in `src/App.tsx`.

## Build

```bash
npm run build
```

Checks the types, builds the site, then prerenders the page into `dist/index.html` (the content is in the HTML, readable without JavaScript). `npm run preview` serves `dist/` to check it. The version shown comes from `../VERSION`.

## Links

`REPO_URL` in `src/content.ts` points to https://github.com/Lautobus/Kanif. The Download and Source buttons and the footer links depend on it; Download leads to `/releases/latest`, so every new version needs a GitHub release with its `.dmg` (`./scripts/make-dmg.sh`).

## Update the pictures

The icons and windows are drawn by the app itself. After changing an icon or a window, from the Kanif folder:

```bash
./build.sh
./site/scripts/render-images.sh
```

If a Color Picker view changes height, the script prints it: copy the value into `VIEWS` (`src/components/color-window.tsx`).

## Publish on GitHub Pages

The site is online at https://lautobus.github.io/Kanif/. `.github/workflows/site.yml` builds and publishes it on every push to `main` that changes `site/` or `VERSION` (Settings › Pages › Source: GitHub Actions). It can also be run by hand from the repository's Actions tab.

The site uses relative paths: it works under `/Kanif/` as well as on a domain of its own. Only the head of `index.html` holds the full address (`canonical`, `og:url`, `og:image`), because link previews need it: change those three, and the repository's website (`gh repo edit --homepage …`), if the site moves.

## Preview image

`public/img/og.png` (1200 × 630) is what a shared link shows. It is the top of the page without the menu, the buttons and the note under the panel, with Kanif's name above the title: a screenshot of the page at 1200 × 630 after those changes. Remake it when the panel or the title changes.

## Files

| File | Role |
|---|---|
| `src/content.ts` | Version, links, the 17 tools (texts from `Tools.swift`), the panel's tabs |
| `src/App.tsx` | The sections: top of page, Capture, Pick, Media, System, Privacy, Install, footer |
| `src/components/panel-demo.tsx` | The menu bar panel, clickable |
| `src/components/color-window.tsx` | The Color Picker and its five views |
| `src/components/tool-dock.tsx` | The Dock of the three tool apps |
| `src/components/glyphs.tsx` | Kanif's knife and the gear, in SVG |
| `src/components/ui/`, `src/hooks/`, `src/lib/` | Fluid Functionalism and Magic UI components (installed with `npx shadcn add`) |
| `src/entry-server.tsx`, `scripts/prerender.mjs` | Prerendering at build time |
| `public/img/` | Icons and screenshots made by `scripts/render-images.sh` |
