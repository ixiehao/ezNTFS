# ezNTFS

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · 日本語 · [한국어](README.ko.md)

**Mac に外付け NTFS ドライブを接続しても、ファイルを開けるのに書き込めない？** Finder でドライブを選択し、Command-I（⌘I）を押してフォーマットを確認してください。[Apple 公式の外付けドライブの確認手順](https://support.apple.com/en-us/101830)も参考になります。

NTFS 形式なら、ezNTFS を使うと再フォーマットせずに Finder でファイルをコピーし、編集や保存もできます。Mac と Windows の間でファイルを受け渡す際も、引き続き同じドライブを使えます。ezNTFS は無料のオープンソースアプリで、NTFS-3G と macFUSE を利用しています。

## 正式版 1.0.1 をダウンロード

**Developer ID 署名と Apple の公証済みです。アプリとコマンドラインの安全な取り出し状態が同期されます。** インストール用アプリ、本体アプリ、マウントサービス、インストーラに署名しています。

「Apple メニュー → この Mac について」でチップまたはプロセッサを確認し、対応する Setup ZIP をダウンロードしてください。

| Mac | 対応 OS | インストーラ |
| --- | --- | --- |
| Apple シリコン | macOS 14 以降 | [Apple シリコン版をダウンロード](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey 以降 | [Intel 正式版をダウンロード](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) |

[リリースノートとチェックサム](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [ezNTFS 公式サイト](https://ixiehao.github.io/ezNTFS/ja/)

リリースページでは単体の PKG インストーラと [SHA-256 チェックサム](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt) も入手できます。

<p align="center"><img src="../promotion/ezntfs-overview-ja.webp" width="790" alt="ezNTFS — Mac で NTFS に 書き込もう。 ドライブのマウント、コピーの検証、安全な取り外し。"></p>

## コピーして検証

大切な写真や大容量の動画、仕事のファイルをまとめて渡すとき、コピーの内容が元と同じか確かめたいことがあります。NTFS ドライブを読み書き可能な状態でマウントし、ezNTFS の「コピーして検証…」を選びます。すべての書き込みをディスクに同期してからコピーを一つずつ読み戻し、元ファイルと SHA-256 を照合します。全ファイルが検証を通過すると、コピーが新しいフォルダにまとめられます。

<img src="../../website/assets/ezntfs-ja.webp" width="660" alt="3 台の外付け NTFS ディスクとマウント状態、自動マウント、コピー、取り出しを表示する ezNTFS のウインドウ">

## インストール

インストールまたはアップデート前に、外付けドライブ上のファイルを閉じ、ドライブを安全に取り出し、起動中の ezNTFS を終了してください。

[Intel Mac インストールガイド](../INSTALL-INTEL.ja.md)

ダウンロードしたファイルを解凍し、「Install ezNTFS」を開きます。**ezNTFS は macFUSE 5.5.0 を自動で確認します。** 対応版があればそのまま進み、必要な場合は公式パッケージをダウンロードして検証し、インストーラを開きます。管理者認証、機能拡張の許可、再起動を求められたら macOS の案内に従ってください。

不足している場合は、**依存コンポーネントをインストールまたは修復**を選びます。

<img src="../../website/assets/guide/setup-ja.webp" width="510" alt="ezNTFS のインストール画面に未導入のコンポーネントと「依存コンポーネントをインストールまたは修復」ボタンが表示されている">

Apple シリコン Mac で macFUSE を初めて使用する場合は、[サードパーティ製カーネル機能拡張に関する macFUSE の公式手順](https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs) に従って設定してください。ezNTFS のインストール時は Gatekeeper を有効にしたまま、macOS の案内に従って管理者認証、機能拡張の許可、マウントサービスのフルディスクアクセスを設定してください。

単体の PKG を使う場合：

1. macFUSE 5.5.0 がなければ公式版をインストールします。対応版があればそのまま使えます。[macFUSE 5.5.0 を入手](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)
2. ezNTFS の PKG を開き、macOS の案内に従ってインストールを許可します。

自動ダウンロードに失敗した場合は、上記の公式リンクから macFUSE をインストールしてから「Install ezNTFS」を開き直してください。

インストール後に ezNTFS を開き、「動作環境の確認」で求められる権限や依存コンポーネントを設定します。NTFS ドライブを接続して「読み書きでマウント」を選び、読み書き可能と表示されたら Finder で開けます。

0.5.x からアップデートする場合は、1.0.1 の完全なインストーラですべてのコンポーネントを更新してください。マウントサービスの署名が変更されたため、macOS で Service.app にフルディスクアクセスを再度許可する必要があることがあります。[アクセス権の設定手順（英語）](../PRIVACY.md#add-the-mount-service-to-full-disk-access)に従ってください。

インストール後は、アプリの環境チェックから修復できます。外付けディスクを使用中の場合は、安全に取り出してから再試行してください。

### Homebrew でインストール

次のコマンドで公式セットアップアプリを入手できます。

```sh
brew tap ixiehao/ezntfs https://github.com/ixiehao/ezNTFS.git
brew install --cask ixiehao/ezntfs/ezntfs-setup
open -a "Install ezNTFS"
```

Homebrew は Mac に対応する署名済み ZIP を選択し、SHA-256 を検証します。セットアップで macFUSE と ezNTFS をインストールし、macOS の許可操作を行ってください。Cask の更新後はセットアップを再度開きます。Cask の削除ではセットアップアプリのみが削除されます。

## 使い方

- Mac からドライブにファイルを書き込むには、「読み書きでマウント」を選んで Finder で開きます。別の NTFS ドライバを使用中の場合は、先にアンマウントしてください。
- 同じドライブを頻繁に接続する場合は、設定の「接続時に自動マウント」と「このディスクを自動マウント」をオンにします。安定した識別子のないドライブは手動でマウントできます。

  <img src="../../website/assets/guide/auto-mount-ja.webp" width="330" alt="設定画面で、デモ用ドライブの自動マウントに必要な 2 つのスイッチがオンになっている">

- **コピーして検証**は通常のファイルとフォルダに対応し、空のファイルやフォルダも扱えます。日付や拡張属性の保持はドライバに依存します。macOS のすべてのアクセス権やハードリンク構造、特殊ファイルは対象外です。

  <img src="../../website/assets/guide/copy-ja.webp" width="550" alt="読み書きできるドライブの操作ボタンと、コピーを検証した結果の例">

- 設定で読み書きブロックを 1 MiB、4 MiB（既定）、8 MiB から選べます。ファイルを閉じ、安全に取り出して接続し直すと反映されます。
- 作業が終わったらファイルを閉じ、**安全に取り出す**を選びます。すべてのボリュームが取り出されます。ドライブが使用中なら、関連するウインドウやアプリを閉じてやり直してください。

ウインドウを閉じても、ezNTFS はメニューバーに残ります。「ezNTFS を開く」でウインドウを表示できます。

<details>
<summary>大容量ファイルの書き込み測定</summary>

Apple シリコン搭載 Mac で ezNTFS 0.5.6 Build 43 を測定したところ、Seagate の 4 TB HDD は約 101 MB/s（3 回の中央値）、外付け SSD は 1 回の測定で 320 MB/s でした。毎回、新規の 4 GiB ファイルを書き込み、最後の同期も計測に含めました。実際の速度はドライブや負荷によって異なります。

[検証結果の概要（中国語）](../QA.md#056-build-43-大文件写入)

</details>

## アプリの対応言語

1.0.1 の Apple シリコン版と Intel 版は、英語、簡体字中国語、繁体字中国語、フランス語、ロシア語、スペイン語、日本語、韓国語に対応しています。既定ではシステムの言語を使い、**言語** メニューで変更できます。

## ヘルプ

- macOS にディスクへのアクセスを拒否された場合は、ezNTFS の「フルディスクアクセスを開く」を選びます。一覧に Service.app がない場合は「＋」をクリックし、**Command + Shift + G**（⇧⌘G）を押して `/Library/Application Support/ezNTFS/Service.app` を指定し、追加してオンにします。「動作環境の確認」に戻って「再確認」をクリックします。マウントに失敗していた場合は「マウントを再試行」を選びます。[プライバシーとアクセス権](../PRIVACY.md)
- 「ヘルプ → アップデートを確認」で最新の安定版を確認できます。表示言語は「言語」メニューから変更できます。[問題を報告](https://github.com/ixiehao/ezNTFS/issues)

## 同じ開発者のアプリ

[愛発電で開発を支援](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/ja/"><img src="../../website/assets/apps/singyourwayup-card-ja.webp" width="660" alt="Sing Your Way Up —— 一行ずつ、歌えるように。自分の曲と歌詞を読み込み、この Mac で整列。1 行ずつ繰り返し、速度とキーを調整。"></a></p>

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/ja/) — 手持ちの音源と歌詞を読み込み、一行ずつループ・スロー・キー変更で歌えるまで練習できます。Apple Silicon と macOS 14 以降が必要です。
- [ShotMap](https://ixiehao.github.io/ShotMap/ja/) — 動画を一覧画像にまとめ、見たい場面をすばやく探せます。
- [LumaView](https://ixiehao.github.io/LumaView/ja/) — フォルダ内の画像や写真を快適に閲覧できます。
- [MP4Flow](https://ixiehao.github.io/MP4Flow/) — 動画の変換や簡単な編集ができます。FFmpeg と ffprobe が必要です。
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — 画像の変換や GIF の作成ができます。Apple Silicon と macOS 26 以降が必要です。
- [Video Locator](https://ixiehao.github.io/VideoLocator/ja/) — ローカルの動画から場面を検索し、その時間に移動できます。
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/ja/) — ふりがなと読み上げで日本語の読解を練習できます。

## 開発

[ドキュメント](../README.md) · [ビルド](../DEVELOPMENT.md) · [検証](../QA.md) · [リリース](../RELEASING.md) · [貢献](../CONTRIBUTING.md) · [セキュリティ](../SECURITY.md)

[MIT ライセンス](../../LICENSE) · [サードパーティ製コンポーネント](../THIRD_PARTY.md)
