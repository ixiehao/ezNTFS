# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · 繁體中文 · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

在 Mac 上讀寫 Windows 的 NTFS 磁碟。ezNTFS 是免費開放原始碼的 macOS 工具。連接外接 NTFS 磁碟，選擇 **掛載讀寫**，即可在 Finder 複製檔案並保留原有格式和內容。

可為常用磁碟啟用自動掛載。如果檔案很重要，**複製並驗證** 會重新讀取副本並以 SHA-256 驗證，通過後再交付。ezNTFS 使用 NTFS-3G 和 macFUSE。

## 下載 0.5.8 正式版

| 機型 | 最低系統版本 | 安裝套件 |
| --- | --- | --- |
| Apple 晶片 | macOS 14 | [下載 Apple 晶片版](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.8/ezNTFS-0.5.8-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey | [下載 Intel 版](https://github.com/ixiehao/ezNTFS/releases/download/v0.5.8/ezNTFS-0.5.8-Mac-Intel-Monterey-Setup.zip) |

[版本說明與校驗碼](https://github.com/ixiehao/ezNTFS/releases/tag/v0.5.8) · [ezNTFS 繁體中文官網](https://ixiehao.github.io/ezNTFS/zh-tw/)

## 介面語言

0.5.8 的 Apple 晶片版與 Intel 版均提供英文、簡體中文、繁體中文、法文、俄文、西班牙文、日文與韓文。應用程式預設依照系統設定，也可以在 **語言** 選單手動切換。

## 安裝

解壓縮下載的 ZIP，開啟 **Install ezNTFS** 並依照提示操作。安裝程式會自動確認 macFUSE 5.5.0。若缺少相容版本，會下載並驗證官方安裝套件。依 macOS 提示授權、允許延伸功能或重新啟動。[Intel Mac 安裝指南（簡體中文）](docs/INSTALL-INTEL.zh-CN.md)

若使用獨立 PKG，先關閉外接磁碟上的檔案並安全退出磁碟。確認 macFUSE 5.5.0 已安裝，再開啟 ezNTFS PKG，依照 macOS 提示授權。自動下載失敗時，可以先手動安裝 macFUSE，再重新開啟 Install ezNTFS。[macFUSE 官方下載](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

應用程式和執行檔使用 ad-hoc 簽署。PKG 未簽署，也未經 Apple 公證。

## 使用方式

- 若磁碟已由其他 NTFS 驅動程式掛載，請先卸載，再選擇 **掛載讀寫**。
- 在 **設定** 開啟 **插入磁碟後自動掛載**，並在個別磁碟開啟 **自動掛載**。沒有穩定識別碼的磁碟可以手動掛載。
- **複製並驗證** 支援一般檔案和資料夾。通過 SHA-256 驗證後，副本才會出現在新資料夾。日期及延伸屬性取決於驅動程式。完整的 macOS 權限、硬連結關係及特殊檔案不在支援範圍內。
- 可選擇 1 MiB、4 MiB（預設）或 8 MiB 的讀寫區塊。先關閉檔案並安全退出，重新連接後新設定才會生效。
- 拔下磁碟前，請關閉檔案並按 **安全退出**。這會退出整個磁碟及其所有磁碟區。若磁碟正在使用，請關閉正在使用磁碟的視窗或應用程式，再試一次。

關閉主視窗後，ezNTFS 仍會留在選單列。選擇 **開啟 ezNTFS** 即可恢復視窗。

## 說明與開發

如果 macOS 阻擋磁碟存取，請從 **幫助 → 檢查相依元件** 將 `Service.app` 加入 **完整磁碟存取權限**，再試一次。也可以在 **環境檢查** 中安裝或修復相依元件，或從 **幫助 → 檢查更新** 取得正式版。[隱私與權限](docs/PRIVACY.md) · [問題回報](https://github.com/ixiehao/ezNTFS/issues)

[開發文件](docs/README.md) · [參與開發](CONTRIBUTING.md) · [MIT 授權條款](LICENSE) · [第三方元件](docs/THIRD_PARTY.md)
