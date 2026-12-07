# Site de Kanif « Compose ton Kanif » · plan de construction

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**But :** remplacer le haut de page et les sections d'outils du site par le haut de page composable A3, trois histoires au scroll et un catalogue en galerie, sans toucher à la confidentialité ni à l'installation.

**Architecture :**
- **Modèle :** un modèle de boîte à outils pur (`src/compose/toolbox.ts`) pilote un panneau composable et le plateau du haut de page.
- **Histoires :** un composant générique `ScrollStory` joue chaque histoire à partir du seul scroll, sur une scène de taille fixe mise à l'échelle.
- **Prérendu :** tout reste prérendu. Les tests lisent le HTML de `render()` (`entry-server.tsx`) pour vérifier ce que voient les lecteurs sans JavaScript.
- **Prototype :** le code du prototype jetable (`CustomTools/kanif-site-proto/src/proto/`) sert de point de départ. On le porte, on ne l'importe pas.

**Pile :** Vite 8, React 19, TypeScript, Tailwind v4, motion/react (déjà là). On ajoute en dépendances de dev : Vitest, jsdom, @testing-library/react, @testing-library/user-event.

**Spec :** `docs/superpowers/specs/2026-12-07-site-compose-ton-kanif-design.md` (approuvée le 2026-12-07). La lire avant chaque tâche.

**Branche :** tout se fait sur `site/compose-ton-kanif`. Le site se publie depuis `main` : la fusion, donc la mise en ligne, est la décision de l'utilisateur.

## Contraintes globales

- **Langue :** tout le texte visible est en anglais, avec des guillemets et apostrophes typographiques (’ “ ”).
- **Noms et aides :** repris mot pour mot de `TOOLS` (`src/content.ts`). Aucun texte d'aide n'est réécrit.
- **Rien d'inventé :** pas de témoignage, de chiffre ou de marque tierce (pas de site vidéo reconnaissable, pas de VLC). Les fenêtres des autres apps sont dessinées en HTML, neutres.
- **Images :** celles de Kanif viennent de `public/img/` (rendues par l'app). Aucune photo, aucune illustration tierce.
- **Mouvement :** les ressorts `spring.fast` / `spring.moderate` / `spring.slow` de `src/lib/springs.ts`.
- **Le panneau bouge comme l'app.** Changer d'onglet suit `PageSwapTiming` (`Sources/Kanif/KanifUI.swift:271`) : effacement 120 ms ease-out, hauteur 250 ms démarrée 30 ms avant la fin de l'effacement, apparition 180 ms ease-out. Survol d'une tuile : noir à 7 %, sans transition. Seuls le vol, l'apparition et la disparition des tuiles et le badge « − » sont propres au site.
- **Reduce Motion :** `MotionConfig reducedMotion="user"` est déjà en place. Avec Reduce Motion, pas de vol d'icône et pas de scène fixe : des images finales.
- **Focus :** visible, `#0a6fe0`, 2 px, décalé de 2 px (déjà dans `index.css`). Tout ce qui se clique se fait aussi au clavier.
- **Largeurs :** de 375 à 1440 px et plus. Points de rupture Tailwind : `sm` 640, `md` 768, `lg` 1024.
- **Technique :** chemins relatifs (`img()`), prérendu par `npm run build`, version lue dans `../VERSION`.
- **Couleurs :** encre `#23272f`, fond alterné `#f8f8f8` (`bg-ground`), filets `rgb(35 39 47 / .12)`, bureau `#2d3548 → #161a23`. Les couleurs de catégorie servent aux icônes, aux interrupteurs et aux pastilles à côté d'un nom de catégorie.

## Points de vigilance (non couverts par les tests ordinaires)

1. **Clics répétés pendant un vol** (même case cliquée deux fois en 0,3 s, ou case puis tuile) : l'état reste cohérent. Aucun fantôme orphelin, aucune tuile laissée invisible. *Test en tâche 3.*
2. **Retirer tous les outils** : le titre dit « No tools in your menu bar. », le panneau montre son état vide, et remettre un outil depuis le plateau fonctionne. *Test en tâche 3.*
3. **Clavier seul** : après avoir retiré une tuile au clavier, le focus va sur la case de cet outil dans le plateau, et pas sur `body`. *Test en tâche 3.*
4. **Sauter par une ancre** (#tools, #privacy, #install) : la cible n'est pas cachée sous la barre de navigation fixe (`scroll-margin-top`). Les histoires ne dépendent que de la position du scroll, jamais d'un minuteur. *Test en tâche 4 et vérification en tâche 8.*
5. **Changer la largeur de la fenêtre après des clics** : l'attache reste sous le couteau, le panneau ne dépasse pas de l'écran, et un vol lancé ensuite atterrit au bon endroit (cible mesurée après le rendu). *Vérification au navigateur en tâche 8.*

---

### Task 1: outillage de test et modèle de la boîte à outils

**Fichiers :**
- Modifier : `site/package.json` (dev deps et script `"test": "vitest run"`), `site/vite.config.ts` (bloc `test`)
- Créer : `site/src/test/setup.ts`, `site/src/compose/toolbox.ts`, `site/src/compose/toolbox.test.ts`

**Interfaces :**
- Produit (`src/compose/toolbox.ts`) :
  - `CATEGORIES: { id: Category; title: string; color: string }[]`, dans l'ordre capture, pick, media, system, avec `color: "var(--cat-<id>)"` ;
  - `type Tab = "recent" | Category` ;
  - `countWord(n: number): string`, avec `0 → "No"`, `1 → "One"` … `20 → "Twenty"`, au-delà les chiffres ;
  - `interface Toolbox { hidden: ReadonlySet<string>; visible: Tool[]; tabs: Tab[]; tab: Tab; setTab(t: Tab): void; isShown(id: string): boolean; setShown(id: string, shown: boolean, follow?: boolean): void; tilesFor(t: Tab): Tool[] }` ;
  - `useToolbox(): Toolbox`, qui démarre avec tous les outils et l'onglet `"capture"` ;
  - `PANEL_TOP = 34`, `panelHeight(rows: number): number` (= `147 + rows * 98`), `mostRows(tools?: Tool[]): number`, `screenHeight(panelScale?: number): number` (= `PANEL_TOP + Math.ceil(panelHeight(mostRows()) * panelScale) + 42`).

- [ ] **Étape 1 : installer et configurer.** `npm i -D vitest jsdom @testing-library/react @testing-library/user-event`. Dans `vite.config.ts`, ajouter `test: { environment: "jsdom", setupFiles: ["./src/test/setup.ts"] }` (avec `/// <reference types="vitest/config" />`). Le `setup.ts` contient :
  - des remplaçants minimaux pour `ResizeObserver`, `IntersectionObserver`, `window.matchMedia` (qui répond `matches: false`), `window.scrollTo` et `Element.prototype.scrollBy` ;
  - `cleanup()` après chaque test.

- [ ] **Étape 2 : écrire les tests qui échouent** dans `toolbox.test.ts` :
  - `countWord` : `countWord(0) === "No"`, `countWord(1) === "One"`, `countWord(17) === "Seventeen"`, `countWord(21) === "21"`.
  - Hauteurs : `mostRows() === 3` (Capture a neuf outils), `panelHeight(3) === 441`, `screenHeight() === 517`, `screenHeight(0.8) === 429`.
  - `useToolbox` (avec `renderHook`), état de départ : `visible.length === 17`, `tabs` vaut `["recent","capture","pick","media","system"]`, `tab === "capture"`.
  - `useToolbox`, onglet qui se vide : retirer les trois outils Media (`download-video`, `convert-video`, `convert-image`) après `setTab("media")` retire `"media"` de `tabs`, et `tab` retombe sur `"capture"`.
  - `useToolbox`, paramètre `follow` : `setShown("color-picker", false)` met `tab` à `"pick"`. Après `setTab("recent")`, `setShown("zone", false, false)` laisse `tab` à `"recent"`.
  - `useToolbox`, onglet Recent : `tilesFor("recent")` exclut les outils cachés de `DEMO_RECENTS`.
  - `useToolbox`, tout retirer : cacher les 17 outils donne `tabs.length === 0`, `tab === "recent"` et `tilesFor("recent").length === 0`.

- [ ] **Étape 3 : lancer** `npm test`. Attendu : ÉCHEC, le module `@/compose/toolbox` est introuvable.

- [ ] **Étape 4 : implémenter `toolbox.ts`.** Partir de `kanif-site-proto/src/proto/toolbox.ts`, avec trois différences :
  - pas de `startWith` ;
  - pas de `setCategoryShown` ;
  - `setShown` prend `follow = true`.

  Les constantes de hauteur viennent de `kanif-site-proto/src/proto/hero.tsx` (`panelHeight`, `MOST_ROWS`, `TRAY_SCREEN_HEIGHT`).

- [ ] **Étape 5 : lancer** `npm test`. Attendu : tous les tests PASSENT. `npx tsc --noEmit` ne signale rien.

- [ ] **Étape 6 : commit.** `git add site/package.json site/package-lock.json site/vite.config.ts site/src/test site/src/compose`, puis `git commit -m "Site: test setup and the toolbox model behind the composable panel"`.

### Task 2: l'écran Mac et le panneau composable

**Fichiers :**
- Créer : `site/src/components/mac-screen.tsx`, `site/src/components/compose-panel.tsx`, `site/src/components/compose-panel.test.tsx`
- Modifier : `site/src/index.css` (ajouter `.bezel` et `.wallpaper`, copiés de `kanif-site-proto/src/index.css`)

**Interfaces :**
- Consomme : `Toolbox`, `CATEGORIES`, `Tab` (tâche 1).
- Produit :
  - `MacScreen({ children?, className?, style?, knifeLit = true, menu = "Finder" })`. Le couteau porte `data-knife`. Le fond d'écran est découpé sur son propre calque : ce qui est posé dessus n'est jamais rogné.
  - `PopoverArrow()`. À placer dans le parent positionné du panneau. Sa position `left` se calcule depuis le centre de `[data-knife]` dans le `.bezel` le plus proche, en tenant compte de l'échelle du parent, et se recalcule à chaque redimensionnement de l'écran. Avant la mesure (prérendu) : `right: 22px`.
  - `usePageSwap<K>(key: K): { shownKey: K; visible: boolean; resizing: boolean }`, dans `compose-panel.tsx`. C'est la séquence de `PageSwap` :
    - à t = 0, `visible` passe à `false` ;
    - à 90 ms, `shownKey` devient la nouvelle clé et `resizing` passe à `true` ;
    - à 340 ms, `resizing` repasse à `false` et `visible` à `true`.

    Un changement en cours de séquence l'annule et en repart, comme `sequence?.cancel()`. Si l'ancienne clé n'existe plus (onglet disparu), `shownKey` change tout de suite, sans fondu.
  - `ComposePanel({ box: Toolbox; landing?: ReadonlySet<string>; highlight?: string; onRemove?: (id: string) => void; className?: string })`, en 380 px de large :
    - chaque tuile porte `data-tile={id}`, et son icône `data-tile-icon` ;
    - une tuile dont l'id est dans `landing` reste invisible ;
    - `highlight` éclaire une tuile (`bg-black/[0.07]`).

- [ ] **Étape 1 : écrire les tests qui échouent** dans `compose-panel.test.tsx`. Un petit composant de test monte `useToolbox()` et rend `<ComposePanel box={box} onRemove={(id) => box.setShown(id, false, false)} />`.
  - Il y a 5 onglets (`role="tab"`), « Capture » est sélectionné, et il y a 9 boutons dont le nom commence par « Remove ».
  - Cliquer « Remove Copy Area from the panel » retire `[data-tile="clip"]`, et l'onglet reste « Capture ».
  - Retirer les 3 outils Media fait disparaître l'onglet « Media ».
  - Clavier : focus sur l'onglet « Capture », puis `ArrowRight` → « Pick » est sélectionné et a le focus. `ArrowLeft` depuis « Recent » va sur le dernier onglet.
  - Sans `onRemove`, les tuiles ne sont pas des boutons.
  - Tous les outils cachés : le texte « No tools in the panel. » s'affiche.
  - `usePageSwap` (avec `vi.useFakeTimers()` et `renderHook`), passer de `"capture"` à `"pick"` :
    - à 0 ms : `shownKey === "capture"` et `visible === false` ;
    - à 89 ms : toujours `"capture"` ;
    - à 90 ms : `"pick"` et `resizing === true` ;
    - à 339 ms : `visible === false` ;
    - à 340 ms : `visible === true` et `resizing === false`.
  - `usePageSwap`, changement en cours : passer à `"media"` à 50 ms, après un premier changement, donne `shownKey === "media"` à 140 ms (50 + 90).

- [ ] **Étape 2 : lancer** `npm test -- compose-panel`. Attendu : ÉCHEC, module introuvable.

- [ ] **Étape 3 : implémenter.**
  - `mac-screen.tsx` : porter `kanif-site-proto/src/proto/screen.tsx`, et `PopoverArrow` depuis `kanif-site-proto/src/proto/hero.tsx`.
  - `compose-panel.tsx` : porter `kanif-site-proto/src/proto/panel.tsx`, y compris le badge « − » au survol et au focus, et le libellé `Remove {name} from the panel`. Y ajouter la navigation des onglets au clavier de `PanelDemo` : `tabIndex` sur le seul onglet actif, flèches avec retour au début, focus qui suit.
  - Changer d'onglet passe par `usePageSwap`, et plus par l'animation de mise en page du prototype :
    - l'opacité de la page est animée par `motion` (120 ms ease-out pour sortir, 180 ms ease-out pour entrer) ;
    - la hauteur de la zone des tuiles s'anime en 250 ms (ease-in-out) pendant `resizing`, et se fixe d'un coup avec Reduce Motion.
  - Quand des tuiles s'ajoutent ou se retirent sans changer d'onglet, on garde l'animation propre au site : apparition et disparition en `spring.moderate`, glissement des autres tuiles et hauteur du panneau en `spring.slow`.
  - Survol d'une tuile : `bg-black/[0.07]`, sans `transition`. Couleur des onglets : `spring.fast`.
  - L'état vide est `No tools in the panel.` (l'app n'a pas d'état « aucun outil » à reprendre).

- [ ] **Étape 4 : lancer** `npm test`. Attendu : PASSE.

- [ ] **Étape 5 : commit.** `git commit -m "Site: Mac screen and composable panel"`, avec les fichiers de la tâche.

### Task 3: le haut de page A3

**Fichiers :**
- Créer : `site/src/components/hero.tsx`, `site/src/components/hero.test.tsx`
- Modifier : `site/src/App.tsx` (remplacer `Hero` par le nouveau ; les autres sections restent pour l'instant)

**Interfaces :**
- Consomme : `useToolbox`, `countWord`, `screenHeight`, `CATEGORIES` (tâche 1), `MacScreen`, `PopoverArrow`, `ComposePanel` (tâche 2).
- Produit : `Hero()`, sans props, qui possède son `useToolbox()`.

**Valeurs fixées par la spec :**
- `h1`, première ligne : « {countWord(n)} tool(s) in your menu bar. ». Le mot du nombre est animé (fondu, flou de 6 px, glissement de 0,35 em, `spring.slow`).
- `h1`, seconde ligne, en `#9a9ca1` : « Keep the ones you use. ».
- Taille du `h1` : 38 px. À partir de `sm`, `text-[length:min(68px,6.8cqi)]` dans un parent `@container`, et la première ligne en `whitespace-nowrap`. En dessous de `sm`, un `<br>` coupe après « tools ».
- Paragraphe : « Capture and record the screen, pick text and colors, download and convert video and images, keep the Mac awake. Turn off what you don’t need: its tile leaves the panel, and its tab when nothing is left in it. »
- Boutons : `Download Kanif {VERSION}` (plein, vers `DOWNLOAD_URL`) et `View the source` (vers `REPO_URL`). Ligne dessous : « Free and open source, for Macs with Apple silicon on macOS 14 or later. »
- Plateau :
  - en-tête « Every tool Kanif has », puis « Click one to put it in the panel. Click a tile in the panel to take it out. » ;
  - une case de 52 px par outil, groupée par catégorie avec sa pastille ;
  - case d'un outil dans le panneau : `aria-pressed="true"`, icône à `opacity 0.16` en niveaux de gris, contour en pointillés ;
  - nom accessible : « {name}, in the panel » ou « {name}, not in the panel » ;
  - en dernier, une case non cliquable en pointillés, « More tools to come ».
- Mise en page : grille `md:grid-cols-[minmax(0,2fr)_minmax(0,3fr)]`, plateau à gauche, écran à droite. Hauteur de l'écran : `screenHeight()` px à partir de `md`, `screenHeight(0.8)` px en dessous.
- Sur téléphone (sous `md`) : l'écran passe en premier, en `sticky top-[72px] z-10`, et le panneau est réduit à 0,8 (`origin-top-right`).
- Entre `md` et `lg` : panneau à 0,9, `right-[12px]`.
- Vol (de `kanif-site-proto/src/proto/hero.tsx`, `TrayStage`) :
  - durée 0,62 s, `ease [0.3,0.7,0.2,1]` ;
  - arc qui monte de 80 px au-dessus du plus haut des deux points, rotation de ±8° ;
  - la cible est mesurée dans une `requestAnimationFrame` après le rendu ;
  - avec `useReducedMotion()`, aucun vol.
- Depuis le plateau, `setShown(id, shown)` suit la catégorie. Depuis le panneau, `onRemove` appelle `setShown(id, false, false)`, et le focus passe ensuite sur la case `[data-slot=id]`.

- [ ] **Étape 1 : écrire les tests qui échouent** dans `hero.test.tsx`.
  - **Prérendu :** `render()` de `@/entry-server` contient « Seventeen tools in your menu bar. » et « Keep the ones you use. ».
  - **Retrait depuis le plateau :** sous `<MotionConfig reducedMotion="always">`, cliquer la case « Capture Area, in the panel » change le `h1` en « Sixteen tools in your menu bar. ». La case passe à `aria-pressed="false"` et `[data-tile="zone"]` disparaît.
  - **Retrait depuis le panneau :** cliquer « Remove Copy Area from the panel » donne « Sixteen », et le focus est sur la case `[data-slot="clip"]` (vigilance 3).
  - **Tout retirer :** cliquer les 17 cases donne un `h1` qui commence par « No tools in your menu bar. » et le texte « No tools in the panel. ». Recliquer « Color Picker, not in the panel » donne « One tool in your menu bar. » (vigilance 2).
  - **Double clic rapide :** deux clics sur la même case sans attendre ramènent à « Seventeen ». Puis, avec `await waitFor(…, { timeout: 1500 })` (un vol dure 0,62 s), aucune tuile visible n'est à `opacity: 0` et aucun `img` ne reste dans la couche des vols (vigilance 1 ; ce test s'exécute avec le mouvement normal).
  - **Case « More tools to come » :** elle est présente et ce n'est pas un bouton.

- [ ] **Étape 2 : lancer** `npm test -- hero`. Attendu : ÉCHEC.

- [ ] **Étape 3 : implémenter `hero.tsx`.**
  - Porter `Headline` et `TrayStage` (dans sa variante `side`) depuis le prototype, sans les variantes A1 et A2.
  - Le double clic se règle en dérivant `landing` de l'état réel : une tuile n'est `landing` que si son outil est visible et qu'un vol vers elle est en cours. Un vol dont la cible a disparu est retiré à la fin de son animation.
  - Dans `App.tsx`, remplacer l'ancien `Hero` et retirer ce qui ne sert plus qu'à lui (`PanelDemo`, `MenuBarStrip`).

- [ ] **Étape 4 : lancer** `npm test && npx tsc --noEmit`. Attendu : PASSE.

- [ ] **Étape 5 : vérifier dans le navigateur.** `npm run dev`, aperçu à 1440, 973, 768 et 375 px :
  - le titre tient sur une ligne dès 640 px ;
  - le panneau ne dépasse jamais de l'écran ;
  - l'attache est sous le couteau ;
  - le vol aller et retour atterrit bien ;
  - la console est sans erreur.

- [ ] **Étape 6 : commit.** `git commit -m "Site: composable hero, a tray of every tool beside the panel"`

### Task 4: la mécanique des histoires, et Copy Area

**Fichiers :**
- Créer : `site/src/components/scroll-story.tsx`, `site/src/components/scene.tsx`, `site/src/stories/copy-area.tsx`, `site/src/stories/stories.test.tsx`
- Modifier : `site/src/App.tsx` (insérer `<CopyAreaStory />` après le haut de page)

**Interfaces :**
- Produit (`scroll-story.tsx`) :
  - `interface StoryStep { at: number; title: string; text: string }` ;
  - `ScrollStory({ id, title, steps, renderStage, still }: { id: string; title: string; steps: StoryStep[]; renderStage: (p: MotionValue<number>) => ReactNode; still: ReactNode })`.

  Mise en page de `ScrollStory` :
  - section `h-[340vh]` ;
  - scène `sticky top-16 h-[calc(100svh-4rem)]` ;
  - à gauche, le `h2` et les étapes, avec une ligne de progression en `scaleY = p` et l'étape en cours (dernier `at ≤ p`) en encre pleine, les autres en `#9a9ca1` ;
  - à droite, un `MacScreen` qui contient `Scaled` : une scène de 880 × 520 mise à l'échelle par `ResizeObserver`.

  Avec Reduce Motion : pas de hauteur ni de sticky, les étapes l'une sous l'autre et `still` à droite. La section a `scroll-margin-top: 64px`.
- Produit (`scene.tsx`) : `Pointer`, `Loupe({ x, y }: { x: MotionValue<number>; y: MotionValue<number> })`, `Keycap({ children })`, `GenericWindow({ title, x, y, w, children })` (barre de titre avec les trois pastilles grises, fond blanc, `mac-surface`) et `Flash({ opacity })`. Tous sont portés de `kanif-site-proto/src/proto/copy-story.tsx`.
- Produit : `CopyAreaStory()`.

**Texte fixé :**
- `id` : `copy-area`.
- `h2` : « Copy a piece of the screen, paste it anywhere ».
- Étapes (`at`, titre, texte) :
  - `0` : « Choose Copy Area » / « In the panel, one click from the menu bar. »
  - `0.24` : « Click one corner, then the other » / « The screen holds still and the loupe helps you aim, down to the pixel. »
  - `0.62` : « Paste it anywhere with ⌘V » / « In a message, a document, a chat with an assistant. No file left on the desktop. »
- Scène et seuils : ceux de `Stage` dans `kanif-site-proto/src/proto/copy-story.tsx`. Le panneau est rendu par `ComposePanel` avec `highlight="clip"`.

- [ ] **Étape 1 : écrire les tests qui échouent** dans `stories.test.tsx`.
  - Dans `render()` : le `h2` et les trois titres et textes d'étape de Copy Area apparaissent mot pour mot.
  - Le texte prérendu ne contient pas « shortcut ».
  - Sous `<MotionConfig reducedMotion="always">`, `CopyAreaStory` rend son image fixe, sans élément `sticky`, et `section#copy-area` existe.

- [ ] **Étape 2 : lancer** `npm test -- stories`. Attendu : ÉCHEC.

- [ ] **Étape 3 : implémenter** `scroll-story.tsx`, `scene.tsx` et `copy-area.tsx` en extrayant la mécanique générique de `CopyStory`.

- [ ] **Étape 4 : lancer** `npm test && npx tsc --noEmit`. Attendu : PASSE.

- [ ] **Étape 5 : vérifier dans le navigateur.**
  - Faire défiler lentement : les trois étapes s'allument aux bons seuils.
  - Remonter : la scène se rejoue à l'envers.
  - Saut direct au milieu de la section : la scène est dans l'état correspondant, sans attendre.

- [ ] **Étape 6 : commit.** `git commit -m "Site: scroll-told stories, starting with Copy Area"`

### Task 5: l'histoire Color Picker

**Fichiers :**
- Modifier : `site/src/components/color-window.tsx`, `site/src/stories/stories.test.tsx`, `site/src/App.tsx`
- Créer : `site/src/stories/color-picker.tsx`

**Interfaces :**
- Consomme : `ScrollStory`, `StoryStep`, `GenericWindow`, `Loupe`, `Pointer` (tâche 4) et `ComposePanel`.
- Modifie : `ColorWindow({ view?: number })`. Avec `view`, la fenêtre est contrôlée (ses onglets affichent la vue sans changer d'état). Sans `view`, comportement actuel.
- Produit : `ColorPickerStory()`, avec `id: "color-picker"`.

**Texte fixé :**
- `h2` : « Pick any color on the screen ».
- Étapes :
  - `0` : « Choose Color Picker » / « In the panel, one click from the menu bar. »
  - `0.26` : « Click any pixel on the screen » / « The loupe helps you aim. »
  - `0.56` : « Its color is copied » / « The Color Picker window shows it in every format, with its shades, harmonies and contrast. »

**Scène :**
- Une `GenericWindow` neutre (un document) dont un bloc plein est en `#FFD129`, le jaune de Pick : c'est la couleur sur laquelle les `shots/color-*.png` sont rendus (décision de l'utilisateur).
- 0 → 0,22 : le panneau, avec `highlight="color-picker"`, s'efface.
- 0,26 → 0,5 : la loupe glisse jusqu'au bloc.
- 0,5 : clic, la loupe disparaît.
- 0,56 : `ColorWindow` apparaît sur la vue Codes (`view` 0).
- 0,7 : Harmonies (`view` 1).
- 0,84 : Contrast (`view` 3).

**Image fixe :** `ColorWindow view={1}` à côté du bloc.

- [ ] **Étape 1 : test qui échoue.** Dans `stories.test.tsx`, le prérendu contient le `h2` et les trois étapes de Color Picker. `ColorWindow` rendu avec `view={3}` a son onglet « Contrast » sélectionné.

- [ ] **Étape 2 : lancer** `npm test -- stories`. Attendu : ÉCHEC.

- [ ] **Étape 3 : implémenter** `color-picker.tsx` et la prop `view`. L'ajouter dans `App.tsx` après Copy Area.

- [ ] **Étape 4 : lancer** `npm test && npx tsc --noEmit`. Attendu : PASSE. Puis la même vérification au navigateur qu'en tâche 4.

- [ ] **Étape 5 : commit.** `git commit -m "Site: the Color Picker story"`

### Task 6: l'histoire Download Video

**Fichiers :**
- Créer : `site/src/stories/download-video.tsx`
- Modifier : `site/src/stories/stories.test.tsx`, `site/src/App.tsx`

**Interfaces :**
- Consomme : `ScrollStory`, `StoryStep`, `GenericWindow`, `Pointer`, `Keycap` (tâche 4).
- Produit :
  - `DownloadVideoStory()`, avec `id: "download-video"` ;
  - `DownloadRow({ state: "resolving" | "running" | "done"; progress?: number })` en HTML, à l'image de `JobRowView` (`Sources/Kanif/VideoDownloader.swift:603-650`).

**États de la ligne** (textes de l'app) :
- `resolving` : « Looking for the video… », barre indéterminée.
- `running` : la barre à `progress`, et le texte « Downloading · » suivi du détail que l'app y ajoute (le format est à lire dans `VideoDownloader.swift`, lignes 374 à 410).
- `done` : « Saved to Downloads » (le dossier par défaut est le dossier Téléchargements, `folderPath` vide), avec le bouton loupe « Show in Finder ».

La vignette est un rectangle neutre. Aucune image de vidéo réelle.

**Texte fixé :**
- `h2` : « Download a video from its link ».
- Étapes :
  - `0` : « Copy the link of a page » / « From the browser’s address bar. »
  - `0.3` : « Paste it in Download Video » / « Downloads the video of a web page from its link (copied, pasted or dropped). »
  - `0.7` : « Find it in the Finder » / « Show in Finder selects the file. »

**Scène :**
- 0 → 0,2 : une fenêtre de navigateur générique. Barre d'adresse `https://example.com/video`, page neutre avec un rectangle 16:9 gris et un triangle de lecture. L'adresse se sélectionne, et la touche `⌘C` apparaît.
- 0,3 : la fenêtre Download Video (`shots/download-video.png`, vide). Le pointeur clique « Paste from the Clipboard » : sa position est à mesurer sur l'image.
- 0,4 : ligne `resolving`.
- 0,45 → 0,65 : ligne `running`, de 0 à 1.
- 0,68 : ligne `done`. Le pointeur clique la loupe.
- 0,75 : une `GenericWindow` « Downloads » en liste, avec un fichier `.mp4` sélectionné (fond bleu de sélection `#0a6fe0`).

**Image fixe :** la ligne `done` sur la fenêtre Download Video.

- [ ] **Étape 1 : tests qui échouent.**
  - Le prérendu contient le `h2` et les trois étapes, ainsi que le texte d'aide de Download Video mot pour mot.
  - `DownloadRow state="done"` contient « Saved to Downloads » et un bouton nommé « Show in Finder ».
  - Le HTML de la section ne contient ni « youtube », ni « vlc », ni « vimeo » (insensible à la casse).

- [ ] **Étape 2 : lancer** `npm test -- stories`. Attendu : ÉCHEC.

- [ ] **Étape 3 : implémenter.** L'ajouter dans `App.tsx` après Color Picker.

- [ ] **Étape 4 : lancer** `npm test && npx tsc --noEmit`. Attendu : PASSE. Puis la vérification au navigateur.

- [ ] **Étape 5 : commit.** `git commit -m "Site: the Download Video story"`

### Task 7: le catalogue en galerie

**Fichiers :**
- Modifier : `site/src/content.ts`
- Créer : `site/src/components/catalogue.tsx`, `site/src/components/catalogue.test.tsx`

**Interfaces :**
- Produit (`content.ts`) :
  - `TOOL_DETAILS: Partial<Record<string, string>>` ;
  - `CATEGORY_NOTES: Partial<Record<Category, string>>` ;
  - `CAPTURE_MATRIX: { row: string; ids: string[] }[]`, déplacé depuis `MATRIX` dans `App.tsx` ;
  - `SUGGEST_URL = \`${REPO_URL}/issues/new\``.
- Produit (`catalogue.tsx`) : `Catalogue()`, une `section#tools`.

**Textes déplacés mot pour mot depuis `App.tsx` :**
- `CATEGORY_NOTES.capture` : « Pick an area in two clicks, with a loupe to aim, or click a window. Then macOS’s own thumbnail takes over: click it to mark up, crop or trim, as after ⇧⌘4. »
- La capsule d'enregistrement (`shots/recording-hud.png`, avec son `alt`) et « Recordings stop from this capsule or from the menu bar. Clicks can show in the video. », dans la carte Capture.
- `CATEGORY_NOTES.media` : « Each tool is a small app with its own Dock icon. Drop files or links on the icon: it works in the background, shows its progress on the icon, then quits. »
- `CATEGORY_NOTES.system` : « One click each, in the panel’s System tab. Stay Awake and Hidden Files show their state under their name. »
- `TOOL_DETAILS` : seulement ce que l'aide ne dit pas déjà.
  - `color-picker` : « HEX, RGB, HSL, HSB, CMYK and OKLCH, with harmonies, tones, WCAG contrast and a history. »
  - `download-video` : « Best quality up to 4K, audio only, subtitles and playlists, with yt-dlp inside. »
  - `convert-video` : « From 4K down to 480p, on the Mac’s hardware encoders. »
  - `convert-image` : « The location is removed. »
  - `hidden` : « The Finder restarts with the new setting. »

**Mise en page :**
- `h2` : `All ${countWord(TOOLS.length).toLowerCase()} tools` (« All seventeen tools »).
- Une bande horizontale (`overflow-x-auto`, `snap-x snap-mandatory`, cartes `snap-start`, environ 420 px de large, 85 vw sur téléphone).
- Une carte par catégorie, dans l'ordre de `CATEGORIES`, avec la pastille et le titre de la catégorie.
- Carte Capture : la note, la matrice (en-têtes « To a file », « To the clipboard », « As a video » ; lignes Area, Window, Screen ; une icône de 56 px par cellule, `alt` = nom), puis la liste des neuf outils.
- Pour chaque outil : icône de 40 px, nom, aide, puis le détail éventuel en `text-muted-foreground`, plus petit.
- Dernière carte, en pointillés : « More tools to come », « Kanif grows one small tool at a time. Missing one you’d use? », et un lien « Suggest a tool » vers `SUGGEST_URL`.
- Boutons « Previous » et « Next » (icônes chevron, `aria-label`) : `scrollBy({ left: ±largeur d'une carte + gap, behavior })`, avec `behavior: "auto"` sous Reduce Motion. Désactivés au début et à la fin.
- La bande est focusable (`tabIndex={0}`, `aria-label="All tools, by category"`), et les flèches gauche et droite font la même chose que les boutons.
- Section : `scroll-margin-top: 64px`.

- [ ] **Étape 1 : tests qui échouent** dans `catalogue.test.tsx`.
  - Le `h2` est « All seventeen tools ».
  - Il y a 5 cartes (4 catégories et la carte de fin).
  - L'aide de chacun des 17 outils apparaît mot pour mot, et chaque `TOOL_DETAILS` aussi.
  - « Suggest a tool » a `href` égal à `https://github.com/Lautobus/Kanif/issues/new`.
  - Cliquer « Next » appelle `scrollBy` sur la bande avec `left > 0` (avec `Element.prototype.scrollBy` espionné).
  - `ArrowRight` sur la bande fait le même appel.

- [ ] **Étape 2 : lancer** `npm test -- catalogue`. Attendu : ÉCHEC.

- [ ] **Étape 3 : implémenter.**

- [ ] **Étape 4 : lancer** `npm test && npx tsc --noEmit`. Attendu : PASSE.

- [ ] **Étape 5 : commit.** `git commit -m "Site: the catalogue of every tool, as a gallery"`

### Task 8: assemblage, nettoyage, DESIGN.md et vérification complète

**Fichiers :**
- Modifier : `site/src/App.tsx`, `site/DESIGN.md`, `site/public/img/og.png`
- Supprimer (si plus rien ne les importe, à vérifier avec `grep -rn` dans `site/src`) : `src/components/panel-demo.tsx`, `src/components/tool-dock.tsx`, `src/components/ui/dock.tsx`, `src/components/fluid-hover-highlight.tsx`, `src/hooks/use-fluid-hover.ts`

**Ordre final dans `App.tsx` :**
- le lien d'évitement ;
- `Nav` : Tools → `#tools`, Privacy → `#privacy`, Install → `#install`, GitHub ;
- dans `main` : `Hero`, `CopyAreaStory`, `ColorPickerStory`, `DownloadVideoStory`, `Catalogue`, `PrivacySection`, `InstallSection` ;
- `Footer`.

On supprime `CaptureSection`, `PickSection`, `MediaSection`, `SystemSection`, `ToolRow` et `MATRIX`. `PrivacySection`, `InstallSection` et `Footer` gardent leur texte mot pour mot. Leur forme suit le rythme des nouvelles sections : `Section` actuel, fond `ground` alterné après le catalogue.

- [ ] **Étape 1 : test qui échoue.** Dans `hero.test.tsx` ou un nouveau `app.test.tsx`, le prérendu :
  - contient, dans l'ordre, `id="copy-area"`, `id="color-picker"`, `id="download-video"`, `id="tools"`, `id="privacy"`, `id="install"` ;
  - ne contient plus « Three switches for the Mac » ;
  - garde les six titres de faits de confidentialité (« One permission » … « Open source »).

- [ ] **Étape 2 : lancer, puis implémenter l'assemblage** et supprimer les fichiers morts. Relancer `npm test && npx tsc --noEmit`. Attendu : PASSE.

- [ ] **Étape 3 : mettre à jour `DESIGN.md`** selon la section « DESIGN.md du site » de la spec :
  - la règle du titre ;
  - la règle du mouvement au scroll ;
  - les pastilles de catégorie ;
  - le tableau des composants, avec `MacScreen`, `ComposePanel`, `Hero` (plateau), `ScrollStory`, `Catalogue` et `ColorWindow` contrôlable. Retirer `PanelDemo`, `ToolDock` et le survol glissant s'ils ont été supprimés.

- [ ] **Étape 4 : build complet.** `npm run build`. Attendu : « prerendered dist/index.html ». Puis `grep -c "Seventeen tools in your menu bar." dist/index.html` doit donner 1 ou plus.

- [ ] **Étape 5 : vérification au navigateur.** `npm run preview`, puis :
  - JavaScript désactivé : la page se lit de haut en bas ;
  - Reduce Motion : images fixes, aucun vol ;
  - largeurs 375, 768, 1024 et 1440 ;
  - ancres #tools, #privacy, #install : la cible n'est pas sous la barre (vigilance 4) ;
  - redimensionner la fenêtre après quelques clics, puis relancer un vol (vigilance 5) ;
  - console sans erreur.

- [ ] **Étape 6 : l'aperçu des liens.** Capturer le haut de page à 1200 × 630 (fenêtre réglée à 1200 × 630, page en haut). Remplacer `public/img/og.png` après validation par l'utilisateur.

- [ ] **Étape 7 : commit.** `git commit -m "Site: assemble the new page, retire the old tool sections"`. La fusion dans `main`, qui met le site en ligne, attend l'accord de l'utilisateur.
