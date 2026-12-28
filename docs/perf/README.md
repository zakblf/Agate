# Vitesse d'Agate : méthode

Agate devient rapide par mesures, pas par relecture de tout le code. Chaque étape écrit un fichier court ici, qui sert d'entrée à l'étape suivante : une IA n'a jamais besoin de lire plus d'une zone à la fois.

| Fichier | Contenu | Produit par |
| --- | --- | --- |
| `MAP.md` | Le code découpé en zones, avec tailles et signes de travail refait par SwiftUI | `python3 scripts/perf_map.py > docs/perf/MAP.md` |
| `CHECKLIST.md` | Ce qu'on vérifie dans chaque zone | à la main |
| `scripts/perf_compare.sh AVANT APRÈS [ÉTAPES]` | Tableau avant/après de deux commits, lancés en alternance, pour chaque PR | sur le Mac |
| `runs/<date>/` | Une mesure : `README.md` (médiane et 95e centile de chaque étape contre son budget), `trace-summary.md` (fonctions les plus coûteuses par étape). Les JSON et journaux bruts restent sur le Mac, hors de git | `scripts/perf_baseline.sh` sur le Mac |
| `HOTSPOTS.md` | Les points chauds classés, une fiche par problème | à la main, à partir des mesures |

## Budgets (Mac, build Release, coffre de 5 000 notes)

| Mesure | Budget |
| --- | --- |
| Lancement jusqu'au coffre ouvert | < 500 ms |
| Clic sur une base ou une vue, première image | < 16 ms en médiane, < 50 ms au 95e centile |
| Frappe dans la note longue (100 Ko) | < 8 ms au 95e centile |
| Recherche | < 50 ms |
| Ouverture d'une note | < 50 ms au 95e centile |
| CPU au repos | ~0 % |

## Boucle de travail

1. `scripts/perf_baseline.sh` sur le Mac : build Release avec le benchmark, 5 passages sur 5 000 notes, puis un passage enregistré par Instruments (Time Profiler et signposts), résumé en texte.
2. Lire `runs/<date>/README.md` et `trace-summary.md`, mettre `HOTSPOTS.md` à jour.
3. Une fiche, une PR : ne lire que la fiche et les fichiers qu'elle cite. La PR montre le tableau avant/après mesuré sur le Mac et ne change aucun comportement visible.
4. Resserrer les limites du benchmark en CI (`.github/workflows/ci.yml`) quand une PR gagne du temps, pour qu'aucune régression ne revienne.
5. Recommencer.

Les traces `.trace` restent sur le Mac (ignorées par git) : ouvre-les dans Instruments pour creuser une fiche.
