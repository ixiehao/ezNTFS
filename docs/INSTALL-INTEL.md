# Install ezNTFS on an Intel Mac

English · [简体中文](INSTALL-INTEL.zh-CN.md) · [日本語](INSTALL-INTEL.ja.md)

The Intel edition requires macOS 12.7 Monterey or later. In **Apple menu → About This Mac**, check that the processor is Intel. [Download the Intel Setup ZIP](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip)

## 1. Open the setup app

Close any files on external drives and safely eject the drives. Unzip the download and open **Install ezNTFS** in Finder. Version 1.0.0 is signed with Developer ID and notarized by Apple. If macOS reports an invalid signature or refuses to open the installer, verify that it came from the official release and matches the published SHA-256 before continuing.

## 2. Install dependencies

Follow the setup prompts. ezNTFS checks for macFUSE, NTFS-3G, and the mount service. If a compatible macFUSE installation is present, setup skips it. Otherwise ezNTFS downloads, verifies, and opens the official macFUSE 5.5.0 installer. It tries a mirror automatically if the official source is unavailable.

Complete the macFUSE installation and close its installer. Follow the remaining prompts to install ezNTFS and choose **Open ezNTFS**. If the macFUSE download fails, you can install it from the official release and reopen **Install ezNTFS**. [Official macFUSE 5.5.0 download](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

## 3. Approve the macFUSE extension if prompted

Connect the NTFS drive. If macOS shows **System Extension Blocked**, unlock **System Preferences → Security & Privacy → General** on Monterey and allow the system software from **Benjamin Fleischer**. On newer systems, look in **System Settings → Privacy & Security**. If macOS asks for a restart, restart and open ezNTFS again. [macFUSE kernel extension instructions](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

The Allow button appears only when macOS requests extension approval. If the environment check shows macFUSE as installed but not loaded, first try **Mount Read-Write** on a test NTFS drive. On Monterey, if no Allow button appears, you can follow the official macFUSE troubleshooting guide to trigger the load with `sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext`. Follow the system prompts, restart if requested, and check the environment again. [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

If ezNTFS asks for **Full Disk Access**, enable the mount service, **Service.app**, in that settings panel. If it is missing, click **+**, press **Command + Shift + G**, go to `/Library/Application Support/ezNTFS/`, and add Service.app. Once it is enabled, return to ezNTFS and click **Retry Mount**. [Full permission steps](PRIVACY.md#add-the-mount-service-to-full-disk-access)

## 4. Confirm read-write access and eject safely

Wait for **Read-Write** to appear on the drive card, then click **Open in Finder**. To check write access, create a temporary file, reopen it, and delete it when done. If the drive stays **Read-Only**, check its **Auto Mount** setting or click **Mount Read-Write**.

<img src="../website/assets/guide/copy-en.webp" width="600" alt="Demo NTFS drive in ezNTFS showing Read-Write, Open in Finder, and Safely Eject">

Close the files on the drive, click **Safely Eject**, and wait for confirmation before disconnecting the cable. The image shows a demo drive.
