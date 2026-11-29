# GLACETRACK Mobile (Flutter)

Application terrain **offline-first** pour **Android et iOS**.

## Stack locale

- **SQLite** via `sqflite` (équivalent pratique de Drift pour le cache local typé métier)
- File de mutations (`pending_mutations`) poussée de façon **idempotente** (`POST /api/sync/push` + table `mutation_recue`)
- Tirage incrémental (`GET /api/sync/pull?since=…`)

L’architecture (tables locales + file de sync + curseur) est compatible avec une migration ultérieure vers **Drift** (`drift` + `build_runner`) sans changer le protocole API.

## Prérequis

- Flutter 3.22+ (stable), Android SDK et/ou Xcode

## Lancer

```bash
cd mobile
flutter pub get

# Émulateur Android (API sur la machine hôte)
flutter run --dart-define=API_BASE=http://10.0.2.2:8000

# Simulateur iOS
flutter run --dart-define=API_BASE=http://127.0.0.1:8000
```

Après connexion, enregistrer un appareil (`POST /api/sync/appareils`, code ex. `A010`) et stocker `appareil_id` dans les préférences pour activer le push.

## Comptes démo

Voir le README racine.
