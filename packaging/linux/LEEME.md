# Extension Manager para Firefox / LibreWolf — instalador Linux

Port de [Extension Manager](https://github.com/JasonGrass/auto-extension-manager) que permite
activar y desactivar otras extensiones desde el popup, con reglas automáticas por URL, horario,
escenario y sistema operativo.

## Requisitos

- Linux con `dpkg` (Debian, Ubuntu, Linux Mint y derivadas).
- **LibreWolf, Firefox, Firefox ESR, Waterfox o Floorp 140 o superior**, instalado como paquete o
  tarball (no snap, no flatpak, no AppImage).
- `python3` (viene de serie en Debian/Ubuntu).
- Permisos de administrador (`sudo`).

**Por qué hace falta `sudo`:** Firefox solo deja que una extensión active o desactive otras si su
ID aparece en la política del navegador (`installation_mode: normal_installed`). Sin esa entrada, la
extensión se instala pero los interruptores fallan. No hay forma de evitar este paso.

## Instalar

```sh
unzip extension-manager-linux-0.6.5.1.zip
cd extension-manager-linux-0.6.5.1
sudo bash instalar.sh
```

El instalador:

1. Detecta los navegadores compatibles y su versión.
2. Copia el XPI firmado a `/usr/local/share/extension-manager/`.
3. Añade la entrada a `<navegador>/distribution/policies.json` sin tocar el resto de políticas.
4. Desvía ese fichero con `dpkg-divert` para que la próxima actualización del navegador no borre la
   entrada (el paquete escribirá en `policies.json.distrib`).
5. Guarda el estado para poder desinstalar limpio.

Después, **cierra el navegador por completo y vuelve a abrirlo**. Comprueba:

- `about:policies`: debe aparecer `ExtensionSettings` con `extension-manager@pepe.local`.
- `about:addons`: **Extension Manager 0.6.5.1**.
- Un interruptor de otra extensión debe funcionar.

Si el instalador dice que existe `/etc/firefox/policies/policies.json`, ese fichero tiene prioridad
sobre los de cada navegador. Vacíalo o ejecuta `sudo bash instalar.sh --system` para fusionar ahí.

## Actualizar

1. Descarga el zip nuevo y ejecuta `sudo bash instalar.sh`.
2. Reinicia el navegador.

La política no hay que tocarla: la entrada sobrevive a las actualizaciones del navegador gracias a
`dpkg-divert`. Si LibreWolf cambia sus políticas por defecto, `--check` lo avisa y `--refresh` las
incorpora:

```sh
bash instalar.sh --check
sudo bash instalar.sh --refresh
```

## Desinstalar

```sh
sudo bash desinstalar.sh
```

Reinicia el navegador y quita **Extension Manager** desde `about:addons`. El desinstalador restaura
el fichero original del paquete.

## Iconos

- Botón **«Official icons»** en Gestión: pide permiso para consultar `addons.mozilla.org` y descarga
  los logos oficiales. Es opcional; sin permiso se usa la letra inicial.
- Botón de imagen por extensión: asigna un icono manual (PNG/JPEG/WebP/GIF, 64×64, guardado local).
- Las extensiones *unlisted* (no publicadas en AMO) no tienen logo público y se quedan con la letra.

## Qué no hace

- **Snap, Flatpak o AppImage**: su instalación es de solo lectura y no admiten este método. Usa la
  versión deb o el tarball.
- **Chrome/Edge**: este instalador es solo para navegadores Gecko.
- No desactiva la verificación de firmas: el XPI ya está firmado por Mozilla (canal *unlisted*).
- No hay actualizaciones automáticas desde AMO: actualizar es volver a ejecutar el instalador con el
  XPI nuevo.

## Seguridad y licencia

- El instalador **no usa red**: solo lee y escribe ficheros locales.
- El zip incluye el código fuente en `fuente/` para cumplir la AGPL-3.0.
- Licencia **AGPL-3.0**, fork de JasonGrass/auto-extension-manager. Se conserva `LICENSE` y la
  atribución original.
