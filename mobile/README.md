# GLACETRACK Mobile (Flutter)

Application terrain **offline-first** pour **Android et iOS**, alignée schéma / API v2.1 (mêmes JWT et rôles que le web).

## Fonctions v1

| Rôle | Écrans |
|---|---|
| **Technicien** | Interventions assignées → diagnostic, pièces, photos AVANT/APRES, visite GPS, clôture/signature |
| **Auditeur** | Audits planifiés → checklist critères, photos, clôture `TERMINE` |
| **Détaillant** | Frigos / contrats, déclaration panne + photos, suivi réclamations locales |
| **Gros / société** | Synthèse frigos + interventions + audits (lecture + sync) |

Commun : login JWT, sync pull/push incrémental, file photos, scan QR frigo (caméra ou saisie).

## Stack locale

- **SQLite** via `sqflite` — cache miroir des tables sync (`point_vente`, `refrigerateur`, `affectation_equipement`, `reclamation`, `intervention`, `audit`, `resultat_audit`, `modele_audit`, `critere_audit`, `contrat`, `piece_jointe`)
- File `pending_mutations` → `POST /api/sync/push` (idempotent via `mutation_recue`)
- File `pending_photos` → `POST /api/documents/upload` au sync
- Tirage `GET /api/sync/pull?since=…` (+ modèles/critères audit à chaque pull)

Le schéma et les upsert sont **Drift-ready** (mêmes tables / colonnes) : migration possible vers `drift` + `build_runner` sans changer le protocole API.

Mutations push supportées côté API : `visite.create`, `reclamation.create`, `intervention.update`, `audit.update`, `resultat_audit.upsert`, `point_vente.update`, `notification.lue`, `action_corrective.statut`.

## Prérequis

- Flutter **3.22+** (testé 3.50.x), Dart 3.3+
- **Android** : Android SDK + émulateur ou appareil USB
- **iOS** : macOS + Xcode + simulateur (non disponible sur ce runner Linux CI)

### Blockers environnement cloud actuel

Sur l’agent Linux de ce dépôt :

| Capacité | État |
|---|---|
| Flutter SDK | OK (`3.50.1`) |
| `flutter analyze` / tests unitaires Dart | OK |
| Android SDK / émulateur | **Absent** — `flutter doctor` : *Unable to locate Android SDK* |
| iOS / Xcode | **Absent** (Linux) |
| Linux desktop | ninja + GTK manquants |

→ Le code et le projet Android/iOS sont livrés ; le run device se fait sur une machine développeur.

## Lancer (machine développeur)

**Recommandé — script tout-en-un** (DB + API + web + mobile) :

```bash
# à la racine du repo
./scripts/dev-laptop.sh --device android
# ou stack web seule
./scripts/dev-laptop.sh --no-mobile
```

Manuel :

```bash
cd mobile
flutter pub get

# Port API hôte = 8001 (docker-compose : "8001:8000", ou uvicorn --port 8001)

# Émulateur Android (API sur la machine hôte)
flutter run -d android --dart-define=API_BASE=http://10.0.2.2:8001

# Appareil Android physique (IP LAN de la machine API)
flutter run -d <device-id> --dart-define=API_BASE=http://192.168.x.x:8001

# Simulateur iOS
flutter run -d ios --dart-define=API_BASE=http://127.0.0.1:8001
```

Si `flutter: command not found`, ajoute le SDK au PATH (ex. `export PATH="$HOME/flutter/bin:$PATH"`) ou utilise le chemin absolu.

### WSL2 + émulateur Android Studio (Windows)

Flutter dans Ubuntu/WSL ne voit **pas** l’AVD Windows (`flutter devices` → seulement `Linux`). Il faut brancher ADB sur le serveur Windows :

1. **PowerShell (Windows)** — démarrer adb en écoute réseau :

```powershell
$adb = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe"
& $adb kill-server
& $adb -a -P 5037 start-server
& $adb devices   # doit lister emulator-5554
```

2. **Terminal WSL** (une commande à la fois — `source` ne doit pas fermer le terminal) :

```bash
cd ~/projet/GLACETRACK
git pull
source ./scripts/wsl-android-bridge.sh
```

Vérifiez que le prompt revient, puis :

```bash
flutter devices   # doit montrer l’émulateur
cd ~/projet/GLACETRACK/mobile
flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001
```

(`10.0.2.2` = localhost Windows vu depuis l’émulateur ; Docker WSL sur `:8001` est en général joignable via le port forwarding WSL.)

Alternative : lancer Flutter depuis **PowerShell Windows** sur le projet
`\\wsl$\Ubuntu\home\<user>\projet\GLACETRACK\mobile` (évite le pont ADB).

Au premier sync, l’app enregistre un **appareil** (`POST /api/sync/appareils`) et stocke `appareil_id` pour le push.

## Comptes démo

| Identifiant | Mot de passe | Rôle |
|---|---|---|
| `technicien` | `tech123` | Technicien |
| `auditeur` | `audit123` | Auditeur |
| `client.rd01` | `client123` | Détaillant |
| `resp.rgtun01` | `gros123` | Gros |

Voir aussi le README racine du monorepo.

## Permissions natives

- **Android** : `INTERNET`, `CAMERA`, `ACCESS_FINE/COARSE_LOCATION` (`AndroidManifest.xml`)
- **iOS** : caméra, photothèque, localisation when-in-use (`Info.plist`)
