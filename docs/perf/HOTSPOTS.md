# Points chauds

Mesure de référence : [runs/2026-12-05](runs/2026-12-05/README.md) (M1 Pro, 16 Go, macOS 27.2.1, 5 000 notes, 5 passages, build Release) et sa [trace résumée](runs/2026-12-05/trace-summary.md). Classés par gain ressenti sur effort. Une fiche, une PR.

## Vue d'ensemble

| Mesure | Mesuré (95e centile) | Budget | Écart |
| --- | --- | --- | --- |
| Frappe dans la note longue | 41 ms (médiane 35) ; après H1 et H2 : 12,8 ms (médiane 9,3) | 8 ms | x5, puis x1,6 |
| Ouverture d'une note | 246 ms (médiane 75) ; après H2 : 135 ms la première fois (note longue), 51 ms ensuite | 50 ms | x5, puis x1 en rouvrant |
| Ouverture de la note longue | 201 ms | 100 ms | x2 |
| Lancement jusqu'au coffre ouvert | 2 350 ms (médiane, avec l'attente de calme) ; après H3 : notes affichées à 571 ms, index à jour à 811 ms (médianes à chaud) | 500 ms | x4,7, puis x1,1 |
| Premier clic sur une base | 99 ms (médiane 59) | 50 ms | x2 |
| Changement de vue | 73 ms (médiane 33) | 50 ms | x1,5 |
| Défilement, par pas | 31 ms (médiane 14) ; après H6, par pas de 120 pt : table 13,5 ms en médiane (19,4 au 95e centile), listes ~10 ms (24 à 31) | 16 ms | x1,9, puis x1,2 à x2 au 95e centile |
| Recherche | 10 ms | 50 ms | ok |
| CPU au repos | 0,1 % d'un cœur | ~0 % | ok |
| Mémoire, coffre ouvert puis toutes les vues | 123 puis 161 Mo | à fixer | |

Note de lecture de la trace : `Vaults.start()` et `VaultWindowRoot.body` apparaissent en tête de plusieurs étapes parce qu'ils appellent le benchmark ; ce n'est pas un point chaud (le résumé les ignore désormais).

## H1. La frappe (x5, maintenant x1,6)

- **Mesure de départ** : 35 ms par touche en médiane, 41 ms au 95e centile, sur une note de 100 Ko. Budget 8 ms.
- **Fait** (PR #136), mesuré sur le Mac contre `24d305f`, 100 touches, 3 passages, fenêtre au premier plan : **médiane 28,2 → 15,8 ms (−44 %), 95e centile 35,8 → 24,6 ms (−31 %)**. Faits de la note et texte gardés justes à chaque passage.
  1. L'éditeur n'écrit plus le texte par une liaison observée par SwiftUI : `NoteDocument.text` n'est plus lu par la vue, l'éditeur le lit hors observation (`untrackedText`) et apprend les changements venus d'ailleurs (rechargement, fusion, autre fenêtre) par `watchText`. Avant, chaque touche faisait remettre en page la page de la note (~11 demandes par touche). 34 → 29 ms au 95e centile.
  2. La note ne copie plus le texte entier à chaque touche (`makeContiguousUTF8`, 17 % du temps) : `NoteDocument.typed(by:read:)` le lit seulement pour l'écrire, le montrer dans un autre éditeur, ou quand l'éditeur quitte la note. 28 → 25 ms.
  3. `sizeThatFits` donne à SwiftUI la taille de l'éditeur ; les tableaux cachés ou loin de l'écran sortent de la vue texte (de 28 à 1 dans la note longue), ce qui réduit la mesure Auto Layout de 24 % à 15 % du temps, et la pire touche de 58 à 34 ms.
  - Essayé sans effet : retirer les contraintes des vues de lignes de TextKit (elles sont ajoutées à une vue interne, hors d'atteinte), annulé.
- **Après H2** (la page n'est plus remesurée à chaque touche, voir H2) : **médiane 9,3 ms, 95e centile 12,8 ms** (contre `242a980`, 3 passages).
- **Reste avant H2** (trace de 200 touches, 15 ms par touche) : TextKit lui-même ~47 % (`endEditing`, mise à jour des plages de paragraphes après la touche, curseur) ; Auto Layout ~15 % : chaque vue de ligne ajoutée par TextKit remonte jusqu'à l'hôte SwiftUI de l'éditeur, qui remesure tout son sous-arbre (~5 demandes de mise en page par touche) ; `MarkdownStyler.style` 4 % et `layoutTables` 8 % (recherche des tableaux dans toute la note à chaque touche).
- **Pistes suivantes** : sortir l'éditeur de la mise en page SwiftUI (hôte AppKit pour la page de la note) ; garder la liste des tableaux entre les touches ; mesurer aussi la frappe dans une note de taille courante, la note longue (99 000 caractères, 28 tableaux) étant un cas extrême.
- **Nouvelle étape** `note-scroll` (défilement de la note longue en 24 pas, vérifie que les tableaux montrés sont à l'écran) : 26,6 ms en médiane, 37,1 ms au 95e centile (budget 16).
- **À surveiller** : mémoire en fin de passage 181 → 231 Mo sur ces passages, pas encore expliquée.

## H2. Ouvrir une note (x5, rouvrir maintenant dans le budget)

- **Mesure de départ** : 75 ms en médiane, 246 ms au 95e centile, 649 ms au pire ; note longue 201 ms (première image), 421 ms jusqu'au calme.
- **Cause trouvée** : `KeptHost` est un `NSViewRepresentable` ; SwiftUI demandait à Auto Layout la taille de son `NSHostingView` à travers toutes les vues dedans (environ 880 avec les rangées d'une base), environ 90 fois pendant que le panneau de note glisse, soit ~200 ms par ouverture ou fermeture, et aussi à chaque touche tapée. Repéré en chronométrant chaque `systemLayoutSizeFittingSize` par étape et par vue (`AGATE_PRINT_CHANGES`).
- **Fait** (PR #136) : `KeptHost`, la page d'une base (`NotesHost`) et l'éditeur donnent leur taille à SwiftUI (`sizeThatFits`, la place offerte). Mesuré sur le Mac contre `bf160ce`, 3 passages, 95e centile : fermer une note 191 → 9 ms, rouvrir une note 138 → 54 ms puis 46 ms, note suivante 45 → 26 ms, note longue 170 → 124 ms, ouvrir une base à nouveau 72 → 50 ms ; **frappe 64 → 14,5 ms au 95e centile, médiane 19 → 10,3 ms** (la page était aussi remesurée à chaque touche).
- **Première ouverture** : la note longue était stylée en entier 5 fois avant sa première image (~80 ms chacune) : en posant son texte (le curseur qui bouge), deux fois en recevant sa largeur, une fois par bloc de code coloré ; et la note suivante, dans une autre base, faisait styler encore la note qui partait. Corrigé : une seule passe entière, puis seulement les tableaux, images et diagrammes quand la largeur change ; blocs de code colorés restylés une fois pour tous. **Ouvrir une note : 95e centile 523 → 135 ms, pire 584 → 154 ms** (contre `370901c`, 3 passages).
- **Reste** : la note longue, ~135 ms jusqu'à sa première image (une passe de style entière, ~80 ms) ; l'animation du panneau (~25 images) coûte environ 60 à 90 ms de CPU, dont ~30 ms dans le calcul des zones de déplacement de la fenêtre (`_resetDragMargins`) qui parcourt toutes les vues de la base.
- **Pistes** : styler d'abord la partie visible de la note longue.

## H3. Lancement jusqu'au coffre ouvert (x4,7, maintenant x1,1)

- **Mesure de départ** : le chiffre de 2 350 ms du benchmark comptait une attente de calme et le premier lancement à froid. Avec des repères (`Perf.mark`, lignes `LAUNCH` du benchmark), à chaud : fenêtre à ~420 ms, notes lues dans l'index à ~785 ms, affichées à ~790 ms, index à jour à ~1 125 ms.
- **Trace** (Time Profiler démarré avant l'app) : sur le fil principal, l'app réécrivait son icône dans le Finder à chaque lancement (`NSWorkspace.setIcon`, encodage de l'icône à toutes les tailles, 159 ms, puis jusqu'à ~500 ms selon les jours) et dessinait celle du Dock (87 ms) ; en tâche de fond, lire l'index (`SearchIndex.allItems`, 206 ms, deux fois) passait surtout par `JSONDecoder` pour les propriétés et par `appendingPathComponent`, qui demande au disque si chaque note est un dossier ; la vérification du coffre par `standardizedFileURL` (un `stat` par fichier).
- **Fait** (PR #136), 5 passages alternés, médianes à chaud sur 5 000 notes :
  1. L'icône du Finder n'est réécrite que si elle a changé (clé `finderIcon`, avec la version de l'app), et après l'affichage du coffre. Contre `009feb1` : **notes affichées 1 134 → 721 ms, index à jour 1 495 → 1 064 ms**.
  2. Les propriétés de l'index sont lues par un petit lecteur JSON strict sur les octets (`PropertiesJSON`), `Codable` pour toute autre forme (`JSONSerialization` essayé : pas plus rapide, ses conversions coûtent plus que la lecture) ; URL des notes sans appel au disque (`fileURL(forRelativePath:)`) ; chemins relatifs sans `standardizedFileURL` quand il n'y a rien à normaliser, y compris par `/private` ; icône du Dock dessinée une seconde après le lancement (Apricot, celle du paquet, s'affiche jusque-là). Contre `d007c43` : **fenêtre 372 → 251 ms, notes affichées 783 → 571 ms, index à jour 1 121 → 811 ms**. `allItems` 217 → 73 ms, la note lue depuis l'index 202 → 28 ms.
- **Reste** : de la fin du lancement aux notes lues, le fil principal est occupé 245 ms sur 251 : mise en page AppKit (~105 ms) et commit Core Animation (~83 ms), plus la barre d'outils (`MainToolbar.install`, ~21 ms) ; après l'affichage, `WallLayout` (~37 ms) et `KeptHostingView.layout` (~20 ms). La vérification du coffre en tâche de fond est passée de 359 à 141 ms (`itemFiles(inBase:)` ~38 ms). Les menus construits par SwiftUI avant le lancement (~84 ms) restent à regarder.
- **Pistes** : moins de vues mises en page avant la première image (rangées hors écran de la base, barre latérale) ; vérifier ce que coûte le commit Core Animation.

## H4. Couleur de page recalculée à chaque dessin (gain rapide)

- **Trace** : `Palette.resolvedPage` et `PageTint.mix` pèsent 5 % et 4 % du temps de chaque changement de vue, 5 % de l'ouverture d'une base, aussi au lancement et en fermant une note.
- **Cause** : `Palette.page` (`App/Agate/Theme.swift:219`) est une couleur dynamique dont la fonction convertit deux couleurs en sRGB et les mélange (`App/Shared/PageTint.swift:65`) chaque fois qu'AppKit la résout, donc à chaque cellule et rangée dessinée.
- **Correction** : garder le résultat par (clair/sombre, Boring Mode, accent) ; idem pour `raised` et `chosen`.
- **Gain attendu** : ~5 à 9 % sur vues et bases. **Effort** : faible.

## H5. Changer de vue et ouvrir une base (première image dans le budget)

- **Mesure** (`7f74c89`, 3 bases, 3 passages, Mac au repos) : première image d'un changement de vue 6 à 27 ms en médiane (budget 50), ouvrir une base à nouveau ~0 à 40 ms, ouvrir une base la première fois 24 à 70 ms ; première visite du tableau Kanban ~71 à 79 ms. Le « calme » arrive 340 à 500 ms après, dont environ la moitié sans travail sur le fil principal : l'animation de la barre des vues (ressort, `ViewsToolbarView`) et l'arrivée des lignes (`enterCards`), voulues.
- **Trace** : le modèle SwiftUI d'Instruments n'enregistre rien pour Agate (essayé en attachant, en build signée et en lançant). Time Profiler : les `body` ne coûtent presque rien ; un changement de vue est surtout la mise en page de la barre d'outils (`NSToolbarView layout`, qui fait aussi passer SwiftUI), `_resetDragMargins` et le commit Core Animation, à chaque image de l'animation de la barre des vues (sa largeur change par contrainte). `AGATE_PRINT_CHANGES` : 4 `body` par changement de vue (BaseView, NotesView, WindowTitle par la table des vues ouvertes par base, NotePanel).
- **Fait** (PR #136) : `automaticallyAdjustsContentInsets` n'est plus remis à faux à chaque vue montrée (le poser, même à la même valeur, fait remettre en page la barre de titre par AppKit) ; les vues de défilement des pages naissent sans.
- **Reste** : la première visite du Kanban mesure la hauteur de toutes ses cartes (~50 ms, `CardMeasures` → `CellDrawing.lines`) ; l'animation de la barre des vues remet en page toute la barre d'outils à chaque image (~4 ms par image), à revoir seulement si elle saccade.

## H6. Défilement (x1,9, la table maintenant x1,2)

- **Mesure de départ** (`fce1e7a`) : le pas `scroll` du benchmark saute un quart des rangées, plus de 5 écrans : chaque pas montre un écran entier de rangées neuves. Table ~35 ms en médiane, listes ~22 ms, aucune vue dans le budget. D'où un nouveau pas, `scroll-smooth` (120 pt par pas, 40 pas par vue, seulement s'il est demandé dans `AGATE_BENCHMARK_STEPS`), plus proche d'une image d'un vrai geste au trackpad.
- **Trace** : environ deux tiers du temps est dans Core Animation (dessin des calques, puis rejeu de leurs dessins dans leurs images), un cinquième dans le défilement de la vue (préparation des rangées) ; notre dessin (`GridCell.draw`, `ChecklistRowView.drawBackground`, `CardFields.drawList`) entre 7 et 30 % selon la vue. Seules les rangées nouvellement montrées sont redessinées à chaque pas (table et To Do vérifiés).
- **Fait** (PR #136) : lignes Core Text gardées par texte et police (une rangée mesurait ses valeurs pour les placer, puis les remettait en forme pour les dessiner) ; symboles peints gardés par une clé struct plutôt qu'une chaîne de huit nombres écrite à chaque dessin ; remplissages sans `NSBezierPath`. Contre `05edd57`, 3 bases de 500 notes, 3 passages alternés :
  - `scroll-smooth`, médiane : table 15,2 → 13,5 ms (pas au-dessus de 16 ms : 151 → 87 sur 360), List 11,1 → 9,8, To Do 12,4 → 11,0 ; fil principal occupé en médiane 14,4 → 13,0 (table), 10,2 → 9,1 (List), 11,1 → 9,6 (To Do).
  - `scroll`, médiane : table 35,6 → 26,3 ms, List 18,2 → 14,7, To Do 20,1 → 19,6.
  - Les queues des listes ne s'améliorent pas (95e centile List 17,4 → 24,5 ms en `scroll-smooth`, To Do 34 → 31) : pas expliqué, possiblement du bruit ; à revérifier.
- **Essayé sans effet** : demander des calques 8 bits aux rangées et cellules (`contentsFormat`) : lldb montre qu'ils l'étaient déjà. Le temps `rgba64_*` (~5 ms par grand pas de table) vient d'un autre calque, pas encore identifié (vue de défilement, vue du document, ou un calque sans vue). Annulé.
- **Pics** de 100 à 400 ms pendant le défilement : surtout de l'attente, le fil principal peu occupé ; celui tracé est AppKit qui enregistre en tâche de fond une capture compressée de la fenêtre pour la restauration (`NSPersistentUIFileManager writeWindowSnapshot`, deflate 184 ms). Pas notre dessin.
- **Calque en 16 bits trouvé** (lldb, parcours de tous les calques de la fenêtre) : AppKit dessine le `draw(_:)` d'une vue dans un sous-calque de son calque, au format automatique, qui prend 16 bits par canal sur un écran avec de la marge EDR (la plupart des Mac portables). Les rangées (`GridRowView`, `ChecklistRowView`) et toutes les cellules de la table le gardent maintenant en 8 bits avant de dessiner (`keepsDrawingInEightBits`). Trace : temps `rgba64_*`/`CGSFillDRAM64` 72 → 0 ms et compositing 16 bits (`vCGCompositeConstShape_ARGB16F`, 327 ms) disparu en défilement fluide de la table ; rejeu des calques 606 → 31 ms. Sur un Mac au repos, le benchmark ne voit pas de différence (table ~12 ms par pas, listes ~9 ms en médiane) : le gain se voit quand le Mac est chargé.
- **Reste** : la préparation des rangées par la table (~7 %) ; 8 calques encore automatiques (barre latérale SwiftUI, en-tête de la table, fond).

## H7. Ce que le nouveau design a ralenti (27 décembre, PR 28)

- **Mesure de départ** (Mac, Release, 5 000 notes, 10 bases, 3 passages), avant (`c1cf5fc`) et après le nouveau design (`dbf9eca`), médianes : rouvrir une base 39,6 → 89,4 ms, changer de vue 31,1 → 55,4 ms, un pas de défilement 14,3 → 20,7 ms, mémoire coffre ouvert 95 → 125 Mo.
- **Trace** (Time Profiler) : la List demande la hauteur de toutes ses lignes dès qu'elle montre une base. Chaque ligne relisait ses valeurs (`ListPill.pills`, 20 % du temps d'un changement de vue), et presque tout ce temps partait dans les dates : le libellé déjà écrit (« 1 Jan ») était relu comme une date par trois formateurs, qui échouaient tous (19 %).
- **Fait** (`3406057`) : `DateParsing.parse` refuse tout de suite un texte qui ne commence pas par une année ; les textes de la ligne grise ne sont plus mesurés comme des bulles ; une ligne lue est gardée tant que sa note ne change pas ; quand la largeur change, seules les lignes dont les valeurs passent à la ligne reprennent leur hauteur.
- **Mémoire** : `vmmap` compare les deux versions, la hausse est dans Core Animation (4 → 21 Mo dès Home). Chaque dossier de Home gardait une trentaine de calques, dont deux flous. **Fait** (`0b2b91c`) : un dossier fermé est une seule image, comme sur l'iPhone (`HomeFolderArt`, partagé) ; le dossier lui-même ne prend sa place que pendant qu'il s'ouvre.

| Médiane, Mac | Avant le design | Nouveau design | Optimisé |
|---|---|---|---|
| Rouvrir une base | 39,6 ms | 89,4 ms | **37 à 50 ms** |
| Changer de vue | 31,1 ms | 55,4 ms | **30,7 ms** |
| Un pas de défilement (¼ de page) | 14,3 ms | 20,7 ms | **15,6 ms** |
| Lancement jusqu'au coffre calme | 2 046 ms | 1 307 ms | **1 179 ms** |
| Mémoire sur Home (`footprint`) | 88 Mo | 123 Mo | **96 Mo** |
| Mémoire après toutes les vues | 113 Mo | 170 Mo | **149 Mo** |

- **Fermer une note** reste à ~25 ms (10,5 avant) : voulu. La vue reprend sa place entière dès le clic, une seule fois, et la carte de la note glisse par-dessus ; avant, ce travail venait à la fin de l'animation.
- **iPhone** : pas de recul. La frappe dans la note longue a deux bosses (vers 4 et 12 ms) et sa médiane saute de l'une à l'autre selon le passage : sur 300 touches, 95e centile 16,6 → 17,1 ms. Mémoire à l'ouverture 41 → 39 Mo. Au passage, les blocs de code d'une note qui s'ouvre sont coloriés ensemble au lieu d'être tous restylés à chaque bloc prêt.
- **Reste** : ~20 Mo rendus par l'app mais gardés par le système après le passage sur toutes les vues (`Malloc Large (empty)`), origine non trouvée ; la Table dépasse 16 ms sur 43 % des pas de `scroll-smooth` (35 % avant).

## iPhone (phase 6)

- **Mesure** (simulateur iPhone 17, iOS 27, build Release, 5 000 notes, `scripts/time_iphone.sh`) : lire une base 13 à 15 ms en médiane, calculer une vue 0,1 ms, ouvrir une note 2,5 à 5 ms (note longue au pire ~11 ms), revenir dans l'app 220 à 400 ms (`reloadEverything`, hors fil principal surtout) ; ouvrir le coffre 0,5 à 0,75 s jusqu'aux bases, 1,4 s au tout premier lancement à froid ; mémoire 19 Mo au lancement, 69 à 82 Mo au plus.
- **Vrai iPhone** (iPhone 14 Pro, iOS 27.2, build Release + `SCRIPTED_RUNS` signée par l'équipe personnelle, lancée par `devicectl` avec le coffre copié dans le conteneur de l'app). Le benchmark ouvre maintenant la note longue (~99 Ko, 28 tableaux, 14 blocs de code) à l'écran, y tape 100 touches et la fait défiler, chaque pas chronométré jusqu'au sommeil de la boucle principale après la validation de Core Animation ; il vérifie que le texte tapé arrive dans la note, que les faits de `MarkdownScan` restent justes et que les tableaux à l'écran sont dessinés sur leur Markdown une fois la page posée.
- **Frappe** : 100 à 160 ms par touche (P95 ~175 ms), mémoire jusqu'à 700 Mo. Causes et corrections, mesurées une à une :
  1. Toute la note restylée à chaque touche (63 % du temps, regex sur 99 000 caractères) : une modification qui ne passe pas par `shouldChangeTextIn` (l'`insertText` de la vue, la dictée, l'annulation) n'avait pas de plage ; elle est maintenant prise là où le `NSTextStorage` l'a vue, et l'éditeur annonce chaque modification à `MarkdownScan` comme sur Mac → **5 à 6 ms** en médiane.
  2. Les 28 tableaux redessinés à chaque touche (leur mise en page réaffectée) : redessinés seulement quand leur Markdown ou la page change → P95 73 → 13–18 ms.
  3. Le texte entier copié dans une `String` à chaque touche et SwiftUI qui remettait à jour l'éditeur et son en-tête (liaison `$document.text`) : l'éditeur suit maintenant le `NoteDocument` comme sur Mac (`typed(by:read:)`, `watchText`) ; après une touche, seuls les tableaux près de l'écran sont relus, les autres quand la frappe s'arrête ; `MarkdownScan` cherche les marques de bloc sur place plutôt que caractère par caractère.
  - Résultat : **1,3 ms en médiane, P95 5,6–5,8 ms, pire 7–9 ms** (budget 16 ms).
- **Mémoire de la note longue** : 335 Mo à l'ouverture, dont ~250 Mo pour les tableaux (~9 Mo chacun : leur grille dessinée à l'échelle 3x). « Près de l'écran » se calculait en caractères, qui allaient jusqu'à la fin de la note tant que TextKit n'avait mis en page que l'écran : tous les tableaux étaient dessinés à l'ouverture, et vider le calque d'une grille ne rendait pas sa mémoire. Les tableaux se dessinent maintenant selon leur place (± un écran) et un tableau loin de l'écran lâche sa grille. **Note ouverte 335 → 72–93 Mo, pic 440 → ~190 Mo, fin de passe 330 → ~105 Mo** ; ouvrir la note 460 → ~390 ms.
- **Défilement** : moins de 1 ms par image en médiane, P95 0,5–1,4 ms ; une image isolée de 60 à 90 ms par passe (mise en page de texte neuf). Sauter dans la note : 1,5 ms en médiane, P95 8–23 ms.
- **Revenir dans l'app** : ~590 ms sur l'iPhone (220–400 ms au simulateur), stable.
- **Reste vu** : pendant un défilement très rapide ou juste après un saut, les puces et cases peuvent être dessinées une à deux lignes trop haut un instant (captures d'écran), puis justes une fois la page posée. Le code des décorations n'a pas changé ici ; un essai de mise en page par zone l'aggravait et a été retiré. Instruments ne voit pas l'iPhone pour lancer ou s'attacher à l'app (« Animation Hitches », « Allocations » impossibles) : seul le profil de tout l'appareil marche.

## Poids de l'app (phase 7)

- **Mac** (build Release, universelle, non dépouillée) : 72 Mo, dont binaire 47 Mo (11,7 Mo par architecture une fois dépouillé : une archive App Store le dépouille), `Assets.car` 12,9 Mo (les 8 icônes, ~1,5 Mo chacune, l'image 1024 px deux fois), grammaires Shiki 10 Mo (260 langages, 65 thèmes dont 2 servent), `pele.global.js` 0,7 Mo, traductions 0,8 Mo.
- **iPhone** (simulateur) : 115 → **92 Mo**. VaultKit, avec GRDB et Yams, était en double dans l'extension de partage : il est maintenant une bibliothèque dynamique (`VaultKitShared`) dans l'app, que l'extension charge (extension 21 → 4,3 Mo). Le Mac garde VaultKit lié dans son binaire. Les icônes pèsent 37 Mo (six images 1024 px par icône : iPhone et iPad, clair, sombre, teinté) ; l'App Store n'envoie que celles de l'appareil.
- **Grammaires** : Zak a choisi d'en garder une soixantaine. `scripts/prune_shiki.py` écrit `scripts/shiki-unused.xcfilelist` : les 170 grammaires qu'aucun langage gardé n'utilise et les 63 thèmes inutilisés. Une étape de build des deux apps les déclare une à une comme sorties, ce qui laisse la sandbox des scripts active, et les supprime du paquet copié. 90 langages gardés, paquet Shiki 10,1 → 4,2 Mo, **app Mac 72 → 66 Mo, iPhone 92 → 86 Mo**. Vérifié : langages gardés colorés, emacs-lisp et cobol en texte simple, pas de plantage ; builds propres et incrémentales.

## CI

- Les limites du benchmark Mac passent de 500 à 1 000 ms à environ quatre fois le temps mesuré sur un M1 Pro, et couvrent la note suivante, rouvrir et refermer une note.

## Dans le budget

Recherche (7 ms), CPU au repos (0,1 %), aller à l'Accueil (40 ms), revenir à la vue quittée (26 ms), note suivante (41 ms).

## Ordre proposé

1. H4 (rapide, sans risque), 2. H1, 3. H2, 4. H6, 5. H3 et H5 (mesures complémentaires d'abord), puis l'iPhone et la légèreté (app de 72 Mo en build de mesure).
