#!/usr/bin/env bash
# Extension Manager para Firefox/LibreWolf: instalador, comprobación y desinstalación.
#
# El privilegio de management.setEnabled() viene de una entrada en
# distribution/policies.json con installation_mode normal_installed. Esta entrada
# se pierde cuando el paquete del navegador actualiza su propio fichero, así que
# se desvía con dpkg-divert: el paquete escribe en policies.json.distrib y el
# nuestro (defaults + entrada) queda intacto.
#
# Uso: sudo bash extension-manager.sh          (menú)
#      sudo bash extension-manager.sh --check  (sin menú, para scripts)

set -euo pipefail

INSTALLER_REV="r2"
SELF_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
SCRIPT=$(readlink -f -- "${BASH_SOURCE[0]}")
XPI_NAME="extension-manager-firefox.xpi"
APP_DIR="/usr/local/share/extension-manager"

ROOT="/"
DRY_RUN=0
MODE=""
SYSTEM=0
VERBOSE=0
TUI=0
NO_TUI=0
INTENT=0
XPI="$SELF_DIR/$XPI_NAME"

say() { printf '%s\n' "$*"; }
warn() { printf 'aviso: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
vlog() { if [ "$VERBOSE" -eq 1 ]; then printf '  %s\n' "$*"; fi; }

usage() {
  cat <<'EOF'
Uso: sudo bash extension-manager.sh [opción]

  (sin opción)      abre el menú (terminal interactivo y sudo)
  --install         instala o reinstala sin menú
  --check           comprueba política, desviación y XPI
  --refresh         regenera la política desde los defaults actuales del navegador
  --uninstall       quita la política y el XPI
  --dry-run         enseña lo que haría, sin escribir nada
  --system          usa /etc/firefox/policies/policies.json (ya existente)
  --xpi RUTA        usa otro XPI firmado
  --root DIR        simula un sistema en DIR (pruebas; no usa dpkg)
  --tui / --no-tui  fuerza el menú o el modo texto
  --version         versión del instalador y del XPI
  -v, --verbose     más detalle
  -h, --help        esta ayuda

Navegadores soportados: LibreWolf, Firefox, Firefox ESR, Waterfox y Floorp
nativos en Debian/Ubuntu (paquete o tarball). Snap, Flatpak y AppImage no.
EOF
}

help_text() {
  cat <<EOF
EXTENSION MANAGER · instalador $INSTALLER_REV

QUÉ HACE
  Añade la entrada de política que Firefox exige para que una extensión pueda
  activar y desactivar otras, instala el XPI firmado y protege la política con
  dpkg-divert para que las actualizaciones del navegador no la borren.

POR QUÉ NECESITA SUDO
  La política vive en la carpeta del navegador y solo root puede escribirla.
  Sin ella, la extensión se instala pero los interruptores fallan. No hay forma
  de evitar este paso: es una restricción de Firefox, no del instalador.

DESPUÉS DE INSTALAR
  1. Cierra el navegador por completo.
  2. Ábrelo y revisa about:policies: debe aparecer ExtensionSettings.
  3. En about:addons verás Extension Manager 0.6.5.1.
  4. Prueba el interruptor de otra extensión.

ICONOS
  La extensión no puede leer los iconos de otras extensiones. En Gestión,
  «Official icons» pide permiso a addons.mozilla.org y descarga los logos.
  Es opcional. Los addons no publicados en AMO se quedan con la letra inicial
  o con un icono manual (botón de imagen por extensión). Si reinstalas, hay que
  volver a conceder el permiso.

ACTUALIZACIONES DEL NAVEGADOR
  dpkg escribe la política nueva en policies.json.distrib y la nuestra se queda.
  Tras actualizar, ejecuta --check. Si avisa de que cambiaron los defaults,
  ejecuta --refresh.

DESINSTALAR
  Opción 4 del menú (o --uninstall). Reinicia el navegador y quita el addon
  desde about:addons.

LÍMITES
  Solo navegadores Gecko nativos en Debian/Ubuntu: LibreWolf, Firefox,
  Firefox ESR, Waterfox y Floorp, versión 140 o superior, instalados como
  paquete o tarball. Snap, Flatpak y AppImage no están soportados.

FICHEROS
  XPI:      $APP_DIR/$XPI_NAME
  Estado:   $APP_DIR/state.json
  Política: <navegador>/distribution/policies.json
  Paquete:  <navegador>/distribution/policies.json.distrib

Licencia AGPL-3.0. Fork de JasonGrass/auto-extension-manager.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --install) MODE="install" ;;
    --check) MODE="check" ;;
    --refresh) MODE="refresh" ;;
    --uninstall) MODE="uninstall" ;;
    --dry-run) DRY_RUN=1; INTENT=1 ;;
    --system) SYSTEM=1; INTENT=1 ;;
    --tui) TUI=1 ;;
    --no-tui) NO_TUI=1 ;;
    -v|--verbose) VERBOSE=1 ;;
    --version) SHOW_VERSION=1 ;;
    --xpi)
      shift
      [ $# -gt 0 ] || die "--xpi necesita una ruta"
      XPI=$1
      INTENT=1
      ;;
    --root)
      shift
      [ $# -gt 0 ] || die "--root necesita una ruta"
      ROOT=${1%/}
      [ -n "$ROOT" ] || ROOT="/"
      INTENT=1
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

policy_entry_status() { # fichero id url -> ok | falta | json roto | sin entrada | ...
  python3 - "$1" "$2" "$3" <<'PY'
import json, os, sys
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

browser_name() {
  local name
  name=$(awk -F= '
    /^\[App\]/ { app = 1; next }
    /^\[/ { app = 0 }
    app && $1 == "Name" { print $2; exit }
  ' "$1/application.ini")
  printf '%s' "${name:-$(basename "$1")}"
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

# ---------------------------------------------------------------- comprobación

check_rows() { # imprime filas: estado<TAB>etiqueta<TAB>detalle
  local gid url xpi version
  if [ -f "$SYSTEM_POLICY" ]; then
    printf 'warn\tSistema\t%s tiene prioridad sobre los ficheros por navegador\n' "$SYSTEM_POLICY"
  fi
  if [ -f "$STATE" ]; then
    if ! gid=$(state_get id 2>/dev/null); then
      printf 'error\tEstado\tno se puede leer %s\n' "$STATE"
      printf 'info\tIconos\t«Official icons» en Gestión (permiso de AMO)\n'
      return 0
    fi
    url=$(state_get url)
    xpi=$(state_get xpi)
    version=$(state_get version)
    local meta v
    if [ -f "$xpi" ] && meta=$(read_xpi_meta "$xpi" 2>/dev/null); then
      v=$(sed -n 1p <<<"$meta")
      if [ "$v" = "$version" ]; then
        printf 'ok\tXPI\t%s · firmado\n' "$v"
      else
        printf 'warn\tXPI\tinstalado %s, estado %s\n' "$v" "$version"
      fi
    else
      printf 'error\tXPI\tfalta o no es válido\n'
    fi
    local policy diverted created base_sha res
    while IFS=$'\t' read -r policy diverted created base_sha; do
      [ -n "$policy" ] || continue
      res=$(policy_entry_status "$policy" "$gid" "$url")
      case "$res" in
        ok) printf 'ok\tPolítica\t%s\n' "$policy" ;;
        *) printf 'error\tPolítica\t%s (%s)\n' "$policy" "$res" ;;
      esac
      if [ "$diverted" = "1" ]; then
        if is_diverted "$policy"; then
          printf 'ok\tDesviación\t%s → .distrib\n' "$(basename "$policy")"
          local base="${policy}.distrib"
          if [ -f "$base" ]; then
            if [ -n "$base_sha" ] && [ "$(sha256 "$base")" != "$base_sha" ]; then
              printf 'warn\tDefaults\tel navegador cambió sus políticas; usa Reparar\n'
            else
              printf 'ok\tDefaults\tidénticos al paquete\n'
            fi
          else
            printf 'error\tDefaults\tfalta %s\n' "$base"
          fi
        else
          printf 'error\tDesviación\tfalta dpkg-divert\n'
        fi
      else
        printf 'warn\tProtección\tsin dpkg-divert; una actualización puede borrar la entrada\n'
      fi
    done < <(state_get targets)
  else
    printf 'info\tInstalación\tno hay instalación registrada\n'
  fi
  printf 'info\tIconos\t«Official icons» en Gestión (permiso de AMO)\n'
  return 0
}

do_check() {
  local rows rc=0
  rows=$(check_rows)
  local st label detail
  while IFS=$'\t' read -r st label detail; do
    [ -n "$st" ] || continue
    case "$st" in
      ok) printf '[OK]    %-12s %s\n' "$label" "$detail" ;;
      warn) printf '[AVISO] %-12s %s\n' "$label" "$detail" ;;
      error) printf '[ROTO]  %-12s %s\n' "$label" "$detail" ;;
      *) printf '[INFO]  %-12s %s\n' "$label" "$detail" ;;
    esac
  done <<<"$rows"
  if [ ! -f "$STATE" ] || [ "$(printf '%s\n' "$rows" | grep -c '^error' || true)" -gt 0 ]; then
    rc=1
  fi
  return "$rc"
}

# ---------------------------------------------------------------- acciones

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

# ---------------------------------------------------------------- TUI

C_RESET=""; C_BOLD=""; C_DIM=""; C_REV=""
C_GREEN=""; C_YELLOW=""; C_RED=""; C_CYAN=""; C_BORDER=""
UTF8=1
W=66
COMPACT=0
TUI_ACTIVE=0
TUI_KIND="none"
TUI_STATUS=""; TUI_SYMBOL=""; TUI_COLOR=""
TUI_BROWSERS=""; TUI_POLICY=""; TUI_XPI=""
SEL=0
MENU=()

setup_ui() {
  if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != "dumb" ]; then
    C_RESET=$'\e[0m'; C_BOLD=$'\e[1m'; C_DIM=$'\e[2m'; C_REV=$'\e[7m'
    C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'; C_RED=$'\e[31m'; C_CYAN=$'\e[36m'
    C_BORDER=$'\e[2m'
  fi
  case "$(locale charmap 2>/dev/null)" in
    UTF-8|utf-8) UTF8=1 ;;
    *) UTF8=0 ;;
  esac
  if [ "$UTF8" -eq 1 ]; then
    TL="┌"; TR="┐"; BL="└"; BR="┘"; ML="├"; MR="┤"
    H="─"; V="│"; DOT="●"; WARN="▲"; ERR="✖"; OK="✓"; MARK="▸"; ARROW="↑↓"
  else
    TL="+"; TR="+"; BL="+"; BR="+"; ML="+"; MR="+"
    H="-"; V="|"; DOT="*"; WARN="!"; ERR="x"; OK="+"; MARK=">"; ARROW="^v"
  fi
}

setup_width() {
  local cols=${COLUMNS:-}
  case "$cols" in
    ''|*[!0-9]*) cols=$(tput cols 2>/dev/null || echo 80) ;;
  esac
  case "$cols" in
    ''|*[!0-9]*) cols=80 ;;
  esac
  if [ "$cols" -lt 64 ]; then
    COMPACT=1
    W=$((cols - 1))
  else
    COMPACT=0
    W=66
  fi
  if [ "$W" -lt 40 ]; then W=40; fi
  return 0
}

repeat() {
  local c=$1 n=$2 out=""
  while [ "$n" -gt 0 ]; do out+=$c; n=$((n - 1)); done
  printf '%s' "$out"
}

shorten() {
  local s=$1 max=${2:-40}
  [ "$max" -lt 8 ] && max=8
  if [ "${#s}" -le "$max" ]; then
    printf '%s' "$s"
  elif [ "$UTF8" -eq 1 ]; then
    printf '…%s' "${s: -$((max - 1))}"
  else
    printf '~%s' "${s: -$((max - 1))}"
  fi
}

row() {
  local text=$1
  if [ "$COMPACT" -eq 1 ]; then printf '%s\n' "$text"; return; fi
  local pad=$((W - 4 - ${#text}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%s%s%s %s%*s %s%s%s\n' "$C_BORDER" "$V" "$C_RESET" "$text" "$pad" "" "$C_BORDER" "$V" "$C_RESET"
}

rowc() {
  local color=$1 text=$2
  if [ "$COMPACT" -eq 1 ]; then printf '%s%s%s\n' "$color" "$text" "$C_RESET"; return; fi
  local pad=$((W - 4 - ${#text}))
  [ "$pad" -lt 0 ] && pad=0
  printf '%s%s%s %s%s%*s%s %s%s%s\n' \
    "$C_BORDER" "$V" "$C_RESET" "$color" "$text" "$pad" "" "$C_RESET" "$C_BORDER" "$V" "$C_RESET"
}

box_top() {
  [ "$COMPACT" -eq 1 ] && return 0
  printf '%s%s%s%s%s\n' "$C_BORDER" "$TL" "$(repeat "$H" $((W - 2)))" "$TR" "$C_RESET"
}

box_sep() {
  [ "$COMPACT" -eq 1 ] && return 0
  printf '%s%s%s%s%s\n' "$C_BORDER" "$ML" "$(repeat "$H" $((W - 2)))" "$MR" "$C_RESET"
}

box_bot() {
  [ "$COMPACT" -eq 1 ] && return 0
  printf '%s%s%s%s%s\n' "$C_BORDER" "$BL" "$(repeat "$H" $((W - 2)))" "$BR" "$C_RESET"
}

tui_init() {
  TUI_ACTIVE=1
  printf '\033[?1049h\033[?25l'
  stty -echo 2>/dev/null || true
  trap 'tui_cleanup' EXIT
  trap 'tui_cleanup; exit 130' INT TERM
}

tui_cleanup() {
  if [ "${TUI_ACTIVE:-0}" -eq 1 ]; then
    TUI_ACTIVE=0
    stty echo 2>/dev/null || true
    printf '\033[?25h\033[?1049l'
  fi
}

read_key() {
  KEY=""
  local k k2 k3
  IFS= read -rsn1 k || { KEY="quit"; return; }
  if [ "$k" = $'\e' ]; then
    IFS= read -rsn1 -t 0.05 k2 || { KEY="esc"; return; }
    if [ "$k2" = "[" ]; then
      IFS= read -rsn1 -t 0.05 k3 || { KEY="esc"; return; }
      case "$k3" in
        A) KEY="up" ;;
        B) KEY="down" ;;
        C) KEY="right" ;;
        D) KEY="left" ;;
        *) KEY="" ;;
      esac
    else
      KEY="esc"
    fi
  else
    case "$k" in
      j|J) KEY="down" ;;
      k|K) KEY="up" ;;
      q|Q) KEY="quit" ;;
      ""|$'\r'|$'\n') KEY="enter" ;;
      *) KEY="$k" ;;
    esac
  fi
}

tui_collect() {
  setup_width
  local -a bl=() names=()
  mapfile -t bl < <(detect_browsers)
  local b name ver
  for b in "${bl[@]}"; do
    name=$(browser_name "$b")
    ver=$(browser_version "$b")
    names+=("$name $ver")
  done
  if [ "${#names[@]}" -gt 0 ]; then
    local IFS=', '
    TUI_BROWSERS="${names[*]}"
  else
    TUI_BROWSERS="—"
  fi

  local xpi="$XPI_DEST"
  [ -f "$xpi" ] || xpi="$XPI"
  if [ -f "$xpi" ]; then
    local meta
    if meta=$(read_xpi_meta "$xpi" 2>/dev/null); then
      TUI_XPI="$(sed -n 1p <<<"$meta") · firmado"
    else
      TUI_XPI="inválido"
    fi
  else
    TUI_XPI="no encontrado"
  fi

  TUI_POLICY="—"
  if [ -f "$STATE" ] && state_get id >/dev/null 2>&1; then
    local -a tg=()
    mapfile -t tg < <(state_get targets 2>/dev/null)
    if [ "${#tg[@]}" -gt 0 ]; then
      TUI_POLICY=$(cut -f1 <<<"${tg[0]}")
      if [ "$(cut -f2 <<<"${tg[0]}")" = "1" ]; then TUI_POLICY+=" · desviada"; fi
    fi
  elif [ "${#bl[@]}" -gt 0 ]; then
    TUI_POLICY="${bl[0]}/distribution/policies.json"
  fi

  local rows nerr nwarn nok
  rows=$(check_rows)
  nerr=$(printf '%s\n' "$rows" | grep -c '^error' || true)
  nwarn=$(printf '%s\n' "$rows" | grep -c '^warn' || true)
  nok=$(printf '%s\n' "$rows" | grep -c '^ok' || true)
  if [ "$nerr" -gt 0 ]; then
    TUI_KIND="error"; TUI_STATUS="Atención necesaria"; TUI_SYMBOL="$ERR"; TUI_COLOR="$C_RED"
  elif [ "$nwarn" -gt 0 ]; then
    TUI_KIND="warn"; TUI_STATUS="Instalado · revisar"; TUI_SYMBOL="$WARN"; TUI_COLOR="$C_YELLOW"
  elif [ "$nok" -gt 0 ]; then
    TUI_KIND="ok"; TUI_STATUS="Instalado y protegido"; TUI_SYMBOL="$DOT"; TUI_COLOR="$C_GREEN"
  else
    TUI_KIND="none"; TUI_STATUS="No instalado"; TUI_SYMBOL="–"; TUI_COLOR="$C_DIM"
  fi
}

tui_draw() {
  setup_width
  printf '\033[H\033[J'
  box_top
  rowc "$C_BOLD" "EXTENSION MANAGER · instalador $INSTALLER_REV"
  row ""
  rowc "$TUI_COLOR" "$TUI_SYMBOL $TUI_STATUS"
  rowc "$C_DIM" "Navegador  $(shorten "$TUI_BROWSERS" $((W - 14)))"
  rowc "$C_DIM" "Política   $(shorten "$TUI_POLICY" $((W - 14)))"
  rowc "$C_DIM" "XPI        $(shorten "$TUI_XPI" $((W - 14)))"
  row ""
  box_sep
  local i
  for i in "${!MENU[@]}"; do
    if [ "$i" -eq "$SEL" ]; then
      rowc "$C_REV" "$MARK $((i + 1))  ${MENU[$i]}"
    else
      row "  $((i + 1))  ${MENU[$i]}"
    fi
  done
  box_sep
  rowc "$C_DIM" "$ARROW mover   Enter elegir   1-6 atajo   q salir"
  box_bot
}

tui_message() {
  local title=$1
  shift
  printf '\033[H\033[J'
  box_top
  rowc "$C_BOLD" "$title"
  row ""
  local l
  for l in "$@"; do rowc "" "$l"; done
  row ""
  rowc "$C_DIM" "Enter volver"
  box_bot
  read -rsn1 _ || true
}

tui_confirm() {
  local title=$1
  shift
  printf '\033[H\033[J'
  box_top
  rowc "$C_YELLOW" "$title"
  row ""
  local l
  for l in "$@"; do rowc "" "$l"; done
  row ""
  rowc "$C_DIM" "y confirmar   otra tecla cancelar"
  box_bot
  local k
  read -rsn1 k || true
  [ "$k" = "y" ]
}

tui_run() {
  local label=$1
  shift
  local log rc
  log=$(mktemp)
  printf '\033[H\033[J'
  box_top
  rowc "$C_BOLD" "$label"
  row ""
  rowc "$C_DIM" "Un momento…"
  box_bot
  if ( "$@" ) >"$log" 2>&1; then rc=0; else rc=$?; fi
  if [ "$rc" -ne 0 ]; then
    printf '\033[H\033[J'
    box_top
    rowc "$C_RED" "$ERR No se pudo completar"
    row ""
    local l
    while IFS= read -r l; do
      rowc "$C_DIM" "$(shorten "$l" $((W - 4)))"
    done < <(tail -n 12 "$log")
    row ""
    rowc "$C_DIM" "Enter volver"
    box_bot
    read -rsn1 _ || true
  fi
  rm -f "$log"
  return "$rc"
}

tui_post_install() {
  local v="—"
  if [ -f "$XPI_DEST" ]; then
    local meta
    if meta=$(read_xpi_meta "$XPI_DEST" 2>/dev/null); then
      v=$(sed -n 1p <<<"$meta")
    fi
  fi
  tui_message "Instalación completada" \
    "$OK Política escrita y protegida con dpkg-divert" \
    "$OK XPI $v copiado a $APP_DIR" \
    "$OK Estado guardado" \
    "" \
    "Siguientes pasos" \
    "1. Cierra el navegador por completo." \
    "2. Ábrelo y revisa about:policies." \
    "3. Comprueba about:addons y un interruptor." \
    "4. Iconos: Gestión → «Official icons» (permiso de AMO)."
}

tui_install() {
  if [ "$TUI_KIND" != "none" ]; then
    tui_confirm "Reinstalar" \
      "Se reescribirá la política y se copiará el XPI firmado." \
      "No se pierde la configuración de la extensión." || return 0
  fi
  if tui_run "Instalando Extension Manager" do_install; then
    tui_post_install
  fi
}

tui_uninstall() {
  if [ "$TUI_KIND" = "none" ]; then
    tui_message "Desinstalar" "No hay una instalación registrada por este instalador."
    return 0
  fi
  if ! tui_confirm "Desinstalar" \
    "Se quitará la política y el XPI." \
    "El addon seguirá instalado hasta que lo quites en about:addons."; then
    return 0
  fi
  if tui_run "Desinstalando" do_uninstall; then
    tui_message "Desinstalación completada" \
      "$OK Política restaurada desde el paquete" \
      "$OK XPI y estado eliminados" \
      "" \
      "Reinicia el navegador y quita Extension Manager desde about:addons."
  fi
}

tui_refresh() {
  if [ ! -f "$STATE" ]; then
    tui_message "Reparar política" "No hay una instalación registrada. Usa «Instalar»."
    return 0
  fi
  if tui_run "Reparando política" do_refresh; then
    tui_message "Política reparada" \
      "$OK Se han incorporado los defaults actuales del navegador" \
      "Comprueba el estado con la opción 2."
  fi
}

tui_check() {
  if [ ! -f "$STATE" ]; then
    tui_message "Comprobar estado" \
      "No hay una instalación registrada por este instalador." \
      "Usa «Instalar / reinstalar»."
    return 0
  fi
  local rows
  rows=$(check_rows)
  printf '\033[H\033[J'
  box_top
  rowc "$C_BOLD" "Comprobación"
  row ""
  local st label detail sym col
  while IFS=$'\t' read -r st label detail; do
    [ -n "$st" ] || continue
    case "$st" in
      ok) sym="$OK"; col="$C_GREEN" ;;
      warn) sym="$WARN"; col="$C_YELLOW" ;;
      error) sym="$ERR"; col="$C_RED" ;;
      *) sym="·"; col="$C_DIM" ;;
    esac
    rowc "$col" "$sym $(printf '%-12s' "$label") $(shorten "$detail" $((W - 20)))"
  done <<<"$rows"
  row ""
  local nerr nwarn
  nerr=$(printf '%s\n' "$rows" | grep -c '^error' || true)
  nwarn=$(printf '%s\n' "$rows" | grep -c '^warn' || true)
  if [ "$nerr" -gt 0 ]; then
    rowc "$C_RED" "Hay algo que reparar: «Reparar política» o «Reinstalar»."
  elif [ "$nwarn" -gt 0 ]; then
    rowc "$C_YELLOW" "Funciona, pero hay avisos."
  else
    rowc "$C_GREEN" "Todo correcto."
  fi
  row ""
  rowc "$C_DIM" "Enter volver"
  box_bot
  read -rsn1 _ || true
}

tui_help() {
  local f
  f=$(mktemp)
  help_text >"$f"
  if command -v less >/dev/null 2>&1; then
    less -R "$f"
  else
    cat "$f"
    printf '\nEnter volver'
    read -rsn1 _ || true
  fi
  rm -f "$f"
}

tui_action() {
  case "$SEL" in
    0) tui_install ;;
    1) tui_check ;;
    2) tui_refresh ;;
    3) tui_uninstall ;;
    4) tui_help ;;
    5) return 1 ;;
  esac
  return 0
}

tui_main() {
  [ -t 0 ] && [ -t 1 ] || die "el menú necesita un terminal interactivo"
  if [ "$ROOT" = "/" ] && [ "$(id -u)" -ne 0 ]; then
    say "El menú necesita permisos de administrador."
    say "Ejecuta: sudo bash $SCRIPT"
    exit 1
  fi
  setup_ui
  MENU=("Instalar / reinstalar" "Comprobar estado" "Reparar política" "Desinstalar" "Ayuda y pasos siguientes" "Salir")
  SEL=0
  tui_init
  tui_collect
  while :; do
    tui_draw
    read_key
    case "$KEY" in
      up|k) SEL=$(((SEL - 1 + ${#MENU[@]}) % ${#MENU[@]})) ;;
      down|j) SEL=$(((SEL + 1) % ${#MENU[@]})) ;;
      [1-6]) SEL=$((KEY - 1)); tui_action || break; tui_collect ;;
      enter) tui_action || break; tui_collect ;;
      quit|esc) break ;;
    esac
  done
}

# ---------------------------------------------------------------- arranque

if [ "${SHOW_VERSION:-0}" -eq 1 ]; then
  v="—"
  xpi="$XPI"
  [ -f "$xpi" ] || xpi="$XPI_DEST"
  if [ -f "$xpi" ]; then
    meta=$(read_xpi_meta "$xpi" 2>/dev/null || true)
    [ -n "$meta" ] && v=$(sed -n 1p <<<"$meta")
  fi
  printf 'instalador %s · extensión %s\n' "$INSTALLER_REV" "$v"
  exit 0
fi

if [ "$TUI" -eq 1 ] && [ -n "$MODE" ]; then
  die "--tui no se combina con --install, --check, --refresh ni --uninstall"
fi

if [ -z "$MODE" ] && [ "$TUI" -eq 0 ] && [ "$NO_TUI" -eq 0 ] &&
   [ -t 0 ] && [ -t 1 ]; then
  TUI=1
fi

if [ "$TUI" -eq 1 ]; then
  tui_main
  exit 0
fi

if [ -z "$MODE" ]; then
  if [ "$INTENT" -eq 1 ]; then
    MODE="install"
  else
    usage
    exit 0
  fi
fi

if [ "$DRY_RUN" -eq 0 ] && [ "$ROOT" = "/" ] && [ "$(id -u)" -ne 0 ]; then
  case "$MODE" in
    install|uninstall|refresh)
      if [ -n "${SUDO_ASKPASS:-}" ]; then
        exec sudo -A bash "$SCRIPT" "$@"
      else
        exec sudo bash "$SCRIPT" "$@"
      fi
      ;;
  esac
fi

case "$MODE" in
  check) do_check; exit $? ;;
  uninstall) do_uninstall ;;
  refresh) do_refresh ;;
  install) do_install ;;
  *) die "modo desconocido: $MODE" ;;
esac
