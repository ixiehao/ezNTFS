# 隐私与权限

ezNTFS 在本机读取磁盘状态，并使用用户选择的文件执行复制与校验。自动挂载设置会在本机保存设备标识、分区范围和偏好设置，用于重新识别硬盘。系统日志可能记录分区编号及错误详情，分享日志前请检查其中的个人信息。

安装系统服务时需要 macOS 管理员授权。服务仅接受签名匹配的本机 ezNTFS 客户端请求，并再次确认磁盘和当前登录用户。macOS 可能另外要求为应用或挂载服务启用完全磁盘访问权限。关闭窗口后，应用可继续通过菜单栏运行。

环境检查在本机验证安装和依赖。点击「安装或修复依赖」后，系统缺少兼容 macFUSE 时会从其 GitHub 官方发布下载固定版本并校验。若下载失败或文件校验失败，会依次尝试清华大学 TUNA 和南京大学的 MacPorts 文件镜像。下载请求不包含磁盘或文件信息。驱动和挂载服务修复通过随包提供的 macOS 安装器执行。环境检查还会读取 macOS 版本，调用系统自带的 `systemextensionsctl` 和 `kmutil` 查询 macFUSE 扩展的加载状态，并由本机挂载服务尝试打开系统 TCC 数据库来确认完全磁盘访问权限。这些检测只在本机进行，不读取或上传数据库内容。

选择「检查更新」时，应用会访问 `api.github.com` 的公开 Releases 接口。请求没有登录凭证，也不包含文件、磁盘信息、已安装版本或本机设置。版本比较在本机完成。选择「查看发布页」会在默认浏览器打开 GitHub。GitHub 可看到网络请求通常带有的连接信息。应用没有自动更新检查或遥测。

## 将挂载服务加入完全磁盘访问权限

1. 在 ezNTFS 的权限提示中点击「打开完全磁盘访问权限」。App 会打开系统设置，并将 `/Library/Application Support/ezNTFS/Service.app` 自动复制到剪贴板。
2. 如果列表中没有 Service.app，可以从「在访达中显示」打开的位置拖入，或点击「＋」，在文件选择窗口按 **Command + Shift + G**（⇧⌘G），粘贴已复制的路径，选择 Service.app 并点击「打开」或「添加」。
3. 开启 Service.app 的完全磁盘访问权限，按系统要求完成认证。
4. macOS 27.3 或更新版本可能会提示选择特定文件夹。如果确认信任当前安装的 ezNTFS，且同意授予完全磁盘访问权限，请选择「绕过系统保护」，阅读并确认系统列出的各项权限，再开启完全磁盘访问权限并完成认证。[Apple 权限说明](https://support.apple.com/en-us/149699)
5. ezNTFS 会在授权期间自动检查，授权生效后恢复此前等待权限的挂载请求。必要时空闲的挂载服务由系统自动重新启动。有正在使用的读写驱动或未结清的挂载会话时，服务会继续等待。

## English summary

Disk settings, files, and integrity checks stay on your Mac. The mount service is a local system process. Environment Check also reads the macOS version, queries macFUSE extension state with the system `systemextensionsctl` and `kmutil` tools, and asks the local mount service to open the system TCC database to confirm Full Disk Access. These checks stay on your Mac and never read or upload database contents. If you choose to install dependencies and macFUSE is required, ezNTFS downloads its official release from GitHub, with the Tsinghua and Nanjing University MacPorts mirrors as fallbacks. Update checks also run on request and read the public GitHub Releases API without credentials, files, disk identifiers, preferences, or your installed version. Version comparison runs locally. Choosing **View Release** opens GitHub in your browser.

### Add the mount service to Full Disk Access

1. Click **Open Full Disk Access** in ezNTFS. It opens System Settings and copies `/Library/Application Support/ezNTFS/Service.app` to your clipboard.
2. If Service.app is missing, use **Show in Finder** and drag it into the list, or click **+**, press **Command + Shift + G** (⇧⌘G), paste the copied path, select Service.app, and click Open or Add.
3. Turn on Full Disk Access for Service.app and complete the system authentication if requested.
4. On macOS 27.3 or later, if prompted to choose specific folders, review the permission information. If you trust your ezNTFS installation and agree to Full Disk Access, choose Bypass System Protections, confirm the permissions, turn on Full Disk Access, and authenticate. [Apple’s permission guide](https://support.apple.com/en-us/149699)
5. ezNTFS automatically checks access and resumes pending mounts when permission takes effect. If needed, the system starts a fresh mount service automatically when the service has no active drivers or unresolved mount sessions.
