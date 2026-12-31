# 在 Intel Mac 上安装 ezNTFS

[English](INSTALL-INTEL.md) · 简体中文 · [日本語](INSTALL-INTEL.ja.md)

本指南适用于 ezNTFS 1.0.1（Build 53）。Intel 版支持 macOS 12.7 Monterey 或更新版本。先在「 → 关于本机」确认这台 Mac 显示的是 Intel 处理器。1.0.0 已在 Intel Mac 的 macOS 12.7.6 Monterey 实机验证自动挂载、安全弹出和复制并校验。

[下载 Intel Setup ZIP（推荐）](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) · [版本说明](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [SHA-256 校验值](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)

## 1. 打开安装引导

关闭移动硬盘上的文件，安全弹出所有移动硬盘，再退出旧版 ezNTFS。解压下载的 ZIP，在访达中打开「Install ezNTFS」。1.0.1 使用 Developer ID 签名并通过 Apple 公证，保持 macOS 正常的应用安全设置即可。安装仍可能需要管理员授权、macFUSE 扩展许可和完全磁盘访问权限。

若 macOS 提示签名无效或拒绝打开，请先核对官方发布来源和 SHA-256 校验值，使用校验通过的官方安装包。

## 2. 按提示安装依赖

安装引导会检查 macFUSE、NTFS-3G 和挂载服务。缺少 macFUSE 时，会下载并验证 macFUSE 5.5.0，再打开官方图形安装器。官方来源连接不通时会自动尝试镜像；已经装好兼容版本时会跳过这一步。

<img src="../website/assets/guide/setup-zh-Hans.webp" width="510" alt="安装引导示意图，窗口下方有安装或修复依赖按钮">

macFUSE 安装成功后，关闭它的安装窗口。若 macOS 提示重启，请先重启并重新打开「Install ezNTFS」。接着按提示安装 ezNTFS，输入管理员密码后等安装完成，最后在引导窗口点「打开 ezNTFS」。自动下载失败时，可手动安装官方 macFUSE，再重新打开 ezNTFS 安装引导。[macFUSE 5.5.0 官方下载](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

已安装兼容 macFUSE 的用户也可以使用[独立 Intel PKG](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey.pkg)。从旧版升级时，先安全弹出所有移动硬盘、退出旧版 App，再使用完整的新安装包（Setup ZIP 或独立 PKG）。挂载服务的签名身份变更，可能需要重新授予完全磁盘访问权限。

## 3. 首次挂载时允许 macFUSE 扩展

插入 NTFS 硬盘。如果出现「System Extension Blocked」，在 Monterey 打开「系统偏好设置 → 安全性与隐私 → 通用」，解锁左下角的锁，允许来自 **Benjamin Fleischer** 的系统软件。较新的 macOS 在「系统设置 → 隐私与安全性」中允许。遇到重启提示时，重启后再打开 ezNTFS。[macFUSE 官方安装说明](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

「允许」按钮只在 macOS 请求扩展授权时出现。如果环境检查显示 macFUSE 已安装但未加载，可先对测试 NTFS 硬盘点一次「挂载读写」。Monterey 中仍未出现按钮时，可按 macFUSE 官方排障说明运行 `sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext` 触发扩展加载，再按系统提示授权、重启并重新检查。 [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

## 4. 按提示授予完全磁盘访问权限

挂载服务 **Service.app** 实际负责写入 NTFS 硬盘。若 ezNTFS 提示需要权限，点击「打开完全磁盘访问权限」。Monterey 的入口为「系统偏好设置 → 安全性与隐私 → 隐私 → 完全磁盘访问权限」，较新的 macOS 在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」。按系统提示解锁或认证。

如果列表中没有 Service.app，点击「＋」，按 **Command + Shift + G**，输入完整路径 `/Library/Application Support/ezNTFS/Service.app` 并选中服务，将其添加并开启。回到 ezNTFS，在环境检查中点击「重新检查」，若此前挂载失败则点「重试挂载」。[完整授权步骤](PRIVACY.md#将挂载服务加入完全磁盘访问权限)

## 5. 确认可读写，使用后安全弹出

如果硬盘显示「只读」，点击「挂载读写」。等卡片显示「可读写」，再点「在访达中打开」。可以在测试盘中新建一个临时文件，打开确认后将它删除。常用硬盘可在设置中开启自动挂载。

<img src="../website/assets/guide/copy-zh-Hans.webp" width="600" alt="ezNTFS 界面示意图，示例硬盘显示可读写，有在访达中打开、复制并校验和安全弹出三个按钮">

关闭硬盘上的文件后点「安全弹出」，等 ezNTFS 确认，再拔下连接线。配图使用演示数据。

日后若需修复已安装的组件，可打开「环境检查」，选择「安装或修复依赖」。安装或挂载仍失败时，可在 [GitHub Issues](https://github.com/ixiehao/ezNTFS/issues) 报告 macOS 和 ezNTFS 版本以及对应的报错信息。
