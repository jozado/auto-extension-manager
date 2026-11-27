# Extension Manager en Firefox / LibreWolf

Estado: **funcionando en LibreWolf 161.0** con `management.setEnabled()` sobre extensiones normales
(activar y desactivar), incluido el disparo automático desde reglas. Build Firefox **0.6.5.1**,
firmada en AMO (canal *unlisted*).

Fork de [JasonGrass/auto-extension-manager](https://github.com/JasonGrass/auto-extension-manager)
v0.6.2. Licencia AGPL-3.0 (se conserva `LICENSE` y la atribución).

## 1. Por qué funciona: el privilegio va por ID de política

Firefox solo permite `management.setEnabled()` sobre otras extensiones en dos casos (desde
Firefox 140, [bug 1966113](https://bugzilla.mozilla.org/show_bug.cgi?id=1966113)):

| Instalación | ¿Puede activar/desactivar otras extensiones? |
|---|---|
| Normal | No (solo temas) |
| Con `installation_mode` `force_installed` / `normal_installed` en la política | Sí, sin diálogos |

El código de Firefox comprueba **la entrada del ID en la política**, no cómo se instaló:

```js
get isInstalledByEnterprisePolicy() {
  const policySettings = Services.policies?.getExtensionSettings(this.id)
  return ["force_installed", "normal_installed"].includes(policySettings?.installation_mode)
}
```

Consecuencias:

- El privilegio depende **solo del ID**, así que el addon puede cargarse incluso como temporal desde
  `about:debugging` y aun así recibir el permiso.
- Aun así se firma en AMO (*unlisted*) porque con las firmas activas es la forma cómoda de
  instalarlo y actualizarlo. Firmar no cambia el privilegio.
- `normal_installed` impide desinstalarlo desde `about:addons` mientras la entrada exista.

## 2. Dónde vive la política (y por qué no se usa `/etc` por defecto)

En Linux, Firefox lee `policies.json` de `<instalación>/distribution/` o, si existe, de
`/etc/firefox/policies/policies.json`. **El de `/etc` no se fusiona: sustituye al del navegador.**

El código de LibreWolf 161 tiene `MOZ_SYSTEM_POLICIES: true`, así que si aparece el fichero global,
el navegador ignora su `distribution/policies.json` y con él sus políticas por defecto (telemetría,
uBlock, bloqueos de IA, etc.). Por eso el instalador escribe **un fichero por navegador** y solo
toca `/etc` si el usuario pasa `--system` de forma explícita.

Rutas habituales:

| Navegador | Ruta |
|---|---|
| LibreWolf (deb) | `/usr/share/librewolf/distribution/policies.json` |
| Firefox (deb/tarball) | `/usr/lib/firefox/distribution/` o `/opt/firefox/distribution/` |
| Firefox ESR | `/usr/lib/firefox-esr/distribution/` |
| Waterfox / Floorp | `/usr/lib/<nombre>/distribution/` o `/opt/<nombre>/distribution/` |

Snap, Flatpak y AppImage quedan fuera: su instalación es de solo lectura y el Flatpak no ve `/etc`
(usa una extensión `systemconfig` propia).

### Rutas comprobadas (26 nov 2026)

El instalador no lleva una lista de rutas por navegador: busca carpetas con `application.ini` y
`browser/omni.ja` en `/usr/lib`, `/usr/lib64`, `/usr/share` y `/opt`, hasta dos niveles, y descarta
duplicados por ruta real (Floorp trae `/usr/lib/floorp/firefox -> floorp`). Comprobado con los
paquetes reales (`dpkg-deb -c`), sin instalar nada:

| Paquete | Versión | Instalación | Política |
|---|---|---|---|
| LibreWolf (deb) | 161.0-1 | `/usr/share/librewolf/` | ya existe; se desvía |
| Firefox ESR (Debian 13) | 153.5.1esr | `/usr/lib/firefox-esr/` | no existe; se crea |
| Waterfox (deb de OBS) | 6.7.9 | `/usr/lib/waterfox/` | no existe; se crea |
| Floorp (deb) | 12.21.2 | `/usr/lib/floorp/` | no existe; se crea |

Los tres se instalaron de verdad el 26 nov 2026: con un perfil limpio, `extensions.json` quedó con
`extension-manager@pepe.local` `active: true` y `sourceURI: file:///usr/local/share/extension-manager/…`;
después se purgaron y `--refresh` devolvió el estado a LibreWolf.

En Debian, `/usr/lib/firefox-esr/distribution` es un enlace a `/usr/share/firefox-esr/distribution`:
el fichero se crea ahí y se borra al desinstalar. Ninguno de esos paquetes trae `policies.json`, así
que no hace falta `dpkg-divert` (solo LibreWolf lo trae).

**Versión que se comprueba.** La de la app no sirve en los forks: Floorp declara
`Version=12.21.2@160.0.1` y Waterfox 6.5 (basado en ESR 128) declaraba `6.5.x`. El instalador lee
`platform.ini → [Build] Milestone` (el motor real: 160.0.1, 153.8.0, 161.0) y solo usa
`application.ini` si ese fichero no existe. Un fork con motor < 140 se salta con un aviso claro en
vez de escribir una política que el navegador no podría usar (`management.setEnabled` exige 140).

## 3. Actualizaciones del navegador: `dpkg-divert`

El `policies.json` de LibreWolf **no es un conffile**: una actualización del paquete lo reemplaza sin
preguntar y la entrada desaparece. Ocurrió al pasar a LibreWolf 161: el fichero volvió al del
paquete, el addon siguió instalado pero perdió el privilegio.

Solución del instalador:

```sh
# El paquete pasa a escribir en policies.json.distrib
dpkg-divert --local --rename --add /usr/share/librewolf/distribution/policies.json

# Nuestro fichero = defaults de .distrib + nuestra entrada
```

Con eso, cada actualización escribe en `.distrib` y nuestro `policies.json` sobrevive. Los defaults
quedan congelados hasta que se ejecuta `--refresh`, que los regenera desde `.distrib`. `--check`
compara el hash de `.distrib` y avisa si el navegador los cambió.

El instalador también sirve para Firefox, ESR, Waterfox y Floorp: si el fichero no pertenece a
ningún paquete, lo escribe sin desviar nada.

```sh
sudo bash packaging/linux/extension-manager.sh   # menú
sudo bash packaging/linux/extension-manager.sh --check
```

### Desinstalar

El menú (opción 4) quita la entrada de la política y el XPI del sistema. Con `--purge`, o aceptando
la segunda pregunta del menú, borra también la copia que Firefox guarda en
`<perfil>/extensions/extension-manager@pepe.local.xpi` (o el directorio del mismo nombre si está
desempaquetada), solo en perfiles cuyo `lock` indica que el navegador está cerrado. Es el
equivalente a pulsar «Quitar» en `about:addons`, así que se pierden las reglas y ajustes guardados.
No se edita `extensions.json`: el navegador lo reconcilia al arrancar.

## 4. Compilar, firmar y publicar

```sh
npm ci
cp src/utils/secret.demo.js src/utils/secret.js   # una vez
npm run build:firefox                             # build/ con manifest Firefox
npm test
npx tsc --noEmit
```

Publicar una versión:

1. Subir `version` en `package.json` (la misma versión no se reinstala).
2. `npm run build:firefox`.
3. `rm -f amo-sources.zip && zip -qr amo-sources.zip src utils test docs packaging webpack.config.js tsconfig.json package.json package-lock.json README.md README.en.md README.es.md README.zh.md LICENSE -x 'docs/img/*'`.
4. Firmar en AMO, canal *unlisted*:

   ```sh
   npx --yes web-ext@latest sign --source-dir build --artifacts-dir web-ext-artifacts \
     --channel unlisted --api-key "$JWT_ISSUER" --api-secret "$JWT_SECRET" \
     --upload-source-code amo-sources.zip
   ```

5. Copiar el XPI firmado a `extension-manager-firefox.xpi` y empaquetar el zip para Linux con
   `npm run pack:linux`. Si solo cambia el instalador (como r3), usa
   `INSTALLER_REV=r3 npm run pack:linux`: el XPI no se vuelve a firmar y el zip se llama
   `extension-manager-linux-<versión>-r3.zip`.

`npm run pack:firefox` existe, pero **no** se usa: empaquetaría `build/` sin firmar. Las credenciales
de AMO van en `.amo-api`, que no se versiona; el revisor necesita `amo-sources.zip` porque el código
sale minificado.

## 5. Cambios del port

| Fichero | Cambio |
|---|---|
| `src/manifest.firefox.json` | `background.scripts`, `gecko.id`, `strict_min_version: 140`, `data_collection_permissions`, permiso opcional de AMO |
| `utils/build.firefox.js` | Canal `firefox` (escribe `builderEnv.temp.js` y llama a `build.base`) |
| `utils/build.base.js` | Expone `PACKAGE_CHANNEL` para elegir manifest |
| `webpack.config.js` | Copia el manifest del canal a `build/manifest.json` |
| `utils/pack.firefox.js` | Empaqueta `build/` como XPI sin `.map` |
| `src/utils/channelHelper.js` | `isFirefoxPackage()` |
| `src/utils/extensionHelper.js` | Desinstalar y ajustes del navegador, solo alcanzables en Chrome |
| `src/utils/amoIcon.js` | Iconos oficiales vía API de AMO con permiso opcional |
| `src/utils/customIcon.js` | Icono manual recortado a 64×64 con `OffscreenCanvas` |
| `src/pages/**` | Ocultos papelera, llave y «abrir en el navegador» en Firefox |
| `src/utils/googleAnalyze.js` | Analytics desactivado en el canal Firefox |
| `src/storage/utils/LargeSyncStorage.js` | Arreglo del guardado (§7) |
| `src/storage/sync/options-storage.js` | Cola de escritura y errores propagados |
| `test/largeSyncResilience.test.mjs` | Regresión del guardado |
| `packaging/linux/` | Menú TUI: instalar, comprobar, reparar y desinstalar |
| `utils/pack.linux.sh` | Zip para compartir (XPI + instalador + LEEME + licencia), con `INSTALLER_REV` opcional |
| `README.md`, `docs/img/`, `README.zh.md` | Página principal en español con 15 capturas; el README chino original se conserva aparte |

## 6. Limitaciones

- **Iconos**: `management.ExtensionInfo.icons` devuelve la ruta del manifest de la otra extensión, y
  cargarla solo funciona si esa extensión la publica en `web_accessible_resources`. Casi ninguna lo
  hace; se resuelve con la API de AMO o con un icono manual (§8).
- **Desinstalar y ajustes del navegador**: no hay API. `management.uninstall` no existe (solo
  `uninstallSelf`) y `tabs.create` rechaza `about:addons`. Los botones se ocultan en Firefox.
- **`tab.pendingUrl`** no existe (bug 1620774): las reglas se evalúan al confirmar la navegación.
- **Compartir/importar**: usa IDs de Chrome Web Store, que no equivalen a los de AMO.
- **Analytics**: desactivado en este canal.
- **Snap/Flatpak/AppImage**: fuera del instalador.

## 7. El bug de storage

Síntoma: «Could not load extensions or settings», background muerto con
`[largeSync] - partial string missing, object cannot be reconstructed`.

Dos causas:

1. Si `chrome.storage.sync.QUOTA_BYTES_PER_ITEM` no existe (Firefox), `calculateMaxLength()` da
   `NaN`, el troceado corta en la primera vuelta y guarda `""`. Al leer, la configuración se pierde.
2. `remove()` y `set()` se lanzaban sin esperar. Dos guardados simultáneos se pisan: el `remove` del
   segundo borra fragmentos del primero. Chrome serializa las operaciones; Firefox no.

Arreglos: límites por defecto (`102400`/`8192`), `split()` ignora `undefined`, `reconstruct()`
descarta solo la sección corrupta en vez de lanzar, `remove` se espera antes de `set`, cola de
escritura y errores propagados.

## 8. Iconos

Cadena: **manifest → AMO → letra**, con un **icono manual** por encima de todo.

- **AMO**: `GET https://addons.mozilla.org/api/v5/addons/addon/{guid}/` → `icon_url`, guardado como
  Data URL (`iconSource: "amo"`). Permiso opcional `https://addons.mozilla.org/*`, concedido desde
  «Official icons». Solo se aceptan URLs de `addons.mozilla.org`.
- Los addons **unlisted devuelven 401** y un GUID desconocido **404**; en ambos casos queda la letra.
- **Manual**: PNG/JPEG/WebP/GIF de hasta 2 MB, recortado a 64×64 (`iconSource: "custom"`). Nunca lo
  pisa una actualización ni una reconstrucción forzada.
- La declaración de datos sigue en `required: ["none"]`; la consulta a AMO solo ocurre tras pulsar
  el botón y no envía datos del usuario.

## 9. Diagnóstico

| Mensaje | Significado |
|---|---|
| `setEnabled can only be used for themes or by addons installed by enterprise policy` | Falta la entrada de política o el ID no coincide |
| `setEnabled applies only to theme addons` | Build anterior a Firefox 140 |
| «no ha podido ser instalado porque no ha sido verificado» | El XPI no está firmado o `xpinstall.signatures.required` está en `true` sin firma válida |
| `[largeSync] - partial string missing` | Estado anterior al arreglo; instalar un XPI ≥ 0.6.2.1 |
| El popup carga pero «olvida» ajustes | Bug de storage; comprobar versión instalada |

Comprobar la versión instalada, con el navegador cerrado:

```sh
python3 - <<'EOF'
import json, glob
for path in glob.glob("/home/*/.librewolf/*/extensions.json") + glob.glob("/home/*/.mozilla/firefox/*/extensions.json"):
    for addon in json.load(open(path))["addons"]:
        if addon.get("id") == "extension-manager@pepe.local":
            print(path, addon["version"], addon["active"])
EOF
```
