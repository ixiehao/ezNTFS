# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · Español · [日本語](README.ja.md) · [한국어](README.ko.md)

Lee y escribe en discos NTFS de Windows desde tu Mac. ezNTFS es una aplicación gratuita y de código abierto. Conecta un disco externo NTFS, elige **Montar en lectura y escritura** y copia archivos en el Finder. El disco conserva su formato y su contenido.

Activa el montaje automático para los discos que usas a menudo. Para archivos importantes, **Copiar y verificar** vuelve a leer las copias y las comprueba con SHA-256 antes de entregarlas. ezNTFS utiliza NTFS-3G y macFUSE.

## Descargar la versión estable 0.5.7

| Mac | Sistema mínimo | Instalador |
| --- | --- | --- |
| Mac con chip de Apple | macOS 14 | [ZIP para Mac con chip de Apple](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-AppleSilicon-Setup.zip) |
| Mac con Intel | macOS 12.7 Monterey | [ZIP para Mac con Intel](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.7/ezNTFS-0.5.7-Mac-Intel-Monterey-Setup.zip) |

[Notas de la versión y sumas de comprobación](https://github.com/ixiehao/ezNTFS/releases/tag/v0.5.7) · [Sitio oficial de ezNTFS (en inglés)](https://ixiehao.github.io/ezNTFS/)

## Idiomas de la aplicación

La descarga de la versión 0.5.7 incluye inglés, chino simplificado y japonés. Si compilas el código fuente actual, también puedes usar chino tradicional, francés, ruso, español y coreano. La aplicación sigue el idioma del sistema por defecto. Puedes cambiarlo desde el menú **Idioma**.

## Instalación

Descomprime el ZIP, abre **Install ezNTFS** y sigue las instrucciones. El asistente comprueba si macFUSE 5.5.0 está instalado. Si hace falta, descarga, verifica y abre el instalador oficial. Sigue las solicitudes de macOS para autorizar el acceso, permitir la extensión o reiniciar. [Guía para Mac con Intel (en inglés)](docs/INSTALL-INTEL.md)

Si usas el PKG independiente, primero cierra los archivos de los discos externos y expúlsalos de forma segura. Instala macFUSE 5.5.0 si hace falta, abre el PKG de ezNTFS y autoriza la instalación. Si falla la descarga automática, instala macFUSE a mano y vuelve a abrir Install ezNTFS. [Descarga oficial de macFUSE](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

La aplicación y sus ejecutables tienen firma ad hoc. El PKG no está firmado ni notarizado por Apple.

## Uso

- Si el disco está montado con otro controlador NTFS, desmóntalo antes de elegir **Montar en lectura y escritura**.
- Activa **Montar al conectar** en Ajustes y **Montaje automático** en el disco correspondiente. Los discos sin un identificador estable se pueden montar manualmente.
- **Copiar y verificar** admite archivos normales y carpetas, incluidas las vacías. Las copias aparecen en una carpeta nueva una vez verificadas. Las fechas y los atributos extendidos dependen del controlador. No se admiten los permisos completos de macOS, los enlaces duros ni los archivos especiales.
- El tamaño del bloque de lectura y escritura puede ser de 1, 4 (predeterminado) u 8 MiB. Cierra los archivos, expulsa el disco de forma segura y vuelve a conectarlo para aplicar el cambio.
- Antes de desconectar el disco, cierra sus archivos y elige **Expulsar de forma segura**. Se expulsan el disco completo y todos sus volúmenes. Si está en uso, cierra las ventanas o aplicaciones que lo estén usando e inténtalo de nuevo.

Al cerrar la ventana, ezNTFS sigue disponible en la barra de menús. Elige **Abrir ezNTFS** para volver a mostrarla.

## Ayuda y desarrollo

Si macOS bloquea el acceso al disco, abre **Ayuda → Comprobar dependencias**, concede **Acceso total al disco** a `Service.app` y vuelve a intentar el montaje. Puedes reparar las dependencias desde **Comprobación del entorno** y buscar una nueva versión en **Ayuda → Buscar actualizaciones**. [Privacidad y permisos](docs/PRIVACY.md) · [Informar de un problema](https://github.com/ixiehao/ezNTFS/issues)

[Documentación de desarrollo](docs/README.md) · [Contribuir](CONTRIBUTING.md) · [Licencia MIT](LICENSE) · [Componentes de terceros](docs/THIRD_PARTY.md)
