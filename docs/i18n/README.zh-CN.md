# ezNTFS

[English](../../README.md) · 简体中文 · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

**NTFS 移动硬盘接到 Mac，文件能打开，却拷不进去？** 在访达中选中硬盘，按 Command-I（⌘I）查看磁盘格式。[Apple 官方磁盘排查指南](https://support.apple.com/en-us/101830)

如果格式是 NTFS，ezNTFS 让你无需重新格式化，就能直接在访达里拷入、修改文件，继续用同一块硬盘在 Mac 和 Windows 之间传资料。ezNTFS 免费开源，底层读写由 NTFS-3G 和 macFUSE 提供。

## 下载 1.0.1 正式版

**使用 Developer ID 签名并通过 Apple 公证。安全弹出状态在应用和命令行之间同步。** 安装引导、应用本体、挂载服务和安装包均已签名。

在「苹果菜单 → 关于本机」确认 Mac 使用的芯片或处理器，再下载对应的 Setup ZIP 安装包。

| Mac | 最低系统 | 安装包 |
| --- | --- | --- |
| Apple 芯片 | macOS 14 及以上 | [下载 Apple 芯片版](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey 及以上 | [下载 Intel 正式版](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[发布说明与校验和](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [ezNTFS 中文官网](https://ixiehao.github.io/ezNTFS/zh/)

发布页同时提供独立 PKG 安装包及 [SHA-256 校验文件](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)。

<p align="center"><img src="../promotion/ezntfs-overview-zh-Hans.webp" width="790" alt="ezNTFS — Mac 上的 NTFS 轻松读写硬盘 挂载硬盘、复制并校验、安全弹出。"></p>

## 复制并校验

要交接一批照片、大视频或工作资料，想确认拷走的文件内容与原件一致？将 NTFS 硬盘挂载读写，使用 ezNTFS 的「复制并校验…」功能。它先将整批写入同步到磁盘，再逐个读回副本，与原文件核对 SHA-256。所有文件都通过校验后，副本才会出现在新文件夹。

<img src="../images/promo-cover-zh-Hans.webp" width="660" alt="ezNTFS：在 Mac 读写 NTFS 硬盘，免费开源，无需重新格式化。画面为外置硬盘示意图。">

## 安装

安装或升级前，请关闭外置硬盘上的文件，安全弹出硬盘，并退出正在运行的 ezNTFS。

[Intel Mac 图文安装教程](../INSTALL-INTEL.zh-CN.md)

解压安装包后打开「Install ezNTFS」，按引导继续。**ezNTFS 会自动检测 macFUSE 5.5.0。** 已有兼容版本就跳过，否则会自动下载、验证并打开官方 macFUSE 安装器。管理员授权、扩展许可和重启按 macOS 提示完成。

缺少组件时，点击 **安装或修复依赖**，按引导继续。

<img src="../../website/assets/guide/setup-zh-Hans.webp" width="510" alt="ezNTFS 安装引导列出缺少的组件，底部显示「安装或修复依赖」按钮">

Apple 芯片 Mac 首次使用 macFUSE 时，请按 [macFUSE 官方第三方内核扩展设置指南](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs) 完成设置。安装 ezNTFS 时保持 macOS 正常的 Gatekeeper 安全检查。管理员授权、扩展许可和挂载服务的完全磁盘访问权限仍需按系统提示处理。

如果使用独立 PKG：

1. 缺少 macFUSE 5.5.0 时，先安装官方版本。已有兼容版本可直接使用。[下载 macFUSE 5.5.0](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)
2. 打开 ezNTFS 的 PKG，按 macOS 提示授权安装。

自动下载失败时，可使用上面的官方链接手动安装 macFUSE，再回到「Install ezNTFS」继续。

安装完成后打开 ezNTFS。如果环境检查提示缺少权限或组件，请按引导处理。连接 NTFS 硬盘，点「挂载读写」，显示「可读写」后即可在访达中打开。

从 0.5.x 升级时，请运行完整的 1.0.1 安装包以更新所有组件。挂载服务的签名身份已变更，macOS 可能要求再次为 Service.app 授予完全磁盘访问权限。请按[权限步骤](../PRIVACY.md#将挂载服务加入完全磁盘访问权限)操作。

修复依赖时，可从「环境检查 → 安装或修复依赖」进入。硬盘正在使用时，先安全弹出再重试。

### 使用 Homebrew 安装

项目提供用于官方安装引导的 Homebrew Cask。运行以下命令即可获取安装引导。

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew 会选择该 Mac 对应的签名 Setup ZIP 并校验 SHA-256。在安装引导中完成 macFUSE、管理员授权和所需的 macOS 权限步骤。运行 `brew upgrade --cask ixiehao/ezntfs/ezntfs-setup` 后重新打开引导，即可升级应用和挂载服务。Homebrew 管理的是安装引导，卸载 Cask 只移除该引导。

## 使用

- 想从 Mac 往硬盘里存文件，先选择「挂载读写」，再点「在访达中打开」。如果硬盘由其他 NTFS 驱动接管，先正常卸载。
- 工作中经常插拔同一块盘，在设置里开启「插盘后自动挂载」和「自动挂载当前硬盘」。缺少稳定标识的硬盘可手动挂载。

  <img src="../../website/assets/guide/auto-mount-zh-Hans.webp" width="330" alt="ezNTFS 设置中，演示硬盘已开启「插盘后自动挂载」和「自动挂载当前硬盘」">

- **复制并校验**支持普通文件和目录，包括空文件和空目录。日期和扩展属性取决于驱动支持。完整的 macOS 权限、硬链接关系和特殊文件超出此功能的范围。

  <img src="../../website/assets/guide/copy-zh-Hans.webp" width="550" alt="硬盘显示「可读写」，可点击「在访达中打开」或「复制并校验」，下方是示例校验结果">

- 设置中可选择 1 MiB、4 MiB（默认）或 8 MiB 读写块。关闭盘上文件、安全弹出并重新连接后生效。
- 关闭盘上的文件，再点**安全弹出**。这会弹出整块硬盘及其所有卷。如果硬盘仍被占用，关掉相关窗口或应用后重试。

关闭窗口后，ezNTFS 仍在菜单栏运行。点「打开 ezNTFS」就能回到主窗口。

<details>
<summary>大文件写入实测</summary>

在 Apple 芯片 Mac 上测试 ezNTFS 0.5.6 Build 43 时，希捷 4 TB 机械硬盘写入约 101 MB/s（三轮中位数），外置 SSD 单轮达到 320 MB/s。每轮新建 4 GiB 文件，含末次刷盘。实际速度随硬盘和负载而变化。

[验证摘要](../QA.md#056-build-43-大文件写入)

</details>

## 应用语言

1.0.1 的 Apple 芯片版和 Intel 版均提供英语、简体中文、繁体中文、法语、俄语、西班牙语、日语和韩语。应用默认跟随系统语言，也可以在 **语言** 菜单手动切换。

## 帮助

- 如果 macOS 拒绝访问硬盘，在 ezNTFS 中点「打开完全磁盘访问权限」。列表里没有 Service.app 时，点击「＋」后按 **Command + Shift + G**（⇧⌘G），输入 `/Library/Application Support/ezNTFS/Service.app`，添加并开启 Service.app 的权限。返回环境检查，点「重新检查」。若此前挂载失败，再点「重试挂载」。[完整授权步骤](../PRIVACY.md#将挂载服务加入完全磁盘访问权限)
- 可通过「帮助 → 复制诊断报告」复制环境与磁盘状态摘要，报告不会包含磁盘名称、序列号、文件路径或原始错误。安装后的命令行工具也支持 `/Applications/ezNTFS.app/Contents/MacOS/ezntfs-tool diagnose`。
- 在「帮助 → 检查更新」查看最新正式版，在「语言」菜单切换界面语言。[反馈问题](https://github.com/ixiehao/ezNTFS/issues)

## 同一位开发者的其他应用

[在爱发电支持开发](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/zh/"><img src="../../website/assets/apps/singyourwayup-card-zh.webp" width="660" alt="歌王练成记 —— 一句一句，唱会喜欢的歌。导入自己的歌曲和歌词，在本机对齐，再逐句循环、放慢和换调。"></a></p>

- [歌王练成记](https://ixiehao.github.io/SingYourWayUp/zh/) — 导入自己的音频和歌词，逐句循环、放慢、换调，一句一句把歌学会。需要 Apple 芯片及 macOS 14 或更高版本。
- [ShotMap](https://ixiehao.github.io/ShotMap/zh/) — 把视频拼成一张截图，快速查找素材。
- [LumaView](https://ixiehao.github.io/LumaView/zh/) — 快速浏览文件夹里的图片和照片。
- [MP4Flow](https://ixiehao.github.io/MP4Flow/) — 转换和简单剪辑视频，需安装 FFmpeg 和 ffprobe。
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — 转换图片和制作 GIF，适用于 Apple 芯片及 macOS 26 或更高版本。
- [Video Locator](https://ixiehao.github.io/VideoLocator/zh/) — 在本地视频库中搜索画面，直接跳到对应时间点。
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/zh-hans/) — 用假名注音和朗读辅助练习日语阅读。

## 开发

[文档](../README.md) · [构建](../DEVELOPMENT.md) · [验证](../QA.md) · [发布](../RELEASING.md) · [参与开发](../CONTRIBUTING.md) · [安全](../SECURITY.md)

[MIT 许可证](../../LICENSE) · [第三方组件](../THIRD_PARTY.md)
