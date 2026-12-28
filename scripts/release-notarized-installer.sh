#!/bin/zsh
set -euo pipefail

cd -- "${0:A:h:h}"
if (( $# != 2 )); then
  print -u2 "Usage: $0 <verified NTFS-3G archive> <new notarization record directory>"
  exit 2
fi
: "${EZNTFS_APP_SIGN_IDENTITY:?Set the Developer ID Application identity}"
: "${EZNTFS_INSTALLER_SIGN_IDENTITY:?Set the Developer ID Installer identity}"
: "${NOTARYTOOL_PROFILE:?Set the notarytool Keychain profile}"
[[ "$EZNTFS_APP_SIGN_IDENTITY" == 'Developer ID Application: '* &&
   "$EZNTFS_INSTALLER_SIGN_IDENTITY" == 'Developer ID Installer: '* ]]
app_team="${EZNTFS_APP_SIGN_IDENTITY##*\(}"
app_team="${app_team%\)}"
installer_team="${EZNTFS_INSTALLER_SIGN_IDENTITY##*\(}"
installer_team="${installer_team%\)}"
[[ "$app_team" =~ '^[A-Z0-9]{10}$' && "$app_team" == "$installer_team" ]]
export EZNTFS_RELEASE_TEAM="$app_team"

identities="$(security find-identity -v -p codesigning)"
[[ "$identities" == *\""$EZNTFS_APP_SIGN_IDENTITY"\"* ]] || {
  print -u2 "Developer ID Application identity is unavailable."
  exit 2
}
identities="$(security find-identity -v -p basic)"
[[ "$identities" == *\""$EZNTFS_INSTALLER_SIGN_IDENTITY"\"* ]] || {
  print -u2 "Developer ID Installer identity is unavailable."
  exit 2
}
xcrun notarytool history --keychain-profile "$NOTARYTOOL_PROFILE" --output-format json >/dev/null

source scripts/build-target.zsh
[[ "$monterey_fixture" == no &&
   ( "$architecture" == arm64 || "$deployment_target" == 12.7 ) &&
   -z "${EZNTFS_PREBUILT_DRIVER:-}" &&
   "${EZNTFS_REUSE_INSTALLED_SERVICE:-0}" == 0 ]]
export EZNTFS_NOTARY_RECORD_DIR="${2:A}"
[[ ! -e "$EZNTFS_NOTARY_RECORD_DIR" && ! -L "$EZNTFS_NOTARY_RECORD_DIR" ]]
mkdir -p -- "$EZNTFS_NOTARY_RECORD_DIR"

# Keep both the exact signed candidate and its submission logs in case Apple
# takes longer than expected or reports a validation error.
export EZNTFS_PACKAGE_STAGE="$EZNTFS_NOTARY_RECORD_DIR/staging"
scripts/package-installer.sh "$1"
