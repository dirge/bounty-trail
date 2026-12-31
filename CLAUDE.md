# Bounty Trail — contexte pour Claude

Chasse à l'homme réelle géolocalisée : 1 fugitif, 2-3 chasseurs. MVP Android (Flutter + Firebase), cartes OpenStreetMap (`flutter_map`). Objectif : test interne/fermé Google Play pour un petit groupe d'amis. Répondre en français.

Les règles du jeu (version courante : v0.11) sont dans `docs/regles-du-jeu.docx` (fichier Word). Quand une nouvelle version sort, remplacer ce fichier et mettre à jour le numéro de version ici. Les commentaires du code y renvoient (ex. « règles v0.6 §5 »). En cas de doute sur une règle, demander à Simon.

## Principe de sécurité central
La logique du cercle et des indices tourne **côté serveur** (Cloud Functions). La position exacte du fugitif n'est jamais envoyée aux chasseurs : les positions ne sont pas lisibles côté client (`firestore.rules`), et `getReveal` ne sert le cercle aux chasseurs que pendant les apparitions. Ne jamais contourner ça côté Flutter.

## Pile et structure
- `lib/` : app Flutter. `screens/` (accueil, salle d'attente, partie), `services/` (`game_service.dart` = Firebase, `location_service.dart` = GPS, `preview_services.dart` = faux services), `widgets/` (`hunt_map.dart`, `game_panels.dart`, `background_setup.dart`), `theme.dart` (couleurs, polices Barlow).
- `functions/` : Cloud Functions Node 22, région `europe-west1`. `index.js` expose `startGame`, `getReveal` (qui enregistre aussi la fin de partie : `status: 'over'` et `result`, voir `outcome.js` pour les causes, le vainqueur et la prime), `abandon` (abandon du fugitif, règles dans `abandon.js`), `distress` (bouton d'alerte §11, `distress.js` : arrête la partie sans vainqueur, écrit la position du joueur dans `games/{code}/alerts/{uid}`, seul cas où une position exacte est partagée, et notifie les autres par Firebase Cloud Messaging), `requestCapture` et `answerCapture` (règles `capture.js` : distance de 15 m vérifiée par le serveur, fenêtre de 10 s ; sans réponse du fugitif la capture est validée, il peut la contester et le chasseur patiente alors 30 s ; une demande restée sans réponse est tranchée au prochain `getReveal`) ; `signal.js` porte la perte de signal (§9 : coupure comptée depuis la dernière position reçue, au-delà de 90 s ; 2 min tolérées à chaque coupure puis -10 % de prime par minute ; 5 min cumulées = disqualification, ou partie annulée si batterie sous 5 %) ; le déclencheur `trackSignal` enregistre les coupures dans `games/{code}.signal.gaps` ; `zone.js` valide la zone de jeu (§10 : un cercle centré sur une adresse saisie, cherchée par `lib/services/address_service.dart` avec Photon (suggestions après une pause dans la frappe ; Nominatim les interdit), `games/{code}.zone`, rayon de 250 à 1500 m, à garder identique dans `firestore.rules` et `game_service.dart` ; exigée par `startGame`) et les sorties de zone du fugitif (§9 : suivies par `trackSignal` dans `games/{code}/server/zone`, illisible côté client ; 60 s tolérées par sortie puis -10 % par minute et cercle en continu, figé tant que le fugitif est dedans ; 5 min cumulées = disqualification ; `prize.js` combine sans cumul avec la perte de signal) ; `clues.js` porte les points et les indices (§6 ; `buyClue` les calcule et les débite ; porte-monnaie dans `games/{code}/wallets` et historique du fugitif dans `games/{code}/server`, illisibles côté client ; le « cercle serré » a 30 m de rayon : la position exacte ne sort pas ; plan : `docs/plan-indices-leurres.md`) ; `powers.js` porte les leurres et brouillages (§7 ; `usePower`, état dans `games/{code}/server/powers` ; un leurre fausse un seul achat, cercle serré compris ; un brouillage remontre le cercle précédent avec 100 m de diamètre en plus) ; `account.js` porte la suppression d'un compte (`deleteAccount`, et `purgeDeletedAccount` quand il est supprimé dans la console ; toute nouvelle donnée liée à un joueur doit être ajoutée à `purge` dans `index.js` ; pages web `public/supprimer-mon-compte.html` et `public/confidentialite.html`, Firebase Hosting ; mettre la politique à jour quand l'appli collecte, partage ou efface autre chose) ; `retention.js` porte l'effacement des données de partie (`purgeEndedGame` dès la fin ; 24 h après une alerte ; `sweepGames` toutes les heures ; toute nouvelle collection d'une partie doit être ajoutée à `purgeGame`) ; `schedule.js` calcule le calendrier des apparitions et le diamètre du cercle (réglages de partie et bornes dans `DEFAULTS` et `BOUNDS`, à garder identiques dans `firestore.rules` et `game_service.dart`).
- `firestore.rules`, `firebase.json` : règles et config de déploiement.
- Firebase : projet « bounty-trail », Auth Google obligatoire (`google_sign_in` ; vérifiée aussi par `firestore.rules` et les Cloud Functions ; la console Firebase doit avoir le fournisseur Google, l'empreinte SHA-1 de chaque clé de signature et un `google-services.json` à jour), Firestore. `android/app/google-services.json` est commité volontairement (dépôt privé).
- appId Android : `app.bountytrail.bounty_trail`.

## Commandes
- App : `flutter pub get`, `flutter analyze`, `flutter test`, `flutter run`.
- **Mode aperçu** (données fictives, sans Firebase ni GPS) : `flutter run -d chrome --dart-define=UI_PREVIEW=true`.
- Captures d'écran locales : `flutter test test/screenshots --dart-define=SCREENSHOTS_DIR=/chemin/dossier`.  Ajouter `--dart-define=SCREENSHOTS_PLAY=true` pour du 1080×1920 (Play Store).
- Functions : `cd functions && npm install && npm test` (`node --test`, tests dans les `*.test.js`).
- Déploiement (plan Blaze requis, Simon le lance lui-même) : `firebase deploy --only functions,firestore:rules --project bounty-trail`.

## Version
- Celle de l'appli est dans `pubspec.yaml`, indépendante de la version des règles. La CI remplace le numéro de build par le numéro d'exécution du workflow ; l'accueil affiche les deux.

## CI (GitHub Actions)
- `build.yml` : `flutter analyze`, `flutter test`, puis `flutter build apk --debug` (artefact `bounty-trail-debug-apk`). Il ne réessaie le build que si l'échec vient du téléchargement du NDK.
- Avant de proposer une PR, lancer `flutter analyze` et `flutter test` (et `npm test` si `functions/` change).

- `release.yml` : lancé à la main sur `main`, produit l'AAB signé pour Google Play (secrets `RELEASE_KEYSTORE_BASE64` et `RELEASE_KEYSTORE_PASSWORD` ; marche à suivre dans `docs/publication.md`).

## Pièges connus
- Suivi en arrière-plan : `geolocator` (notification de premier plan) + `permission_handler` **épinglé à ^12** (la 13 exige compileSdk 37, le projet est en 36). Ne pas monter la version sans cela.
- Suivi : `GameScreen` contrôle le GPS toutes les 5 s et relance le flux après une erreur, mais seulement appli visible (Android interdit de démarrer le service depuis l'arrière-plan).
- Huawei / Honor (constaté sur un P20) : EMUI ferme l'appli écran verrouillé, sauf réglage manuel « Lancement d'applications », impossible à lire depuis l'appli. La salle d'attente l'explique (`device_service.dart`) ; si l'appli est fermée quand même, `session_store.dart` permet de reprendre la partie au redémarrage.
- `startGame` exige `gpsReady: true` sur toutes les fiches joueur. Ce champ est tenu à jour par la salle d'attente ; une ancienne version de l'appli bloque donc le lancement.
- Les positions du fugitif sont renvoyées toutes les 30 s ; un fugitif immobile donne « no-position ». L'horloge serveur fait foi pour la fenêtre de 30 s.
- Modifier `functions/` ou `firestore.rules` demande un redéploiement par Simon.

## Reste à faire
- **Google Play** (voir `docs/publication.md` ; le build signé fonctionne) : compte Play, envoi en test interne, SHA-1 de la clé de publication et de la clé Google Play dans Firebase et la clé API, nouveau `google-services.json`, fiche Play (déclaration de localisation en arrière-plan avec vidéo), testeurs. Tester en entier la version de publication (compactée). Risque de refus lié à `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
- **Essais sur téléphones** : zone de jeu et sortie de zone, indices, leurres et brouillages, connexion Google, effacement des données.
- **Fonctions à faire** : zones interdites, capture par QR code (le bouton + confirmation existe).

## Localisation et Google Play
- Toute demande d'autorisation de position passe d'abord par `widgets/location_disclosure.dart` (texte exigé par Google : à mettre à jour si une nouvelle fonction utilise la position en arrière-plan).

## Interface
- Maquette de l'écran de partie (Claude Design, privée, compte de Simon) : https://claude.ai/artifact/MdXLXCyTmo9KkpdDrBgCFr. Le code fait foi pour ce qui est déjà implémenté.
- Style sombre et tendu : ambre = chasseur, bleu clair = fugitif, rouge réservé au cercle et au danger. Utiliser `AppColors` et `displayStyle` (`lib/theme.dart`), pas de couleurs en dur.
- Ne pas afficher de bouton pour une fonction qui n'existe pas encore.

## Conventions
- Ne jamais committer de clés de signature (`*.jks`, `key.properties`) ni de secrets Firebase privés (clés `*-adminsdk-*.json`) ; voir `.gitignore`.
- Texte de l'interface et commentaires en français.
- Branches et PR plutôt que commits directs sur `main`.
