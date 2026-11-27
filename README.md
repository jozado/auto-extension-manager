<p align="center">
  <img src="src/assets/img/design-devin/Light-128.png" width="72" alt="Extension Manager">
</p>

<h1 align="center">Extension Manager para Firefox · LibreWolf</h1>

<p align="center">
  <strong>Enciende y apaga tus extensiones como interruptores.</strong><br>
  Y deja que lo haga solo: la VPN únicamente en los sitios que la necesitan,<br>
  el traductor solo donde hace falta. El resto del tiempo, apagadas.
</p>

<p align="center">
  <a href="https://github.com/jozado/auto-extension-manager/releases/latest">
    <img src="https://img.shields.io/github/v/release/jozado/auto-extension-manager?style=for-the-badge&label=versi%C3%B3n&color=2ea44f" alt="Última versión">
  </a>
  <img src="https://img.shields.io/badge/licencia-AGPL--3.0-blue?style=for-the-badge" alt="AGPL-3.0">
  <img src="https://img.shields.io/badge/Firefox-140%2B-FF7139?style=for-the-badge&logo=firefoxbrowser&logoColor=white" alt="Firefox 140+">
  <img src="https://img.shields.io/badge/Linux-Debian%2FUbuntu-A81D33?style=for-the-badge&logo=debian&logoColor=white" alt="Debian/Ubuntu">
</p>

<p align="center">
  <a href="https://github.com/jozado/auto-extension-manager/releases/latest"><strong>⬇ Descargar la última versión</strong></a>
  &nbsp;·&nbsp;
  <a href="packaging/linux/LEEME.md">Guía de instalación</a>
  &nbsp;·&nbsp;
  <a href="#instalación-en-linux">Capturas del instalador</a>
  &nbsp;·&nbsp;
  <a href="README.en.md">English</a>
  &nbsp;·&nbsp;
  <a href="README.zh.md">中文</a>
</p>

<p align="center">
  <a href="docs/img/popup.png"><img src="docs/img/popup.png" width="480" alt="Panel de Extension Manager con interruptores, búsqueda y grupos"></a>
  <br>
  <sub>El panel: interruptores, búsqueda, grupos y el estado de cada extensión.</sub>
</p>

## El problema de tenerlo todo encendido

Instalamos una extensión para una cosa concreta y se queda encendida para siempre. Quince
extensiones abiertas son quince programas pequeños trabajando a la vez:

- Cada una mantiene código y datos en memoria.
- Muchas ejecutan scripts en **cada página** que abres, aunque en esa web no hagan falta.
- Eso se nota en la carga de las páginas, en la batería y en la fluidez del navegador.
- Y las que tienen permiso para leer webs ven también las que no necesitan.

La solución no es desinstalarlas: es encenderlas solo cuando toca. Eso es lo que hace Extension
Manager, a mano o con reglas.

## Qué hace

- **Interruptor por extensión** desde su panel: un clic y se enciende o se apaga.
- **Grupos**: enciende o apaga varias a la vez.
- **Reglas automáticas** por dirección web (URL), hora, sistema operativo y perfil.
- **Perfiles (Profile)**: situaciones con nombre, como «trabajo», «anime» o «compras», que activan
  un conjunto de reglas.
- **Historial**: qué se encendió, qué se apagó y cuándo.
- **Iconos reales** (oficiales o puestos a mano) e interfaz en lista o cuadrícula.

Las reglas no son solo «encender»: puedes hacer que una extensión se encienda al entrar en una web,
se apague al salir, o que esté encendida **solo** en un sitio concreto.

## Por qué en Firefox hace falta este fork

En Chrome, cualquier extensión con el permiso `management` puede apagar otras. Firefox no: exige
que la extensión esté declarada en la **política** del navegador, un permiso que solo el
administrador del sistema puede escribir. Sin él, Extension Manager se instala pero sus
interruptores no hacen nada.

Este fork resuelve eso con un instalador para Linux que:

1. Pone la entrada de política que Firefox pide (`installation_mode: normal_installed`).
2. Instala el XPI firmado por Mozilla.
3. Protege la política con `dpkg-divert` para que una actualización del navegador no la borre.

La extensión está **firmada por Mozilla**, pero no publicada en la tienda (canal *unlisted*): por eso
se instala con este script y no desde `about:addons`.

## Ejemplos que puedes copiar

### La VPN solo para el anime

Los sitios de anime están bloqueados en tu país. La VPN los abre, pero no la necesitas para el
correo, el banco o YouTube; tenerla encendida siempre es más lento y le da acceso a todo tu
tráfico. Mejor solo donde hace falta.

Regla: si la URL contiene `jkanime.net` → VPN encendida; en cualquier otra web → apagada. Si cambias
de dominio, cambias la regla, no la extensión.

<table>
  <tr>
    <td align="center" width="50%">
      <a href="docs/img/regla-vpn-1.png"><img src="docs/img/regla-vpn-1.png" width="100%" alt="Regla Anime con la URL jkanime.net y la VPN como destino"></a>
      <br><sub><b>La regla:</b> URL contiene <code>jkanime.net</code> y el destino es la VPN.</sub>
    </td>
    <td align="center" width="50%">
      <a href="docs/img/regla-vpn-2.png"><img src="docs/img/regla-vpn-2.png" width="100%" alt="Acción Enable Only When Matched seleccionada"></a>
      <br><sub><b>La acción:</b> «Enable Only When Matched» (encender solo al coincidir).</sub>
    </td>
  </tr>
</table>

<p align="center">
  <a href="docs/img/regla-vpn-3.png"><img src="docs/img/regla-vpn-3.png" width="780" alt="Lista de reglas con la regla Anime activa"></a>
  <br>
  <sub><b>La lista:</b> la regla «Anime», aplicada y activa.</sub>
</p>

### Cupones solo en tiendas

El comparador de precios y cupones no pinta nada en tu correo o en la documentación del trabajo.
Regla: solo en las webs de compras que uses. En el resto, apagado y sin leer la página.

### Traductor solo donde hace falta

Actívalo solo en dominios de otro idioma o en las webs concretas que lees traducidas. Así no
reescribe páginas que ya entiendes (y no gasta CPU en ellas).

### Trabajo y ocio

Las herramientas de trabajo, de 9 a 18 de lunes a viernes. Fuera de ese horario se apagan solas y
el navegador queda más ligero para lo demás.

### Una extensión pesada, a demanda

La que reescribe todas las páginas (modo oscuro, corrector, grabador) solo cuando la pides, con un
perfil o un interruptor. El resto del día, fuera.

## ¿Cuánto ahorra?

Al apagar una extensión, el navegador deja de ejecutar su código de fondo y sus scripts en las
páginas: libera memoria y quita trabajo en cada carga. No hay un «ahorra X MB» universal, porque
depende de la extensión y de cuántas pestañas tengas. Lo que sí está medido es el impacto en tiempo
y energía. Un estudio de 2024 con 72 extensiones encontró:

| Qué se midió | Resultado |
|---|---|
| Extensiones con impacto medible en el rendimiento | 64 de 72 (89 %) |
| Tiempo de carga de página | 21 extensiones lo subieron de media un **18 %** |
| Energía al cargar una página | 41 gastaron de media un **17 %** más |
| Energía con la página ya cargada | 45 seguían gastando un **2 %** más |

Lo importante: el impacto aparece **incluso cuando la extensión no está haciendo nada en esa web**.
Por eso una regla que la apaga donde no la necesitas vale doble.

> Jin, Li y Zou, *Impact of Extensions on Browser Performance: An Empirical Study on Google Chrome*
> (2024), [arXiv:2404.06827](https://arxiv.org/abs/2404.06827). El estudio es en Chrome; en Firefox
> el motor es otro, pero el patrón es el mismo: código que corre en cada página.

Para ver **tu** caso: escribe `about:memory` en la barra de direcciones, pulsa **Measure** y busca la
sección **Extensions**. Ahí sale cada extensión y lo que ocupa.

## Instalación en Linux

Requisitos: Debian/Ubuntu o derivados, `python3`, y LibreWolf, Firefox, Firefox ESR, Waterfox o
Floorp con el motor de Firefox **140 o superior**, instalados como paquete del sistema o
descargados de su web. En Waterfox y Floorp el número de versión que se ve no es el del motor
(Floorp 12.21 usa Firefox 160); el instalador comprueba el motor real y avisa si es antiguo. Las
versiones de Snap, Flatpak y AppImage no valen para este método.

Descarga el zip desde [Releases](https://github.com/jozado/auto-extension-manager/releases/latest),
descomprímelo y ejecuta:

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

Elige **1**. No hace falta escribir `sudo` delante: si no eres administrador, el instalador pide la
contraseña en el terminal y sigue solo (la contraseña no se ve mientras la escribes).

<table>
  <tr>
    <td align="center" width="50%">
      <a href="docs/img/instalador-no-instalado.png"><img src="docs/img/instalador-no-instalado.png" width="100%" alt="Menú del instalador con el navegador detectado y sin instalar"></a>
      <br><sub><b>Antes:</b> detecta LibreWolf y avisa de que no hay instalación.</sub>
    </td>
    <td align="center" width="50%">
      <a href="docs/img/instalador-instalado.png"><img src="docs/img/instalador-instalado.png" width="100%" alt="Menú del instalador con el estado Instalado y protegido"></a>
      <br><sub><b>Después:</b> «Instalado y protegido», con la política desviada.</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <a href="docs/img/instalador-comprobar.png"><img src="docs/img/instalador-comprobar.png" width="100%" alt="Pantalla de comprobación con todo correcto"></a>
      <br><sub><b>Comprobar:</b> permiso, protección, copia y versión, en una pantalla.</sub>
    </td>
    <td align="center" width="50%">
      <a href="docs/img/instalador-instalacion-completa.png"><img src="docs/img/instalador-instalacion-completa.png" width="100%" alt="Pantalla de instalación completada con los pasos siguientes"></a>
      <br><sub><b>Al terminar:</b> qué reiniciar, dónde mirar y cómo probarlo.</sub>
    </td>
  </tr>
</table>

<p align="center">
  <a href="docs/img/instalador-ayuda.png"><img src="docs/img/instalador-ayuda.png" width="540" alt="Ayuda del instalador en lenguaje llano"></a>
  <br>
  <sub>La opción <b>5</b> explica todo en lenguaje llano; el pie siempre dice cómo volver.</sub>
</p>

Después:

1. Cierra el navegador del todo y vuelve a abrirlo.
2. Escribe `about:policies` en la barra de direcciones (la misma donde escribes las webs) y pulsa
   Enter: debe aparecer `ExtensionSettings` con `extension-manager@pepe.local`.
3. Escribe `about:addons` en esa misma barra: verás **Extension Manager** y su versión.
4. Abre su panel y prueba el interruptor de otra extensión.

Guía paso a paso, actualización y desinstalación: [`packaging/linux/LEEME.md`](packaging/linux/LEEME.md).

### Iconos

Las extensiones no pueden leer los logos de las demás, así que al principio el panel usa la letra
inicial:

<p align="center">
  <a href="docs/img/popup-sin-iconos.png"><img src="docs/img/popup-sin-iconos.png" width="380" alt="Panel con la letra inicial de cada extensión"></a>
</p>

En la pestaña **Management (Gestión)**, pulsa **«Official icons»**. La extensión pedirá permiso para
leer los logos de `addons.mozilla.org` (AMO, la tienda oficial de Mozilla):

<table>
  <tr>
    <td align="center" width="50%">
      <a href="docs/img/iconos-1-clic.png"><img src="docs/img/iconos-1-clic.png" width="100%" alt="Botón Official icons señalado en Management"></a>
      <br><sub><b>1.</b> Management → <b>Official icons</b>.</sub>
    </td>
    <td align="center" width="50%">
      <a href="docs/img/iconos-2-permitir.png"><img src="docs/img/iconos-2-permitir.png" width="100%" alt="Aviso de permisos de addons.mozilla.org con el botón Permitir"></a>
      <br><sub><b>2.</b> Acepta el permiso de <code>addons.mozilla.org</code>.</sub>
    </td>
  </tr>
</table>

<p align="center">
  <a href="docs/img/iconos-3-resultado.png"><img src="docs/img/iconos-3-resultado.png" width="760" alt="Management con los logos oficiales de las extensiones"></a>
  <br>
  <sub><b>Resultado:</b> los logos oficiales, también en el panel.</sub>
</p>

Es opcional: sin permiso se usa la letra inicial, y también puedes poner un icono manual por
extensión (PNG, JPEG, WebP o GIF). Las extensiones no publicadas en AMO no tienen logo público.

### Actualizar

1. Descarga el zip nuevo y ejecuta `bash extension-manager.sh`.
2. Elige **Instalar / reinstalar** y reinicia el navegador.

La política sobrevive a las actualizaciones del navegador gracias a `dpkg-divert`. Para comprobarlo,
`bash extension-manager.sh --check`; si avisa de que el navegador cambió sus permisos, ejecuta
`bash extension-manager.sh --refresh`.

### Desinstalar

En el menú, opción **4**. Primero quita el permiso y el archivo del sistema; después pregunta si
quieres quitar también la extensión del navegador:

<table>
  <tr>
    <td align="center" width="50%">
      <a href="docs/img/instalador-desinstalar-1.png"><img src="docs/img/instalador-desinstalar-1.png" width="100%" alt="Confirmación para quitar el permiso del navegador"></a>
      <br><sub><b>1.</b> Quita la política y el archivo del sistema.</sub>
    </td>
    <td align="center" width="50%">
      <a href="docs/img/instalador-desinstalar-2.png"><img src="docs/img/instalador-desinstalar-2.png" width="100%" alt="Confirmación para quitar también la extensión del navegador"></a>
      <br><sub><b>2.</b> Si aceptas, también la extensión (se pierden sus reglas).</sub>
    </td>
  </tr>
</table>

El navegador debe estar cerrado para ese último paso. Si lo dejas abierto, el instalador no toca ese
perfil y te dice cómo terminar.

## Límites, dichos claro

- **Snap, Flatpak y AppImage**: su instalación es de solo lectura y no admiten este método. Usa la
  versión deb o el tarball.
- **Sin actualizaciones automáticas**: la extensión no está publicada en la tienda; para actualizar
  hay que volver a ejecutar el instalador con el XPI nuevo.
- **Compartir e importar** sigue usando IDs de la tienda de Chrome; en Firefox no equivalen a los de
  AMO.
- **Desinstalar y ajustes de otras extensiones**: no hay API en Firefox. Esos botones se ocultan en
  lugar de dejarlos ahí para que fallen.

## Lo que añade este fork (para quien venga del proyecto original)

- Port a Firefox/LibreWolf con manifest propio (`background.scripts`, mínimo Firefox 140).
- Firma en AMO (canal *unlisted*) para que el navegador acepte el XPI con las firmas activas.
- Iconos oficiales desde AMO con permiso opcional, o icono manual por extensión.
- Interfaz honesta: se ocultan los botones que Firefox no puede ofrecer.
- Arreglo del guardado en `storage.sync` que rompía la configuración en Firefox.
- Instalador para Linux con menú, comprobación, reparación y desinstalación.

Detalle técnico del port y del privilegio: [`docs/PORT-FIREFOX.md`](docs/PORT-FIREFOX.md).

## Código y licencia

Fork de [JasonGrass/auto-extension-manager](https://github.com/JasonGrass/auto-extension-manager),
con su autoría y su licencia originales.

Código fuente: <https://github.com/jozado/auto-extension-manager>

**AGPL-3.0**: software libre. Si lo compartes o lo modificas, el código tiene que seguir siendo
público. El zip de Linux incluye el XPI firmado, el instalador, el LEEME y `LICENSE`; el árbol
completo está en el repositorio.
