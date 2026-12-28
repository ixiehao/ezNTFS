# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · Español · [日本語](README.ja.md) · [한국어](README.ko.md)

<p align="center"><img src="docs/promotion/ezntfs-overview-es.webp" width="790" alt="ezNTFS — Escribe en NTFS desde tu Mac. Monta discos, verifica las copias y expúlsalos con seguridad."></p>

¿Tu Mac lee el disco NTFS, pero no puede escribir en él? Con ezNTFS, gratis y de código abierto, lee y escribe desde Finder sin formatear el disco.

Activa el montaje automático para los discos que usas a menudo. ezNTFS utiliza NTFS-3G y macFUSE.

[Apoyar el desarrollo en Afdian](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/"><img src="website/assets/apps/singyourwayup-card-en.webp" width="660" alt="Sing Your Way Up — una app gratuita para Mac que ayuda a aprender una canción línea a línea: usa tu propio audio y tu letra, y repite, ralentiza y transpón cada línea."></a></p>

## Copiar y verificar

Para pasar varios vídeos grandes, monta el disco NTFS en modo de lectura y escritura y elige «Copiar y verificar». Tras sincronizar la escritura, ezNTFS vuelve a leer cada copia y compara su huella SHA-256 con la del original. Las copias aparecen en una carpeta nueva solo cuando todos los archivos superan la verificación.

## Descargar la versión estable 1.0.0

| Mac | Sistema mínimo | Instalador |
| --- | --- | --- |
| Mac con chip de Apple | macOS 14 | [ZIP para Mac con chip de Apple](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-AppleSilicon-Setup.zip) |
| Mac con Intel | macOS 12.7 Monterey | [ZIP para Mac con Intel](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip) |

[Notas de la versión y sumas de comprobación](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.0) · [Sitio oficial de ezNTFS](https://ixiehao.github.io/ezNTFS/es/)

<img src="website/assets/ezntfs-es.webp" width="660" alt="Ventana de ezNTFS con tres discos NTFS de demostración, sus estados de montaje y controles de montaje automático, copia y expulsión">

## Idiomas de la aplicación

La versión 1.0.0 para Mac con chip de Apple y Mac con Intel está disponible en inglés, chino simplificado, chino tradicional, francés, ruso, español, japonés y coreano. La aplicación sigue el idioma del sistema por defecto. Puedes cambiarlo desde el menú **Idioma**.

## Instalación

Descomprime el ZIP, abre **Install ezNTFS** y sigue las instrucciones. El asistente comprueba si macFUSE 5.5.0 está instalado. Si hace falta, descarga, verifica y abre el instalador oficial. Sigue las solicitudes de macOS para autorizar el acceso, permitir la extensión o reiniciar. [Guía para Mac con Intel (en inglés)](docs/INSTALL-INTEL.md)

Si falta algún componente, pulsa **Instalar o reparar dependencias** para empezar.

<img src="website/assets/guide/setup-es.webp" width="510" alt="El instalador de ezNTFS muestra los componentes que faltan y el botón «Instalar o reparar dependencias»">

Si usas el PKG independiente, primero cierra los archivos de los discos externos y expúlsalos de forma segura. Instala macFUSE 5.5.0 si hace falta, abre el PKG de ezNTFS y autoriza la instalación. Si falla la descarga automática, instala macFUSE a mano y vuelve a abrir Install ezNTFS. [Descarga oficial de macFUSE](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

La aplicación, sus ejecutables y los paquetes PKG están firmados con Developer ID y notarizados por Apple.

## Uso

- Si el disco está montado con otro controlador NTFS, desmóntalo antes de elegir **Montar en lectura y escritura**.
- En Ajustes, activa **Montar al conectar** y **Montar este disco automáticamente**. Los discos sin un identificador estable se pueden montar manualmente.

  <img src="website/assets/guide/auto-mount-es.webp" width="330" alt="Ajustes de ezNTFS con las dos opciones de montaje automático activadas para un disco de demostración">

- **Copiar y verificar** admite archivos normales y carpetas, incluidos archivos y carpetas vacíos. Las fechas y los atributos extendidos dependen del controlador. No se admiten los permisos completos de macOS, los enlaces duros ni los archivos especiales.

  <img src="website/assets/guide/copy-es.webp" width="550" alt="Disco en lectura y escritura, botones de Finder y de copia, y ejemplo de verificación">

- El tamaño del bloque de lectura y escritura puede ser de 1, 4 (predeterminado) u 8 MiB. Cierra los archivos, expulsa el disco de forma segura y vuelve a conectarlo para aplicar el cambio.
- Antes de desconectar el disco, cierra sus archivos y elige **Expulsar de forma segura**. Se expulsan el disco completo y todos sus volúmenes. Si está en uso, cierra las ventanas o aplicaciones que lo estén usando e inténtalo de nuevo.

Al cerrar la ventana, ezNTFS sigue disponible en la barra de menús. Elige **Abrir ezNTFS** para volver a mostrarla.

<details>
<summary>Pruebas de escritura de archivos grandes</summary>

En pruebas de ezNTFS 0.5.6 Build 43 en un Mac con chip de Apple, un disco duro Seagate de 4 TB escribió a unos 101 MB/s (mediana de tres pruebas). Un SSD externo alcanzó 320 MB/s en una prueba. Cada prueba escribió un archivo nuevo de 4 GiB e incluyó la sincronización final. La velocidad depende del disco y de la carga de trabajo.

[Resumen de las verificaciones (en chino)](docs/QA.md#056-build-43-大文件写入)

</details>

## Más aplicaciones del mismo desarrollador

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/) — Aprende una canción línea a línea: repite, ralentiza y transpón tu propio audio y tu letra. Requiere Apple silicon y macOS 14 o posterior.
- [ShotMap](https://ixiehao.github.io/ShotMap/es/) — Crea una hoja de contactos de cada vídeo para encontrar tus clips.
- [LumaView](https://ixiehao.github.io/LumaView/es/) — Explora las fotos e imágenes de una carpeta en tu Mac.
- [MP4Flow](https://ixiehao.github.io/MP4Flow/es/) — Convierte, recorta y une vídeos en tu Mac.
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — Convierte imágenes y clips por lotes a WebP o GIF.
- [Video Locator](https://ixiehao.github.io/VideoLocator/) — Busca escenas en tus vídeos locales y salta al momento exacto.
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/) — Lee en japonés con furigana y audio en tu Mac.

## Ayuda y desarrollo

Si macOS bloquea el acceso al disco, abre **Ayuda → Comprobar dependencias**, concede **Acceso total al disco** a `Service.app` y ezNTFS reanudará automáticamente los montajes pendientes. Puedes reparar las dependencias desde **Comprobación del entorno** y buscar una nueva versión en **Ayuda → Buscar actualizaciones**. [Privacidad y permisos](docs/PRIVACY.md) · [Informar de un problema](https://github.com/ixiehao/ezNTFS/issues)

[Documentación de desarrollo](docs/README.md) · [Contribuir](CONTRIBUTING.md) · [Licencia MIT](LICENSE) · [Componentes de terceros](docs/THIRD_PARTY.md)
