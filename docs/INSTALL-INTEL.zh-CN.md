# 在 Intel Mac 上安装 ezNTFS

[English](INSTALL-INTEL.md) · 简体中文 · [日本語](INSTALL-INTEL.ja.md)

Intel 正式版支持 macOS 12.7 Monterey 或更新版本。先在「 → 关于本机」确认这台 Mac 显示的是 Intel 处理器。[下载 Intel 正式版](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip)

## 1. 打开安装引导

如果正在使用移动硬盘，先关闭盘上的文件并安全弹出。解压下载的 ZIP，在访达中打开「Install ezNTFS」。1.0.0 使用 Developer ID 签名并通过 Apple 公证。若 macOS 提示签名无效或拒绝打开，请先核对官方发布来源和 SHA-256 校验值。

## 2. 按提示安装依赖

安装引导会检查 macFUSE、NTFS-3G 和挂载服务。缺少 macFUSE 时，会下载并验证 macFUSE 5.5.0，再打开官方图形安装器。官方来源连接不通时会自动尝试镜像；已经装好兼容版本时会跳过这一步。

<img src="../website/assets/guide/setup-zh-Hans.webp" width="510" alt="安装引导示意图，窗口下方有安装或修复依赖按钮">

macFUSE 安装成功后，关闭它的安装窗口。接着按提示安装 ezNTFS，输入管理员密码后等安装完成，最后在引导窗口点「打开 ezNTFS」。自动下载失败时，可手动安装官方 macFUSE，再重新打开 ezNTFS 安装引导。[macFUSE 5.5.0 官方下载](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

## 3. 首次挂载时允许 macFUSE 扩展

插入 NTFS 硬盘。如果出现「System Extension Blocked」，在 Monterey 打开「系统偏好设置 → 安全性与隐私 → 通用」，解锁左下角的锁，允许来自 **Benjamin Fleischer** 的系统软件。较新的 macOS 在「系统设置 → 隐私与安全性」中允许。遇到重启提示时，重启后再打开 ezNTFS。[macFUSE 官方安装说明](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

「允许」按钮只在 macOS 请求扩展授权时出现。如果环境检查显示 macFUSE 已安装但未加载，可先对测试 NTFS 硬盘点一次「挂载读写」。Monterey 中仍未出现按钮时，可按 macFUSE 官方排障说明运行 `sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext` 触发扩展加载，再按系统提示授权、重启并重新检查。 [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

如果 ezNTFS 提示需要「完全磁盘访问权限」，请在权限设置里开启挂载服务 **Service.app**。列表里没有时，点击「＋」，按 **Command + Shift + G**，进入 `/Library/Application Support/ezNTFS/`，选择 Service.app 并添加。授权后回到 ezNTFS 点「重试挂载」。[完整授权步骤](PRIVACY.md#将挂载服务加入完全磁盘访问权限)

## 4. 确认可读写，使用后安全弹出

插入硬盘后，等卡片显示「可读写」，再点「在访达中打开」。可以新建一个临时测试文件，打开确认后将它删除。如果硬盘仍显示「只读」，检查卡片上的「自动挂载」，或者点「挂载读写」。

<img src="../website/assets/guide/copy-zh-Hans.webp" width="600" alt="ezNTFS 界面示意图，示例硬盘显示可读写，有在访达中打开、复制并校验和安全弹出三个按钮">

关闭硬盘上的文件后点「安全弹出」，等 ezNTFS 确认，再拔下连接线。配图使用演示数据。
