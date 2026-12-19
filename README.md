# Bounty Trail

Chasse à l'homme réelle géolocalisée (1 fugitif, 2-3 chasseurs). MVP Android en Flutter + Firebase, cartes OpenStreetMap.

Les règles complètes (v0.4, brouillon) sont dans [`docs/regles-du-jeu.docx`](docs/regles-du-jeu.docx).

## Fonctionnement

1. L'organisateur crée une partie et règle la durée de la chasse (20 à 240 min, 90 par défaut) et l'intervalle entre les apparitions (5 à 30 min, 10 par défaut).
2. Les autres joueurs rejoignent la salle d'attente avec le code à 4 lettres ; l'organisateur choisit le fugitif et lance la partie, une fois la localisation active sur tous les téléphones.
3. La chasse commence dès le lancement : chacun part de là où il se trouve, sans avance pour le fugitif.
4. Pendant la chasse, un cercle contenant le fugitif apparaît 30 s sur la carte des chasseurs, à intervalle régulier. Il rétrécit au fil de la partie (300, 250, puis 150 m de diamètre) et apparaît toutes les 5 min en fin de chasse.

La position continue d'être envoyée en arrière-plan, grâce à un service de premier plan Android.

**Pas encore implémenté :** capture, sortie de zone, détresse, indices, leurres, build signé pour Google Play.

## Structure

- `lib/` : application Flutter (`screens/`, `services/`, `widgets/`)
- `functions/` : Cloud Functions (lancement de la partie, cercle du fugitif)
- `firestore.rules` : règles d'accès Firestore
- `test/` : tests Flutter et captures d'écran
- `docs/` : règles du jeu

## Développement

```
flutter pub get
flutter analyze
flutter test
flutter run
```

Pour voir l'interface dans Chrome avec des données fictives, sans Firebase ni GPS :

```
flutter run -d chrome --dart-define=UI_PREVIEW=true
```

Si Flutter ne détecte pas Chrome (par exemple installé via Flatpak), servir l'aperçu en local et l'ouvrir à la main dans n'importe quel navigateur :

```
flutter run -d web-server --web-port=8123 --dart-define=UI_PREVIEW=true
```

Puis ouvrir `http://localhost:8123`. Si le port est déjà pris (`Address already in use`), en choisir un autre. La touche `r` recharge à chaud.

Pour générer les captures d'écran en local :

```
flutter test test/screenshots --dart-define=SCREENSHOTS_DIR=/chemin/dossier
```

Ne jamais committer de clés de signature (`*.jks`, `key.properties`) ni de secrets Firebase privés.

## Cloud Functions (cercle du fugitif)

Dossier `functions/` (Node 22, région `europe-west1`). La position exacte n'est jamais lisible côté client : `getReveal` ne sert le cercle aux chasseurs que pendant les apparitions (règles v0.4 §5).

```
cd functions && npm install && npm test
```

Déploiement, depuis la racine du dépôt (plan Blaze requis), à refaire après toute modification de `functions/` ou de `firestore.rules` :

```
firebase deploy --only functions,firestore:rules --project bounty-trail
```

## CI (GitHub Actions)

Les deux workflows tournent à chaque PR et à chaque push sur `main`. Leurs artefacts se téléchargent depuis l'onglet Actions, en ouvrant l'exécution.

- **Build APK** : analyse, teste et construit un APK debug (artefact `bounty-trail-debug-apk`).
- **Captures d'écran** : produit des PNG des écrans principaux (artefact `captures-ecran`) et ajoute le lien en commentaire de la PR.
