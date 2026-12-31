# Fiche Play : textes et vidéo

## Textes

**Nom** (30 caractères max)

```
Bounty Trail
```

**Description courte** (80 caractères max)

```
Chasse à l'homme grandeur nature : traquez le fugitif entre amis, en vrai.
```

**Description complète** (4000 caractères max)

```
Bounty Trail transforme votre quartier en terrain de chasse. Un joueur prend la fuite, les autres le traquent, à pied, avec leur téléphone.

COMMENT ÇA MARCHE
• Créez une partie et partagez son code à vos amis.
• Choisissez le fugitif et la zone de jeu : un cercle autour d'une adresse, de 250 à 1500 m de rayon.
• La chasse commence. À intervalles réguliers, un cercle apparaît sur la carte des chasseurs : le fugitif est quelque part à l'intérieur.
• Pour capturer, approchez-vous à moins de 15 m. Le serveur vérifie la distance.

POUR LES CHASSEURS
Gagnez des points au fil de la partie et dépensez-les en indices : direction prise par le fugitif, zone chaude ou cercle serré.

POUR LE FUGITIF
Brouillez les pistes avec des leurres qui faussent un indice, ou des brouillages qui dégradent la prochaine apparition. Mais restez dans la zone et gardez votre réseau : les écarts font fondre la prime, et peuvent mener à la disqualification.

VOTRE POSITION
• Pendant une partie, l'application utilise votre position, même écran verrouillé. Une notification « Partie en cours » reste affichée.
• Les chasseurs ne voient que des zones approximatives du fugitif.
• Votre position exacte n'est partagée que si vous déclenchez le bouton d'alerte.
• Les positions sont effacées à la fin de la partie (24 h après une alerte).
• Ni publicité, ni mesure d'audience.

À SAVOIR
• Il faut un compte Google, une connexion Internet et le GPS.
• De 20 minutes à 4 heures de chasse.
• La prime est un score de jeu : aucun argent réel.
• Jeu destiné aux adultes. Un mineur ne joue qu'accompagné d'un adulte responsable.
• Jouez dans le respect du code de la route et des propriétés privées.
```

**Catégorie** : Jeu > Aventure. **Contact** : bountytrail.contact@gmail.com.
**Confidentialité** : https://bounty-trail.web.app/confidentialite.html

## Déclaration de localisation en arrière-plan

**Fonction** (une seule est demandée) :

```
Apparition du cercle du fugitif pendant une partie en cours.
```

**Justification** :

```
Bounty Trail est un jeu de chasse à l'homme en extérieur. Pendant une partie, les chasseurs voient à intervalles réguliers une zone approximative du fugitif, calculée par le serveur à partir de sa position. Les joueurs marchent avec le téléphone en poche, écran verrouillé : sans position en arrière-plan, le cercle n'apparaît plus et la partie est faussée. La collecte n'a lieu que pendant une partie, avec une notification permanente, et s'arrête à la fin.
```

## Vidéo (environ 30 s)

Il faut deux téléphones (la partie exige deux joueurs). Sur le téléphone filmé, celui du
**fugitif**, réinstaller l'appli pour que les autorisations soient redemandées, et se connecter
avant de filmer. Utiliser l'enregistreur d'écran d'Android.

| Temps | À l'écran |
|---|---|
| 0-4 s | Accueil, « Créer une partie ». |
| 4-9 s | Message « Ta localisation », laissé assez longtemps pour être lu, puis « Continuer ». |
| 9-18 s | Demande Android de position, notification, puis « Toujours autoriser » et batterie. |
| 18-22 s | Salle d'attente : fugitif, zone, « Lancer la partie ». |
| 22-26 s | Retour à l'accueil du téléphone, volet des notifications : « Partie en cours ». |
| 26-30 s | Écran du chasseur : le cercle apparaît alors que le fugitif a l'appli en arrière-plan. |

- Couper au montage les attentes, mais garder le message et les demandes d'autorisation.
- Le dernier plan se filme sur l'autre téléphone, au moment d'une apparition.
- Choisir un lieu qui n'est pas le domicile : la carte et l'adresse sont visibles.
- Mettre la vidéo sur YouTube en « non répertoriée » et coller le lien dans la déclaration.

## Visuels à fournir

Icône 512×512, image de présentation 1024×500, au moins deux captures d'écran de téléphone.

Captures de téléphone (1080×1920, PNG sans transparence) : `docs/play-store/capture-*.png`. Pour les régénérer : `flutter test test/screenshots --dart-define=SCREENSHOTS_DIR=/chemin --dart-define=SCREENSHOTS_PLAY=true --dart-define=SCREENSHOTS_MAP=true` (vraies tuiles OpenStreetMap). Ce sont les écrans du mode aperçu (données fictives), pas de vraies parties.

Captures d'appareils pliables (PNG, `docs/play-store/pliable-*.png`) : déplié 1:1 (1920×1920), déplié 4:3 (1920×1440), déplié 3:4 (1440×1920) et écran extérieur plié 10:16 (1200×1920). Pour les régénérer : `flutter test test/screenshots --dart-define=SCREENSHOTS_DIR=/chemin --dart-define=SCREENSHOTS_FOLD=true --dart-define=SCREENSHOTS_MAP=true` (`SCREENSHOTS_MAP` télécharge de vraies tuiles OpenStreetMap avec `curl` ; sans lui, fond neutre).
