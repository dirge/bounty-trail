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
