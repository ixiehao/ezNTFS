# 官网维护

[English](https://ixiehao.github.io/ezNTFS/) · [简体中文](https://ixiehao.github.io/ezNTFS/zh/) · [繁體中文](https://ixiehao.github.io/ezNTFS/zh-tw/) · [Français](https://ixiehao.github.io/ezNTFS/fr/) · [Русский](https://ixiehao.github.io/ezNTFS/ru/) · [Español](https://ixiehao.github.io/ezNTFS/es/) · [日本語](https://ixiehao.github.io/ezNTFS/ja/) · [한국어](https://ixiehao.github.io/ezNTFS/ko/)

页眉的地球图标展开语言菜单。所有选项都是真实链接，关闭 JavaScript 仍可以切换。英文使用根路径，简体中文与日文保留原有网址。

从仓库根目录生成站点并核对静态输出。

```sh
python3 scripts/build-website.py
python3 scripts/build-website.py --check
python3 -m http.server 8000 --bind 127.0.0.1 --directory dist/website
```

`website/content.json` 集中维护版本、系统要求、依赖和八语正文。页面有实质内容更新时，将 `lastModified` 设为实际更新日期，供站点地图使用。发布新的安装包后更新版本与对应的真实 App 截图。网页、Markdown、站点地图和结构化数据均从同一份内容生成。截图来自隔离 App 的演示磁盘模式。窗口以及 Tabler 操作图标和原始许可证随站点提供。

Apple 芯片版与 Intel 版共用 `version`。发布新安装包后，按 Release 里的实际附件名更新 `setupPackages.appleSilicon` 和 `setupPackages.intel`，核对两个 Setup ZIP 和最低系统版本。八语图文指南的截图放在 `website/assets/guide/`，按 `动作-语言.webp` 命名，展示挂载前、复制校验、安全弹出、自动挂载设置和安装依赖。主图和指南使用无损 WebP，按实际显示尺寸导出，每语种页面的截图合计上限为 140 KiB。首屏之外的图按需加载。

用当前发布版的界面从隔离的 `--preview-window` 取图。主图使用 `multiple`，指南使用 `readOnly`、`ready`、`ejected`。自动挂载图从 `ready` 的设置弹窗截取两个开关，安装图使用缺少依赖的隔离安装引导状态。演示盘使用虚构名称和容量。导出时只截取应用窗口或相关操作区域，发布前清除截图附带的元数据，并逐语核对画面。FAQ 中的大文件示例以[公开测试记录](QA.md#056-build-43-大文件写入)为准。

独立的 1200 × 630 PNG 分享卡片位于 `website/assets/social/`。Open Graph 和 X 卡片使用对应语言的分享图，`SoftwareApplication.screenshot` 指向实际应用截图。用 Oxipng 无损压缩卡片，逐张核对解码后的像素、尺寸和体积。发布后从现有 HTTPS 地址检查 `image/png` 和分享标签。

Stars 链接指向 GitHub 仓库首页。页面打开时通过 GitHub 公开 API 匿名读取数量，可见时每五分钟刷新。Pages 部署时用只读令牌获取一次计数作为断网或限流时的后备值，令牌只在构建步骤中使用。

`stableAppLanguages` 以公开安装包的实际语言资源为准，`appLanguageSelection` 说明如何在应用内切换语言。发行包含新翻译的安装包后，更新各语言官网页面的对应内容和各语言 README 的支持说明。

验收运行 `npm ci --prefix website --ignore-scripts` 和 `npx --prefix website playwright install chromium webkit`，然后运行 `npm test --prefix website`。检查覆盖八语、320 / 768 / 1440 像素、无 JavaScript 访问、语言链接、FAQ 键盘操作、可见截图和横向溢出。

GitHub Actions 仅将 `dist/website` 发布到 Pages。推送主分支前先核对下载附件和签名说明。成功部署后逐语回读网页，并检查下载、样式、截图、站点地图、Markdown 和 `llms.txt`。域名根路径的爬虫规则由该域名的主页仓库管理。

IndexNow 仅提交确实更新的项目标准网址。先确认公开的项目子路径验证文件与 `website/indexnow-key.txt` 一致，再通过 `keyLocation` 指定该文件。HTTP 200 和 202 分别表示通知已接收和已接收待验证。 [IndexNow 文档](https://www.indexnow.org/documentation)
