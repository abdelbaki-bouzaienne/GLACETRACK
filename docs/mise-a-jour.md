# Mettre à jour GLACETRACK

Le web, l’API et l’APK doivent porter **la même version**. Elle est écrite dans le fichier `VERSION` à la racine du dépôt, et affichée :

- sur l’écran de connexion web et mobile
- dans le menu / le profil
- sur `GET /health` (`"version": "1.1.0"`)

Si l’écran affiche un avertissement du type « Application 1.1.0, API 1.0.0 », une des trois parties n’a pas été reconstruite.

## Checklist unique

À faire **dans cet ordre**, sur le serveur puis pour l’APK :

1. Récupérer le code  
   `git pull`
2. Reconstruire **API et web** (la base n’est pas effacée)  
   `docker compose up -d --build`
3. Vérifier la version API  
   `curl -s http://127.0.0.1:8001/health`  
   (sur OVH : l’URL publique `/health`)  
   La réponse doit contenir la version du fichier `VERSION`.
4. Vérifier le web : ouvrir la page de connexion, la version est sous le formulaire.
5. Reconstruire l’APK **après** l’API, pas avant :  
   `cd mobile`  
   `flutter pub get`  
   `flutter build apk --release --dart-define=API_BASE=https://glacetrack.mindbloom.tn`
6. Installer l’APK  
   `adb install -r build/app/outputs/flutter-apk/app-release.apk`
7. Ouvrir l’app : la version sur l’écran de connexion doit être la même que `/health`.

Un rebuild APK seul ne met pas à jour l’API ni le web.

## Changer le numéro de version

1. Modifier `VERSION` (ex. `1.1.1`)
2. Lancer `./scripts/sync-version.sh` pour aligner l’APK (`pubspec.yaml` et `mobile/lib/app_version.dart`)
3. Suivre la checklist ci-dessus
