#!/usr/bin/env bash
# Instala el port de Extension Manager en navegadores Gecko nativos de Linux
# (LibreWolf, Firefox, Firefox ESR, Waterfox, Floorp).
#
# El privilegio de management.setEnabled() viene de una entrada en
# distribution/policies.json con installation_mode normal_installed. Esta entrada
# se pierde cuando el paquete del navegador actualiza su propio fichero, así que
# se desvía con dpkg-divert: el paquete escribe en policies.json.distrib y el
# nuestro (defaults + entrada) queda intacto.
#
# Uso: sudo bash instalar.sh [--dry-run|--check|--refresh|--uninstall]

set -euo pipefail

SELF_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT=$(readlink -f -- "${BASH_SOURCE[0]}")
XPI_NAME="extension-manager-firefox.xpi"
APP_DIR="/usr/local/share/extension-manager"

ROOT="/"
DRY_RUN=0
MODE="install"
SYSTEM=0
VERBOSE=0
XPI="$SELF_DIR/$XPI_NAME"

say() { printf '%s\n' "$*"; }
warn() { printf 'aviso: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
vlog() { if [ "$VERBOSE" -eq 1 ]; then printf '  %s\n' "$*"; fi; }

usage() {
  cat <<'EOF'
Uso: sudo bash instalar.sh [opciones]

  (sin opciones)   instala en todos los navegadores Gecko detectados
  --dry-run        enseña lo que haría, sin escribir nada
  --check          comprueba que la entrada y el XPI siguen en su sitio
  --refresh        regenera la política desde los defaults actuales del navegador
  --uninstall      quita la entrada y el XPI (luego reinicia y desinstala el addon)
  --xpi RUTA       usa otro XPI firmado
  --system         usa /etc/firefox/policies/policies.json (ya existente)
  --root DIR       simula un sistema en DIR (para pruebas; no usa dpkg)
  -v, --verbose    más detalle
  -h, --help       esta ayuda

Navegadores soportados: LibreWolf, Firefox, Firefox ESR, Waterfox y Floorp
instalados como paquete o tarball. Snap, Flatpak y AppImage no están soportados.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1 ;;
    --check) MODE="check" ;;
    --refresh) MODE="refresh" ;;
    --uninstall) MODE="uninstall" ;;
    --system) SYSTEM=1 ;;
    -v|--verbose) VERBOSE=1 ;;
    --xpi)
      shift
      [ $# -gt 0 ] || die "--xpi necesita una ruta"
      XPI=$1
      ;;
    --root)
      shift
      [ $# -gt 0 ] || die "--root necesita una ruta"
      ROOT=${1%/}
      [ -n "$ROOT" ] || ROOT="/"
      ;;
    -h|--help) usage; exit 0 ;;
    *) die "opción desconocida: $1 (usa --help)" ;;
  esac
  shift
done

rootpath() {
  if [ "$ROOT" = "/" ]; then
    printf '%s' "$1"
  else
    printf '%s%s' "$ROOT" "$1"
  fi
}

APP_DIR=$(rootpath "$APP_DIR")
STATE="$APP_DIR/state.json"
XPI_DEST="$APP_DIR/$XPI_NAME"
SYSTEM_POLICY=$(rootpath "/etc/firefox/policies/policies.json")

# ---------------------------------------------------------------- utilidades

version_ge() { # $1 >= $2
  [ "$1" = "$2" ] && return 0
  [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1)" = "$2" ]
}

read_xpi_meta() { # imprime versión e id, o falla con mensaje
  python3 - "$1" <<'PY'
import json, sys, zipfile
path = sys.argv[1]
try:
    z = zipfile.ZipFile(path)
except Exception as exc:
    sys.exit(f"no es un XPI válido: {exc}")
names = set(z.namelist())
if "manifest.json" not in names:
    sys.exit("el XPI no contiene manifest.json")
manifest = json.loads(z.read("manifest.json"))
if not any(n.startswith("META-INF/") and n.endswith((".rsa", "cose.sig")) for n in names):
    sys.exit("el XPI no está firmado (falta META-INF/cose.sig o mozilla.rsa)")
gecko = manifest.get("browser_specific_settings", {}).get("gecko", {})
gid = gecko.get("id")
if not gid:
    sys.exit("el manifest no declara browser_specific_settings.gecko.id")
print(manifest.get("version", "desconocida"))
print(gid)
PY
}

policy_merge() { # $1=fichero base  $2=destino  $3=id  $4=install_url
  python3 - "$1" "$2" "$3" "$4" <<'PY'
import json, os, sys
base, dest, gid, url = sys.argv[1:5]
data = {}
if os.path.exists(base):
    try:
        with open(base, encoding="utf-8") as f:
            data = json.load(f)
    except json.JSONDecodeError as exc:
        sys.exit(f"{base}: JSON inválido ({exc})")
if not isinstance(data, dict):
    sys.exit(f"{base}: la raíz del JSON no es un objeto")
policies = data.setdefault("policies", {})
if not isinstance(policies, dict):
    sys.exit(f"{base}: 'policies' no es un objeto")
settings = policies.setdefault("ExtensionSettings", {})
if not isinstance(settings, dict):
    sys.exit(f"{base}: 'ExtensionSettings' no es un objeto")
settings[gid] = {"installation_mode": "normal_installed", "install_url": url}
tmp = dest + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
with open(tmp, encoding="utf-8") as f:
    json.load(f)
os.replace(tmp, dest)
PY
}

policy_remove() { # $1=fichero  $2=id  -> removed | absent
  python3 - "$1" "$2" <<'PY'
import json, os, sys
path, gid = sys.argv[1:3]
try:
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
except json.JSONDecodeError as exc:
    sys.exit(f"{path}: JSON inválido ({exc})")
policies = data.get("policies", {})
settings = policies.get("ExtensionSettings", {})
if gid not in settings:
    print("absent")
    sys.exit(0)
del settings[gid]
tmp = path + ".tmp"
with open(tmp, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
os.replace(tmp, path)
print("removed")
PY
}

policy_is_empty() { # true si solo queda un ExtensionSettings vacío
  python3 - "$1" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
policies = data.get("policies", {})
only_es = set(policies) <= {"ExtensionSettings"}
print("yes" if only_es and not policies.get("ExtensionSettings") else "no")
PY
}

sha256() {
  if [ -f "$1" ]; then sha256sum "$1" | cut -d' ' -f1; fi
}

is_dpkg_owned() {
  command -v dpkg >/dev/null 2>&1 && dpkg -S -- "$1" >/dev/null 2>&1
}

is_diverted() {
  command -v dpkg-divert >/dev/null 2>&1 &&
    [ -n "$(dpkg-divert --list "$1" 2>/dev/null)" ]
}

detect_browsers() {
  local bases=(/usr/lib /usr/lib64 /usr/share /opt) base dir rooted
  for base in "${bases[@]}"; do
    rooted=$(rootpath "$base")
    [ -d "$rooted" ] || continue
    for dir in "$rooted"/*; do
      [ -d "$dir" ] || continue
      [ -f "$dir/application.ini" ] || continue
      [ -f "$dir/browser/omni.ja" ] || continue
      printf '%s\n' "$dir"
    done
  done | awk '!seen[$0]++'
}

browser_version() {
  awk -F= '
    /^\[App\]/ { app = 1; next }
    /^\[/ { app = 0 }
    app && $1 == "Version" { print $2; exit }
  ' "$1/application.ini"
}

# ---------------------------------------------------------------- estado

state_get() { # $1 = clave simple
  python3 - "$STATE" "$1" <<'PY'
import json, sys
data = json.load(open(sys.argv[1], encoding="utf-8"))
value = data[sys.argv[2]]
if isinstance(value, list):
    for item in value:
        print("\t".join([
            item["policy"],
            "1" if item.get("diverted") else "0",
            "1" if item.get("created") else "0",
            item.get("base_sha256", ""),
        ]))
else:
    print(value)
PY
}

state_write() { # usa XPI_VERSION, GID, XPI_DEST, URL y POLICY_TARGETS
  local tmp="$APP_DIR/.targets.tmp" entry
  : >"$tmp"
  for entry in "${POLICY_TARGETS[@]}"; do printf '%s\n' "$entry" >>"$tmp"; done
  python3 - "$STATE" "$XPI_VERSION" "$GID" "$XPI_DEST" "$URL" "$tmp" <<'PY'
import json, sys
state, version, gid, xpi, url, tsv = sys.argv[1:7]
targets = []
for line in open(tsv, encoding="utf-8"):
    policy, diverted, created, base = line.rstrip("\n").split("|")
    targets.append({
        "policy": policy,
        "diverted": diverted == "1",
        "created": created == "1",
        "base_sha256": base,
    })
with open(state, "w", encoding="utf-8") as f:
    json.dump({"version": version, "id": gid, "xpi": xpi, "url": url,
               "targets": targets}, f, indent=2)
    f.write("\n")
PY
  rm -f "$tmp"
}

# ---------------------------------------------------------------- modos

do_check() {
  [ -f "$STATE" ] || die "no hay instalación registrada en $STATE"
  local gid url xpi version entry policy diverted created base_sha status=0
  gid=$(state_get id)
  url=$(state_get url)
  xpi=$(state_get xpi)
  version=$(state_get version)

  say "Instalación registrada: $version ($gid)"
  if [ ! -f "$xpi" ] || ! read_xpi_meta "$xpi" >/dev/null 2>&1; then
    warn "el XPI no existe o no es válido: $xpi"
    status=1
  fi

  while IFS=$'\t' read -r policy diverted created base_sha; do
    local result
    result=$(python3 - "$policy" "$gid" "$url" <<'PY'
import json, sys, os
path, gid, url = sys.argv[1:4]
if not os.path.exists(path):
    print("falta")
    sys.exit(0)
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception:
    print("json roto")
    sys.exit(0)
entry = data.get("policies", {}).get("ExtensionSettings", {}).get(gid)
if not entry:
    print("sin entrada")
elif entry.get("installation_mode") != "normal_installed":
    print("modo incorrecto")
elif entry.get("install_url") != url:
    print("install_url distinto")
else:
    print("ok")
PY
)
    if [ "$result" = "ok" ]; then
      say "[OK]    $policy"
    else
      say "[ROTO]  $policy ($result)"
      status=1
    fi
    if [ "$diverted" = "1" ]; then
      if is_diverted "$policy"; then
        local base="${policy}.distrib"
        if [ -f "$base" ] && [ -n "$base_sha" ] && [ "$(sha256 "$base")" != "$base_sha" ]; then
          warn "el navegador cambió sus defaults: ejecuta --refresh ($base)"
        fi
      else
        warn "falta la desviación de dpkg para $policy"
        status=1
      fi
    fi
  done < <(state_get targets)

  if [ -f "$SYSTEM_POLICY" ]; then
    warn "existe $SYSTEM_POLICY y tiene prioridad sobre los ficheros por navegador"
  fi
  exit "$status"
}

do_uninstall() {
  [ -f "$STATE" ] || die "no hay instalación registrada en $STATE"
  local gid xpi policy diverted created base_sha
  gid=$(state_get id)
  xpi=$(state_get xpi)

  while IFS=$'\t' read -r policy diverted created base_sha; do
    if [ "$diverted" = "1" ] && is_diverted "$policy"; then
      say "Restaurando $policy desde el paquete"
      if [ "$DRY_RUN" -eq 0 ]; then
        rm -f "$policy" "${policy}.tmp"
        dpkg-divert --rename --remove "$policy"
      fi
      continue
    fi
    [ -f "$policy" ] || continue
    if [ "$DRY_RUN" -eq 1 ]; then
      say "Quitaría la entrada de $policy"
      continue
    fi
    local result
    result=$(policy_remove "$policy" "$gid")
    if [ "$result" = "removed" ]; then
      say "Entrada quitada de $policy"
      if [ "$created" = "1" ] && [ "$(policy_is_empty "$policy")" = "yes" ]; then
        rm -f "$policy"
        say "Fichero creado por el instalador: eliminado"
      fi
    fi
  done < <(state_get targets)

  if [ "$DRY_RUN" -eq 0 ]; then
    rm -f "$xpi" "$STATE"
    rmdir "$APP_DIR" 2>/dev/null || true
  fi
  say ""
  say "Reinicia el navegador y quita Extension Manager desde about:addons."
}

do_refresh() {
  [ -f "$STATE" ] || die "no hay instalación registrada en $STATE"
  do_install
}

do_install() {
  local browsers dir bver policy base diverted created just_diverted
  local meta
  local -a browser_targets=()
  POLICY_TARGETS=()

  if [ ! -f "$XPI" ] && [ -f "$STATE" ]; then
    XPI=$(state_get xpi)
  fi
  [ -f "$XPI" ] || die "no encuentro el XPI: $XPI"
  meta=$(read_xpi_meta "$XPI") || die "XPI inválido: $XPI"
  XPI_VERSION=$(sed -n '1p' <<<"$meta")
  GID=$(sed -n '2p' <<<"$meta")
  say "XPI: $XPI (versión $XPI_VERSION, id $GID)"

  if [ "$SYSTEM" -eq 1 ] && [ ! -f "$SYSTEM_POLICY" ]; then
    die "--system requiere que exista $SYSTEM_POLICY"
  fi
  if [ "$SYSTEM" -eq 0 ] && [ -f "$SYSTEM_POLICY" ]; then
    die "existe $SYSTEM_POLICY y tiene prioridad sobre los ficheros por navegador.
      Limpia ese fichero o ejecuta con --system para fusionar ahí."
  fi

  mapfile -t browsers < <(detect_browsers)
  [ "${#browsers[@]}" -gt 0 ] || die "no he detectado ningún navegador Gecko nativo"

  if [ "$DRY_RUN" -eq 0 ]; then
    install -d -m 0755 "$APP_DIR"
  fi

  URL=$(python3 - "$XPI_DEST" <<'PY'
import pathlib, sys
print(pathlib.Path(sys.argv[1]).as_uri())
PY
)

  if [ "$DRY_RUN" -eq 1 ]; then
    say "Copiaría $XPI -> $XPI_DEST"
  elif [ "$(realpath "$XPI")" != "$(realpath "$XPI_DEST" 2>/dev/null || true)" ]; then
    install -m 0644 "$XPI" "$XPI_DEST"
    say "XPI instalado en $XPI_DEST"
  fi

  if [ "$SYSTEM" -eq 1 ]; then
    browser_targets=("$SYSTEM_POLICY")
  else
    browser_targets=("${browsers[@]}")
  fi

  for dir in "${browser_targets[@]}"; do
    if [ "$SYSTEM" -eq 1 ]; then
      policy=$dir
      bver="global"
      base=$policy
      diverted=0
      created=0
    else
      bver=$(browser_version "$dir")
      if [ -z "$bver" ]; then
        warn "no puedo leer la versión de $dir; lo salto"
        continue
      fi
      if ! version_ge "$bver" "140.0"; then
        warn "$(basename "$dir") $bver es anterior a 140; lo salto"
        continue
      fi
      policy="$dir/distribution/policies.json"
      base=$policy
      diverted=0
      created=0
      just_diverted=0
      if [ ! -f "$policy" ]; then
        created=1
      fi
      if [ "$ROOT" = "/" ] && [ "$DRY_RUN" -eq 0 ] && [ -f "$policy" ] && is_dpkg_owned "$policy" &&
         ! is_diverted "$policy"; then
        say "Desviando $policy con dpkg-divert"
        dpkg-divert --local --rename --add "$policy"
        base="${policy}.distrib"
        diverted=1
        just_diverted=1
      elif is_diverted "$policy"; then
        base="${policy}.distrib"
        diverted=1
        [ -f "$base" ] || die "la desviación existe pero falta $base"
      fi
    fi

    say "Instalando en $policy"
    if [ "$DRY_RUN" -eq 1 ]; then
      say "  (dry-run) fusionaría la entrada $GID -> $URL"
      POLICY_TARGETS+=("$policy|$diverted|$created|$(sha256 "$base")")
      continue
    fi

    if [ ! -d "$(dirname "$policy")" ]; then
      mkdir -p "$(dirname "$policy")"
    fi
    if [ "$diverted" -eq 0 ] && [ -f "$policy" ] && [ ! -f "${policy}.bak-extension-manager" ]; then
      cp -a "$policy" "${policy}.bak-extension-manager"
    fi

    if ! policy_merge "$base" "$policy" "$GID" "$URL"; then
      if [ "$diverted" -eq 1 ] && [ "${just_diverted:-0}" -eq 1 ]; then
        rm -f "$policy"
        dpkg-divert --rename --remove "$policy"
      fi
      die "no he podido escribir la política en $policy (¿JSON inválido?)"
    fi
    vlog "entrada escrita"
    POLICY_TARGETS+=("$policy|$diverted|$created|$(sha256 "$base")")
  done

  [ "${#POLICY_TARGETS[@]}" -gt 0 ] || die "no se ha instalado en ningún navegador"

  if [ "$DRY_RUN" -eq 0 ]; then
    state_write
    say "Estado guardado en $STATE"
  fi

  say ""
  say "Hecho. Cierra el navegador por completo y vuelve a abrirlo."
  say "Comprueba about:policies y que el interruptor de una extensión funciona."
  if [ "${DRY_RUN:-0}" -eq 1 ]; then
    say "(dry-run: no se ha escrito nada)"
  fi
}

# ---------------------------------------------------------------- arranque

if [ "$MODE" != "check" ] && [ "$DRY_RUN" -eq 0 ] && [ "$ROOT" = "/" ] &&
   [ "$(id -u)" -ne 0 ]; then
  if [ -n "${SUDO_ASKPASS:-}" ]; then
    exec sudo -A bash "$SCRIPT" "$@"
  else
    exec sudo bash "$SCRIPT" "$@"
  fi
fi

case "$MODE" in
  check) do_check ;;
  uninstall) do_uninstall ;;
  refresh) do_refresh ;;
  install) do_install ;;
  *) die "modo desconocido: $MODE" ;;
esac
