# 第三方组件

- NTFS-3G 的顺序写入预留和分配统计按 GPL-2.0-or-later 提供，随驱动源代码归档分发。[顺序写入预留补丁](../scripts/ntfs-3g-sequential-reservation.patch)

- [Tabler Icons Outline 3.46.0](https://github.com/tabler/tabler-icons/tree/v3.46.0) 的 SVG 用于操作图标。完整 MIT 许可与版权声明见 [许可证](../Resources/Tabler/LICENSE)，构建时随 App 分发。
- NTFS-3G 2026.9.28 随 PKG 安装。ezNTFS 通过独立进程运行驱动。驱动改动遵循 GPL-2.0-or-later，提供外置卷扇区直写、写穿缓存、暂存文件批量分配及状态报告。驱动的 `source/` 目录包含上游源码归档、补丁、直写实现、构建脚本、`COPYING` 和 `COPYING.LIB`。构建脚本核对上游源码的 SHA-256 后应用补丁。各文件适用条款以上游源码声明为准。[NTFS-3G 2026.9.28](https://github.com/tuxera/ntfs-3g/releases/tag/2026.9.28) · [驱动状态补丁](../scripts/ntfs-3g-status.patch) · [批量分配补丁](../scripts/ntfs-3g-batch-allocation.patch) · [直写补丁](../scripts/ntfs-3g-direct-io.patch)
- [macFUSE](https://macfuse.github.io/) 由官方安装器独立安装。ezNTFS 安装时从本机已安装的 macFUSE 复制经校验的 FUSE 动态库；ezNTFS 的 PKG 不含 macFUSE 二进制。
- DMG 构建工具及锁定版本见 [dmg-requirements.txt](../scripts/dmg-requirements.txt)，仅用于构建。
