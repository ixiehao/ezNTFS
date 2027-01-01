# ezNTFS

English · [简体中文](docs/i18n/README.zh-CN.md) · [繁體中文](docs/i18n/README.zh-TW.md) · [Français](docs/i18n/README.fr.md) · [Русский](docs/i18n/README.ru.md) · [Español](docs/i18n/README.es.md) · [日本語](docs/i18n/README.ja.md) · [한국어](docs/i18n/README.ko.md)

**Can't copy files to an external NTFS drive on your Mac, even though you can open them?** In Finder, select the drive and press Command-I to check its format. [Apple’s guide to external drive problems](https://support.apple.com/en-us/101830) explains how to check it.

If the drive is NTFS, ezNTFS lets you copy, edit and save files in Finder without reformatting. Keep using the same external drive to move files between Mac and Windows. ezNTFS is free and open source, powered by NTFS-3G and macFUSE.

## Download 1.0.1 (stable)

**Developer ID-signed and Apple-notarized. Safe ejection now stays in effect across the app and command-line tool.** The setup app, installed app, mount service, and installer packages are signed.

Check **Apple menu → About This Mac** for the chip or processor, then download the Setup ZIP for your Mac.

| Mac | Minimum system | Installer |
| --- | --- | --- |
| Apple silicon | macOS 14 or later | [Apple silicon Setup ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey or later | [Intel Setup ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[Release notes and checksums](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [ezNTFS official website](https://ixiehao.github.io/ezNTFS/)

The release page also offers standalone PKG installers and [SHA-256 checksums](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt).

<p align="center"><img src="docs/promotion/ezntfs-overview-en.webp" width="790" alt="ezNTFS — Write to NTFS on Mac, verify copies and safely eject external drives."></p>

## Copy & Verify

Handing over a batch of photos, large videos or work files and want to check that the copies match the originals? Mount the NTFS drive read-write and use the **Copy & Verify…** action in ezNTFS. It synchronizes the entire batch of writes to the drive, reads back each copy and compares its SHA-256 with the original. The copies appear in a new folder only after every file passes.

<img src="website/assets/ezntfs-en.webp" width="660" alt="ezNTFS window showing three external NTFS disks, individual mount states, and controls for auto mount, copying, and ejection">

## Install

Before installing or upgrading, close files on external drives, safely eject the drives, and quit ezNTFS if it is running.

[Intel Mac installation guide](docs/INSTALL-INTEL.md)

Unzip the download, open **Install ezNTFS**, and follow the setup prompts. **ezNTFS automatically checks for macFUSE 5.5.0.** If a compatible version is installed, setup skips this step. Otherwise it downloads, verifies, and opens the official macFUSE installer. Follow any macOS prompts for administrator approval, extension approval, or a restart.

If any components are missing, click **Install or Repair Dependencies** to start.

<img src="website/assets/guide/setup-en.webp" width="510" alt="ezNTFS setup shows the missing components and the Install or Repair Dependencies button">

If this is your first time using macFUSE on an Apple silicon Mac, follow the [official macFUSE instructions for enabling third-party kernel extensions](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs). Keep Gatekeeper enabled when installing ezNTFS. macOS may still request administrator authorization, extension approval, or Full Disk Access for the mount service.

For the standalone PKG:

1. If macFUSE 5.5.0 is missing, install it from the official release. You can reuse a compatible installation. [Get macFUSE 5.5.0](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)
2. Open the ezNTFS PKG and approve installation in macOS.

If the automatic download fails, use the official macFUSE link above and then reopen **Install ezNTFS**.

Open ezNTFS after installation and follow Environment Check if it reports any missing permissions or components. Connect the NTFS drive, choose **Mount Read-Write**, and open it in Finder when the drive shows **Read-Write**.

Upgrading from 0.5.x? Run the full 1.0.1 installer to update all components. The mount service has a new signing identity. macOS may ask you to grant Full Disk Access to Service.app again. Follow the [permission steps](docs/PRIVACY.md#add-the-mount-service-to-full-disk-access).

For repairs, use **Environment Check → Install or Repair Dependencies** from the installed app. If an external disk is busy, safely eject it and retry.

### Install with Homebrew

The ezNTFS repository provides a Homebrew tap for its official setup assistant. Run the following commands.

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

The cask selects the signed setup ZIP for your Mac and verifies its SHA-256. Complete installation in the setup assistant, including any macFUSE, administrator or macOS permission prompts. After `brew upgrade --cask ixiehao/ezntfs/ezntfs-setup`, reopen the assistant to upgrade the installed app and service. Homebrew manages only the setup assistant; uninstalling the cask removes that assistant.

## Use

- To copy or save files from Mac onto the drive, choose **Mount Read-Write**, then **Open in Finder**. Unmount it first if another NTFS driver is using it.
- If you plug in the same drive regularly, turn on **Mount on Connection** and **Auto Mount This Disk** in Settings. Drives without a stable identifier can still be mounted manually.

  <img src="website/assets/guide/auto-mount-en.webp" width="330" alt="ezNTFS Settings with Mount on Connection and Auto Mount This Disk enabled for a demo drive">

- **Copy & Verify** supports regular files and folders, including empty files and folders. Dates and extended attributes depend on driver support. Full macOS permissions, hard-link relationships and special files are outside its scope.

  <img src="website/assets/guide/copy-en.webp" width="550" alt="Read-Write status, Open in Finder and Copy &amp; Verify buttons, and a sample verification result">

- In Settings, choose a read/write block size of 1 MiB, 4 MiB (default), or 8 MiB. Close files, safely eject, and reconnect the drive to apply the change.
- Close open files before choosing **Safely Eject**. This ejects the whole drive, including all its volumes. If it’s busy, close the windows or apps using it and retry.

Closing the window leaves ezNTFS in the menu bar. Choose **Open ezNTFS** to bring it back.

<details>
<summary>Large-file write tests</summary>

In ezNTFS 0.5.6 Build 43 tests on an Apple silicon Mac, a 4 TB Seagate hard drive wrote at about 101 MB/s (median of three runs). An external SSD reached 320 MB/s in one run. Each run wrote a new 4 GiB file and included the final flush. Actual speeds vary by drive and workload.

[Validation summary](docs/QA.md#056-build-43-大文件写入)

</details>

## Languages

The v1.0.1 download includes English, Simplified Chinese, Traditional Chinese, French, Russian, Spanish, Japanese, and Korean on both Apple silicon and Intel. The app follows your system language by default. You can change it from the **Language** menu.

## Help

- If macOS blocks disk access, click **Open Full Disk Access** in ezNTFS. If Service.app is missing from the list, click **+**, press **Command + Shift + G** (⇧⌘G), and enter `/Library/Application Support/ezNTFS/Service.app`. Add and enable Service.app, return to Environment Check and click **Check Again**. If mounting previously failed, click **Retry Mount**. [Full permission steps](docs/PRIVACY.md#add-the-mount-service-to-full-disk-access)
- Use **Help → Copy Diagnostic Report** to copy an environment and disk-state summary suitable for sharing. The report omits disk names, serial numbers, file paths and raw errors. The installed CLI also supports `/Applications/ezNTFS.app/Contents/MacOS/ezntfs-tool diagnose`.
- Use **Help → Check for Updates** for the latest stable release. Choose your preferred language from the **Language** menu. [Report an issue](https://github.com/ixiehao/ezNTFS/issues)

## More apps from the same developer

[Support development on Afdian](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/"><img src="website/assets/apps/singyourwayup-card-en.webp" width="660" alt="Sing Your Way Up — Learn a song, one line at a time. Align your own lyrics, then loop, slow down and transpose any line."></a></p>

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/) — Learn a song line by line: loop, slow down and transpose your own audio and lyrics. Requires Apple silicon and macOS 14 or later.
- [ShotMap](https://ixiehao.github.io/ShotMap/) — See each video as a contact sheet and find footage faster.
- [LumaView](https://ixiehao.github.io/LumaView/) — Browse images and photos in a folder on your Mac.
- [MP4Flow](https://ixiehao.github.io/MP4Flow/) — Convert and edit videos. Requires FFmpeg and ffprobe.
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — Convert images and make GIFs. Requires Apple silicon and macOS 26 or later.
- [Video Locator](https://ixiehao.github.io/VideoLocator/) — Search your local videos and jump to the matching scene.
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/) — Read Japanese with furigana and audio on your Mac.

## Development

[Documentation](docs/README.md) · [Build](docs/DEVELOPMENT.md) · [Validation](docs/QA.md) · [Releasing](docs/RELEASING.md) · [Contributing](docs/CONTRIBUTING.md) · [Security](docs/SECURITY.md)

[MIT License](LICENSE) · [Third-party components](docs/THIRD_PARTY.md)
