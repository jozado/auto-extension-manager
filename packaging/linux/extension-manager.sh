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

ORIG_ARGS=("$@")

INSTALLER_REV="r3"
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
PURGE=0
XPI="$SELF_DIR/$XPI_NAME"

say() { printf '%s\n' "$*"; }
warn() { printf 'aviso: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
vlog() { if [ "$VERBOSE" -eq 1 ]; then printf '  %s\n' "$*"; fi; }

usage() {
  cat <<'EOF'
Uso: bash extension-manager.sh [opción]

  (sin opción)      abre el menú (pide la contraseña si hace falta)

  Las opciones siguientes son para scripts. Si dudas, usa el menú.
  --install         instala o reinstala sin menú
  --check           comprueba política, desviación y XPI
  --refresh         regenera la política desde los defaults actuales del navegador
  --uninstall       quita la política y el XPI
  --purge           además quita la extensión del navegador (pierde reglas y ajustes)
  --dry-run         ensayo: enseña lo que haría sin tocar nada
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

QUÉ ES ESTO
  Extension Manager es una extensión del navegador que
  enciende y apaga otras extensiones, como los interruptores
  de la luz: un clic y la extensión se activa o se apaga.
  También puede hacerlo sola según la web que abres, la hora
  o el sistema operativo.

  Este programa no es la extensión: es el instalador que
  prepara el navegador para que esos interruptores funcionen.

QUÉ HACE EL INSTALADOR
  1. Le da a Extension Manager un permiso especial dentro del
     navegador. Ese permiso se llama «política» y es lo que
     Firefox exige a cualquier extensión que quiera encender
     o apagar otras; sin él, los interruptores no hacen nada.
  2. Copia la extensión ya firmada (el archivo .xpi) a una
     carpeta del sistema. «Firmada» significa que Mozilla la
     ha revisado y le ha puesto un sello digital; sin ese
     sello, el navegador no la deja instalar.
  3. Protege el permiso para que una actualización del
     navegador no lo borre. Esa protección se llama
     dpkg-divert y es un truco estándar de Debian: el
     navegador escribe su versión nueva aparte y la nuestra se
     queda.
  4. Guarda una nota de lo que hizo, para poder comprobarlo y
     deshacerlo.

POR QUÉ PIDE LA CONTRASEÑA (SUDO)
  El permiso se guarda en una carpeta del sistema donde solo
  puede escribir el administrador (root). sudo es la orden que
  pide esa contraseña y ejecuta el instalador como
  administrador.

  Abre un terminal y entra en la carpeta donde
  descomprimiste el zip. Escribe:
      bash extension-manager.sh
  Pulsa Enter. Si no eres administrador, el propio instalador
  pedirá la contraseña y seguirá solo, sin que tengas que
  escribir nada más.

CÓMO EJECUTAR UNA ORDEN
  Algunas secciones te piden escribir una orden. Se escriben
  en el terminal, una ventana donde se le dan órdenes al
  sistema:
    1. Abre la carpeta donde descomprimiste el zip.
    2. Clic derecho en un hueco vacío → «Abrir en terminal».
       Si no aparece, abre «Terminal» en el menú de
       aplicaciones y escribe: cd y la ruta de esa carpeta.
    3. Escribe la orden y pulsa Enter.

  Si la orden pide la contraseña, no se ve nada mientras la
  escribes: es normal. Escribe y pulsa Enter.

QUÉ PASA AL TERMINAR
  1. Cierra el navegador del todo: todas las ventanas.
  2. Vuelve a abrirlo.
  3. Abre una pestaña y escribe about:policies en la barra de
     direcciones (la misma donde escribes las webs, arriba) y
     pulsa Enter. Es una página de información del navegador:
     deben aparecer ExtensionSettings y
     extension-manager@pepe.local. Son dos textos que deben
     estar ahí: el primero es el permiso y el segundo, el
     nombre interno de la extensión.
  4. Escribe about:addons en esa misma barra y pulsa Enter.
     Es la página de las extensiones instaladas: verás
     Extension Manager y su versión.
  5. Abre su panel y prueba el interruptor de otra extensión:
     debe encenderla y apagarla.

ICONOS
  Las extensiones no pueden leer los logos de las demás. En
  la pestaña Management (Gestión), el botón «Official icons»
  pide permiso a AMO (addons.mozilla.org, la tienda oficial de
  extensiones de Mozilla) y descarga los logos oficiales. Es
  opcional: sin permiso se usa la letra inicial.

  Las extensiones que no están publicadas en AMO no tienen
  logo público y se quedan con la letra, o con el icono que
  elijas a mano (botón de imagen).

ACTUALIZACIONES DEL NAVEGADOR
  Cuando el navegador se actualiza, Debian escribe su lista de
  permisos nueva en un archivo aparte
  (policies.json.distrib) y la nuestra no se toca.

  Para comprobarlo, abre el terminal en la carpeta del
  instalador y escribe:
      bash extension-manager.sh --check
  Si avisa de que el navegador cambió sus permisos, escribe:
      bash extension-manager.sh --refresh
  y vuelve a comprobar con --check.

DESINSTALAR
  Menú, opción 4. Quita el permiso y el archivo de la
  extensión y después te pregunta si quieres quitarla también
  del navegador. Si dices que sí, se borran sus reglas y
  ajustes guardados (igual que si la quitaras a mano en la
  página de extensiones, about:addons).

LÍMITES
  Solo navegadores basados en Firefox (Gecko, el motor de
  Firefox) instalados con el paquete de Debian/Ubuntu o
  descargados de la web del navegador. No valen las versiones
  de Snap, Flatpak ni AppImage (las que se instalan desde la
  tienda de aplicaciones). Hace falta que el motor de Firefox
  sea 140 o superior; el instalador lo comprueba y avisa si el
  navegador es antiguo (en Waterfox y Floorp el número de
  versión que se ve no es el del motor).

PARA CURIOSOS
  XPI       el archivo de una extensión; el navegador lo
            abre como un zip.
  Perfil    la carpeta donde el navegador guarda tus datos y
            extensiones.
  Política  el permiso que el navegador lee al arrancar.
  Archivos:
    extensión  $APP_DIR/$XPI_NAME
    estado     $APP_DIR/state.json
    permiso    <navegador>/distribution/policies.json
    original   <navegador>/distribution/policies.json.distrib

Código fuente:
  https://github.com/jozado/auto-extension-manager

Licencia AGPL-3.0, software libre: si lo compartes o lo
modificas, el código tiene que seguir siendo público. Fork de
JasonGrass/auto-extension-manager, con su autoría original.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    --install) MODE="install" ;;
    --check) MODE="check" ;;
    --refresh) MODE="refresh" ;;
    --uninstall) MODE="uninstall" ;;
    --purge) PURGE=1; MODE="uninstall" ;;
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

# Perfil del usuario real: al relanzar con sudo, HOME puede ser /root.
PROFILE_HOME=${HOME:-/root}
if [ -n "${SUDO_USER:-}" ] && [ "$ROOT" = "/" ]; then
  PROFILE_HOME=$(getent passwd "$SUDO_USER" 2>/dev/null | cut -d: -f6)
  [ -n "$PROFILE_HOME" ] || PROFILE_HOME=${HOME:-/root}
fi
PROFILE_HOME=$(rootpath "$PROFILE_HOME")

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
    # dos niveles: /usr/lib/firefox y /opt/firefox/firefox (tarball mal extraído)
    for dir in "$rooted"/* "$rooted"/*/*; do
      [ -d "$dir" ] || continue
      [ -f "$dir/application.ini" ] || continue
      [ -f "$dir/browser/omni.ja" ] || continue
      printf '%s\t%s\n' "$(readlink -f -- "$dir")" "$dir"
    done
  done | awk -F'\t' '!seen[$1]++ { print $2 }'
}

browser_version() {
  awk -F= '
    /^\[App\]/ { app = 1; next }
    /^\[/ { app = 0 }
    app && $1 == "Version" { print $2; exit }
  ' "$1/application.ini"
}

gecko_version() { # versión del motor; en los forks no coincide con la de la app
  local v
  v=$(awk -F= '
    /^\[Build\]/ { build = 1; next }
    /^\[/ { build = 0 }
    build && $1 == "Milestone" { print $2; exit }
  ' "$1/platform.ini" 2>/dev/null || true)
  [ -n "$v" ] || v=$(browser_version "$1")
  printf '%s' "$v"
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

profile_roots() { # $1 = home; imprime las carpetas de configuración de navegadores
  local home=$1 d
  for d in .librewolf .mozilla .waterfox .floorp \
           .config/librewolf .config/mozilla .config/waterfox .config/floorp; do
    if [ -d "$home/$d" ]; then printf '%s\n' "$home/$d"; fi
  done
}

profile_addons() { # $1 = home, $2 = id -> copias de la extensión en los perfiles
  local home=$1 gid=$2 root
  profile_roots "$home" | while IFS= read -r root; do
    find "$root" -maxdepth 5 \
      \( -path "*/extensions/$gid.xpi" -o -path "*/extensions/$gid" \) \
      -print 2>/dev/null || true
  done
}

profile_busy() { # $1 = perfil; true si el navegador lo tiene abierto
  local lock="$1/lock" pid
  [ -L "$lock" ] || return 1
  pid=$(readlink -- "$lock" 2>/dev/null) || return 1
  pid=${pid##*:+}
  [ -n "$pid" ] || return 1
  kill -0 "$pid" 2>/dev/null
}

purge_addon() { # $1 = id de la extensión
  local gid=$1 path profile busy=0 removed=0
  local -a found=()
  mapfile -t found < <(profile_addons "$PROFILE_HOME" "$gid")
  if [ "${#found[@]}" -eq 0 ]; then
    say "No he encontrado la extensión en ningún perfil de $PROFILE_HOME."
    return 0
  fi
  for path in "${found[@]}"; do
    profile=$(dirname "$(dirname "$path")")
    if profile_busy "$profile"; then
      warn "el navegador está abierto ($profile); no toco nada ahí"
      busy=1
      continue
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
      say "Borraría $path"
      continue
    fi
    rm -rf -- "$path"
    say "Extensión quitada de $profile"
    removed=$((removed + 1))
  done
  if [ "$busy" -eq 1 ]; then
    say "Cierra el navegador y repite para terminar de quitarla."
  elif [ "$removed" -gt 0 ]; then
    say "Reinicia el navegador: ya no aparecerá en la lista de extensiones."
  fi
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
        rmdir "$(dirname "$policy")" 2>/dev/null || true
        say "Fichero creado por el instalador: eliminado"
      fi
    fi
  done < <(state_get targets)

  if [ "$DRY_RUN" -eq 0 ]; then
    rm -f "$xpi" "$STATE"
    rmdir "$APP_DIR" 2>/dev/null || true
  fi
  say ""
  if [ "$PURGE" -eq 1 ]; then
    purge_addon "$gid"
  else
    say "Reinicia el navegador y quita Extension Manager desde about:addons."
  fi
}

do_refresh() {
  [ -f "$STATE" ] || die "no hay instalación registrada en $STATE"
  do_install
}

do_install() {
  local browsers dir bver bname appver detail policy base diverted created just_diverted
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
  if [ "${#browsers[@]}" -eq 0 ]; then
    if [ -d "$(rootpath /snap/firefox/current)" ] || [ -d "$(rootpath /var/lib/flatpak/app/org.mozilla.firefox)" ]; then
      die "no he detectado ningún navegador Gecko nativo.
      Hay un Firefox de Snap o Flatpak, y esas versiones no admiten este método.
      Instala el paquete .deb de Mozilla, Debian/Ubuntu o el tarball oficial."
    fi
    die "no he detectado ningún navegador Gecko nativo"
  fi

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
      bver=$(gecko_version "$dir")
      if [ -z "$bver" ]; then
        warn "no puedo leer la versión de $dir; lo salto"
        continue
      fi
      if ! version_ge "$bver" "140.0"; then
        bname=$(browser_name "$dir")
        appver=$(browser_version "$dir")
        detail=""
        [ -n "$appver" ] && [ "$appver" != "$bver" ] && detail=" (la app se llama $appver)"
        warn "$bname usa el motor Gecko $bver$detail y hace falta 140 o superior; lo salto"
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
H_LINES=24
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

setup_height() {
  local rows=${LINES:-}
  case "$rows" in
    ''|*[!0-9]*) rows=$(tput lines 2>/dev/null || echo 24) ;;
  esac
  case "$rows" in
    ''|*[!0-9]*) rows=24 ;;
  esac
  [ "$rows" -lt 12 ] && rows=12
  H_LINES=$rows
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

shorten_head() { # como shorten, pero corta el final (para listas ordenadas)
  local s=$1 max=${2:-40}
  [ "$max" -lt 8 ] && max=8
  if [ "${#s}" -le "$max" ]; then
    printf '%s' "$s"
  elif [ "$UTF8" -eq 1 ]; then
    printf '%s…' "${s:0:$((max - 1))}"
  else
    printf '%s~' "${s:0:$((max - 1))}"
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
  local b name ver app
  for b in "${bl[@]}"; do
    name=$(browser_name "$b")
    app=$(browser_version "$b")
    ver=$(gecko_version "$b")
    app=${app%%@*} # Floorp publica su versión como 12.21.2@160.0.1
    if [ -n "$ver" ] && [ -n "$app" ] && [ "$app" != "$ver" ]; then
      names+=("$name $app · Gecko $ver")
    else
      names+=("$name ${ver:-—}")
    fi
  done
  if [ "${#names[@]}" -gt 0 ]; then
    TUI_BROWSERS=$(printf '%s, ' "${names[@]}")
    TUI_BROWSERS=${TUI_BROWSERS%, }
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
  rowc "$C_DIM" "Navegador  $(shorten_head "$TUI_BROWSERS" $((W - 15)))"
  rowc "$C_DIM" "Política   $(shorten "$TUI_POLICY" $((W - 15)))"
  rowc "$C_DIM" "XPI        $(shorten "$TUI_XPI" $((W - 15)))"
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
    "1. Cierra el navegador del todo." \
    "2. Vuelve a abrirlo." \
    "3. En la barra de direcciones (donde escribes" \
    "   las webs) escribe about:policies y pulsa Enter." \
    "   Debe aparecer ExtensionSettings y su nombre." \
    "4. Escribe about:addons en esa misma barra:" \
    "   verás Extension Manager y su versión." \
    "5. Abre su panel y prueba un interruptor." \
    "6. Iconos: Management (Gestión) → «Official icons»." \
    "   Pide permiso a la tienda de Mozilla (AMO)."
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
    "Se quitará el permiso del navegador y el archivo" \
    "de la extensión que guarda este instalador."; then
    return 0
  fi
  local purge=0 old ok=0 gid="" rest=0
  if [ -f "$STATE" ]; then
    gid=$(state_get id 2>/dev/null || true)
  fi
  if tui_confirm "Quitar también la extensión" \
    "Se borrará del navegador, como si pulsaras Quitar" \
    "en la página de extensiones (about:addons)." \
    "Sus reglas y ajustes se pierden." \
    "" \
    "Cierra el navegador antes de aceptar."; then
    purge=1
  fi
  old=$PURGE
  PURGE=$purge
  if tui_run "Desinstalando" do_uninstall; then ok=1; fi
  PURGE=$old
  if [ "$ok" -eq 1 ]; then
    if [ "$purge" -eq 1 ]; then
      if [ -n "$gid" ]; then
        rest=$(profile_addons "$PROFILE_HOME" "$gid" | wc -l | tr -d ' ')
      fi
      if [ "$rest" -eq 0 ]; then
        tui_message "Desinstalación completada" \
          "$OK Permiso del navegador restaurado" \
          "$OK Archivo del sistema eliminado" \
          "$OK Extensión quitada del navegador" \
          "" \
          "Reinicia el navegador y ya no aparecerá."
      else
        tui_message "Desinstalación completada" \
          "$OK Permiso del navegador restaurado" \
          "$OK Archivo del sistema eliminado" \
          "$WARN Queda en un perfil con el navegador abierto" \
          "" \
          "Cierra el navegador y repite la opción 4," \
          "o quítala en about:addons (la página de extensiones)."
      fi
    else
      tui_message "Desinstalación completada" \
        "$OK Permiso del navegador restaurado" \
        "$OK Archivo del sistema eliminado" \
        "" \
        "Reinicia el navegador." \
        "La extensión sigue instalada: quítala en la página" \
        "de extensiones (about:addons) o repite la opción 4."
    fi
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

wrap_file() { # $1 = fichero, $2 = ancho; respeta la indentación al partir
  local line indent body cut head
  local width=$2
  while IFS= read -r line || [ -n "$line" ]; do
    if [ "${#line}" -le "$width" ] || [ -z "${line// /}" ]; then
      printf '%s\n' "$line"
      continue
    fi
    indent=${line%%[! ]*}
    body=${line#"$indent"}
    while [ $(( ${#indent} + ${#body} )) -gt "$width" ]; do
      cut=${body:0:$((width - ${#indent}))}
      [ -n "$cut" ] || { printf '%s%s\n' "$indent" "$body"; break; }
      head=${cut% *}
      if [ "$head" = "$cut" ]; then
        printf '%s%s\n' "$indent" "$cut"
        body=${body:${#cut}}
      else
        printf '%s%s\n' "$indent" "$head"
        body=${body:$(( ${#head} + 1 ))}
      fi
    done
    printf '%s%s\n' "$indent" "$body"
  done < "$1"
}

tui_view() { # $1 = título, $2 = fichero de texto
  local title=$1 file=$2 wrap view top=0 i
  local -a lines=()
  setup_width
  setup_height
  wrap=$((W - 4))
  [ "$wrap" -lt 24 ] && wrap=24
  mapfile -t lines < <(wrap_file "$file" "$wrap")
  local total=${#lines[@]}
  if [ "$COMPACT" -eq 1 ]; then
    view=$((H_LINES - 4))
  else
    view=$((H_LINES - 7))
  fi
  [ "$view" -lt 4 ] && view=4
  if [ "$total" -lt "$view" ]; then view=$total; fi
  [ "$view" -lt 1 ] && view=1
  while :; do
    printf '\033[H\033[J'
    box_top
    rowc "$C_BOLD" "$title"
    box_sep
    for ((i = top; i < top + view; i++)); do
      if [ "$i" -lt "$total" ]; then
        row "${lines[$i]}"
      else
        row ""
      fi
    done
    box_sep
    rowc "$C_DIM" "$ARROW mover   Espacio página   q volver"
    box_bot
    read_key
    case "$KEY" in
      up|k)
        if [ "$top" -gt 0 ]; then top=$((top - 1)); fi
        ;;
      down|j)
        if [ $((top + view)) -lt "$total" ]; then top=$((top + 1)); fi
        ;;
      " "|f)
        top=$((top + view))
        ;;
      b)
        top=$((top - view))
        ;;
      g)
        top=0
        ;;
      G)
        top=$((total - view))
        ;;
      quit|esc|enter|left)
        break
        ;;
    esac
    if [ "$top" -gt $((total - view)) ]; then top=$((total - view)); fi
    if [ "$top" -lt 0 ]; then top=0; fi
  done
}

tui_help() {
  local f
  f=$(mktemp)
  help_text >"$f"
  tui_view "Ayuda y pasos siguientes" "$f"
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
    command -v sudo >/dev/null 2>&1 || die "hace falta sudo para escribir la política"
    say "Se necesitan permisos de administrador; pidiendo la contraseña…"
    exec sudo bash "$SCRIPT" "${ORIG_ARGS[@]}"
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
        exec sudo -A bash "$SCRIPT" "${ORIG_ARGS[@]}"
      else
        exec sudo bash "$SCRIPT" "${ORIG_ARGS[@]}"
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
