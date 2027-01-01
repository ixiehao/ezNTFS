# ezNTFS

[English](../../README.md) · [简体中文](README.zh-CN.md) · 繁體中文 · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

**NTFS 外接硬碟接上 Mac，檔案能開啟，卻無法複製進去？** 在 Finder 中選取硬碟，按下 Command-I（⌘I）查看磁碟格式。[Apple 官方磁碟疑難排解指南](https://support.apple.com/en-us/101830)

如果格式是 NTFS，ezNTFS 讓你無須重新格式化，就能直接在 Finder 中複製檔案、編輯與儲存資料，繼續使用同一顆硬碟在 Mac 和 Windows 之間傳輸檔案。ezNTFS 免費且開放原始碼，透過 NTFS-3G 和 macFUSE 提供讀寫功能。

## 下載 1.0.1 正式版

**採用 Developer ID 簽署並通過 Apple 公證。安全退出狀態會在應用程式及命令列之間同步。** 安裝引導程式、應用程式、掛載服務及安裝套件均已簽署。

在「蘋果選單 → 關於這台 Mac」確認晶片或處理器，再下載對應的 Setup ZIP 安裝套件。

| 機型 | 最低系統版本 | 安裝套件 |
| --- | --- | --- |
| Apple 晶片 | macOS 14 或更新版本 | [下載 Apple 晶片版](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey 或更新版本 | [下載 Intel 版](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[版本說明與校驗碼](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [ezNTFS 繁體中文官網](https://ixiehao.github.io/ezNTFS/zh-tw/)

版本發布頁也提供獨立 PKG 安裝套件與 [SHA-256 校驗檔案](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)。

<p align="center"><img src="../promotion/ezntfs-overview-zh-Hant.webp" width="790" alt="ezNTFS — Mac 上的 NTFS 輕鬆讀寫硬碟 掛載硬碟、複製並驗證、安全退出。"></p>

## 複製並驗證

準備交付一批照片、大型影片或工作檔案，想確認副本內容與原始檔案一致？將 NTFS 硬碟掛載為可讀寫，使用 ezNTFS 的「複製並驗證…」功能。ezNTFS 先將整批寫入的資料同步至磁碟，再逐一讀回副本，比對每個原始檔案的 SHA-256。所有檔案都通過驗證後，副本才會出現在新的資料夾中。

<img src="../../website/assets/ezntfs-zh-Hant.webp" width="660" alt="ezNTFS 顯示三顆 NTFS 示範硬碟、各自的掛載狀態，以及自動掛載、複製和退出按鈕">

## 安裝

安裝或更新前，請關閉外接磁碟上的檔案，安全退出磁碟，並結束正在執行的 ezNTFS。

解壓縮下載的 ZIP，開啟 **Install ezNTFS** 並依照提示操作。安裝程式會自動確認 macFUSE 5.5.0。若缺少相容版本，會下載並驗證官方安裝套件。依 macOS 提示授權、允許延伸功能或重新啟動。[Intel Mac 安裝指南（簡體中文）](../INSTALL-INTEL.zh-CN.md)

缺少元件時，點選 **安裝或修復相依元件** 並依引導操作。

<img src="../../website/assets/guide/setup-zh-Hant.webp" width="510" alt="ezNTFS 安裝引導列出缺少的元件，底部顯示「安裝或修復相依元件」按鈕">

Apple 晶片 Mac 首次使用 macFUSE 時，請依 [macFUSE 官方第三方核心延伸功能設定指南](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs) 完成設定。安裝 ezNTFS 時保留 macOS 的正常 Gatekeeper 安全檢查。管理員授權、延伸功能許可及掛載服務的完整磁碟存取權限仍需依系統提示處理。

若使用獨立 PKG，請確認 macFUSE 5.5.0 已安裝，再開啟 ezNTFS PKG，依照 macOS 提示授權。自動下載失敗時，可以先手動安裝 macFUSE，再重新開啟 Install ezNTFS。[macFUSE 官方下載](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

完成安裝後開啟 ezNTFS，依環境檢查提示處理缺少的權限或元件。連接 NTFS 硬碟，選擇「掛載讀寫」，顯示可讀寫後即可在 Finder 中開啟。

從 0.5.x 更新時，請執行完整的 1.0.1 安裝套件以更新所有元件。掛載服務的簽署身分已變更，macOS 可能要求重新授予 Service.app 完整磁碟存取權限。請依照[權限設定說明（簡體中文）](../PRIVACY.md#将挂载服务加入完全磁盘访问权限)操作。

### 使用 Homebrew 安裝

可以透過 Homebrew 取得官方安裝引導。

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew 會選擇對應晶片架構的簽名套件並驗證 SHA-256。請依引導完成安裝、macFUSE 與 macOS 授權。升級 Cask 後請重新開啟引導，解除安裝 Cask 只會移除安裝引導。

## 使用方式

- 若要從 Mac 將檔案寫入硬碟，先選擇「掛載讀寫」，再於 Finder 中開啟磁碟。若磁碟已由其他 NTFS 驅動程式掛載，請先卸載。
- 若經常插拔同一顆硬碟，在 **設定** 開啟 **插入磁碟後自動掛載** 和 **自動掛載當前硬碟**。沒有穩定識別碼的硬碟可手動掛載。

  <img src="../../website/assets/guide/auto-mount-zh-Hant.webp" width="330" alt="ezNTFS 設定中，示範硬碟已開啟「插入磁碟後自動掛載」和「自動掛載當前硬碟」">

- **複製並驗證**支援一般檔案和資料夾，包括空白檔案和空資料夾。日期及延伸屬性取決於驅動程式。完整的 macOS 權限、硬連結關係及特殊檔案不在支援範圍內。

  <img src="../../website/assets/guide/copy-zh-Hant.webp" width="550" alt="硬碟顯示可讀寫，並顯示 Finder、複製與驗證按鈕，以及驗證結果">

- 可選擇 1 MiB、4 MiB（預設）或 8 MiB 的讀寫區塊。先關閉檔案並安全退出，重新連接後新設定才會生效。
- 拔下磁碟前，請關閉檔案並按 **安全退出**。這會退出整個磁碟及其所有磁碟區。若磁碟正在使用，請關閉正在使用磁碟的視窗或應用程式，再試一次。

關閉主視窗後，ezNTFS 仍會留在選單列。選擇 **開啟 ezNTFS** 即可恢復視窗。

<details>
<summary>大型檔案寫入實測</summary>

在 Apple 晶片 Mac 上測試 ezNTFS 0.5.6 Build 43 時，Seagate 4 TB 傳統硬碟寫入約 101 MB/s（三次測試的中位數），外接 SSD 單次達到 320 MB/s。每次寫入新的 4 GiB 檔案，計入最後一次同步至磁碟。實際速度視硬碟和工作負載而定。

[驗證摘要](../QA.md#056-build-43-大文件写入)

</details>

## 介面語言

1.0.1 的 Apple 晶片版與 Intel 版均提供英文、簡體中文、繁體中文、法文、俄文、西班牙文、日文與韓文。應用程式預設依照系統設定，也可以在 **語言** 選單手動切換。

## 說明與開發

如果 macOS 阻擋磁碟存取，請在 ezNTFS 選擇「開啟完整磁碟存取權限」。若列表中沒有 Service.app，按一下「＋」、**Command + Shift + G**（⇧⌘G），輸入 `/Library/Application Support/ezNTFS/Service.app`，加入並開啟其權限。返回「環境檢查」，按「重新檢查」，如有掛載失敗則按「重試掛載」。也可以在「環境檢查」中安裝或修復相依元件，或從「幫助 → 檢查更新」取得正式版。[隱私與權限](../PRIVACY.md) · [問題回報](https://github.com/ixiehao/ezNTFS/issues)

[開發文件](../README.md) · [參與開發](../CONTRIBUTING.md) · [MIT 授權條款](../../LICENSE) · [第三方元件](../THIRD_PARTY.md)

## 同一位開發者的其他應用

[在愛發電支持開發](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/zh/"><img src="../../website/assets/apps/singyourwayup-card-zh.webp" width="660" alt="歌王練成記 —— 匯入自己的歌曲與歌詞，在本機對齊，再逐句循環、放慢和換調，一句一句把歌學會。"></a></p>

- [歌王練成記](https://ixiehao.github.io/SingYourWayUp/zh/) — 匯入自己的音訊與歌詞，逐句循環、放慢、換調，一句一句把歌學會。需要 Apple 晶片及 macOS 14 或更高版本。
- [ShotMap](https://ixiehao.github.io/ShotMap/zh/) — 把影片製作成縮圖拼圖，快速尋找素材。
- [LumaView](https://ixiehao.github.io/LumaView/zh/) — 快速瀏覽資料夾裡的圖片和照片。
- [MP4Flow](https://ixiehao.github.io/MP4Flow/zh/) — 在 Mac 上轉換、剪輯和合併影片。
- [Any2WebP](https://ixiehao.github.io/Any2WebP/zh/) — 批次將圖片和短片轉換為 WebP 或 GIF。
- [Video Locator](https://ixiehao.github.io/VideoLocator/zh/) — 在本機影片庫搜尋畫面，直接跳到對應時間點。
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/zh-hant/) — 搭配假名標註與朗讀練習日文閱讀。
