# Plan : points et indices, puis leurres et brouillages

État au 25 décembre 2026. Référence : `regles-du-jeu.docx`, sections 6 et 7.

## Décisions

| Question | Décision |
|---|---|
| « Position exacte » (40 pts) | Remplacée par un très petit cercle (30 m de rayon), 10 secondes : la position exacte ne sort pas du serveur |
| Zone chaude | Un cercle autour de la position actuelle, avec la bonne moitié mise en évidence |
| Découpage | PR 1 : points et indices. PR 2 : leurres et brouillages |

## Précisions

- Coûts divisés par deux au dernier quart d'heure, arrondis au supérieur (8, 13, 20).
- Aucun indice quand le signal du fugitif est perdu, ni s'il n'y a rien à montrer : rien n'est débité.
- Direction : déplacement sur les 5 dernières minutes, en 8 secteurs ; « immobile » sous 30 m.
- Les cercles des indices restent figés tant que le fugitif est dedans, pour qu'on ne puisse pas
  les superposer.
- Le fugitif est prévenu de chaque achat (30 s au plus), sans savoir lequel ni par qui.

## PR 1 : points et indices

- **Serveur :** `clues.js` (règles), fonction `buyClue`, historique des positions du fugitif.
  Points, achats et historique sont illisibles côté client.
- **Appli :** bouton « Indices » chez les chasseurs, affichage sur la carte, alerte au fugitif.

## PR 2 : leurres et brouillages

3 leurres (le prochain indice est faux) et 2 brouillages (un par tranche de 30 min : apparition
figée, puis cercle agrandi de 100 m).

| Question | Décision |
|---|---|
| Leurre et cercle serré | Le leurre le fausse aussi : cercle placé à 100 à 200 m |
| « Le prochain indice » | Le premier achat, quel que soit le chasseur, et lui seul |
| « Grossit de 100 m » | 100 m de diamètre en plus |
