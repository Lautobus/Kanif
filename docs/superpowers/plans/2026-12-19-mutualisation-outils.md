# Outils embarqués mutualisés · plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**But :** que Kanif n'embarque chaque chose qu'une fois. Les codecs de ffmpeg sont partagés entre ffmpeg et ffprobe. Un seul Python sert à yt-dlp et à gallery-dl, qui ne se décompressent plus à chaque lancement. La fenêtre « Sign In Here… » ne garde plus le cache des sites.

**Architecture :**
- **ffmpeg :** compilé en bibliothèques partagées (`libav*.dylib`, `libsw*.dylib`) rangées dans `Contents/Frameworks`. `ffmpeg` et `ffprobe` restent dans `Contents/MacOS` et pointent sur ces bibliothèques par `@executable_path/../Frameworks`.
- **Python :** le CPython de python-build-standalone (arm64, version stripped), allégé, avec ses bytecodes compilés d'avance, dans l'app. Les bibliothèques dont yt-dlp et gallery-dl ont besoin sont installées une fois, dans le `site-packages` de ce Python.
- **yt-dlp :** son paquet officiel en zip, `yt-dlp`, qui se met à jour seul (`-U`). Kanif le lance par `python -I -B <zip>`.
- **gallery-dl :** sa roue officielle (PyPI), lancée par `python -I -B -m gallery_dl`.
- **Lancement :** tous les lancements passent par `Shell.run`, comme aujourd'hui.

**Tech :** zsh (`scripts/fetch-tools.sh`, `build.sh`), Swift (`BundledTools`, `DownloadPipeline`, `GalleryJob`, `SignIns`), codesign et notarytool.

**Spec :** la conversation du 19 décembre 2026 (ce plan la résume) :
- ffprobe double les 21 Mo de codecs de ffmpeg ;
- yt-dlp et gallery-dl embarquent chacun leur Python et se décompressent à chaque lancement : 71 et 29 Mo, 8,3 s et 3,8 s avant de démarrer ;
- yt-dlp est fourni pour Intel et Apple Silicon et existe deux fois sur le disque, 36 Mo dans l'app plus une copie dans Application Support ;
- la fenêtre de connexion garde 17 Mo de cache HTTP.

## Contraintes globales

- **Plateforme :** macOS 14 et plus, Apple Silicon (arm64) seulement, comme `Info.plist` et l'appcast le disent déjà.
- **Sources officielles, épinglées par SHA-256 :**
  - python-build-standalone, release `20261215`, `cpython-3.14.11+20261215-aarch64-apple-darwin-install_only_stripped.tar.gz` ;
  - yt-dlp : asset `yt-dlp` de la dernière release, contrôlé par `SHA2-256SUMS` ;
  - gallery-dl : `1.32.22` depuis PyPI ;
  - dépendances depuis PyPI, versions et SHA-256 écrits dans `scripts/python-packages.txt`.
- **Rien n'est pris sur le Mac :** ni Homebrew, ni le PATH, ni le Python du système. Tout se compile et se teste avec `env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin`.
- **FFmpeg reste LGPL :** pas de `--enable-gpl` ni de `--enable-nonfree`.
- **Signature :** chaque fichier Mach-O (exécutable, `.dylib`, `.so`) est signé Developer ID avec runtime durci et horodatage. Objectif : supprimer les deux exceptions `disable-library-validation` (`Resources/yt-dlp.entitlements`, `Resources/gallery-dl.entitlements`).
- **L'app n'écrit jamais dans son propre paquet :** Python tourne toujours avec `-B`, sur des bytecodes compilés au build en `unchecked-hash`.
- **Pas de mutagen :** Kanif n'utilise aucune option d'intégration de yt-dlp (`--embed-*`), et mutagen est GPL.
- **Dépendances Python :** celles que listent les builds actuels :
  - `Cryptodome` (pycryptodomex), `brotli`, `certifi`, `curl_cffi` ;
  - `requests`, `urllib3`, `websockets`, `yt_dlp_ejs` ;
  - plus les dépendances de requests (`charset_normalizer`, `idna`).
- **Décisions de l'utilisateur :** rien n'est poussé, installé ni publié sans sa demande (CLAUDE.md). Le travail se fait sur la branche `mutualisation` (worktree `.claude/worktrees/mutualisation`).
- **Exclus :**
  - affiner Sparkle en arm64 : moins de 1 Mo à gagner, pour un risque sur le chemin des mises à jour ;
  - le moteur JavaScript de yt-dlp : `deno` est trouvé sur le Mac de l'utilisateur, à traiter à part.

## Points à surveiller

1. **Le sceau de l'app reste intact après usage.** `codesign --verify --deep --strict` doit encore passer après un vrai téléchargement et une vraie conversion. Testé en tâche 3, étape « usage réel ».
2. **Copie de yt-dlp déjà mise à jour.** Une copie plus récente que celle de l'app, mais encore au format exécutable, doit être remplacée par le zip. Python ne peut pas lancer l'ancien exécutable. Testé en tâche 3 avec une fausse copie `yt-dlp` datée de 2099.
3. **Annuler ne laisse aucun processus derrière.** Ni Python, ni le ffmpeg lancé par yt-dlp. Testé en tâche 3 : `pgrep` doit être vide 2 s après l'annulation.
4. **Mac nu.** Tout fonctionne avec `env -i PATH=/usr/bin:/bin`, sans le `deno` ni le `ffmpeg` de Homebrew. Testé en tâches 2 et 3.
5. **Chemins avec espaces et accents** (« Lautobus App », « Application Support »). Le zip de yt-dlp est lancé depuis un dossier qui contient un espace. Testé en tâche 2.

---

### Tâche 1 : ffmpeg et ffprobe sur des codecs partagés

**Fichiers :**
- Modifier : `scripts/fetch-tools.sh` (section ffmpeg)
- Modifier : `build.sh` (copie et signature des bibliothèques)
- Modifier : `DEVELOPMENT.md` (outils embarqués, signature, liens du build de dev), `THIRD_PARTY_NOTICES.md` (FFmpeg lié dynamiquement)

**Interfaces :**
- Produit : `vendor/lib/*.dylib`, les bibliothèques d'ffmpeg nommées par leur nom d'installation (`libavcodec.62.dylib`…), et `vendor/bin/ffmpeg`, `vendor/bin/ffprobe` qui les chargent depuis `@executable_path/../Frameworks/`.

- [ ] **Étape 1 :** dans `fetch-tools.sh`, configurer ffmpeg avec `--enable-shared --disable-static --install-name-dir='@executable_path/../Frameworks'`, garder LAME statique dans `libavcodec`, puis copier dans `vendor/lib` les vraies bibliothèques, sans les liens symboliques. Recompiler aussi quand `vendor/lib/libavcodec.*.dylib` manque : ainsi un `vendor/` resté en statique se met à jour seul.
- [ ] **Étape 2 :** remplacer la vérification `otool` par une vérification de `ffmpeg`, `ffprobe` et de chaque bibliothèque. Seuls `/usr/lib/`, `/System/Library/` et `@executable_path/../Frameworks/lib(av|sw)` sont autorisés.
- [ ] **Étape 3 :** lancer `FORCE=ffmpeg ./scripts/fetch-tools.sh`. Attendu : `✓ ffmpeg 9.0.3 with LAME 3.100`, et `vendor/bin/ffprobe` pèse moins de 1 Mo.
- [ ] **Étape 4 :** dans `build.sh`, copier `vendor/lib/*.dylib` dans `Contents/Frameworks/` et les signer avant `ffmpeg` et `ffprobe`.
- [ ] **Étape 5 :** lancer `INSTALL=0 ./build.sh`. Vérifier que :
  - `build/Kanif.app/Contents/MacOS/ffmpeg -version` et `ffprobe -version` s'exécutent sous `env -i` ;
  - `codesign --verify --deep --strict build/Kanif.app` passe ;
  - le dossier de l'app a perdu environ 20 Mo (comparer avec `du -sh`).
- [ ] **Étape 6 :** convertir avec le build de dev une vidéo, un son et une image : `--tool convert-media --convert <file>`, plus `--change` pour MP4, ProRes, GIF, MP3, M4A, WAV, JPEG et HEIC. Les huit fichiers sont produits, et `ffprobe` les lit avec la durée attendue (±0,1 s).
- [ ] **Étape 7 :** commit « ffmpeg and ffprobe share one set of libraries ».

### Tâche 2 : prototype du Python partagé (étape de décision)

**Fichiers :** rien dans le dépôt. Tout se passe dans le scratchpad, sous `proto-python/`.

**Interfaces :**
- Produit : les décisions écrites en tête de la tâche 3, à savoir :
  - où vit Python dans l'app (`Contents/Resources/python` par défaut) ;
  - la liste de ce qu'on retire de la bibliothèque standard ;
  - les sources gardées ou non à côté des bytecodes ;
  - si `python3.14` a besoin d'une permission (entitlement).

- [ ] **Étape 1 :** télécharger le Python standalone, le zip `yt-dlp` avec `SHA2-256SUMS`, et les roues de gallery-dl et des dépendances. Pour les roues : `pip download --only-binary :all: --platform macosx_11_0_arm64 --python-version 3.14 --implementation cp`. Vérifier chaque SHA-256.
- [ ] **Étape 2 :** installer les roues dans `lib/python3.14/site-packages`, puis retirer le superflu :
  - `tkinter`, `idlelib`, `turtledemo`, `ensurepip`, `test`, `pydoc_data` ;
  - `config-3.14-darwin`, `include/`, `share/`, `pip` ;
  - Tcl/Tk.
  
  Compiler ensuite avec `compileall --invalidation-mode unchecked-hash`.
- [ ] **Étape 3 :** signer chaque Mach-O avec `--options runtime --timestamp`, sans aucune permission, puis vérifier :
  - `python -I -B -c "import ssl, sqlite3, ctypes, curl_cffi, Cryptodome.Cipher.AES, brotli, websockets, yt_dlp_ejs"` passe ;
  - `python -I -B <dossier avec espace>/yt-dlp -v --simulate` liste les huit bibliothèques sous « Optional libraries », sans mutagen ;
  - `--list-impersonate-targets` montre curl_cffi disponible ;
  - tout cela tourne sous `env -i PATH=/usr/bin:/bin`.
- [ ] **Étape 4 :** mesurer et comparer aux critères. Le résultat va dans le rapport à l'utilisateur.

  | Mesure | Aujourd'hui | Critère |
  |---|---|---|
  | `yt-dlp --version` | 8,3 s | < 1,5 s |
  | `gallery-dl --version` | 3,8 s | < 1 s |
  | Poids (Python + paquets + zip + roue) | 58 Mo | < 58 Mo |
  | Copie de yt-dlp dans Application Support | 36 Mo | < 5 Mo |

- [ ] **Étape 5 :** `-U` sur une copie de la version 2026.11.23 du zip, dans un dossier temporaire. La copie se met à jour, et `--version` donne la dernière version.
- [ ] **Étape 6 :** test réel :
  - une vidéo publique courte (TED) avec `--ffmpeg-location` sur le ffmpeg de la tâche 1 ;
  - un post public en images avec gallery-dl ;
  - les mêmes avec les outils actuels, pour comparer : fichiers identiques en format et en durée.
- [ ] **Décision :**
  - si le démarrage, la signature ou `-U` échoue sans remède dans le prototype, on s'arrête là et on fait le rapport : les tâches 1 et 4 sortent seules ;
  - sinon, on passe à la tâche 3.

### Tâche 3 : le Python partagé dans Kanif

**Fichiers :**
- Modifier : `scripts/fetch-tools.sh` (sections yt-dlp et gallery-dl remplacées par une section Python)
- Créer : `scripts/python-packages.txt` (`nom==version --hash=sha256:…`, une ligne par roue)
- Modifier : `build.sh` (`HELPERS=(ffmpeg ffprobe)`, copie de `vendor/python` et du zip, signature)
- Supprimer : `Resources/yt-dlp.entitlements`, `Resources/gallery-dl.entitlements`
- Modifier : `Sources/Kanif/BundledTools.swift`, `DownloadPipeline.swift`, `DownloadMedia.swift`, `GalleryJob.swift`, `DownloadOffer.swift` (types seulement)
- Modifier : `DEVELOPMENT.md`, `THIRD_PARTY_NOTICES.md` (Python, PSF, et la licence de chaque paquet)

**Interfaces :**
- Produit, dans `BundledTools` :

  ```swift
  /// A tool Kanif runs: an executable and the arguments that always come first.
  struct ToolCommand: Sendable { let path: String; let leading: [String] }
  static func python() throws -> URL                 // Contents/Resources/python/bin/python3.14
  static func ytDlp() throws -> ToolCommand          // python -I -B <Application Support>/Kanif/yt-dlp.zip
  static func galleryDl() throws -> ToolCommand      // python -I -B -m gallery_dl
  ```

- Les appels deviennent `Shell.run(command.path, command.leading + arguments)`. `DownloadTools.ytDlp` passe au type `ToolCommand`.
- La copie de yt-dlp s'appelle `yt-dlp.zip`. Un ancien `yt-dlp` (exécutable) trouvé dans Application Support est supprimé.

- [ ] **Étape 1 :** dans `fetch-tools.sh`, une section Python qui télécharge, vérifie, installe `python-packages.txt` avec `pip install --require-hashes --only-binary :all: --target`, allège selon les décisions de la tâche 2, compile, et pose le zip `yt-dlp` vérifié dans `vendor/python-tools/`. Commande : `FORCE=python ./scripts/fetch-tools.sh`. Attendu : une ligne `✓` par élément.
- [ ] **Étape 2 :** dans `build.sh`, copier, puis signer tous les Mach-O de `Resources/python` sans permission. Garder le reste de la signature. Lancer `INSTALL=0 ./build.sh`, puis `codesign --verify --deep --strict` doit passer.
- [ ] **Étape 3 :** `ToolCommand`, `python()`, `ytDlp()` et `galleryDl()`, puis brancher les six appels. Lancer `swift build -c release`, qui compile sans avertissement nouveau.
- [ ] **Étape 4 :** test « copie déjà mise à jour ». Avec `--history-folder` et un faux `yt-dlp` daté de 2099 dans un dossier de support de test, Kanif doit lancer le zip et l'ancien fichier doit avoir disparu.
- [ ] **Étape 5 :** usage réel avec le build de dev (aides développeur, fenêtres hors écran) :
  - téléchargement d'une vidéo, d'un son, et des images d'un post public ;
  - annulation pendant l'analyse d'un lien, puis `pgrep -f "python3.14|ffmpeg"` vide 2 s après ;
  - bouton de mise à jour de yt-dlp (`updateYtDlp`) sur une copie ancienne ;
  - puis `codesign --verify --deep --strict` sur l'app assemblée qui a servi.
- [ ] **Étape 6 :** mesurer le temps entre « Download » et la première ligne de progression, avant et après, sur la même vidéo.
- [ ] **Étape 7 :** commit « One Python for yt-dlp and gallery-dl, nothing unpacked at launch ».

### Tâche 4 : la fenêtre « Sign In Here… » ne garde plus le cache des sites

**Fichiers :**
- Modifier : `Sources/Kanif/SignIns.swift`

**Interfaces :**
- Produit : `static func dropCaches() async` dans `SignIns`. Elle retire de `SignIns.store` les types `WKWebsiteDataTypeDiskCache`, `WKWebsiteDataTypeMemoryCache` et `WKWebsiteDataTypeFetchCache`, et garde les cookies et le stockage des sites.

- [ ] **Étape 1 :** écrire un test hors ligne : un petit programme Swift dans le scratchpad, avec un `WKWebsiteDataStore(forIdentifier:)` de test. Il charge une page locale servie par `python3 -m http.server`, constate que `NetworkCache` dépasse 0, appelle la même suppression, puis constate que `NetworkCache` est vide et que le cookie posé par la page est toujours là.
- [ ] **Étape 2 :** `dropCaches()`, appelée quand la fenêtre de connexion se ferme. Lancer `swift build -c release`.
- [ ] **Étape 3 :** commit « Sign-in window: the sites' cache goes when it closes ».

### Tâche 5 : contrôle d'ensemble

- [ ] **Étape 1 :** `./scripts/make-dmg.sh` dans le worktree. Il compile, notarise et fabrique le .dmg, sans toucher aux notes de la 2.7.0 ni à l'appcast, et sans rien publier. Attendu : app et .dmg « Accepted ». Relever la taille du .dmg.
- [ ] **Étape 2 :** relancer la comparaison d'images des 44 fenêtres (aides développeur). Rien ne doit changer à l'écran.
- [ ] **Étape 3 :** mettre à jour `DEVELOPMENT.md` et faire le commit final.
- [ ] **Étape 4 :** rapport à l'utilisateur :
  - poids et temps, avant et après ;
  - ce qui a été testé pour de vrai ;
  - les décisions qui lui reviennent : fusion, installation, publication.
