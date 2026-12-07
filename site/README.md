# Kanif website

Kanif's presentation page, in English. A single static page: Vite, React, Tailwind, with components from Fluid Functionalism and Magic UI. Design rules: [DESIGN.md](DESIGN.md).

## Work on it

```bash
cd site
npm install
npm run dev
```

Opens http://localhost:5173. The texts and the list of tools are in `src/content.ts`, the page in `src/App.tsx`. Tests: `npm test`.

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

The site is online at https://kanif.tools/. `.github/workflows/site.yml` builds and publishes it on every push to `main` that changes `site/` or `VERSION` (Settings › Pages › Source: GitHub Actions). It can also be run by hand from the repository's Actions tab. https://lautobus.github.io/Kanif/ redirects there.

The domain is set in the repository's Settings › Pages (Custom domain, HTTPS enforced), not by a `CNAME` file, which a site published by Actions ignores; it is verified on the Lautobus account (Settings › Pages, a `_github-pages-challenge-Lautobus` TXT record). Its DNS zone is at OVH: the four GitHub Pages A and AAAA records, `www` as a CNAME to `lautobus.github.io.`, and the mail records (MX, SPF) of the Zimbra mailbox. OVH's record list can lag behind its DNS servers after a text import: check with `dig @dns17.ovh.net kanif.tools` before editing a single record there.

The site uses relative paths: it works on its domain as well as under `/Kanif/`. Only the head of `index.html` holds the full address (`canonical`, `og:url`, `og:image`), because link previews need it: change those three, and the repository's website (`gh repo edit --homepage …`), if the site moves.

## Preview image

`public/img/og.png` (1200 × 630) is what a shared link shows. It is the top of the page without the menu, the paragraph, the buttons and the facts line, with Kanif's name above the title: a screenshot of the page at 1200 × 630 after those changes (headless Chrome, `--window-size=1200,630`). Remake it when the panel or the title changes.

## Files

| File | Role |
|---|---|
| `src/content.ts` | Version, links, the 17 tools (texts from `Tools.swift`), the site's details, the panel's tabs |
| `src/App.tsx` | The page in order: top of page, the three stories, the catalogue, Privacy, Install, footer |
| `src/components/hero.tsx` | The top of the page: the title, the tray of every tool and the panel on a Mac screen |
| `src/compose/toolbox.ts` | Which tools the panel shows and which tab is open, as in the app |
| `src/components/compose-panel.tsx`, `mac-screen.tsx` | The menu bar panel in HTML, and the Mac screen it opens on |
| `src/components/scroll-story.tsx`, `scene.tsx`, `src/stories/` | The three stories told by scrolling, and the pieces their scenes are drawn with |
| `src/components/catalogue.tsx` | Every tool, by category, as a grid of cards |
| `src/components/color-window.tsx` | The Color Picker and its five views |
| `src/components/glyphs.tsx` | Kanif's knife and the gear, in SVG |
| `src/components/ui/`, `src/lib/` | Fluid Functionalism components (installed with `npx shadcn add`) |
| `src/entry-server.tsx`, `scripts/prerender.mjs` | Prerendering at build time |
| `public/img/` | Icons and screenshots made by `scripts/render-images.sh` |
