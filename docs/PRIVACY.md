# 隐私与权限

ezNTFS 在本机读取磁盘状态，并使用用户选择的文件执行复制与校验。自动挂载设置会在本机保存设备标识、分区范围和偏好设置，用于重新识别硬盘。系统日志可能记录分区编号及错误详情，分享日志前请检查其中的个人信息。

安装系统服务时需要 macOS 管理员授权。服务仅接受签名匹配的本机 ezNTFS 客户端请求，并再次确认磁盘和当前登录用户。macOS 可能另外要求为应用或挂载服务启用完全磁盘访问权限。关闭窗口后，应用可继续通过菜单栏运行。

环境检查在本机验证安装和依赖。点击「安装或修复依赖」后，系统缺少兼容 macFUSE 时会从其 GitHub 官方发布下载固定版本并校验。若下载失败或文件校验失败，会依次尝试清华大学 TUNA 和南京大学的 MacPorts 文件镜像。下载请求不包含磁盘或文件信息。驱动和挂载服务修复通过随包提供的 macOS 安装器执行。环境检查还会读取 macOS 版本，调用系统自带的 `systemextensionsctl` 和 `kmutil` 查询 macFUSE 扩展的加载状态，并由本机挂载服务尝试打开系统 TCC 数据库来确认完全磁盘访问权限。这些检测只在本机进行，不读取或上传数据库内容。

选择「检查更新」时，应用会访问 `api.github.com` 的公开 Releases 接口。请求没有登录凭证，也不包含文件、磁盘信息、已安装版本或本机设置。版本比较在本机完成。选择「查看发布页」会在默认浏览器打开 GitHub。GitHub 可看到网络请求通常带有的连接信息。应用没有自动更新检查或遥测。

用户可以从「帮助」或「环境检查」复制诊断报告。报告在本地生成，仅包含应用和 macOS 版本、组件、系统权限状态以及磁盘状态数量，不包含卷名称、设备标识、文件路径、原始错误或文件内容。应用不会自动上传报告。

## 将挂载服务加入完全磁盘访问权限

以下步骤适用于正式版 1.0.0（Build 52）。写入 NTFS 磁盘的挂载服务是 Service.app。升级旧版后，服务的签名身份变更可能需要重新授权。

1. 点击 ezNTFS 中的「打开完全磁盘访问权限」。若页面未直接打开，可在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」中找到此项；macOS 12 Monterey 使用「系统偏好设置 → 安全性与隐私 → 隐私 → 完全磁盘访问权限」。
2. 如果列表中没有 Service.app，点击「＋」，在文件选择窗口按 **Command + Shift + G**（⇧⌘G），输入 `/Library/Application Support/ezNTFS/Service.app` 并按回车键。选择 Service.app 并点击「打开」或「添加」。也可以使用 ezNTFS 中的「在访达中显示」，从访达将 Service.app 拖入权限列表。
3. 开启 Service.app 的完全磁盘访问权限，按系统要求完成认证。
4. macOS 27.3 或更新版本可能会提示选择特定文件夹。完全磁盘访问权限允许服务访问本机所有文件。如果确认信任从官方发布页安装的 ezNTFS 并接受这些权限，请选择「绕过系统保护」，阅读并确认系统列出的各项权限，再开启完全磁盘访问权限并完成认证。[Apple 权限说明](https://support.apple.com/en-us/149699)
5. 确认 Service.app 已开启后，回到 ezNTFS 的环境检查点击「重新检查」。如果此前挂载失败，点击「重试挂载」。

开发中的后续版本会在打开完全磁盘访问权限时复制 Service.app 路径、自动检查权限，并在授权生效后恢复此前等待权限的挂载请求。必要时空闲的挂载服务由系统重新启动，有正在使用的读写驱动或未结清的挂载会话时，服务会继续等待。

## English summary

Disk settings, files, and integrity checks stay on your Mac. The mount service is a local system process. Environment Check also reads the macOS version, queries macFUSE extension state with the system `systemextensionsctl` and `kmutil` tools, and asks the local mount service to open the system TCC database to confirm Full Disk Access. These checks stay on your Mac and never read or upload database contents. If you choose to install dependencies and macFUSE is required, ezNTFS downloads its official release from GitHub, with the Tsinghua and Nanjing University MacPorts mirrors as fallbacks. Update checks also run on request and read the public GitHub Releases API without credentials, files, disk identifiers, preferences, or your installed version. Version comparison runs locally. Choosing **View Release** opens GitHub in your browser.

### Add the mount service to Full Disk Access

These steps apply to the stable 1.0.0 release (Build 52). Service.app is the mount service that writes to NTFS disks. After upgrading an older release, you may need to grant access again because the service's signing identity has changed.

1. Click **Open Full Disk Access** in ezNTFS. If the panel does not open directly, go to System Settings → Privacy & Security → Full Disk Access (System Preferences → Security & Privacy → Privacy → Full Disk Access on macOS 12 Monterey).
2. If Service.app is missing, click **+**, press **Command + Shift + G** (⇧⌘G), enter `/Library/Application Support/ezNTFS/Service.app` and press Return. Select Service.app and click Open or Add. You can also use **Show in Finder** in ezNTFS and drag the service into the list from Finder.
3. Turn on Full Disk Access for Service.app and complete the system authentication if requested.
4. On macOS 27.3 or later, you may be prompted to choose specific folders. Full Disk Access allows the service to access all files on your Mac. If you trust the ezNTFS installation from the official release and agree to grant these permissions, choose Bypass System Protections, review and confirm the permissions, turn on Full Disk Access and authenticate. [Apple’s permission guide](https://support.apple.com/en-us/149699)
5. Confirm that Service.app is enabled, return to Environment Check in ezNTFS and click **Check Again**. If mounting previously failed, click **Retry Mount**.

In a newer development version, opening Full Disk Access also copies the Service.app path to the clipboard, checks access automatically and resumes pending mounts when permission takes effect. If needed, the system restarts the idle mount service when it has no active drivers or unresolved mount sessions.
