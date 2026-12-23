# Plan : abandon, puis perte de signal

État au 23 décembre 2026 : plan validé. PR 1 (abandon) fusionnée, PR 2 (perte de signal) codée,
**à ne pas fusionner avant le test écran verrouillé**. Référence : `regles-du-jeu.docx`, section 9.

## Décisions

| Question | Décision |
|---|---|
| Départ des 2 et 5 minutes | La dernière position reçue |
| Tolérance de 2 minutes | À chaque coupure, avec les 5 minutes cumulées |
| Affichage de la prime | En pourcentage |
| Abandon pendant une demande de capture | La capture est comptée |

Le cumul avec la sortie de zone attendra : la sortie de zone n'existe pas encore.

## PR 1 : abandon

- **Serveur :** fonction `abandon`, réservée au fugitif, qui termine la partie avec la cause
  `abandon` (déjà prévue dans `functions/outcome.js`).
- **Appli :** bouton « Abandonner » côté fugitif, avec confirmation en deux étapes.
- **Chasseur qui abandonne :** il quitte la partie sans l'interrompre.
- **Tests :** fugitif seul autorisé, partie déjà finie, demande de capture en cours.

## PR 2 : perte de signal

1. **Batterie :** l'appli l'envoie avec chaque position, pour distinguer panne et faute.
   Paquet `battery_plus` (compatibilité avec compileSdk 36 à vérifier). Champ à accepter dans
   `firestore.rules`, facultatif pour les anciennes versions de l'appli.
2. **Compteur :** un déclencheur Firestore sur la position du fugitif cumule les coupures de
   plus de 90 s. Sans lui, une coupure serait oubliée dès la reconnexion si personne n'avait
   interrogé le serveur entre-temps.
3. **Coupure en cours :** `getReveal` la constate, applique la pénalité et disqualifie à
   5 minutes (`signal-fault`, ou `signal-breakdown` si la batterie était sous 5 %).
4. **Dernier cercle connu :** calculé une seule fois côté serveur, puis figé. La position exacte
   ne sort jamais.
5. **Appli :** « Signal du fugitif perdu » et la prime restante chez les chasseurs, alerte chez
   le fugitif à la reconnexion. Interrogation du serveur toutes les 30 s au plus.
6. **Tests :** seuils de 90 s, 2 et 5 minutes, cumul, batterie, fin du temps pendant une coupure.

**Risque principal :** un téléphone qui suspend l'appli écran verrouillé ferait disqualifier un
fugitif honnête. Faire le test écran verrouillé **avant** de fusionner la PR 2.
