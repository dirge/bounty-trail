# Publier sur Google Play

## 1. Créer la clé de publication (une seule fois)

Il faut l'outil `keytool`, fourni avec Java :

```
sudo apt install openjdk-17-jdk-headless
keytool -genkeypair -v -keystore ~/.android/bounty-trail-release.jks -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 -alias bounty-trail
```

Choisir un mot de passe long, fait de lettres et de chiffres. `keytool` demande aussi un nom et un
pays : ils sont inscrits dans le certificat, visible de qui inspecte l'appli.

**Sauvegarder le fichier et le mot de passe** ailleurs que sur ce poste (gestionnaire de mots de
passe, clé USB). Ne jamais les committer ni les envoyer par message.

## 2. Confier la clé à GitHub

```
base64 -w0 ~/.android/bounty-trail-release.jks | gh secret set RELEASE_KEYSTORE_BASE64
gh secret set RELEASE_KEYSTORE_PASSWORD
```

La seconde commande demande le mot de passe : il n'apparaît pas dans l'historique du terminal.

## 3. Construire

GitHub > Actions > « Build Google Play (signé) » > Run workflow, sur `main`. Télécharger
l'artefact `bounty-trail-release-aab` (gardé 3 jours) et l'envoyer dans la Play Console, piste
« Test interne ».

## 4. Déclarer les empreintes (sinon la connexion Google échoue)

Les empreintes SHA-1 à ajouter dans Firebase (Paramètres du projet > application Android) **et**
dans la restriction Android de la clé API (Google Cloud > API et services > Identifiants) :

- celle de la clé de publication, affichée par le build ;
- celles des clés de signature de Google Play, qui signent l'appli que les testeurs installent. Ce
  sont les plus importantes. La signature étant hybride, il y en a **trois** (classique,
  post-quantique, et classique pour les anciens Android) : Play Console > Signature d'application >
  « Copier toutes les empreintes de certificat » (SHA-1). Ne pas prendre la clé d'importation.

Puis télécharger le nouveau `google-services.json`, remplacer `android/app/google-services.json`
et reconstruire.

## 5. À savoir

- L'appli de test (APK de la CI) et celle de Google Play n'ont pas la même signature : désinstaller
  l'une avant d'installer l'autre.
- La version de publication est compactée par Android : la tester en entier avant d'inviter du monde.
- Fiche Play : déclaration de la localisation en arrière-plan, vidéo de 30 s, politique de
  confidentialité (https://bounty-trail.web.app/confidentialite.html), page de suppression du
  compte (https://bounty-trail.web.app/supprimer-mon-compte.html).
- L'appli demande `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, une autorisation que Google restreint :
  elle peut motiver un refus. Il faudrait alors la retirer et guider le joueur vers les réglages.
