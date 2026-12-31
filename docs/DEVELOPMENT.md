# 开发与构建

## 环境

CI 使用 Xcode 26.3 的 Swift 工具链。默认打包目标为 macOS 14，Intel Monterey 包的目标为 macOS 12.7。本次安装包基于 NTFS-3G 2026.9.28 和 macFUSE 5.5.0。构建需预装官方 macFUSE，并确保 `pkg-config` 在 PATH 中。安装时会校验本机 macFUSE 签名、版本和动态库摘要。

## 维护检查工具

`scripts/check-maintenance.py` 提供与 CI 共用的检查入口（Python 3.9+）。

```zsh
python3 scripts/check-maintenance.py app
python3 scripts/check-maintenance.py docs
python3 scripts/check-maintenance.py website
python3 scripts/check-maintenance.py all
```

`app` 运行本地化、安装器、C 扇区回归、Swift 测试及 Release 构建；Intel 默认采用 Monterey 配置，可用 `--target standard` 检查标准构建。`docs` 检查八语 README 与三个 Intel 安装指南的当前稳定版下载、macFUSE 链接及本地引用。`website` 还会在临时目录生成并检查网页，使用 `website` 下已安装的 Playwright 及 Chromium、WebKit 测试；如需留存静态产物，可传入 `--website-output dist/website`。`all` 依次执行全部检查。详细参数见 `--help`。

`python3 scripts/check-public-docs.py --sync-release-links` 可从 `website/content.json` 中的已发布稳定版版本和附件名更新上述十一份文档的已识别 Release 链接。操作只修改链接目标，各语言的版本说明、签名文案、依赖说明与真实发布附件仍需核对。默认调用不修改文件。

## 构建

从 [NTFS-3G 发行页](https://github.com/tuxera/ntfs-3g/releases/tag/2026.9.28) 获取源码归档。从项目根目录运行以下命令，构建脚本会按上游公布的 SHA-256 校验归档。

```zsh
swift test
python3 scripts/check-localizations.py
scripts/package-installer.sh /path/to/ntfs-3g_ntfsprogs-2026.9.28.tgz
```

PKG 安装主 App、按需启动的系统服务和版本化驱动。安装器会从本机官方 macFUSE 安装中校验并复制必要的动态库到系统目录。输出目录按构建架构分开，成品使用 `ezNTFS-<版本>-Mac-AppleSilicon.pkg` 或 `ezNTFS-<版本>-Mac-Intel.pkg`，配套 ZIP 在同一包名后加 `-Setup.zip`。脚本拒绝覆盖已存在的正式产物。仅构建应用用于调试时可用 `scripts/build-app.sh`。拖放式 DMG 用于界面预览，完整部署从 PKG 入口安装。

以上为开发构建入口。正式分发使用 [Developer ID 签名与公证流程](RELEASING.md#正式安装包) 并完成对应架构的真实安装验证。

PKG 默认按当前架构构建。可以为 App、系统服务、安装辅助程序和 NTFS-3G 指定同一个目标架构。下例构建 Intel 原生包，要求构建机已安装官方 macFUSE 5.5.0，并能运行 Intel 命令行程序。在 Apple 芯片 Mac 上，这项构建验证使用 Rosetta。Intel Mac 使用 Xcode 26.3 等同时支持 Swift 6 和 Intel 的工具链。

```zsh
EZNTFS_ARCHITECTURE=x86_64 scripts/package-installer.sh /path/to/ntfs-3g_ntfsprogs-2026.9.28.tgz
```

两个架构和不同的最低系统目标使用独立的构建缓存。安装器在写入系统目录前检查架构。Intel Monterey 实盘包使用以下命令构建，生成带 `Monterey` 后缀的 Intel 安装包。

```zsh
EZNTFS_ARCHITECTURE=x86_64 EZNTFS_MONTEREY=1 scripts/package-installer.sh /path/to/ntfs-3g_ntfsprogs-2026.9.28.tgz
```

Monterey 包使用 AppKit 窗口和菜单栏，以及 macOS 12 提供的 XPC C API。应用和挂载服务双向校验签名。首次连接已确认的外置 NTFS 卷时默认尝试读写挂载，各盘可单独关闭自动挂载。服务仍会核对设备与分区身份，拒绝抢占由其他驱动管理的卷，并正常弹出占用解除后的磁盘。Intel 正式版从 macOS 12.7 Monterey 起支持。

实机安装时解压 `Setup.zip` 并打开 `Install ezNTFS.app`。跟随安装器完成管理员授权、macFUSE 扩展许可及必要的重启，再打开 ezNTFS。若系统拒绝挂载服务访问外置磁盘，可从应用打开「完全磁盘访问权限」并在访达显示挂载服务，授权后点「重试挂载」。验证请使用可写入测试文件的实体 NTFS 外接盘。

macOS 27.3 及以上在授予完全磁盘访问权限时，可能先提示选择特定文件夹，并显示逐项权限说明。如果从应用跳转后仅打开「隐私与安全」，请手动进入「完全磁盘访问权限」。若确认从可信来源安装的 `Service.app` 需要此权限并同意授予，请在出现文件夹选择提示时选择绕过系统保护，阅读并逐项确认权限说明，再打开完全磁盘访问并完成系统要求的认证。升级替换服务后，若系统再次提示权限不足，请核对新服务的授权。取消授权时，已由 macOS 原生只读挂载的卷仍可继续访问。[Apple 完全磁盘访问说明（英文）](https://support.apple.com/en-us/149699)

## 本地化

0.5.1 起，安装与驱动修复包在打开时检查 macFUSE。需要的版本来自随包驱动清单。已有兼容版本时可以继续。缺装时显示对应的官方发布地址，版本不符和安装不完整各有提示。真正写入系统目录前，安装器还会复核签名和动态库摘要。运行 `node --test scripts/check-installer.mjs` 检查全部安装器语种和各分支。

应用与安装器使用八种本地化资源。语言菜单由 `AppLanguage` 定义，默认跟随 macOS 的语言偏好。新增语种时同时更新 App 的 `Localizable.strings`、`InfoPlist.strings`、安装器的文案与欢迎页，以及 README 和官网的语言说明。运行 `python3 scripts/check-localizations.py` 核对键、占位符和资源目录。繁體中文的 App 标识为 `zh-Hant`，README 路径为 `README.zh-TW.md`。

完整打包同时生成 `*-Setup.zip` 和独立 PKG。首次安装时，从 ZIP 中打开 `Install ezNTFS.app`。已有版本从「环境检查」启动同一流程。引导会校验官方 macFUSE 镜像的 SHA-256 和内含 PKG 的 Developer ID Installer 签名。修改 macFUSE 版本时要同步复核官方镜像及动态库摘要，再构建两种架构。可设置 `EZNTFS_TEST_MACFUSE_DMG` 指向官方镜像并运行 `swift test`，实测只读解包和签名验证。

下载依次尝试 GitHub 官方发布、清华大学 TUNA 和南京大学的 MacPorts 文件镜像。每个来源使用相同的文件大小和 SHA-256 校验，通过后再验证内含安装包的签名。设置 `EZNTFS_TEST_MACFUSE_MIRRORS=1` 可模拟前序来源不可用并实际验证两个备用镜像。

主 PKG 在受保护的系统目录保留本版主安装器，用于修复挂载服务。单独的驱动修复 PKG 随主应用分发。安装器再次检查磁盘占用，挂载服务的 XPC 客户端签名要求也继续生效。

App 文案位于 `Sources/EzNTFSApp/Resources/*.lproj`，安装器文案位于 `scripts/installer/Resources/*.lproj`。语言使用稳定键，运行状态在显示时根据当前 App 语言渲染。macOS 安装器按自己的系统语言选择资源。驱动和系统返回的原始信息留在「技术详情」。提交文案改动前运行本地化检查，并在最窄窗口核对各语言的按钮、标题和错误提示。

## 界面预览与离屏渲染

`ezNTFS` 可执行文件支持以下调试参数。预览只注入合成状态，不改动系统设置、磁盘或权限。

- `--preview-window <ready|readOnly|multiple|ejected>`：打开主界面的演示状态。
- `--preview-health <scenario>`：打开「环境检查」或安装引导窗口。`HealthScenario` 定义在 `Sources/EzNTFSApp/HealthPreview.swift`，覆盖 `ready`、`firstInstall`、`upgrade`、`extensionApproval`、`fullDiskAccess`、`driverRepair`、`awaitingInstaller`、`diskBusy`、`downloadError` 等 24 种状态；首次安装类状态使用安装引导窗口。
- `--render-health <path> [scenario] [dark] [lang]`、`--render-settings <path> [scenario] [dark] [lang]`、`--render-guide <path> [dark] [lang]`：导出 PNG 到指定路径。`--render-health` 与 `--render-guide` 使用 `ImageRenderer`，行内链接和检查指示器改用可在快照中绘制的 `ConsoleLinkButtonStyle` 与 `HealthSpinner`；`--render-settings` 使用 `NSHostingView`，以保留原生开关和下拉框。离屏图适合核对排版、换行与浅深色，真实窗口和控件外观仍用 `--preview-health` 检查。

环境检查的文案与状态推导集中在 `HealthPresentation.swift`，样式在 `HealthStyle.swift`。同一状态只由一个摘要卡、至多一个过程提示条、清单行与唯一主操作表达，修改状态或文案后应渲染 `ready`、`firstInstall`、`extensionApproval`、`fullDiskAccess`、`awaitingInstaller`、`installIncomplete`、`downloadError` 等代表状态核对布局。

## 实现

- 磁盘状态使用 Disk Arbitration、IOKit 和系统挂载事件驱动。状态读取来自 I/O Registry、Disk Arbitration 缓存描述和内核缓存挂载表。刷新与身份检查均不调用 `diskutil list` 或 `diskutil info`。每次读写挂载、复制或弹出前以当前设备身份复核。
- 安全弹出成功后保存本次开机的 USB 设备标识。驱动卷节点在同一连接下重新出现时继续保留弹出状态。按物理设备保存多条弹出记录。拔下时解除对应设备的暂停，其他外置卷继续接收磁盘事件。
- 识别依据 macOS 缓存确认的 NTFS 格式及外置物理设备属性，覆盖 MBR、GPT 和系统可识别的整盘 NTFS。GPT 类型标识本身不足以确认文件系统。保存的指纹命中多个卷时暂停该指纹的自动挂载。缺少稳定标识的硬盘只支持手动操作。Nigate 正在运行时先提示用户；授权失败可手动重试。正常卸载失败、硬盘重连、驱动拒绝读写或设备身份不符会终止本次操作。
- 管理员通过系统安装器安装按需启动的 launchd 服务。XPC 核对 App 和服务的代码签名身份，服务重新确认外置 NTFS 分区及当前登录用户，从受保护的绝对路径运行已校验的驱动。挂载使用 `norecover` 并保留 Windows 兼容文件名约束。macFUSE 的 `iosize=4194304` 与复制块大小一致，最终交付仍经过逐文件同步和整批 SHA‑256 回读。
- 读写切换沿用系统挂载表中原有的 `/Volumes` 一级路径。卸载前，服务尝试以只读方式打开已核对的设备节点。权限被拒时保留原只读挂载。初次原生挂载准备期间和卸载清理期间，出现同名目录时累计等待最多 2.5 秒，每次重试前重新核对设备身份。若系统已经发布当前卷的只读挂载，回到正常的读写切换流程。其他卷、同名文件和符号链接会直接报告冲突。若读写切换失败且服务已卸载原只读卷，服务会尝试恢复原生只读挂载。
- 带 `directIOProtocol=1` 的驱动可对已确认的外置物理 NTFS 卷使用扇区直写和每卷 2 MiB 小块写穿缓存。目录和属性查询可复用已读取的扇区，大块顺序读取绕过缓存。写入仍直接提交设备并更新或失效相应缓存。挂载服务在释放原挂载后读取逻辑扇区大小和 NTFS 卷序列号。驱动复核外置存储属性、IOMedia 实例、设备节点、容量与引导扇区，并独占打开对应原始设备。512 B 和 4096 B 逻辑扇区可进入此路径。普通镜像和其他逻辑扇区使用缓冲路径。
- 裸设备路径读取 `$MFT` 时，可在同一已初始化的连续区段内预读最多 8 KiB，并将原始扇区存入现有写穿缓存。NTFS-3G 仍逐条校验所请求的记录，写入失效与设备错误沿用扇区缓存的现有处理。
- 复制在待交付位置独占创建批次暂存目录。所有写入和元数据操作结束后再逐个读回校验，只有整批通过才交付。遇到存在同名冲突的独立 AppleDouble 伴随文件时会拒绝该批，避免无声丢失。普通失败会尝试清理本次暂存。意外拔盘后如留下 `.ezntfs-….partial`，可在重新连接并确认无复制任务时处理该批次。
- 支持批量分配的驱动在安装清单中声明 `batchAllocationProtocol`，新版驱动还在私有状态通道报告每批上限。服务只对对应的活动驱动和挂载文件系统 ID 返回该值。旧版批量驱动的上限为 64 MiB。「复制并校验」对已知长度且至少 64 MiB 的普通文件，按驱动限额和应用的 512 MiB 上限取较小值，末批以实际文件长度为止。驱动只在私有暂存目录中对顺序增长的普通无名数据流做实分配。暂存 EOF 可先于写入进度，内容仍须刷盘并完成 SHA-256 回读才能交付。
- 「环境检查」同时核对 macOS 版本、macFUSE 5.5.0 的安装状态、扩展加载状态和挂载服务的完全磁盘访问权限。安装状态检查 macFUSE 组件的版本、签名和动态库摘要，扩展加载状态检查系统是否已加载扩展。系统版本对照本构建的最低系统（Apple 芯片 macOS 14、Intel macOS 12.7）。扩展状态通过 `/usr/bin/systemextensionsctl list` 和 `/usr/bin/kmutil showloaded` 只读查询，区分已加载、等待用户批准、未加载和查询失败。完全磁盘访问由挂载服务的 `access` XPC 操作尝试只读打开系统 TCC 数据库后回报已授权、被拒绝或不可用；旧版服务不支持该操作时显示「检查未完成」和重试指引，不影响其余检查。检测在打开窗口、点「重新检查」或从系统设置返回时重新执行。安装引导完成组件安装后打开已安装的主程序，由主程序使用其签名身份向服务查询授权。首次检测到权限缺失时自动展示授权指南（其他依赖未就绪时打开环境检查）。点击「打开完全磁盘访问权限」会自动复制 Service.app 路径并开始最多五分钟的轮询，确认授权后恢复此前等待权限的挂载请求。服务的 refreshAccess XPC 操作在权限仍被拒绝、持有安装锁、没有活动驱动及未结清的挂载会话时允许进程退出，下次 XPC 请求由 launchd 自动启动服务。未加载的扩展提供「安全性与隐私」和 macFUSE 官方发布页入口；权限指南提供拖放 Service.app、复制路径和在访达中显示的操作，并在 macOS 27.3 及以上显示新的确认流程。运行 `EZNTFS_TEST_LIVE_ENVIRONMENT=1 swift test --filter liveEnvironmentProbeReportsLocalState` 可在本机核对扩展和 TCC 探测输出。界面用摘要卡给出总体结论和下一步，清单按「系统与驱动」「服务与权限」两组列出每项的用途、状态、下一步和可折叠的技术详情，检查中显示骨架屏；失败或等待状态在摘要下方用单一提示条说明且不重复主操作。设置弹窗显示环境状态入口，主界面的权限错误、磁盘卡片和环境检查共用同一份「完全磁盘访问权限」说明。

设置可选择 1 MiB、4 MiB（默认）或 8 MiB 传输块。选择会跨启动保存，通过受限枚举传给挂载服务，其他大小的请求会被拒绝。选项在卷重新挂载后生效。成功挂载后按启动会话、文件系统 ID、设备与路径记录该卷的传输块配置。切换偏好不改动这些记录，重挂会获得新的文件系统身份。内置复制使用本次挂载的已确认配置，未记录的挂载回退到 1 MiB，复制与校验在整个任务中固定使用对应块大小。

默认挂载和内置串行复制共用 4 MiB I/O 大小。每个复制任务复用一个与挂载设置相同大小的缓冲，小文件和文件尾部按实际剩余长度处理。8 MiB 可以减少大文件写入的块边界，每个复制任务的应用缓冲比默认设置多 4 MiB，单次 I/O 的等待也可能增加。

取消检查位于每次读取与补写之前，已开始的系统调用需要等待返回。低速设备上的取消和进度反馈间隔可能增加。性能验证应同时覆盖大文件、小文件、随机访问和并发播放；测试记录注明设备、缓存与同步条件。边界回归包括 4 MiB 前后长度、处理中取消、满盘清理与重试，以及正常卸载重挂后的内容核对。

## 安全弹出

系统服务启动前台 NTFS-3G 进程，通过独立管道接收状态。驱动保留本次挂载的写入、同步与关闭错误。服务在启动驱动前为这次设备连接建立记录。服务重启后若失去进程状态，仍不能确认安全弹出。旧驱动没有状态协议，升级时应同时更新主程序、服务和驱动。

新建保护记录必须包含卷 UUID 或非零 NTFS 卷序列号，否则停止读写挂载。升级前遗留的记录若缺少可比较的卷标识，用户可通过「核验并恢复读写」发起迁移。服务必须确认稳定硬件指纹与分区几何完全一致、原生只读挂载、原连接已结束、无活动写入驱动，并读取当前非零 NTFS 卷序列号。当前序列号贯穿只读完整性核验、归档前复核及恢复读写。历史 UUID 或序列号仍可比较时，必须匹配。缺少历史卷标识时无法证明卷从未重新格式化，因此仍应保留源文件并核对受影响的副本。任何身份不符、校验失败或归档前取消均保留保护记录，不启动写入驱动。

挂载会话以块存储设备对象为准。同一个 USB 设备重新枚举时，只有块存储设备、分区介质、挂载文件系统身份和已确认就绪的驱动都连续，原会话才继续有效。真实拔插、挂载更换或驱动报错仍由恢复门槛处理。

弹出前，服务核对设备身份、同盘各个 macFUSE 卷的挂载点和文件系统 ID。正常卸载后，只有每个受管驱动都确认完成、状态管道关闭、进程正常退出且没有报告错误，才请求系统弹出整盘。应用收到服务成功回执后才显示可以拔线。设备忙、驱动状态不明、请求超时、写入失败或同期另一个分区出错，都不能当作成功。没有强制卸载。该检查不能保证 USB 桥或设备已将缓存持久保存。

1.0.1 起，CLI 与 GUI 共用服务端的安全弹出状态。[`SafeEjection.swift`](../Sources/EzNTFSCore/SafeEjection.swift) 在持有挂载锁且整盘弹出完成后，把当前启动会话的设备和块存储连接 ID 写入受保护的 `ejected-devices-v1.json`。服务在挂载和恢复读写前检查此状态，GUI 由系统通知同步读取并排除已弹出连接；退出应用后状态仍有效，真实拔插产生的新连接可以重新挂载。这次修复的实盘复现、重新插入回读、发布 CI 和 Homebrew 升级结果集中记录于 [1.0.1 发布与实盘验收](QA.md#101-build-53-安全弹出修复正式发布)。

扇区直写驱动监听本次 IOMedia 的移除事件。断线或终止 I/O 错误会失效写穿缓存，并沿同一挂载状态协议拒绝确认成功。正常卸载和安全弹出仍核对驱动状态与退出结果。实盘验收可在系统日志中按 `ezNTFS direct I/O active` 核对驱动进程和对应设备。

## 临时镜像回归

常规顺序写入默认启用预留，各挂载独立追踪一个新建普通文件。文件从头连续写满 8 MiB 后，按 512 MiB 档在写入前沿预留下一段簇。预留只更新物理分配和映射，EOF 与有效数据长度由实际写入推进。只有空闲空间至少容纳两档时才发起预留。空间不足或预留返回 ENOSPC 时回退按需分配，其他错误沿现有驱动错误路径上报。正常关闭时回收未用尾部。重开已有文件、随机写入和「复制并校验」的暂存文件仍走各自的分配路径。

开启 `EZNTFS_TRACE_ALLOC=1` 后，驱动结束时在 stderr 输出 `EZTRACE A <数据区分配调用数> <失败次数> <请求簇数> <分配耗时纳秒>`。手动启动隔离驱动时可用 `EZNTFS_SEQUENTIAL_RESERVE=0` 获取对照数据，正常挂载服务不设置该变量。

```zsh
python3 scripts/check-sequential-reservation.py /path/to/ntfs-3g /path/to/mkntfs /path/to/ntfsinfo
```

脚本只格式化和挂载自己创建的普通镜像，核对默认开启时的 EOF、有效数据长度及物理分配，关闭和提前取消后的回收，低空间回退、已有文件追加、非连续写入与 SHA-256。

设置 `EZNTFS_TEST_IMAGE` 为本机合成 NTFS 镜像的绝对路径再运行 `swift test`，可执行真实 macFUSE 回归。测试写入私有克隆。App 包内的 `ezntfs-tool verify-image <路径>` 也使用私有克隆，验证重挂后文件内容。

可使用已安装的 NTFS-3G `mkntfs` 生成测试镜像。以下命令只适用于新建的临时普通文件，运行前应确认 `mkntfs` 可用。

```zsh
fixture_dir=$(mktemp -d)
truncate -s 768m "$fixture_dir/fixture.img"
mkntfs -F -Q -s 512 -L EZNTFS-QA "$fixture_dir/fixture.img"
EZNTFS_TEST_IMAGE="$fixture_dir/fixture.img" swift test
```

未设置 `EZNTFS_TEST_IMAGE` 时镜像集成测试会跳过。安装前验证本地构建的驱动时，可指定 `EZNTFS_TEST_DRIVER`，或者给 `verify-image` 传入 `--driver <路径>`。测试完成后可删除自己创建的临时目录。

将 `EZNTFS_TEST_DRIVER` 指向支持批量分配的本地驱动，设置 `EZNTFS_TEST_BATCH_ALLOCATION=1` 并运行 `swift test --filter copiesFileAcrossAllocationBatches`，可核对实际分配空间、未写范围和跨批次复制结果。验证 512 MiB 限额时，另外设置 `EZNTFS_TEST_BATCH_MIB=512`，使用至少有 1 GiB 可用空间的合成 NTFS 镜像。

弹出状态测试使用 `EZNTFS_STATUS_DRIVER` 指向带状态协议的驱动，`EZNTFS_STATUS_FIXTURES` 指向存放两份空白 NTFS 镜像 `512.img` 和 `4096.img` 的目录。文件名对应实际逻辑扇区大小。运行 `swift test --filter DriverSessionTests`。测试复制普通文件镜像并执行真实挂载和卸载，模拟最后的整盘弹出。仅隔离故障构建可设置 `EZNTFS_STATUS_FAULTS=1`。安装包禁止包含故障注入开关。

用同一隔离故障驱动，设置 `EZNTFS_STATUS_FAULTS=1`、`EZNTFS_STATUS_DRIVER` 和 `EZNTFS_TEST_IMAGE` 后运行 `swift test --filter batchSyncFailureDoesNotPublishDirectoryCopy`，验证「复制并校验」整批刷盘失败时会清理暂存目录并拒绝交付。

使用 `EZNTFS_MONTEREY_PREVIEW=1` 代替 `EZNTFS_MONTEREY=1` 可生成包含空白 NTFS 镜像的开发测试包。安装后点「连接测试磁盘」，应用会创建私有副本，可按普通磁盘方式开启自动挂载和安全弹出。「验证读写」写入并校验一个合成文件，重新连接后再次点击会核对刚才写入的同一文件。实际读写挂载仍走系统服务，服务会确认镜像归当前登录用户所有。实盘包和默认构建均跳过虚拟磁盘。

设置 `EZNTFS_TEST_IMAGE_TEMPLATE` 指向包内的 `EZNTFS-QA.img.gz`，以 `swift test -Xswiftc -DEZNTFS_MONTEREY_PREVIEW` 验证测试镜像的连接、弹出和重连身份。

## 图标

复制、访达、弹出和设置等操作图标使用 Tabler Icons Outline 3.46.0。原始 SVG 放在 `Resources/Tabler.xcassets`，完整 MIT 许可证随包分发。原创 NTFS Dock 图标和单色硬盘标志分别放在 `Resources/Brand` 与 `Resources/Brand.xcassets`。菜单栏另用 19 × 15 pt 的单色模板标记，实际轮廓约 17 pt 宽。构建从品牌 SVG 导出 App 图标的各个尺寸。[Tabler Icons 3.46.0](https://github.com/tabler/tabler-icons/releases/tag/v3.46.0)
