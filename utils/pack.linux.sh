#!/usr/bin/env bash
# Monta el zip que se comparte: instalador + XPI firmado + código fuente (AGPL).
# Uso: bash utils/pack.linux.sh   (o npm run pack:linux)

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(node -p "require('./package.json').version")
XPI=extension-manager-firefox.xpi

[ -f "$XPI" ] || {
  echo "error: falta $XPI; firma la build con web-ext (canal unlisted) antes de empaquetar" >&2
  exit 1
}

python3 - "$XPI" "$VERSION" <<'PY'
import json, sys, zipfile
xpi, version = sys.argv[1:3]
with zipfile.ZipFile(xpi) as z:
    manifest = json.loads(z.read("manifest.json"))
    names = set(z.namelist())
if manifest.get("version") != version:
    sys.exit(f"el XPI es {manifest.get('version')} y package.json dice {version}")
if not any(n.startswith("META-INF/") and n.endswith((".rsa", "cose.sig")) for n in names):
    sys.exit("el XPI no está firmado")
print(f"XPI {version} firmado")
PY

REV=${INSTALLER_REV:-}
SUFFIX=""
[ -n "$REV" ] && SUFFIX="-$REV"
OUT="zip/extension-manager-linux-$VERSION$SUFFIX"
ARCHIVE="zip/extension-manager-linux-$VERSION$SUFFIX.zip"
rm -rf "$OUT" "$ARCHIVE"
mkdir -p "$OUT/fuente"

cp -a packaging/linux/extension-manager.sh packaging/linux/LEEME.md "$OUT/"
chmod +x "$OUT/extension-manager.sh"
cp -a "$XPI" "$OUT/"

for item in src utils test docs package.json package-lock.json webpack.config.js \
            tsconfig.json LICENSE README.md README.en.md README.es.md; do
  [ -e "$item" ] && cp -a "$item" "$OUT/fuente/"
done
find "$OUT/fuente" -type f \( -name secret.js -o -name builderEnv.temp.js \) -delete
rm -rf "$OUT/fuente/src/utils/generate"

if command -v zip >/dev/null 2>&1; then
  (cd zip && zip -qr "$(basename "$ARCHIVE")" "$(basename "$OUT")")
else
  python3 - "$ARCHIVE" "$OUT" <<'PY'
import os, sys, zipfile
archive, out = sys.argv[1:3]
base = os.path.dirname(out)
with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
    for root, _, files in os.walk(out):
        for name in files:
            path = os.path.join(root, name)
            z.write(path, os.path.relpath(path, base))
PY
fi

echo "Creado $ARCHIVE ($(du -h "$ARCHIVE" | cut -f1))"
sha256sum "$ARCHIVE" | cut -d' ' -f1
