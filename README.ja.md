# ezNTFS

[English](README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-TW.md) · [Français](README.fr.md) · [Русский](README.ru.md) · [Español](README.es.md) · 日本語 · [한국어](README.ko.md)

<p align="center"><img src="docs/promotion/ezntfs-overview-ja.webp" width="790" alt="ezNTFS — Mac で NTFS に 書き込もう。 ドライブのマウント、コピーの検証、安全な取り外し。"></p>

Windows で使っていた NTFS ドライブは、Mac でファイルを開けても書き込めないことがあります。無料のオープンソースアプリ ezNTFS なら、再フォーマットせずに Finder で読み書きできます。

よく使うドライブは個別に自動マウントできます。NTFS の読み書きには NTFS-3G と macFUSE を使っています。

[愛発電で開発を支援](https://ifdian.net/a/ixiehao)

<p align="center"><a href="https://ixiehao.github.io/SingYourWayUp/ja/"><img src="website/assets/apps/singyourwayup-card-ja.webp" width="660" alt="Sing Your Way Up —— 一行ずつ、歌えるように。自分の曲と歌詞を読み込み、この Mac で整列。1 行ずつ繰り返し、速度とキーを調整。"></a></p>

## コピーして検証

大容量の動画をまとめて移すときは、NTFS ドライブを読み書き可能な状態でマウントし、「コピーして検証」を選びます。ezNTFS は書き込みをディスクに反映したあと、コピーを一つずつ読み戻し、元ファイルと SHA-256 を照合します。すべてのファイルが検証を通過すると、コピーが新しいフォルダにまとめられます。

## 正式版 1.0.0 をダウンロード

| Mac | 対応 OS | インストーラ |
| --- | --- | --- |
| Apple シリコン | macOS 14 以降 | [Apple シリコン版をダウンロード](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-AppleSilicon-Setup.zip) |
| Intel Mac | macOS 12.7 Monterey 以降 | [Intel 正式版をダウンロード](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip) |

[リリースノートとチェックサム](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.0) · [ezNTFS 公式サイト](https://ixiehao.github.io/ezNTFS/ja/)

<img src="website/assets/ezntfs-ja.webp" width="660" alt="3 台の外付け NTFS ディスクとマウント状態、自動マウント、コピー、取り出しを表示する ezNTFS のウインドウ">

## アプリの対応言語

1.0.0 の Apple シリコン版と Intel 版は、英語、簡体字中国語、繁体字中国語、フランス語、ロシア語、スペイン語、日本語、韓国語に対応しています。既定ではシステムの言語を使い、**言語** メニューで変更できます。

## インストール

[Intel Mac インストールガイド](docs/INSTALL-INTEL.ja.md)

ダウンロードしたファイルを解凍し、「Install ezNTFS」を開きます。**ezNTFS は macFUSE 5.5.0 を自動で確認します。** 対応版があればそのまま進み、必要な場合は公式パッケージをダウンロードして検証し、インストーラを開きます。管理者認証、機能拡張の許可、再起動を求められたら macOS の案内に従ってください。

不足している場合は、**依存コンポーネントをインストールまたは修復**を選びます。

<img src="website/assets/guide/setup-ja.webp" width="510" alt="ezNTFS のインストール画面に未導入のコンポーネントと「依存コンポーネントをインストールまたは修復」ボタンが表示されている">

単体の PKG を使う場合：

1. 外付けドライブ上のファイルを閉じ、ドライブを安全に取り出してからインストールやアップデートを行います。
2. macFUSE 5.5.0 がなければ公式版をインストールします。対応版があればそのまま使えます。[macFUSE 5.5.0 を入手](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)
3. ezNTFS の PKG を開き、macOS の案内に従ってインストールを許可します。

自動ダウンロードに失敗した場合は、上記の公式リンクから macFUSE をインストールしてから「Install ezNTFS」を開き直してください。

アプリ、同梱の実行ファイル、PKG インストーラは Developer ID で署名され、Apple の公証を受けています。

インストール後は、アプリの環境チェックから修復できます。外付けディスクを使用中の場合は、安全に取り出してから再試行してください。

## 使い方

- **読み書きでマウント**すると、Finder でドライブに書き込めます。別の NTFS ドライバを使用中の場合は、先にアンマウントしてください。
- 設定の「接続時に自動マウント」と「このディスクを自動マウント」をオンにします。安定した識別子のないドライブは手動でマウントできます。

  <img src="website/assets/guide/auto-mount-ja.webp" width="330" alt="設定画面で、デモ用ドライブの自動マウントに必要な 2 つのスイッチがオンになっている">

- **コピーして検証**は通常のファイルとフォルダに対応し、空のファイルやフォルダも扱えます。日付や拡張属性の保持はドライバに依存します。macOS のすべてのアクセス権やハードリンク構造、特殊ファイルは対象外です。

  <img src="website/assets/guide/copy-ja.webp" width="550" alt="読み書きできるドライブの操作ボタンと、コピーを検証した結果の例">

- 設定で読み書きブロックを 1 MiB、4 MiB（既定）、8 MiB から選べます。ファイルを閉じ、安全に取り出して接続し直すと反映されます。
- 作業が終わったらファイルを閉じ、**安全に取り出す**を選びます。すべてのボリュームが取り出されます。ドライブが使用中なら、関連するウインドウやアプリを閉じてやり直してください。

ウインドウを閉じても、ezNTFS はメニューバーに残ります。「ezNTFS を開く」でウインドウを表示できます。

<details>
<summary>大容量ファイルの書き込み測定</summary>

Apple シリコン搭載 Mac で ezNTFS 0.5.6 Build 43 を測定したところ、Seagate の 4 TB HDD は約 101 MB/s（3 回の中央値）、外付け SSD は 1 回の測定で 320 MB/s でした。毎回、新規の 4 GiB ファイルを書き込み、最後の同期も計測に含めました。実際の速度はドライブや負荷によって異なります。

[検証結果の概要（中国語）](docs/QA.md#056-build-43-大文件写入)

</details>

## ヘルプ

- macOS にディスクへのアクセスを拒否された場合は、「ヘルプ → 依存ツールを確認…」を開きます。権限の案内から設定を開き、Service.app を「フルディスクアクセス」に追加してオンにします。一覧にない場合は「＋」をクリックし、Command + Shift + G を押して `/Library/Application Support/ezNTFS/` に移動し、Service.app を選択して追加します。許可後、ezNTFS は自動でアクセスを確認し、保留中のマウントを再開します。[プライバシーとアクセス権](docs/PRIVACY.md)
- 「ヘルプ → アップデートを確認」で最新の安定版を確認できます。表示言語は「言語」メニューから変更できます。[問題を報告](https://github.com/ixiehao/ezNTFS/issues)

## 同じ開発者のアプリ

- [Sing Your Way Up](https://ixiehao.github.io/SingYourWayUp/ja/) — 手持ちの音源と歌詞を読み込み、一行ずつループ・スロー・キー変更で歌えるまで練習できます。Apple Silicon と macOS 14 以降が必要です。
- [ShotMap](https://ixiehao.github.io/ShotMap/ja/) — 動画を一覧画像にまとめ、見たい場面をすばやく探せます。
- [LumaView](https://ixiehao.github.io/LumaView/ja/) — フォルダ内の画像や写真を快適に閲覧できます。
- [MP4Flow](https://ixiehao.github.io/MP4Flow/) — 動画の変換や簡単な編集ができます。FFmpeg と ffprobe が必要です。
- [Any2WebP](https://ixiehao.github.io/Any2WebP/) — 画像の変換や GIF の作成ができます。Apple Silicon と macOS 26 以降が必要です。
- [Video Locator](https://ixiehao.github.io/VideoLocator/ja/) — ローカルの動画から場面を検索し、その時間に移動できます。
- [Yomigoyomi](https://ixiehao.github.io/Yomigoyomi/ja/) — ふりがなと読み上げで日本語の読解を練習できます。

## 開発

[ドキュメント](docs/README.md) · [ビルド](docs/DEVELOPMENT.md) · [検証](docs/QA.md) · [リリース](docs/RELEASING.md) · [貢献](CONTRIBUTING.md) · [セキュリティ](SECURITY.md)

[MIT ライセンス](LICENSE) · [サードパーティ製コンポーネント](docs/THIRD_PARTY.md)
