# Bounty Trail

Chasse à l'homme réelle géolocalisée (1 fugitif, 2-3 chasseurs). MVP Android en Flutter + Firebase, cartes OpenStreetMap.

## Développement
```
flutter pub get
flutter test
flutter run
```
Le CI (GitHub Actions) analyse, teste et construit un APK debug à chaque PR.

Ne jamais committer de clés de signature (`*.jks`, `key.properties`) ni de secrets Firebase privés.

## Cloud Functions (cercle du fugitif)
Dossier `functions/` (Node 22, région `europe-west1`). La position exacte n'est jamais lisible côté client : `getReveal` ne sert le cercle aux chasseurs que pendant les apparitions (règles v0.3 §5).
```
cd functions && npm install && npm test
firebase deploy --only functions,firestore:rules   # plan Blaze requis
```
