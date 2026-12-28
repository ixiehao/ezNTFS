# 发布准备

## 首次公开源码

1. 预定仓库为 `ixiehao/ezNTFS`，与 App 的更新入口一致。正式公开前检查 Git 暂存清单，保留项目源码、多语言 README、构建脚本、测试、公开文档及许可证。构建缓存、安装包、临时镜像、原始日志、本机维护记录和签名凭据留在仓库之外。
2. 在 GitHub 默认分支确认 macOS CI 通过。按仓库安全策略启用 GitHub 私密漏洞报告，并验证 [SECURITY.md](../SECURITY.md) 中的入口。版本标签采用 `v<主版本>.<次版本>.<修订版本>`。
3. 在 Release 正文列明 macOS 版本、架构、macFUSE 版本、安装与磁盘权限步骤、已验证范围和签名状态。预览包标记为 Prerelease。应用「检查更新」只读取 GitHub 的公开稳定版，发布草稿和预览包不会成为更新候选。

## 正式安装包

1. 在干净目录用拟发布的 Git 提交构建，记录提交、标签、架构和 SHA-256。正式发行使用 `scripts/release-notarized-installer.sh`，从已校验的源码重新编译 NTFS-3G，并重新构建后台服务。两种 Developer ID 身份必须属于同一团队，公证凭据保存在本机钥匙串。分别运行 Apple 芯片和 Intel Monterey 构建，并为每个架构指定独立的本地公证记录目录。
   ```zsh
   export EZNTFS_APP_SIGN_IDENTITY="Developer ID Application: <Name> (<Team ID>)"
   export EZNTFS_INSTALLER_SIGN_IDENTITY="Developer ID Installer: <Name> (<Team ID>)"
   export NOTARYTOOL_PROFILE="<Keychain profile>"
   EZNTFS_ARCHITECTURE=arm64 scripts/release-notarized-installer.sh /path/to/ntfs-3g.tgz /path/to/arm64-record
   EZNTFS_ARCHITECTURE=x86_64 EZNTFS_MONTEREY=1 scripts/release-notarized-installer.sh /path/to/ntfs-3g.tgz /path/to/intel-record
   ```
   脚本逐层公证并附加驱动修复 PKG、缓存重装 PKG、最终主 PKG 的票据，再提交 Setup ZIP，为其中的 Setup App 附加票据后重新封装最终 ZIP。检查各项 `Accepted` 状态和公证日志、签名、票据、架构及最终包内部一致性。公证记录目录保留提交 ID 与暂存内容，便于检查正在处理的申请。开发测试仍可使用 `scripts/package-installer.sh` 的默认 ad-hoc 路径，未公证的包按实际状态标注。
2. 校验主应用、安装引导、辅助程序、后台服务和驱动的签名及架构。在默认安全设置的干净环境验证 `Setup.zip` 与 PKG 全新安装、从旧 ad-hoc 版本完整升级、仅驱动修复、后台服务恢复、挂载、安全弹出和移除。核对完全磁盘访问权限及 XPC 双向身份绑定。记录安全提示、离线票据验证和各架构的实际覆盖情况。
3. 核对两种 PKG 都包含对应的 NTFS-3G 完整源码归档、`ntfs-3g-status.patch`、构建脚本、`COPYING` 和 `COPYING.LIB`，并且不包含 macFUSE 动态库。正式附件使用 `ezNTFS-<版本>-Mac-AppleSilicon` 和 `ezNTFS-<版本>-Mac-Intel-Monterey`，分别附上 `.pkg` 和 `-Setup.zip`。在 `SHA256SUMS.txt` 中列出完整文件名，并附上对应源码归档。[第三方组件](THIRD_PARTY.md)
4. 从公开地址无认证下载每个附件，核对 SHA-256 和可执行文件签名。核对 GitHub 最新稳定版、官网和各语言 README 的下载链接。用较旧的 App 点「检查更新」，确认能发现稳定版并打开同一发布页。
