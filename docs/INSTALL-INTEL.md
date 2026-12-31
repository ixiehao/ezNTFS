# Install ezNTFS on an Intel Mac

English · [简体中文](INSTALL-INTEL.zh-CN.md) · [日本語](INSTALL-INTEL.ja.md)

This guide covers ezNTFS 1.0.1 (Build 53). The Intel edition requires macOS 12.7 Monterey or later. In **Apple menu → About This Mac**, check that the processor is Intel. In 1.0.0, automatic mounting, safe eject and Copy & Verify were tested on an Intel Mac running macOS 12.7.6 Monterey.

[Download the Intel Setup ZIP (recommended)](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) · [Release notes](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [SHA-256 checksums](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)

## 1. Open the setup app

Close any files on external drives, safely eject the drives and quit any previous version of ezNTFS. Unzip the download and open **Install ezNTFS** in Finder. Version 1.0.1 is signed with Developer ID and notarized by Apple. Keep your normal macOS app security settings. Administrator approval, macFUSE extension approval and Full Disk Access may still be required.

If macOS reports an invalid signature or refuses to open the installer, check the release link and compare the download's SHA-256 with the published checksums. Use the verified official installer.

## 2. Install dependencies

Follow the setup prompts. ezNTFS checks for macFUSE, NTFS-3G, and the mount service. If a compatible macFUSE installation is present, setup skips it. Otherwise ezNTFS downloads, verifies, and opens the official macFUSE 5.5.0 installer. It tries a mirror automatically if the official source is unavailable.

Complete the macFUSE installation and close its installer. If macOS asks you to restart, do so and reopen **Install ezNTFS**. Follow the remaining prompts to install ezNTFS, authenticate as an administrator and choose **Open ezNTFS**. If the macFUSE download fails, you can install it from the official release and reopen **Install ezNTFS**. [Official macFUSE 5.5.0 download](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

<img src="../website/assets/guide/setup-en.webp" width="510" alt="Example setup window with the Install or Repair Dependencies button">

If you already have a compatible macFUSE installation, you can also use the [standalone Intel PKG](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey.pkg). To upgrade from an older release, install the complete new setup (ZIP or standalone PKG) after safely ejecting your drives and quitting the old app. The mount service's new signing identity may require granting Full Disk Access again.

## 3. Approve the macFUSE extension if prompted

Connect the NTFS drive. If macOS shows **System Extension Blocked**, unlock **System Preferences → Security & Privacy → General** on Monterey and allow the system software from **Benjamin Fleischer**. On newer systems, look in **System Settings → Privacy & Security**. If macOS asks for a restart, restart and open ezNTFS again. [macFUSE kernel extension instructions](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

The Allow button appears only when macOS requests extension approval. If the environment check shows macFUSE as installed but not loaded, first try **Mount Read-Write** on a test NTFS drive. On Monterey, if no Allow button appears, you can follow the official macFUSE troubleshooting guide to trigger the load with `sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext`. Follow the system prompts, restart if requested, and check the environment again. [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

## 4. Grant Full Disk Access if requested

The mount service, **Service.app**, performs the actual writes to NTFS drives. If ezNTFS asks for access, choose **Open Full Disk Access**. On Monterey, the panel is in **System Preferences → Security & Privacy → Privacy → Full Disk Access**. On newer systems, it is in **System Settings → Privacy & Security → Full Disk Access**. Unlock or authenticate if prompted.

If Service.app is missing, click **+**, press **Command + Shift + G**, enter `/Library/Application Support/ezNTFS/Service.app` and select the service. Turn it on. Return to ezNTFS and click **Check Again** in Environment Check, then **Retry Mount** if mounting previously failed. [Full permission steps](PRIVACY.md#add-the-mount-service-to-full-disk-access)

## 5. Confirm read-write access and eject safely

If the drive is **Read-Only**, click **Mount Read-Write**. Wait for **Read-Write** to appear on the drive card, then click **Open in Finder**. To check write access, create a temporary file on a test drive, reopen it and delete it when done. Enable automatic mounting in Settings for drives you use regularly.

<img src="../website/assets/guide/copy-en.webp" width="600" alt="Demo NTFS drive in ezNTFS showing Read-Write, Open in Finder, and Safely Eject">

Close the files on the drive, click **Safely Eject**, and wait for confirmation before disconnecting the cable. The image shows a demo drive.

If an installed component needs repair later, open **Environment Check** and choose **Install or Repair Dependencies**. If installation or mounting still fails, use [GitHub Issues](https://github.com/ixiehao/ezNTFS/issues) to report your macOS version, ezNTFS version and the relevant error message.
