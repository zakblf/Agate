# Checklist de revue par zone

Une session relit une zone de `MAP.md` avec cette liste. Chaque « non » devient une fiche dans `HOTSPOTS.md`, avec `fichier:ligne`.

## État et SwiftUI

- [ ] Chaque vue n'observe que les propriétés qu'elle affiche : pas de gros modèle lu en entier dans un `body`.
- [ ] Aucun tri, filtre, formatage ou calcul coûteux dans un `body` : fait une fois et gardé.
- [ ] Identités stables dans les `ForEach`, pas d'`AnyView` dans les listes, conteneurs paresseux pour les longues listes.
- [ ] Pas de chaîne de `.onChange` où un état modifié en déclenche un autre.
- [ ] Pas de `GeometryReader` qui réécrit un état à chaque mise en page.

## Fil principal et repos

- [ ] Aucune lecture de fichier, requête SQLite ou déchiffrement sur le fil principal.
- [ ] Aucune minuterie, animation infinie ou sondage quand rien ne bouge.
- [ ] Écritures disque regroupées après une pause, pas à chaque changement.

## Éditeur

- [ ] Seules les lignes touchées sont restylées à la frappe.
- [ ] Pas de copie du texte complet vers SwiftUI à chaque touche.
- [ ] Expressions régulières, polices et attributs créés une seule fois.

## VaultKit

- [ ] Requêtes SQLite indexées et groupées, recherche plein texte via FTS.
- [ ] Lancement depuis l'index local, sans relire tous les fichiers.
- [ ] Surveillance du dossier par événements, sans rescan complet.

## Légèreté

- [ ] Pas de code mort (outil Periphery).
- [ ] Ressources lourdes (icônes, grammaires Shiki, images) chargées à la demande.
- [ ] Images et aperçus réduits et libérés, pas de note gardée en double en mémoire.
