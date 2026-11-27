# Extension Manager para Firefox / LibreWolf — instalador Linux

Port de [Extension Manager](https://github.com/JasonGrass/auto-extension-manager) que permite
activar y desactivar otras extensiones desde el popup, con reglas automáticas por URL, horario,
escenario y sistema operativo.

## Requisitos

- Linux con `dpkg` (Debian, Ubuntu, Linux Mint y derivadas).
- **LibreWolf, Firefox, Firefox ESR, Waterfox o Floorp** con el motor de Firefox **140 o
  superior**, instalado con el paquete de Debian/Ubuntu o descargado de la web del navegador
  (no snap, no flatpak, no AppImage). En Waterfox y Floorp el número de versión que se ve no es el
  del motor (por ejemplo, Floorp 12.21 usa Firefox 160); el instalador comprueba el motor real y
  avisa si es demasiado antiguo.
- `python3` (viene de serie en Debian/Ubuntu).
- Permisos de administrador (`sudo`).

**Por qué hace falta `sudo`:** Firefox solo deja que una extensión active o desactive otras si su
ID aparece en la política del navegador (`installation_mode: normal_installed`). Sin esa entrada, la
extensión se instala pero los interruptores fallan. No hay forma de evitar este paso.

## Instalar

```sh
unzip extension-manager-linux-0.6.5.1-r3.zip
cd extension-manager-linux-0.6.5.1-r3
bash extension-manager.sh
```

Se abre un menú:

```
1  Instalar / reinstalar
2  Comprobar estado
3  Reparar política
4  Desinstalar
5  Ayuda y pasos siguientes
6  Salir
```

- Flechas o `j`/`k` para moverte, `Enter` para elegir, números como atajo y `q` para salir.
- No hace falta escribir `sudo` delante: si no eres administrador, el propio instalador pide la
  contraseña en la terminal y sigue.
- La ayuda (opción 5) se abre a pantalla completa: `↑↓` para moverte, `Espacio` para pasar página y
  `q` para volver al menú.
- El menú detecta los navegadores, enseña el estado y solo pide confirmación antes de reinstalar o
  desinstalar.
- Si el terminal es estrecho, se compacta; si no hay terminal, usa el modo texto de abajo.

El instalador:

1. Detecta los navegadores compatibles y su versión.
2. Copia el XPI firmado a `/usr/local/share/extension-manager/`.
3. Añade la entrada a `<navegador>/distribution/policies.json` sin tocar el resto de políticas.
4. Desvía ese fichero con `dpkg-divert` para que la próxima actualización del navegador no borre la
   entrada (el paquete escribirá en `policies.json.distrib`).
5. Guarda el estado para poder comprobar y desinstalar limpiamente.

Después, **cierra el navegador por completo y vuelve a abrirlo**. Comprueba:

- `about:policies`: debe aparecer `ExtensionSettings` con `extension-manager@pepe.local`.
- `about:addons`: **Extension Manager 0.6.5.1**.
- Un interruptor de otra extensión debe funcionar.

Si el instalador dice que existe `/etc/firefox/policies/policies.json`, ese fichero tiene prioridad
sobre los de cada navegador. Vacíalo o ejecuta `sudo bash extension-manager.sh --system` para
fusionar ahí.

## Iconos

- La extensión no puede leer los logos de otras extensiones. En **Gestión**, el botón
  **«Official icons»** pide permiso a `addons.mozilla.org` y descarga los oficiales. Es opcional.
- Sin permiso se usa la letra inicial; también puedes poner un icono manual por extensión (botón de
  imagen, PNG/JPEG/WebP/GIF, guardado local).
- Los addons *unlisted* no tienen logo público y se quedan con la letra.
- Si reinstalas la extensión, hay que volver a conceder el permiso de AMO.

## Actualizar

1. Descarga el zip nuevo y ejecuta `bash extension-manager.sh`.
2. Elige **Instalar / reinstalar** y reinicia el navegador.

La política no hay que tocarla: la entrada sobrevive a las actualizaciones del navegador gracias a
`dpkg-divert`. Si LibreWolf cambia sus políticas por defecto, el menú lo marca como aviso:

```sh
bash extension-manager.sh --check
sudo bash extension-manager.sh --refresh
```

## Desinstalar

En el menú, opción **4** (o `sudo bash extension-manager.sh --uninstall`). El instalador quita el
permiso del navegador y el archivo de la extensión y, después, te pregunta si quieres quitarla
también del navegador. Si aceptas:

1. Se borra de los perfiles de LibreWolf/Firefox con el navegador cerrado.
2. Al reiniciar, desaparece de la lista de extensiones.

Las reglas y ajustes guardados en la extensión se pierden, igual que si la quitaras a mano. Si el
navegador estaba abierto, no se toca ese perfil: ciérralo y repite la opción 4, o quítala en
`about:addons`. El instalador restaura el fichero de políticas original del paquete.

## Modo texto (scripts)

```sh
bash extension-manager.sh --check
sudo bash extension-manager.sh --install
sudo bash extension-manager.sh --refresh
sudo bash extension-manager.sh --uninstall
sudo bash extension-manager.sh --uninstall --purge   # quita también la extensión del navegador
sudo bash extension-manager.sh --dry-run
bash extension-manager.sh --help
```

## Qué no hace

- **Snap, Flatpak o AppImage**: su instalación es de solo lectura y no admiten este método. Usa la
  versión deb o el tarball.
- **Chrome/Edge**: este instalador es solo para navegadores Gecko.
- No desactiva la verificación de firmas: el XPI ya está firmado por Mozilla (canal *unlisted*).

## Seguridad y licencia

- El instalador **no usa red**: solo lee y escribe ficheros locales.
- El zip lleva el XPI firmado, `extension-manager.sh`, este LEEME y `LICENSE`. El código completo
  está en <https://github.com/jozado/auto-extension-manager> (AGPL-3.0); no viaja dentro del zip.
- Licencia **AGPL-3.0**, fork de JasonGrass/auto-extension-manager. Se conserva `LICENSE` y la
  atribución original.
