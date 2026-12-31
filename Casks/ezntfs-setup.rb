cask "ezntfs-setup" do
  arch arm: "AppleSilicon", intel: "Intel-Monterey"

  version "1.0.0"
  sha256 arm: "0ef4549a899c1e6fe291f8c5407df08fd7b595b5db1121b4553265b391aa06e9",
         intel: "08087dd9abe3f83461eeb4dba360d9e5c71ac8fba8c3220236241032f54b646e"

  url "https://github.com/ixiehao/ezNTFS/releases/download/v#{version}/ezNTFS-#{version}-Mac-#{arch}-Setup.zip"
  name "ezNTFS Setup"
  desc "Setup installer for read-write NTFS access and verified copying"
  homepage "https://github.com/ixiehao/ezNTFS"

  on_arm do
    depends_on macos: :sonoma
  end
  on_intel do
    depends_on macos: :monterey
  end

  app "Install ezNTFS.app"

  caveats <<~EOS
    To finish installation, safely eject external disks, quit ezNTFS, and open:
      open "#{appdir}/Install ezNTFS.app"

    Intel Macs require macOS 12.7 or later. The setup assistant checks the
    exact minimum macOS version before proceeding.
    Follow the signed setup assistant to install the required macFUSE version,
    NTFS-3G and the mount service. macOS may request approval or a restart.
    Homebrew manages the setup app. After brew upgrade, reopen it to upgrade
    ezNTFS. Uninstalling this cask removes the setup app only.
  EOS
end
