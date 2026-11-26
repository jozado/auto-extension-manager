# Extension Manager para Firefox / LibreWolf

Fork de [JasonGrass/auto-extension-manager](https://github.com/JasonGrass/auto-extension-manager)
con soporte real para navegadores Gecko: activa y desactiva otras extensiones, con reglas por URL,
horario, escenario y sistema operativo.

![popup](src/assets/img/design-devin/Light-128.png)

## Qué añade este fork

- **Port a Firefox/LibreWolf** con manifest propio (`background.scripts`, mínimo Firefox 140).
- **Firma en AMO** (canal *unlisted*) para que el navegador acepte el XPI con las firmas activas.
- **Iconos reales**: oficiales desde AMO con permiso opcional, o un icono manual por extensión.
- **Interfaz honesta en Firefox**: se ocultan los botones sin API posible (desinstalar, llave,
  «abrir en el navegador»), en lugar de dejar botones que fallan.
- **Arreglo del guardado** en `storage.sync` que rompía la configuración en Firefox.
- **Instalador para Linux** con `dpkg-divert`, para que la política sobreviva a las actualizaciones
  del navegador.

## Instalación (Linux)

Descarga el zip desde [Releases](../../releases) y sigue
[`packaging/linux/LEEME.md`](packaging/linux/LEEME.md):

```sh
unzip extension-manager-linux-0.6.5.1-r2.zip
cd extension-manager-linux-0.6.5.1-r2
sudo bash extension-manager.sh
```

Se abre un menú para instalar/reinstalar, comprobar el estado, reparar la política, desinstalar y
leer la ayuda con los pasos posteriores (incluido el permiso de iconos de AMO).

Requiere un navegador Gecko nativo (LibreWolf, Firefox, Firefox ESR, Waterfox o Floorp) **140+** y
`sudo`. La política es obligatoria: Firefox no permite `management.setEnabled()` sobre otras
extensiones de ninguna otra forma.

## Limitaciones

- Snap, Flatpak y AppImage no están soportados por el instalador.
- Sin actualizaciones automáticas desde AMO: hay que volver a ejecutar el instalador con el XPI nuevo.
- Compartir/importar sigue usando IDs de Chrome Web Store; en Firefox no equivalen a los de AMO.
- No hay `management.uninstall` ni permiso para abrir `about:addons` desde una extensión.

Detalle técnico del port y del privilegio: [`docs/PORT-FIREFOX.md`](docs/PORT-FIREFOX.md).

## Compilar

```sh
npm ci
cp src/utils/secret.demo.js src/utils/secret.js
npm run build:firefox      # build/ con manifest Firefox
npm test                   # incluye los tests del instalador
npx tsc --noEmit
```

Empaquetar el zip para compartir (necesita el XPI firmado en la raíz):

```sh
npm run pack:linux
```

## Licencia

AGPL-3.0. Se conserva `LICENSE` y la atribución del proyecto original.
