# Plan : zone de jeu, puis sortie de zone

État au 25 décembre 2026 : plan validé. Référence : `regles-du-jeu.docx`, sections 9 et 10.

## Décisions

| Question | Décision |
|---|---|
| Forme de la zone | Un cercle (centre et rayon) |
| Compteurs de 5 minutes | Séparés : un pour la zone, un pour le signal |
| Pénalités simultanées | Pas de cumul : une minute pénalisée ne retire que 10 %, une fois |

Les zones interdites ne sont pas dans ce plan.

## Précisions

| Question | Décision |
|---|---|
| Centre et rayon | Centre = adresse saisie par l'organisateur ; rayon de 250 à 1500 m, 750 m par défaut |
| Imprécision du GPS | Hors zone seulement si la distance au centre, moins la précision GPS, dépasse le rayon |
| Signal perdu alors que le fugitif était dehors | Le compteur hors zone continue jusqu'à une position reçue dans la zone, pour que couper le téléphone ne rapporte rien |
| Les 5 minutes hors zone | Tout le temps passé dehors, les 60 premières secondes de chaque sortie comprises |

## PR 1 : définir la zone

- **Salle d'attente :** l'organisateur saisit l'adresse du centre (suggestions Photon,
  données OpenStreetMap) et règle le rayon au curseur.
  Tous les joueurs la voient sur une carte avant le lancement.
- **Données :** `games/{code}.zone = { lat, lng, radiusM }`, modifiable par l'organisateur dans la
  salle d'attente seulement (`firestore.rules`, mêmes bornes que le serveur).
- **Lancement :** `startGame` refuse une partie sans zone. Tous les téléphones devront donc être à
  jour.
- **Partie :** contour de la zone sur la carte, dans une couleur distincte du cercle du fugitif.

## PR 2 : sortie de zone

1. **Détection (serveur) :** le déclencheur sur la position du fugitif ouvre et ferme les sorties.
   Les positions arrivant toutes les 30 s, la détection a la même finesse.
2. **Pénalité :** après 60 s dehors, -10 % par minute. La prime se calcule sur la réunion des
   périodes pénalisées (zone et signal), ce qui évite le cumul.
3. **Disqualification :** 5 minutes cumulées hors zone, cause `out-of-zone` (déjà prévue).
4. **Cercle en continu :** au-delà des 60 s, `getReveal` sert un cercle aux chasseurs. Il reste
   figé tant que le fugitif est dedans et n'est recalculé que s'il en sort : des cercles
   renouvelés à chaque appel permettraient, en les superposant, de retrouver sa position.
5. **Appli :** côté fugitif, alerte et vibration avec le compte à rebours de 60 s ; côté
   chasseurs, « Fugitif hors zone », le cercle et la prime restante.
6. **Tests :** bord de zone et précision GPS, seuils de 60 s et 5 minutes, cumul des sorties,
   chevauchement avec une perte de signal, capture ou fin du temps pendant une sortie.

## Après chaque PR

Redéploiement des Cloud Functions et des règles Firestore, puis essai sur téléphones, dont
l'alerte de sortie écran verrouillé.
