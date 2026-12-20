# GLACETRACK Mobile (Flutter)

Application terrain **offline-first** pour **Android et iOS**, alignée schéma / API v2.1 (mêmes JWT et rôles que le web).

## Fonctions v1

| Rôle | Écrans |
|---|---|
| **Technicien** | Interventions assignées → diagnostic, pièces, photos AVANT/APRES, visite GPS, clôture/signature |
| **Auditeur** | Audits planifiés → checklist critères, photos, clôture `TERMINE` |
| **Détaillant** | Conservateurs / contrats, déclaration panne + photos, suivi réclamations locales |
| **Gros** | Carte, clients, points de vente, conservateurs, contrats. Menu : affectations, réclamations, audits |
| **Société** | Carte, conservateurs, interventions, audits. Menu : clients, PDV, affectations, réclamations, contrats |
| **Admin** | Dashboard, utilisateurs, référentiels, configuration, mon profil (sans parc) |

Commun : login JWT, menu (tiroir) aligné sur le web par rôle, sync pull/push incrémental, file photos, scan QR conservateur (caméra ou saisie). La carte charge `GET /api/carte/points-vente`, comme le web : filtres, volumes en litres, itinéraire GPS via OSRM.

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

L’AVD tourne sous **Windows** ; Flutter dans **WSL** ne le voit souvent pas
(`Connection refused` sur `127.0.0.1:5555`). Ne pointez **pas** Android Studio
vers `\\wsl$\...\flutter` (UNC → *Dart SDK not configured* / *device daemon exited*).

**Chemin recommandé — copie NTFS Windows (obligatoire pour `flutter run`)**

`\\wsl$\` / `subst Z:` **ne supportent pas les file locks** → Flutter reste bloqué sur
*Waiting for another flutter command to release the Swift Package Manager lock...*
(même bug que SMB : [flutter#192802](https://github.com/flutter/flutter/issues/192802)).

Copiez le projet sur un disque Windows local :

```powershell
$env:Path = "C:\src\flutter\bin;$env:LOCALAPPDATA\Android\Sdk\platform-tools;$env:LOCALAPPDATA\Android\Sdk\emulator;$env:Path"

# Ctrl+C si un flutter est bloqué, puis :
Get-Process | Where-Object { $_.ProcessName -match 'flutter|dart|dartaotruntime' } | Stop-Process -Force

robocopy \\wsl$\Ubuntu\home\abouzayen\projet\GLACETRACK\mobile C:\src\glacetrack-mobile /MIR /XD build .dart_tool ios\Pods .idea
cd C:\src\glacetrack-mobile
flutter pub get
flutter emulators --launch Medium_Phone_API_37.0
adb wait-for-device
flutter run -d emulator-5554 --dart-define=API_BASE=http://10.0.2.2:8001
```

Après modifs dans WSL : re-`robocopy` vers `C:\src\glacetrack-mobile` (ou développez directement sous `C:\src\...`).

Flutter Windows : `C:\src\flutter` — https://docs.flutter.dev/get-started/install/windows

**Optionnel** — tenter le pont ADB depuis WSL :

```bash
source ./scripts/wsl-android-bridge.sh
# si un device apparaît :
flutter run -d <id> --dart-define=API_BASE=http://10.0.2.2:8001
```

Pour un réseau WSL plus favorable : `%UserProfile%\.wslconfig` avec
`networkingMode=mirrored`, puis `wsl --shutdown`.

Au premier sync, l’app enregistre un **appareil** (`POST /api/sync/appareils`) et stocke `appareil_id` pour le push.

## Comptes démo

| Identifiant | Mot de passe | Rôle |
|---|---|---|
| `technicien` | `tech123` | Technicien |
| `auditeur` | `audit123` | Auditeur |
| `client.rd01` | `client123` | Détaillant |
| `resp.rgtun01` | `gros123` | Revendeur gros |

Voir aussi le README racine du monorepo.

## Permissions natives

- **Android** : `INTERNET`, `CAMERA`, `ACCESS_FINE/COARSE_LOCATION` (`AndroidManifest.xml`)
- **iOS** : caméra, photothèque, localisation when-in-use (`Info.plist`)
