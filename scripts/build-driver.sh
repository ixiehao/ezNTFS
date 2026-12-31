#!/bin/zsh
set -euo pipefail

if (( $# != 2 )); then
  print -u2 -- "Usage: $0 <verified NTFS-3G release archive> <new output directory>"
  exit 2
fi
archive="${1:A}"
output="${2:A}"
version=2026.9.28
source_hash=350d9415c59f7c3fa74e23985ad2d56423c6a168337368f672e2e362d8f295c8
fuse_version=5.5.0
fuse_lib=/usr/local/lib/libfuse.2.dylib
fuse_bundle=/Library/Filesystems/macfuse.fs
fuse_signer='anchor apple generic and certificate leaf[subject.OU] = "3T5GSNBU6W"'
source "${0:A:h}/build-target.zsh"
cpu="$architecture"

[[ "$(/usr/bin/shasum -a 256 "$archive" | /usr/bin/cut -d ' ' -f 1)" == "$source_hash" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$fuse_bundle/Contents/Info.plist")" == "$fuse_version" ]]
/usr/bin/codesign --verify --strict --arch "$cpu" -R="$fuse_signer" "$fuse_lib"
/usr/bin/codesign --verify --strict --arch "$cpu" -R="$fuse_signer" "$fuse_bundle/Contents/Resources/mount_macfuse"
/usr/bin/codesign --verify --strict --arch "$cpu" -R="$fuse_signer" "$fuse_bundle/Contents/Frameworks/MFMount.framework/Versions/A/MFMount"
work="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/ezntfs-driver.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
/usr/bin/tar -xzf "$archive" -C "$work"

# Build the NTFS code into the driver and omit gettext from its runtime dependencies.
original_script="${0:A}"
cd "$work/ntfs-3g-$version"
/usr/bin/patch --fuzz=0 -p1 < "${original_script:h}/ntfs-3g-status.patch"
/usr/bin/patch --fuzz=0 -p1 < "${original_script:h}/ntfs-3g-batch-allocation.patch"
/usr/bin/patch --fuzz=0 -p1 < "${original_script:h}/ntfs-3g-direct-io.patch"
/usr/bin/patch --fuzz=0 -p1 < "${original_script:h}/ntfs-3g-sequential-reservation.patch"
/bin/cp -R -- "${original_script:h}/direct-io" libntfs-3g/ezntfs-direct-io
export MACOSX_DEPLOYMENT_TARGET="$deployment_target"
# Autoconf may find Homebrew's libintl.h even with NLS disabled.
CC=/usr/bin/clang \
ac_cv_header_libintl_h=no \
CFLAGS="-arch $cpu -g -O2 -UEZNTFS_IMAGE_FAULTS -ffile-prefix-map=${work:A}=/usr/src/ezntfs" \
LDFLAGS="-arch $cpu -Wl,-headerpad_max_install_names -framework IOKit -framework CoreFoundation" \
FUSE_CFLAGS="-I/usr/local/include/fuse -D_FILE_OFFSET_BITS=64" \
FUSE_LIBS="$fuse_lib" \
./configure --with-fuse=external --enable-static --disable-shared --disable-nls --disable-plugins
/usr/bin/make -j "$(/usr/sbin/sysctl -n hw.ncpu)"
if [[ -n "${EZNTFS_TEST_IMAGE_OUTPUT:-}" ]]; then
  [[ "$monterey_fixture" == yes ]]
  /usr/bin/truncate -s 64m "$work/EZNTFS-QA.img"
  ntfsprogs/mkntfs -F -Q -s 512 -L EZNTFS-QA "$work/EZNTFS-QA.img"
  /usr/bin/gzip -n -c "$work/EZNTFS-QA.img" > "$EZNTFS_TEST_IMAGE_OUTPUT"
fi

minimum_os="$(/usr/bin/xcrun vtool -arch "$cpu" -show-build src/ntfs-3g | /usr/bin/awk '$1 == "minos" { print $2 }')"
if [[ "$minimum_os" != "$MACOSX_DEPLOYMENT_TARGET" ]]; then
  print -u2 -- "NTFS-3G was linked for macOS $minimum_os, expected $MACOSX_DEPLOYMENT_TARGET."
  exit 1
fi

mkdir -- "$output"
mkdir -p -- "$output/bin" "$output/lib" "$output/source"
/usr/bin/install -m 755 src/ntfs-3g "$output/bin/ntfs-3g"
# Remove linker debug map entries containing the build machine's temporary paths.
/usr/bin/strip -S "$output/bin/ntfs-3g"
/usr/bin/install -m 644 "$fuse_lib" "$output/lib/libfuse.2.dylib"
/usr/bin/codesign --verify --strict --arch "$cpu" -R="$fuse_signer" "$output/lib/libfuse.2.dylib"
/usr/bin/install_name_tool -change /usr/local/lib/libfuse.2.dylib '@loader_path/../lib/libfuse.2.dylib' "$output/bin/ntfs-3g"
identity="${EZNTFS_APP_SIGN_IDENTITY:--}"
sign_options=()
if [[ "$identity" != - ]]; then
  # The driver loads the verified library from the separately installed macFUSE.
  sign_options=(--options runtime --timestamp --entitlements "${original_script:h}/NTFS3G.entitlements")
fi
/usr/bin/codesign --force --sign "$identity" "${sign_options[@]}" --identifier local.ezntfs.ntfs3g "$output/bin/ntfs-3g"
/usr/bin/codesign --verify --strict "$output/bin/ntfs-3g"
/usr/bin/install -m 644 "$archive" "$output/source/ntfs-3g-$version.tgz"
/usr/bin/install -m 644 COPYING COPYING.LIB "$original_script" "${original_script:h}/"{NTFS3G.entitlements,build-target.zsh,ntfs-3g-status.patch,ntfs-3g-batch-allocation.patch,ntfs-3g-direct-io.patch,ntfs-3g-sequential-reservation.patch} "$output/source"
/bin/cp -R -- "${original_script:h}/direct-io" "$output/source/direct-io"
/usr/bin/python3 - "$output" "$version" "$fuse_version" "$cpu" "$work" <<'PY'
import hashlib
import os
import plistlib
import subprocess
import sys
from pathlib import Path

output, version, fuse, architecture, work = sys.argv[1:]
root = Path(output)
driver = root / "bin/ntfs-3g"
image = driver.read_bytes()
if any(path in image for path in (os.fsencode(work), os.fsencode(os.path.realpath(work)))):
    raise SystemExit("Driver contains a local build directory")
if (b"EZNTFS/1 READY" not in image or b"ezNTFS direct I/O active" not in image
        or any(name in image for name in (b"fail-write", b"fail-sync", b"fail-close"))):
    raise SystemExit("Expected the NTFS-3G direct I/O and status build without fault injection")
lib = root / "lib/libfuse.2.dylib"
fuse_path = "@loader_path/../lib/libfuse.2.dylib"
fuse_framework = "/Library/Filesystems/macfuse.fs/Contents/Frameworks/MFMount.framework/Versions/A/MFMount"

for binary, expected, skip in [(driver, {fuse_path}, 1), (lib, {fuse_framework}, 2)]:
    dependencies = subprocess.check_output(
        ["/usr/bin/otool", "-arch", architecture, "-L", str(binary)], text=True
    ).splitlines()[skip:]
    loaded = {line.strip().split(" (", 1)[0] for line in dependencies}
    unapproved = {path for path in loaded if not path.startswith(("/usr/lib/", "/System/Library/"))} - expected
    if not expected <= loaded or unapproved:
        raise SystemExit(f"Unexpected dependency closure in {binary}: {sorted(loaded)}")

files = {str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
         for path in (driver, lib)}
with (root / "candidate.plist").open("wb") as stream:
    plistlib.dump({"build": f"{version}-{files['bin/ntfs-3g'][:12]}", "version": version,
                   "macFUSEVersion": fuse, "files": files, "statusProtocol": 1,
                   "batchAllocationProtocol": 1, "directIOProtocol": 1}, stream)
PY
"$output/bin/ntfs-3g" --version
