# Fiabilité des outils Media · plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**But :** corriger les cinq défauts relevés dans Kanif 2.7.0 par une autre session, puis confirmés dans le code le 19 décembre 2026.

**Architecture :** chaque correction passe par le moteur commun déjà en place, jamais par un cas isolé :
- `BundledTools` pour la copie de yt-dlp ;
- `MediaQueue` pour lancer, annuler, relancer et préparer ;
- `Files` pour réserver un nom ;
- `applicationShouldTerminate` pour quitter.

**Tech :** Swift, CryptoKit (SHA-256), Security (trousseau), Darwin `open(O_CREAT|O_EXCL)`.

**Spec :** les cinq points rapportés par l'autre session, et la décision de l'utilisateur pour le point 1 : « Vérifier à chaque lancement ».
1. **yt-dlp :** la copie de yt-dlp dans Application Support est lancée sans vérification, alors qu'elle tourne sous la permission d'enregistrement d'écran de Kanif.
2. **Quitter :** quitter, ou relancer pour une mise à jour, pendant un téléchargement laisse un fichier de cookies en clair dans le dossier temporaire et des morceaux de vidéo.
3. **Relancer :** annuler puis réessayer aussitôt lance deux travaux. L'ancien, en finissant, marque le nouveau comme annulé et perd sa référence. Son nettoyage peut effacer les morceaux du nouveau.
4. **Même nom :** deux téléchargements du même titre visent le même nom (`Files.freeName` choisit un nom qui sera écrit plus tard). Le second échoue (`ffmpeg -n`) et son nettoyage efface le fichier du premier.
5. **Analyses :** coller 50 liens lance 50 analyses (yt-dlp) à la fois, car `MediaQueue.add` prépare tout de suite chaque lien.

## Contraintes globales

- **La branche :** `fiabilite`, partie de `mutualisation` (elle repose sur `ToolCommand` et sur la copie `yt-dlp.zip`). Rien n'est poussé, installé ni publié sans demande.
- **Un moteur par sujet :** un seul endroit lance, annule et relance un travail (`MediaQueue`), et une seule façon de choisir un nom de fichier (`Files.reserve`, qui remplace `Files.freeName` partout).
- **Le trousseau sans question :** il ne doit jamais demander l'accès pendant un test ni chez l'utilisateur. Un build de développement (`DeveloperAids.enabled`) garde l'empreinte dans un fichier de son dossier de support, puisque le trousseau ne le reconnaîtrait pas d'un build à l'autre.
- **Tests :** pas de cible de tests dans le paquet. Chaque point est testé par un petit programme hors ligne, ou par le build de dev avec ses aides (`--support-folder`, `--history-folder`, fenêtres hors écran), dans le scratchpad, jamais sur les dossiers de l'utilisateur.

## Points à surveiller

1. **yt-dlp mis à jour, empreinte absente :** déjà testé (tâche 1, faite).
2. **Mise à jour de yt-dlp pendant les travaux :** un téléchargement garde la copie avec laquelle il a commencé (tâche 1, faite).
3. **Quitter pendant une préparation (analyse d'un lien) :** l'arrêt attend aussi la fin de l'analyse. Et si le nettoyage traîne, Kanif quitte quand même au bout de 10 s. Testé en tâche 2.
4. **Changer le résultat d'une ligne pendant qu'elle travaille** (`restarting`) : ça passe par le même lancement que « réessayer », et ça reste fonctionnel. Testé en tâche 3.
5. **Nom réservé puis échec :** le fichier vide réservé est retiré, et seulement lui. Testé en tâche 4.

---

### Task 1: vérifier la copie de yt-dlp à chaque lancement (fait)

Fait sur la branche `mutualisation`, commit debcb07, avec les corrections de sa relecture :
- les copies sont nommées par leur SHA-256 et jamais réécrites ;
- `YtDlpSeal` garde l'empreinte acceptée dans le trousseau (dans un fichier pour un build de dev), et la vérifie avant chaque lancement ;
- `-U` tourne sur une copie à part.

Testé par un programme construit sur `BundledTools.swift` (6 situations), sur la variante trousseau (service de test supprimé ensuite), et par un vrai téléchargement.

### Task 2: quitter attend que les travaux soient nettoyés

**Fichiers :** modifier `Sources/Kanif/App.swift` (`applicationShouldTerminate`), `Sources/Kanif/MediaWork.swift` (`MediaQueue`), `Sources/Kanif/SignIns.swift`.

**Interfaces :**
- `MediaQueue.stopAll() async` : annule tous les travaux actifs de toutes les files et attend la fin de leurs tâches, préparations comprises.
- `applicationShouldTerminate` : après « Stop and Quit », renvoie `.terminateLater`. Il attend `stopAll()`, ou 10 s au plus, puis passe à la suite : l'enregistrement en cours s'il y en a un, sinon `reply(true)`.
- `SignIns.removeLeftovers()` : appelée au lancement, elle supprime les `kanif-signin-*.txt` du dossier temporaire, laissés par un arrêt brutal.

- [ ] **Étape 1 :** test avec le build de dev : un téléchargement réel en cours (`--download`, `--support-folder`), puis `--quit-after <s>`. Si l'aide n'existe pas, on envoie l'événement Apple « quit » au processus de dev par son pid, jamais à l'app installée. Attendu : aucun `*.part` ni `kanif-signin-*` ne reste, et le processus se termine. Lancé avant le code : des morceaux restent.
- [ ] **Étape 2 :** écrire le code. Relancer le test, qui passe.
- [ ] **Étape 3 :** commit « Quitting waits for downloads to clean up ».

### Task 3: un seul travail à la fois par ligne

**Fichiers :** modifier `Sources/Kanif/MediaWork.swift` (`MediaJob`, `MediaQueue`).

**Interfaces :**
- `MediaJob.generation: Int`.
- `MediaQueue.launch(_ job: MediaJob, _ body: @escaping @MainActor () async -> Void)` : le seul endroit qui crée `job.task`. Il attend la fin de la tâche précédente de la ligne, puis lance `body`. Il incrémente `generation`, et une tâche dont la génération est dépassée ne touche plus à `state`, `task` ni `progress`.
- `prepare`, `pump`/`run`, `remake` et `retry` passent tous par `launch`.

- [ ] **Étape 1 :** test hors ligne : un programme compilé avec une copie réduite de `MediaQueue` et une `MediaJob` factice dont le travail dure 2 s et ne s'arrête qu'1 s après l'annulation. Il fait annuler puis réessayer, et vérifie qu'une seule exécution tourne à la fois, que l'état final est `.done`, et que la ligne peut encore être annulée. Lancé avant le code (même logique que l'actuelle) : l'état final est `.cancelled`.
- [ ] **Étape 2 :** écrire `launch`, et y faire passer `prepare`, `run`, `remake` et `retry`. Relancer le test, qui passe. `swift build -c release` passe.
- [ ] **Étape 3 :** commit « One way to launch a job: a row never runs twice ».

### Task 4: un nom réservé, pas seulement choisi

**Fichiers :**
- Modifier `Sources/Kanif/Files.swift` : `Files.reserve` remplace `Files.freeName`.
- Modifier `Sources/Kanif/MediaEncoding.swift`, pour écrire à côté puis remplacer le nom réservé.
- Modifier les appels dans `DownloadMedia.swift`, `GalleryJob.swift`, `ConvertMedia.swift` et `ScreenshotUI.swift`.

**Interfaces :**
- `Files.reserve(_ name: String, _ ext: String, in folder: URL) throws -> URL` : crée un fichier vide avec `open(O_CREAT|O_EXCL)`, « Nom.ext » puis « Nom 2.ext »… Un lien symbolique, même cassé, compte comme pris.
- `MediaEncoding.make(_:from:to:report:)` : `to` est un nom réservé.
  - ffmpeg écrit `.<nom>.kanif.<ext>` dans le même dossier, puis `rename(2)` le met sur le nom réservé.
  - ImageIO écrit directement sur le nom réservé.
  - En cas d'échec ou d'annulation, il retire le fichier temporaire et le nom réservé, qui sont les siens.

- [ ] **Étape 1 :** test hors ligne : 20 tâches simultanées réservent « Interview.mp3 » dans un dossier de test. Attendu : 20 fichiers distincts (« Interview.mp3 » à « Interview 20.mp3 »). Puis deux `MediaEncoding.make` simultanés vers deux noms réservés depuis le même titre : deux fichiers valides. Un troisième qui échoue (source illisible) ne supprime que son propre nom.
  
  Lancé avant le code, avec `freeName` : les noms se répètent.
- [ ] **Étape 2 :** écrire le code, et remplacer `freeName` partout (six appels). Relancer le test, qui passe. Vérifier la conversion réelle de la tâche 1 du plan de mutualisation : les sept encodeurs et Convert Media.
- [ ] **Étape 3 :** commit « One way to name a new file: reserved at once ».

### Task 5: les liens analysés quelques-uns à la fois

**Fichiers :** modifier `Sources/Kanif/MediaWork.swift` (`MediaQueue`).

**Interfaces :**
- `MediaQueue.preparingAtOnce = 3`.
- `pump()` lance aussi les préparations, dans l'ordre et dans cette limite. `add` et `replace` (les listes de lecture) ne préparent plus eux-mêmes.

- [ ] **Étape 1 :** test hors ligne (le même programme que la tâche 3) : 50 travaux à préparer, chaque préparation durant 0,5 s. Le nombre maximal de préparations simultanées vaut 3, et les 50 finissent. Lancé avant le code : 50.
- [ ] **Étape 2 :** écrire le code. Relancer le test, qui passe.
- [ ] **Étape 3 :** test réel avec le build de dev : coller une liste de lecture courte (`--download`) et vérifier que ses vidéos sont décrites puis téléchargées.
- [ ] **Étape 4 :** commit « Links are looked at a few at a time ».

### Task 6: contrôle d'ensemble

- [ ] **Étape 1 :** `INSTALL=0 ./build.sh`, puis `codesign --verify --deep --strict`. Téléchargements réels (vidéo, son, images) et une conversion réelle, sur un environnement de Mac nu, avec `--support-folder`.
- [ ] **Étape 2 :** relecture indépendante de la branche, puis un passage de corrections.
- [ ] **Étape 3 :** mettre à jour `DEVELOPMENT.md`, puis rapport à l'utilisateur.
