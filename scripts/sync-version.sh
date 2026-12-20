#!/usr/bin/env bash
# Aligne pubspec.yaml et mobile/lib/app_version.dart sur le fichier VERSION.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(tr -d '[:space:]' < "$ROOT/VERSION")"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "VERSION invalide : $VERSION" >&2
  exit 1
fi

BUILD="$(sed -n 's/^version: .*+\([0-9][0-9]*\)$/\1/p' "$ROOT/mobile/pubspec.yaml")"
BUILD="${BUILD:-1}"
python3 - <<PY
from pathlib import Path
root = Path("$ROOT")
version = "$VERSION"
build = "$BUILD"
pubspec = root / "mobile" / "pubspec.yaml"
text = pubspec.read_text(encoding="utf-8")
lines = []
replaced = False
for line in text.splitlines(True):
    if line.startswith("version:"):
        lines.append(f"version: {version}+{build}\n")
        replaced = True
    else:
        lines.append(line)
if not replaced:
    raise SystemExit("ligne version: absente de pubspec.yaml")
pubspec.write_text("".join(lines), encoding="utf-8")
(root / "mobile" / "lib" / "app_version.dart").write_text(
    "/// Version produit, alignée sur le fichier VERSION à la racine du dépôt.\n"
    f"const String appVersion = '{version}';\n",
    encoding="utf-8",
)
for dest in (root / "backend" / "VERSION", root / "web" / "VERSION"):
    dest.write_text(f"{version}\n", encoding="utf-8")
print(f"Version {version} (build {build})")
PY
