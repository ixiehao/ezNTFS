# Intel Mac に ezNTFS をインストールする

[English](INSTALL-INTEL.md) · [简体中文](INSTALL-INTEL.zh-CN.md) · 日本語

このガイドは ezNTFS 1.0.1（Build 53）向けです。Intel 版には macOS 12.7 Monterey 以降が必要です。**Apple メニュー → この Mac について**で、プロセッサが Intel であることを確認してください。1.0.0 では macOS 12.7.6 Monterey の Intel Mac 実機で、自動マウント、安全な取り出し、コピーして検証の動作を確認しました。

[Intel 版 Setup ZIP をダウンロード（推奨）](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey-Setup.zip) · [リリースノート](https://github.com/ixiehao/ezNTFS/releases/tag/v1.0.1) · [SHA-256 チェックサム](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/SHA256SUMS.txt)

## 1. セットアップアプリを開く

外付けドライブ上のファイルを閉じ、すべてのドライブを安全に取り出して、旧版の ezNTFS を終了します。ZIP を解凍し、Finder で「Install ezNTFS」を開きます。1.0.1 は Developer ID で署名され、Apple の公証を受けています。macOS の通常のアプリセキュリティ設定のまま利用できます。管理者認証、macFUSE の機能拡張の許可、フルディスクアクセスの設定が必要になる場合があります。

署名が無効という警告が出た場合や起動が拒否された場合は、公式配布元と公開されている SHA-256 のチェックサムを照合し、確認済みの公式インストーラを使用してください。

## 2. 依存コンポーネントをインストールする

画面の案内に従って進めます。ezNTFS は macFUSE、NTFS-3G、マウントサービスの状態を確認します。対応する macFUSE があればそのまま進みます。必要な場合は macFUSE 5.5.0 の公式パッケージをダウンロードして検証し、インストーラを開きます。公式配布元に接続できない場合は、自動でミラーを試します。

macFUSE のインストールが終わったら、そのインストーラを閉じます。macOS から再起動を求められた場合は、再起動後に「Install ezNTFS」を開き直してください。案内に従って ezNTFS をインストールし、管理者認証を行ってから「ezNTFS を開く」を選びます。自動ダウンロードに失敗した場合は、公式版の macFUSE を手動でインストールしてから「Install ezNTFS」を開き直してください。[macFUSE 5.5.0 の公式ダウンロード](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

<img src="../website/assets/guide/setup-ja.webp" width="510" alt="依存コンポーネントのインストールまたは修復ボタンが表示されたセットアップ画面の例">

対応する macFUSE をすでにインストールしている場合は、[Intel 版の単体 PKG](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.1/ezNTFS-1.0.1-Mac-Intel-Monterey.pkg) も使用できます。旧版からアップグレードする際は、ドライブを安全に取り出して旧版を終了した後、新しい完全インストーラ（Setup ZIP または単体 PKG）を使用してください。マウントサービスの署名の変更に伴い、フルディスクアクセスの再許可が必要になることがあります。

## 3. 求められた場合は macFUSE の機能拡張を許可する

NTFS ドライブを接続します。機能拡張がブロックされた場合は、Monterey の「システム環境設定 → セキュリティとプライバシー → 一般」で鍵を解除し、**Benjamin Fleischer** のシステムソフトウェアを許可します。それ以降の macOS では「システム設定 → プライバシーとセキュリティ」を開きます。再起動を求められた場合は、再起動してから ezNTFS を開き直してください。[macFUSE の機能拡張を許可する手順（英語）](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

「許可」ボタンは macOS が機能拡張の許可を求めたときに表示されます。環境チェックで macFUSE がインストール済み・未読み込みの場合は、まずテスト用 NTFS ドライブで「読み書きでマウント」を試してください。Monterey で許可ボタンが表示されない場合は、macFUSE 公式のトラブルシューティングに従い、`sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext` で読み込みを試みます。システムの案内に従い、求められた場合は再起動して環境を再確認してください。 [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

## 4. 求められた場合はフルディスクアクセスを許可する

NTFS ドライブへの書き込みはマウントサービスの **Service.app** が担当します。ezNTFS が許可を求めたら、「フルディスクアクセスを開く」を選びます。Monterey では「システム環境設定 → セキュリティとプライバシー → プライバシー → フルディスクアクセス」、それ以降の macOS では「システム設定 → プライバシーとセキュリティ → フルディスクアクセス」を開きます。必要に応じて鍵を解除し、認証します。

Service.app が一覧にない場合は「＋」をクリックし、**Command + Shift + G** を押して `/Library/Application Support/ezNTFS/Service.app` を入力し、Service.app を選択して追加します。Service.app のアクセスをオンにします。ezNTFS に戻り、環境チェックで「再確認」を選びます。マウントが失敗していた場合は「マウントを再試行」を選びます。[詳しい許可手順（英語）](PRIVACY.md#add-the-mount-service-to-full-disk-access)

## 5. 読み書きを確認し、安全に取り出す

「読み取り専用」のドライブは「読み書きでマウント」を選びます。カードに「読み書き可」と表示されたら、「Finder で開く」を選びます。書き込みを確認するには、テスト用のドライブに一時ファイルを作って開き直し、確認後に削除します。よく使うドライブは設定で自動マウントを有効にできます。

<img src="../website/assets/guide/copy-ja.webp" width="600" alt="デモ用の NTFS ドライブが読み書き可になり、Finder で開くと安全に取り出すボタンが表示されている画面">

ドライブ上のファイルを閉じて「安全に取り出す」を選び、完了の表示を確認してから接続を外します。画像はデモ用のドライブです。

インストール済みのコンポーネントを修復するには、環境チェックから依存コンポーネントのインストールまたは修復を選びます。インストールやマウントのエラーが続く場合は、macOS と ezNTFS のバージョン、該当するエラーメッセージを [GitHub Issues](https://github.com/ixiehao/ezNTFS/issues) で報告してください。
