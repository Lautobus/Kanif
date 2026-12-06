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

Still to do: a preview image (`og:image`) for shared links.

## Update the pictures

The icons and windows are drawn by the app itself. After changing an icon or a window, from the Kanif folder:

```bash
./build.sh
./site/scripts/render-images.sh
```

If a Color Picker view changes height, the script prints it: copy the value into `VIEWS` (`src/components/color-window.tsx`).

## Publish on GitHub Pages

In the repository: Settings › Pages › Source: GitHub Actions. Then this workflow, in `.github/workflows/site.yml` at the repository's root (check the actions' versions when adding it):

```yaml
name: Site
on:
  push:
    branches: [main]
    paths: ["site/**", "VERSION"]
  workflow_dispatch:
permissions:
  contents: read
  pages: write
  id-token: write
concurrency: { group: pages, cancel-in-progress: true }
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    steps:
      - uses: actions/checkout@v5
      - uses: actions/setup-node@v5
        with:
          node-version: 22
          cache: npm
          cache-dependency-path: site/package-lock.json
      - run: npm ci && npm run build
        working-directory: site
      - uses: actions/configure-pages@v5
      - uses: actions/upload-pages-artifact@v4
        with: { path: site/dist }
      - id: deployment
        uses: actions/deploy-pages@v4
```

The site uses relative paths: it works as is under `https://lautobus.github.io/Kanif/` as well as on a domain of its own.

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
