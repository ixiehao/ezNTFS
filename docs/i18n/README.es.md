# ezNTFS

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · Español · [日本語](README.ja.md) · [한국어](README.ko.md)

**¿Tu Mac abre los archivos de un disco externo NTFS, pero no te deja copiar otros nuevos en él?** Selecciona el disco en Finder y pulsa Comando-I (⌘I) para comprobar su formato. [La guía de Apple sobre discos externos](https://support.apple.com/en-us/101830) explica cómo hacerlo.

Si el disco utiliza NTFS, con ezNTFS puedes copiar, editar y guardar archivos desde Finder sin volver a formatearlo. Así puedes seguir usando el mismo disco para transferir archivos entre Mac y Windows. ezNTFS es gratis y de código abierto, y utiliza NTFS-3G y macFUSE.

## Descargar la versión estable 1.0.1

**Firmada con Developer ID y notarizada por Apple. La expulsión segura se sincroniza entre la aplicación y la línea de comandos.** El asistente de instalación, la aplicación, el servicio de montaje y los paquetes de instalación están firmados.

Comprueba el chip o procesador en **menú Apple → Acerca de este Mac** y descarga el Setup ZIP correspondiente.

| Mac | Sistema mínimo | Instalador |
| --- | --- | --- |
| Mac con chip de Apple | macOS 14 o posterior | [ZIP para Mac con chip de Apple](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Mac con Intel | macOS 12.7 Monterey o posterior | [ZIP para Mac con Intel](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[Notas de la versión y sumas de comprobación](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [Sitio oficial de ezNTFS](https://ixiehao.github.io/ezNTFS/es/)

En la página de la versión también encontrarás los instaladores PKG independientes y las [sumas SHA-256](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt).

<p align="center"><img src="../promotion/ezntfs-overview-es.webp" width="790" alt="ezNTFS — Escribe en NTFS desde tu Mac. Monta discos, verifica las copias y expúlsalos con seguridad."></p>

## Copiar y verificar

¿Vas a entregar un lote de fotos, vídeos grandes o documentos de trabajo y quieres comprobar que el contenido de las copias coincide con el original? Monta el disco NTFS en modo de lectura y escritura y elige **Copiar y verificar…** en ezNTFS. La aplicación sincroniza todas las escrituras del lote con el disco, vuelve a leer cada copia y compara su huella SHA-256 con la del original. Las copias aparecen en una carpeta nueva solo cuando todos los archivos superan la verificación.

<img src="../../website/assets/ezntfs-es.webp" width="660" alt="Ventana de ezNTFS con tres discos NTFS de demostración, sus estados de montaje y controles de montaje automático, copia y expulsión">

## Instalación

Antes de instalar o actualizar, cierra los archivos de los discos externos, expulsa los discos de forma segura y sal de ezNTFS si está abierto.

Descomprime el ZIP, abre **Install ezNTFS** y sigue las instrucciones. El asistente comprueba si macFUSE 5.5.0 está instalado. Si hace falta, descarga, verifica y abre el instalador oficial. Sigue las solicitudes de macOS para autorizar el acceso, permitir la extensión o reiniciar. [Guía para Mac con Intel (en inglés)](../INSTALL-INTEL.md)

Si falta algún componente, pulsa **Instalar o reparar dependencias** para empezar.

<img src="../../website/assets/guide/setup-es.webp" width="510" alt="El instalador de ezNTFS muestra los componentes que faltan y el botón «Instalar o reparar dependencias»">

Si es la primera vez que usas macFUSE en un Mac con chip de Apple, sigue [las instrucciones oficiales de macFUSE para activar las extensiones del kernel de terceros](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs). Mantén Gatekeeper activado al instalar ezNTFS y sigue las solicitudes de macOS para la autorización del administrador, la extensión y el Acceso total al disco del servicio de montaje.

Si usas el PKG independiente, instala macFUSE 5.5.0 si hace falta, abre el PKG de ezNTFS y autoriza la instalación. Si falla la descarga automática, instala macFUSE a mano y vuelve a abrir Install ezNTFS. [Descarga oficial de macFUSE](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

Tras la instalación, abre ezNTFS y sigue las indicaciones de Comprobación del entorno para conceder permisos o instalar componentes. Conecta el disco NTFS, elige **Montar en lectura y escritura** y ábrelo en Finder cuando aparezca en modo de lectura y escritura.

Al actualizar desde 0.5.x, utiliza el instalador completo de 1.0.1 para actualizar todos los componentes. Es posible que macOS te pida volver a conceder Acceso total al disco a Service.app debido a la nueva identidad de firma del servicio de montaje. Sigue [los pasos de permisos (en inglés)](../PRIVACY.md#add-the-mount-service-to-full-disk-access).

### Instalar con Homebrew

Usa estos comandos para obtener el asistente oficial.

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew selecciona el ZIP firmado para tu Mac y comprueba su SHA-256. Completa la instalación de macFUSE y ezNTFS en el asistente y concede los permisos de macOS. Vuelve a abrir el asistente después de actualizar el cask. Al desinstalar el cask solo se elimina el asistente.

## Uso

- Para copiar o guardar archivos del Mac en el disco, elige **Montar en lectura y escritura** y ábrelo en Finder. Si está montado con otro controlador NTFS, desmóntalo antes.
- Si conectas el mismo disco a menudo, activa **Montar al conectar** y **Montar este disco automáticamente** en Ajustes. Los discos sin un identificador estable se pueden montar manualmente.

  <img src="../../website/assets/guide/auto-mount-es.webp" width="330" alt="Ajustes de ezNTFS con las dos opciones de montaje automático activadas para un disco de demostración">

- **Copiar y verificar** admite archivos normales y carpetas, incluidos archivos y carpetas vacíos. Las fechas y los atributos extendidos dependen del controlador. No se admiten los permisos completos de macOS, los enlaces duros ni los archivos especiales.

  <img src="../../website/assets/guide/copy-es.webp" width="550" alt="Disco en lectura y escritura, botones de Finder y de copia, y ejemplo de verificación">

- El tamaño del bloque de lectura y escritura puede ser de 1, 4 (predeterminado) u 8 MiB. Cierra los archivos, expulsa el disco de forma segura y vuelve a conectarlo para aplicar el cambio.
- Antes de desconectar el disco, cierra sus archivos y elige **Expulsar de forma segura**. Se expulsan el disco completo y todos sus volúmenes. Si está en uso, cierra las ventanas o aplicaciones que lo estén usando e inténtalo de nuevo.

Al cerrar la ventana, ezNTFS sigue disponible en la barra de menús. Elige **Abrir ezNTFS** para volver a mostrarla.

<details>
<summary>Pruebas de escritura de archivos grandes</summary>

En pruebas de ezNTFS 0.5.6 Build 43 en un Mac con chip de Apple, un disco duro Seagate de 4 TB escribió a unos 101 MB/s (mediana de tres pruebas). Un SSD externo alcanzó 320 MB/s en una prueba. Cada prueba escribió un archivo nuevo de 4 GiB e incluyó la sincronización final. La velocidad depende del disco y de la carga de trabajo.

[Resumen de las verificaciones (en chino)](../QA.md#056-build-43-大文件写入)

</details>

## Idiomas de la aplicación

La versión 1.0.1 para Mac con chip de Apple y Mac con Intel está disponible en inglés, chino simplificado, chino tradicional, francés, ruso, español, japonés y coreano. La aplicación sigue el idioma del sistema por defecto. Puedes cambiarlo desde el menú **Idioma**.

## Ayuda y desarrollo

Si macOS bloquea el acceso al disco, elige **Abrir Acceso total al disco** en ezNTFS. Si no aparece Service.app, pulsa **+** y **Command + Shift + G** (⇧⌘G), e introduce `/Library/Application Support/ezNTFS/Service.app`. Añade Service.app y activa su permiso. Vuelve a Comprobación del entorno y pulsa **Volver a comprobar**. Si el montaje había fallado, pulsa **Reintentar montaje**. Puedes reparar las dependencias desde **Comprobación del entorno** y buscar una nueva versión en **Ayuda → Buscar actualizaciones**. [Privacidad y permisos](../PRIVACY.md) · [Informar de un problema](https://github.com/ixiehao/ezNTFS/issues)

[Documentación de desarrollo](../README.md) · [Contribuir](../CONTRIBUTING.md) · [Licencia MIT](../../LICENSE) · [Componentes de terceros](../THIRD_PARTY.md)

## Más aplicaciones del mismo desarrollador

[Apoyar el desarrollo en Afdian](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/"><img src="../../website/assets/apps/singyourwayup-card-en.webp" width="660" alt="Sing Your Way Up — una app gratuita para Mac que ayuda a aprender una canción línea a línea: usa tu propio audio y tu letra, y repite, ralentiza y transpón cada línea."></a></p>

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/) — Aprende una canción línea a línea: repite, ralentiza y transpón tu propio audio y tu letra. Requiere Apple silicon y macOS 14 o posterior.
- [ShotMap](https://ixiehao.github.io/ShotMap/es/) — Crea una hoja de contactos de cada vídeo para encontrar tus clips.
- [LumaView](https://ixiehao.github.io/LumaView/es/) — Explora las fotos e imágenes de una carpeta en tu Mac.
- [MP4Flow](https://ixiehao.github.io/MP4Flow/es/) — Convierte, recorta y une vídeos en tu Mac.
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — Convierte imágenes y clips por lotes a WebP o GIF.
- [Video Locator](https://ixiehao.github.io/VideoLocator/) — Busca escenas en tus vídeos locales y salta al momento exacto.
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/) — Lee en japonés con furigana y audio en tu Mac.
