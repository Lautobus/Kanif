# Site de Kanif · « Compose ton Kanif » · conception

Date : 2026-12-07. Statut : brouillon, à approuver.
Prototype de référence (jetable) : `CustomTools/kanif-site-proto`, servi sur le port 5181. Le code utile est dans `src/proto/` : `hero.tsx`, `panel.tsx`, `screen.tsx`, `toolbox.ts`, `switch.tsx`, `copy-story.tsx`.

## Pourquoi

Avant de faire connaître Kanif, le site doit passer un cap. Le site publié (`site/`, lautobus.github.io/Kanif) est propre et net, mais sans plaisir.

Les sites que l'utilisateur trouve réussis ont trois points communs :
- **Le produit en action** sur un vrai écran de Mac.
- **Une action précise par section.**
- **Le scroll** : « il se passe vraiment quelque chose au scroll ».

Ses références : NotchNook, Screen Movie, GotEmail, Finger Marathon, Glaze, Wallspace, Klack, Canapé, Alcove. Ce sont des exemples, pas une liste de choses à copier. Pour Kanif, il doute qu'une page entièrement sombre fonctionne : quelques écrans sombres sur une page claire, oui ; tout en sombre, non.

Kanif est **une seule boîte à outils, que chacun compose** : on active les outils qu'on utilise et on éteint les autres. L'idée est d'offrir le plus large choix possible de petites fonctions. L'app le permet déjà (Réglages › outils, par outil et par catégorie), mais le site n'en dit rien.

Le nouveau site doit faire comprendre cette idée sans l'expliquer : on compose son Kanif dès le haut de la page.

## Objectifs

- **Haut de page :** en un coup d'œil, Kanif est une boîte à outils qu'on compose, et on peut l'essayer sur place.
- **Trois histoires au scroll :** trois outils montrés en action, un par catégorie, chacun avec un geste différent.
- **Catalogue :** tous les outils sont visibles et décrits, dans les mots de l'app.
- **Contenu conservé :** les faits sur la confidentialité et l'installation restent ; seule la mise en forme change.
- **Croissance :** le site tient à 30 outils environ sans changer de conception. Tout est généré depuis `TOOLS`.
- **Kanif grandit :** le site dit que d'autres outils arrivent (forme à trancher, voir les questions ouvertes).

## Non-objectifs

Ces sujets sont hors de ce document :
- le nom de domaine ;
- Sparkle, la page des nouveautés et la FAQ (une autre session s'en occupe) ;
- une page par outil ;
- Homebrew et les dons ;
- la traduction (le site reste en anglais) ;
- la personnalisation par glisser-déposer dans l'app elle-même. Ce sera discuté plus tard : le plateau du site pourra lui servir de maquette.

## Anti-objectifs : ce qui serait un échec même si ça marche

- **Une page entièrement sombre**, ou l'allure d'un modèle de site SaaS générique.
- **Du contenu inventé** : témoignages, chiffres d'usage, captures d'écran truquées, une interface dessinée autrement que dans l'app.
- **Une animation qui cache l'information ou qui saccade.**
- **Un scroll qui se bat contre l'utilisateur.** On ne détourne jamais la molette : on utilise le scroll natif avec des scènes fixes (sticky).
- **Une page illisible sans JavaScript** ou avec Reduce Motion activé.

## Contraintes

- **Technique :** même pile que le site actuel : Vite, React 19, TypeScript, Tailwind v4, motion/react et les composants shadcn déjà installés.
- **Prérendu :** la page reste prérendue au build (`src/entry-server.tsx`, `scripts/prerender.mjs`) et se lit sans JavaScript. Chemins relatifs, version lue dans `../VERSION`.
- **Images :** seulement les vraies images de l'app, produites par `site/scripts/render-images.sh`. Les noms et les aides des outils sont repris mot pour mot de `Sources/Kanif/Tools.swift`, via `content.ts`.
- **Mouvement :** les trois ressorts de Kanif (`src/lib/springs.ts`).
- **Accessibilité :**
  - tout se fait au clavier, avec un focus visible (`#0a6fe0`) ;
  - avec Reduce Motion, on affiche des images fixes : pas de vol d'icône, pas de scène au scroll ;
  - les contrastes respectent AA.
- **Largeurs :** de 375 px (téléphone) à 1440 px et plus.

## Approches considérées

**Direction du site.** Plusieurs pistes ont été proposées avant de prototyper. L'utilisateur a choisi la direction A, « Compose ton Kanif », parce qu'elle dit ce qu'est Kanif : une boîte que chacun compose. Les pistes d'avant lancement ont été mises de côté :
- des démos enregistrées avec Kanif ;
- la personnalité du canif ;
- une base de lancement (Sparkle et le reste, pris par une autre session) ;
- une page par outil.

**Haut de page.** Trois variantes ont été prototypées et comparées dans le navigateur :

| Variante | Principe | Verdict |
|---|---|---|
| A1 · Interrupteurs | La liste de réglages de l'app (17 interrupteurs) à côté de l'écran | Rejetée : en largeur étroite, la liste passe sous l'écran et il faut remonter pour voir l'effet. Elle ne tiendrait pas à 30 outils. C'est le reproche que l'utilisateur fait déjà aux réglages de l'app : « efficace mais pas trop visuel ». |
| A2 · Plateau dessous | Un plateau d'icônes sous l'écran | Fonctionne, mais sur un écran peu haut, le plateau et le panneau ne tiennent pas ensemble. |
| **A3 · Plateau à côté** | Le plateau dans une colonne à gauche (environ 40 %), un écran carré à droite | **Retenue.** Tout se voit sans défiler, les icônes volent latéralement, et ça tient la croissance : à 30 outils, le plateau gagne des rangées mais reste plus court que l'écran. |

**Histoires au scroll.** Trois options : une seule, trois, ou une par catégorie (quatre). Retenu : **trois**, un outil par catégorie qui a un geste à montrer. Les outils System (Stay Awake, Hidden Files, Sleep Display) sont des interrupteurs en un clic : il n'y a pas d'histoire à raconter, ils vont dans le catalogue.

## Ce qui a été décidé

### Ordre de la page

1. Barre de navigation (fixe) : logo Kanif, puis Tools, Privacy, Install, GitHub.
2. Haut de page A3.
3. Histoire 1 : Copy Area (Capture).
4. Histoire 2 : Color Picker (Pick).
5. Histoire 3 : Download Video (Media).
6. Catalogue de tous les outils, en galerie horizontale, avec une carte de fin « More tools to come ».
7. Confidentialité : faits actuels, mot pour mot.
8. Installation : contenu actuel.
9. Pied de page : inchangé.

Les sections actuelles Capture (matrice), Pick, Media et System, ainsi que le Dock des trois apps (`ToolDock`), sont remplacées par les histoires et le catalogue. Leurs éléments réutilisables y passent :
- la matrice Area/Window/Screen dans la carte Capture du catalogue ;
- `ColorWindow` dans l'histoire Color Picker.

### Haut de page (A3)

**Titre.** « {Nombre} tools in your menu bar. » sur une seule ligne, puis en gris « Keep the ones you use. ».
- Le nombre est écrit en lettres. Il change quand on ajoute ou retire un outil, avec un fondu, un flou et un léger glissement.
- Dès 640 px de large, la première ligne ne passe jamais à la ligne : sa taille vaut `min(68px, 6.8cqi)`. Le facteur 6.8 est calculé sur la phrase la plus longue, « Seventeen tools… », qui fait 14,4 fois la taille du texte. Le titre garde donc toujours deux lignes, et rien ne saute sous lui.
- Sur téléphone, le titre fait 38 px et passe à la ligne après « tools ».
- Au-delà de 20 outils, il faudra recalculer le facteur.

**Sous le titre.** Le paragraphe qui présente les catégories, les boutons « Download Kanif {VERSION} » et « View the source », et la ligne des faits (free and open source, Apple silicon, macOS 14).

**État de départ.** Les 17 outils dans le panneau, comme le réglage par défaut de l'app (décision de l'utilisateur). Le h1 prérendu, celui que lisent les moteurs de recherche et les lecteurs sans JavaScript, dit donc « Seventeen tools in your menu bar. », comme la description. Le plateau démarre avec toutes ses icônes en fantôme. Le premier geste est d'en retirer une : elle quitte le panneau et vole jusqu'à sa case.

**Plateau (colonne de gauche).**
- En-tête : « Every tool Kanif has », puis « Click one to put it in the panel. Click a tile in the panel to take it out. ».
- Les icônes sont groupées par catégorie, avec le nom de la catégorie et sa pastille de couleur.
- Chaque case fait 52 px.
- Une icône déjà dans le panneau devient grise et transparente (16 %), avec un contour en pointillés.
- Chaque case est un bouton : `aria-pressed`, un nom accessible qui dit son état, une infobulle avec le nom de l'outil.
- **Outils à venir :** une dernière case en pointillés à la fin du plateau. Son contenu dépend de la question ouverte 2.

**Écran (colonne de droite).**
- Un cadre de Mac (`MacScreen`) avec le fond d'écran de l'icône Kanif : le dégradé `#2d3548 → #161a23` de DESIGN.md, plus deux halos.
- Une barre des menus avec Finder, ses menus et le couteau Kanif allumé.
- Le panneau en haut à droite. Son attache est calculée à partir de la position du couteau : elle reste dessous à toutes les largeurs.
- La hauteur de l'écran est calculée depuis la plus grande catégorie (une rangée par trois outils) : le panneau ne dépasse jamais en bas.

**Panneau.**
- Le comportement de l'app, piloté par l'état du plateau. Les tuiles apparaissent et disparaissent ; les autres font de la place.
- Un onglet disparaît quand sa catégorie est vide. Si l'onglet ouvert disparaît, on passe au premier qui reste.
- Ajouter ou retirer un outil depuis le plateau ouvre l'onglet de sa catégorie, pour montrer où ça se passe.
- **Retirer depuis le panneau** (demandé par l'utilisateur) : cliquer une tuile la retire. L'icône vole jusqu'à sa case du plateau, et le panneau reste sur l'onglet affiché, y compris Recent.
  - Au survol et au focus clavier, un badge « − » gris apparaît en haut à gauche de l'icône, comme dans les modes d'édition de macOS.
  - Chaque tuile est un bouton (« Remove {nom} from the panel »).
  - Sur le site, cliquer une tuile retire l'outil, alors que dans l'app ça l'ouvre. Le badge et le texte du plateau rendent ce geste explicite.
- Sans aucun outil, le panneau affiche l'état vide de l'app.
- **Les animations du panneau sont celles de l'app** (vérifié dans `Sources/Kanif/KanifUI.swift` et `ToolsPanel.swift`, demandé par l'utilisateur) :
  - **Changer d'onglet** (`PageSwap`, `PageSwapTiming`) : la page s'efface en 0,12 s (ease-out) en gardant sa hauteur. Le panneau prend la nouvelle hauteur en 0,25 s, en commençant 0,03 s avant la fin de l'effacement. La nouvelle page apparaît en 0,18 s (ease-out). Avec Reduce Motion, la hauteur change d'un coup mais les fondus restent, comme dans l'app.
  - **Un onglet qui disparaît** parce que sa catégorie est vide : le panneau passe au premier onglet restant sans fondu, comme `PageSwap.displayed`.
  - **Survol d'une tuile** : fond noir à 7 %, sans transition. Survol et sélection d'un onglet : couleur du texte avec le ressort `fast` (0,08 s).
  - **Ce que l'app n'anime pas** : dans l'app, cacher un outil (clic droit sur une tuile › « Hide “nom” », ou les réglages) le fait disparaître d'un coup. Le vol de l'icône, l'apparition ou la disparition des tuiles, le glissement des autres tuiles et le badge « − » sont propres au site. Ils rendent le geste lisible et utilisent les ressorts de l'app : `slow` pour la taille du panneau, `moderate` pour l'apparition des tuiles.

**Vol.**
- L'icône part du plateau, fait un arc (environ 0,6 s, légère rotation) et se pose exactement à la place de sa tuile. La tuile reste invisible jusqu'à l'arrivée.
- Le retour fait le même trajet à l'envers, qu'on clique la case du plateau ou la tuile du panneau.
- Avec Reduce Motion, il n'y a pas de vol : simple changement avec un fondu.

**Largeurs.**
- Deux colonnes (2fr / 3fr) dès 768 px.
- En dessous, l'écran puis le plateau, l'un sous l'autre.
- Sur téléphone, le panneau est réduit à 80 %. *Arbitrage :* l'écran, réduit, reste fixe en haut pendant que le plateau défile dessous, comme le faisait A1. Sinon l'icône volerait vers un panneau hors de vue, le défaut qui a fait écarter A1.

**Prérendu.** Le HTML contient l'état de départ. Le plateau devient interactif après l'hydratation.

### Les histoires au scroll (modèle commun)

**Mise en page.** Chaque section est haute d'environ 3,4 écrans. Une scène fixe (sticky) reste sous la barre de navigation : `top: 64px`, hauteur `100svh - 64px`.
- **À gauche :** un titre h2 et trois étapes (titre plus une ligne). Une ligne de progression avance avec le scroll, et l'étape en cours s'allume.
- **À droite :** un `MacScreen` qui contient une scène de taille fixe (880 × 520) mise à l'échelle de la place disponible.

**Ce qui pilote la scène.** Uniquement le scroll (`useScroll` sur la section), jamais un minuteur. Revenir en arrière rejoue la scène à l'envers.

**Reduce Motion ou sans JavaScript.** Pas de scène fixe : l'image finale et les trois étapes, l'une sous l'autre.

**Texte.** Il ne décrit que ce que l'app fait vraiment, avec les mots de son aide quand ils existent.

**Images des scènes.** *Arbitrage :*
- Ce qui appartient à Kanif (icônes, panneau, fenêtres de ses outils) vient toujours des vraies images de l'app.
- Les fenêtres des autres apps (un message, un navigateur, le Finder) sont dessinées en HTML : génériques, neutres, sans marque. Leur contenu reste neutre aussi (une phrase, une page sans site reconnaissable). Le prototype faisait déjà ainsi avec la fenêtre « New message ».
- Aucune photo et aucune illustration tierce.

**Histoire 1 · Copy Area.** Déjà prototypée dans `copy-story.tsx`.
- Titre : « Copy a piece of the screen, paste it anywhere ».
- Étape 1 : « Choose Copy Area » / « In the panel, one click from the menu bar. » (Kanif 2.0.1 n'a pas de raccourci par outil : le texte du prototype, « or with its shortcut », était faux.)
- Étape 2 : « Click one corner, then the other » / « The screen holds still and the loupe helps you aim, down to the pixel. »
- Étape 3 : « Paste it anywhere with ⌘V » / « In a message, a document, a chat with an assistant. No file left on the desktop. »
- La scène : le panneau s'efface, le pointeur va sur une fenêtre Color Picker, la sélection grandit avec la loupe, un flash blanc, une fenêtre « New message » apparaît, la touche ⌘V, puis la capture collée.

**Histoire 2 · Color Picker.**
- Le geste : on choisit Color Picker, la loupe passe sur un pixel d'une scène, on clique, la couleur est copiée.
- Le pixel visé est le jaune de la catégorie Pick, `#FFD129` (`--cat-pick`), pour que la scène reste dans les couleurs de Kanif (décision de l'utilisateur, le 7 décembre). Les cinq images `shots/color-*.png` ont été rendues de nouveau sur ce jaune par `render-images.sh` ; leurs hauteurs ne changent pas.
- Ensuite, la fenêtre Color Picker s'ouvre et passe d'une vue à l'autre au fil du scroll : Codes, puis Harmonies, puis Contrast. Ce sont les vraies images `shots/color-*.png`, ou `ColorWindow`.
- Le texte s'appuie sur l'aide de l'outil : « Click any pixel on the screen (the loupe helps you aim): its color is copied, and the Color Picker window shows it in every format, with its shades, harmonies and contrast. »

**Histoire 3 · Download Video.**
- Le parcours montré est celui par défaut de l'app : on copie le lien d'une page dans une fenêtre de navigateur générique, on choisit Download Video, puis « Paste from the Clipboard ».
- La ligne de téléchargement avance, puis se termine. On clique « Show in Finder », et une fenêtre Finder montre le fichier sélectionné.
- Le dépôt d'un lien sur le couteau de la barre des menus n'est pas montré : ce réglage est désactivé par défaut (`menuBarDrop`).
- Aucune marque tierce : pas de site vidéo reconnaissable, pas de lecteur nommé. Pas de VLC non plus : c'est l'usage personnel de l'utilisateur, pas un fait sur Kanif.
- La fenêtre vide vient de `shots/download-video.png`. La ligne de téléchargement est soit redessinée en HTML à l'identique de l'app, soit ajoutée au script de rendu (voir ce qui reste au constructeur).

### Catalogue

- **Titre** généré depuis les données (« All seventeen tools »), pour suivre le nombre d'outils.
- **Une galerie horizontale**, une carte par catégorie. Chaque outil y a son icône, son nom et son aide, mot pour mot.
- **La carte Capture** reprend la matrice Area/Window/Screen × Capture/Copy/Record : c'est la façon la plus claire de lire ses neuf outils.
- **Navigation :**
  - défilement horizontal natif avec arrêts sur chaque carte (scroll snap) ;
  - boutons précédent et suivant ;
  - flèches du clavier quand la galerie a le focus ;
  - balayage au doigt sur écran tactile.
  - La galerie n'est pas pilotée par le scroll vertical : trois sections fixes suffisent.
- **Les faits du site actuel restent.** *Arbitrage :* chaque carte garde aussi les précisions que le site donne aujourd'hui, reprises mot pour mot de `site/src/App.tsx`. L'aide de l'outil passe en premier, la précision dessous en plus discret :
  - la capsule d'enregistrement (`recording-hud.png`) et sa phrase, dans la carte Capture ;
  - en tête de la carte Media : les outils Media sont de petites apps avec leur icône dans le Dock, sur laquelle on dépose des fichiers ;
  - pour Download Video : jusqu'en 4K, audio seul, sous-titres, playlists, yt-dlp inclus ;
  - pour Color Picker : la liste des formats, le contraste WCAG et l'historique ;
  - pour Text from Area : la lecture du texte par macOS, hors ligne.

  C'est ce que veut un catalogue « le plus complet possible ».
- **Dernière carte : outils à venir.** Son contenu dépend de la question ouverte 2.
- **Avec Reduce Motion :** pareil, sans défilement animé.

### Confidentialité, installation, pied de page

Le contenu reste mot pour mot ; seule la mise en forme suit le nouveau rythme de la page. Les six faits de confidentialité, les deux étapes d'installation et le bloc « Build it yourself » ne changent pas.

### DESIGN.md du site, à mettre à jour avec ce chantier

Ces règles changent par décision de l'utilisateur :

- **« The title names the category… »** Le h1 devient le titre au nombre d'outils. Le nom de la catégorie (« A menu bar toolbox for the Mac ») reste dans `<title>`, la meta description et l'aperçu des liens.
- **« No reveal on scroll, no parallax »** devient : le scroll ne pilote que les gestes du produit (les trois histoires). Toujours pas d'apparition en fondu sur chaque section, pas de parallaxe décorative, pas de détournement de la molette. Reduce Motion donne des images fixes.
- **Couleurs de catégorie.** Elles sont permises aussi en pastille à côté du nom d'une catégorie (plateau, catalogue), en plus des icônes et des interrupteurs.
- **Tableau des composants.** Ajouter Tray, MacScreen, ScrollStory et Gallery. Retirer ToolDock s'il n'est plus utilisé.

L'image d'aperçu des liens (`public/img/og.png`) est refaite à partir du nouveau haut de page.

## Questions ouvertes (à l'utilisateur)

1. ~~État de départ~~ : tranché, 17 outils.
2. **Outils à venir.** La forme dépend de la liste des 3 ou 4 outils réellement prévus. Un bloc « Vote for the next tools » avec leurs icônes, et trois façons de compter les votes, toutes sans email :
   - **Un clic sur l'icône, compté par un outil de statistiques respectueux de la vie privée** (GoatCounter par exemple : gratuit pour un projet non commercial, sans cookie, donc sans bandeau). Personne n'a besoin de compte, le vote est mémorisé dans le navigateur pour éviter les doubles clics, et les résultats se lisent dans le tableau de bord. Bonus : on sait enfin combien de gens visitent le site. Limite : les chiffres ne s'affichent pas sur la page.
   - **Un petit service à soi** (un Cloudflare Worker, gratuit) qui compte les votes et les affiche en direct sur la page. Plus de mise en place.
   - **Une issue GitHub par outil**, où l'on vote d'un 👍. Aucun service, mais il faut un compte GitHub. Sans liste arrêtée, on garde une case vide « More tools to come » à la fin du plateau et une carte « Suggest a tool » vers les issues. L'idée de recueillir des emails est écartée pour l'instant : elle demande un service tiers, une mention RGPD et une lettre à écrire.

## Ce qui reste au constructeur

- **Le panneau :** faire évoluer `PanelDemo` (navigation au clavier, changement d'onglet en trois temps comme `SettingsSwap`) pour qu'il accepte l'état du plateau, ou partir de `ProtoPanel`. Le comportement décrit plus haut fait foi.
- **Récupérer le prototype** (`kanif-site-proto/src/proto`) proprement dans `site/src`.
- **Histoires 2 et 3 :** le découpage précis et les seuils de scroll.
- **La ligne de téléchargement :** la dessiner en HTML ou l'ajouter au script de rendu de l'app.
- **Les histoires sur téléphone.** Elles n'ont pas été vérifiées. Proposition : la scène réduite reste fixe en haut, et l'étape en cours s'affiche dessous.
- **La mise en forme** de la galerie, de la confidentialité et de l'installation, dans les règles de DESIGN.md.
- **Le respiro** entre deux histoires.
