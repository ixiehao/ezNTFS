cask "ezntfs-setup" do
  arch arm: "AppleSilicon", intel: "Intel-Monterey"

  version "1.0.1"
  sha256 arm: "72b0740bdcf5d2636568d53dc165cf18ca4eaca87c3ee9c3940a9a151aa33b71",
         intel: "9e360d7770923fa86d0be0eefcb8b7d1fbd84b4ab1688bba68bb822b29d40b6d"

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
