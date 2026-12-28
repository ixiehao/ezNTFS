# Intel Mac に ezNTFS をインストールする

[English](INSTALL-INTEL.md) · [简体中文](INSTALL-INTEL.zh-CN.md) · 日本語

Intel 版には macOS 12.7 Monterey 以降が必要です。**Apple メニュー → この Mac について**で、プロセッサが Intel であることを確認してください。[Intel 版の Setup ZIP をダウンロード](https://github.com/ixiehao/ezNTFS/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip)

## 1. セットアップアプリを開く

外付けドライブ上のファイルを閉じ、ドライブを安全に取り出します。ZIP を解凍し、Finder で「Install ezNTFS」を開きます。1.0.0 は Developer ID で署名され、Apple の公証を受けています。署名が無効という警告が出た場合や起動が拒否された場合は、公式配布元と SHA-256 のチェックサムを確認してください。

## 2. 依存コンポーネントをインストールする

画面の案内に従って進めます。ezNTFS は macFUSE、NTFS-3G、マウントサービスの状態を確認します。対応する macFUSE があればそのまま進みます。必要な場合は macFUSE 5.5.0 の公式パッケージをダウンロードして検証し、インストーラを開きます。公式配布元に接続できない場合は、自動でミラーを試します。

macFUSE のインストールが終わったら、そのインストーラを閉じます。案内に従って ezNTFS をインストールし、「ezNTFS を開く」を選びます。自動ダウンロードに失敗した場合は、公式版の macFUSE を手動でインストールしてから「Install ezNTFS」を開き直してください。[macFUSE 5.5.0 の公式ダウンロード](https://github.com/macfuse/macfuse/releases/tag/macfuse-5.5.0)

## 3. 求められた場合は macFUSE の機能拡張を許可する

NTFS ドライブを接続します。機能拡張がブロックされた場合は、Monterey の「システム環境設定 → セキュリティとプライバシー → 一般」で鍵を解除し、**Benjamin Fleischer** のシステムソフトウェアを許可します。それ以降の macOS では「システム設定 → プライバシーとセキュリティ」を開きます。再起動を求められた場合は、再起動してから ezNTFS を開き直してください。[macFUSE の機能拡張を許可する手順（英語）](https://github.com/macfuse/macfuse/wiki/Getting-Started#allow-the-macfuse-kernel-extension-to-load-apple-silicon-and-intel-macs)

「許可」ボタンは macOS が機能拡張の許可を求めたときに表示されます。環境チェックで macFUSE がインストール済み・未読み込みの場合は、まずテスト用 NTFS ドライブで「読み書きでマウント」を試してください。Monterey で許可ボタンが表示されない場合は、macFUSE 公式のトラブルシューティングに従い、`sudo /usr/bin/kmutil load -p /Library/Filesystems/macfuse.fs/Contents/Extensions/12/macfuse.kext` で読み込みを試みます。システムの案内に従い、求められた場合は再起動して環境を再確認してください。 [macFUSE Troubleshooting Guide](https://github.com/macfuse/macfuse/wiki/Getting-Started#troubleshooting-guide)

ezNTFS が「フルディスクアクセス」を求めたら、マウントサービスの **Service.app** をオンにします。一覧にない場合は「＋」をクリックし、Command + Shift + G を押して `/Library/Application Support/ezNTFS/` に移動し、Service.app を選択して追加します。許可したら ezNTFS に戻り、「マウントを再試行」を選びます。

## 4. 読み書きを確認し、安全に取り出す

ドライブのカードに「読み書き可」と表示されたら、「Finder で開く」を選びます。書き込みを確認するには、一時ファイルを作って開き直し、確認後に削除します。「読み取り専用」のままなら、「自動マウント」の設定を確認するか、「読み書きでマウント」を選びます。

<img src="../website/assets/guide/copy-ja.webp" width="600" alt="デモ用の NTFS ドライブが読み書き可になり、Finder で開くと安全に取り出すボタンが表示されている画面">

ドライブ上のファイルを閉じて「安全に取り出す」を選び、完了の表示を確認してから接続を外します。画像はデモ用のドライブです。
