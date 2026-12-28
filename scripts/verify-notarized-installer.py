#!/usr/bin/env python3
"""Inspect the exact distribution files without installing anything."""

import hashlib
import plistlib
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path


def run(*args):
    command = [str(arg) for arg in args]
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT)
    print(result.stdout, end="", flush=True)
    result.check_returncode()
    return result.stdout


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_package(path, team):
    signature = run("/usr/sbin/pkgutil", "--check-signature", path)
    require(re.search(r"Developer ID Installer: .+ \(" + team + r"\)", signature),
            f"Incorrect Installer signing identity: {path}")
    run("/usr/bin/xcrun", "stapler", "validate", path)


def verify_code(path, executable, identifier, architecture, minimum, team):
    run("/usr/bin/codesign", "--verify", "--deep", "--strict", path)
    description = run("/usr/bin/codesign", "-d", "--verbose=4", path)
    require(f"Identifier={identifier}\n" in description and
            f"TeamIdentifier={team}\n" in description and
            f"({team})" in description and "Authority=Developer ID Application:" in description and
            "runtime" in description and "Timestamp=" in description,
            f"Unexpected distribution signature: {path}")
    require(run("/usr/bin/lipo", "-archs", executable).strip() == architecture,
            f"Incorrect architecture: {executable}")
    build = run("/usr/bin/xcrun", "vtool", "-show-build", executable)
    require(re.search(r"\bminos\s+" + re.escape(minimum) + r"(?:\.0)?\s", build),
            f"Incorrect deployment target: {executable}")
    entitlements = subprocess.check_output(
        ["/usr/bin/codesign", "-d", "--entitlements", "-", str(path)],
        stderr=subprocess.DEVNULL)
    expected = ({"com.apple.security.cs.disable-library-validation": True}
                if identifier == "local.ezntfs.ntfs3g" else {})
    if entitlements.startswith((b"<?xml", b"<plist", b"bplist")):
        require(plistlib.loads(entitlements) == expected, f"Unexpected entitlements: {path}")
    else:
        # Modern codesign displays DER entitlements as a structured text dump;
        # older versions return a property list. Accept only the exact entries.
        lines = [line.strip() for line in entitlements.decode().splitlines() if line.strip()]
        driver_entitlement = ["[Dict]", "[Key] com.apple.security.cs.disable-library-validation",
                              "[Value]", "[Bool] true"]
        require(lines == driver_entitlement if expected else lines in ([], ["[Dict]"]),
                f"Unexpected entitlements: {path}")
    return re.search(r"^CDHash=([0-9a-f]{40})$", description, re.MULTILINE).group(1)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_version(bundle, version, build):
    info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
    require(info["CFBundleShortVersionString"] == version and info["CFBundleVersion"] == build,
            f"Incorrect release version: {bundle}")


def verify_component_version(component, version):
    info = ET.parse(component / "PackageInfo").getroot()
    require(info.attrib["version"] == version, f"Incorrect component version: {component}")


def main():
    package, archive, architecture, minimum, team, version, build = sys.argv[1:]
    with tempfile.TemporaryDirectory(prefix="ezntfs-notary-verify.") as temporary:
        root = Path(temporary)
        verify_package(package, team)
        run("/usr/bin/ditto", "-x", "-k", archive, root / "setup")
        setup = root / "setup/Install ezNTFS.app"
        run("/usr/bin/xcrun", "stapler", "validate", setup)
        verify_version(setup, version, build)
        verify_code(setup, setup / "Contents/MacOS/ezNTFS", "local.ezntfs.setup",
                    architecture, minimum, team)
        require(digest(setup / "Contents/Resources/ezNTFS-Install.pkg") == digest(Path(package)),
                "Embedded and standalone installers differ")
        run("/usr/sbin/pkgutil", "--expand-full", package, root / "package")
        for component in ("ezNTFS.pkg", "Reinstall.pkg"):
            verify_component_version(root / "package" / component, version)
        payload = root / "package/ezNTFS.pkg/Payload"
        app = payload / "Applications/ezNTFS.app"
        verify_version(app, version, build)
        support = payload / "Library/Application Support/ezNTFS"
        service = support / "Service.app"
        tool = app / "Contents/MacOS/ezntfs-tool"
        driver, = (support / "Driver").glob("*/bin/ntfs-3g")
        helper = root / "package/ezNTFS.pkg/Scripts/check-driver-usage"
        code_items = (
            (app, app / "Contents/MacOS/ezNTFS", "local.ezntfs.app"),
            (tool, tool, "local.ezntfs.tool"),
            (service, service / "Contents/MacOS/ezntfs-service", "local.ezntfs.mount"),
            (driver, driver, "local.ezntfs.ntfs3g"),
            (helper, helper, "local.ezntfs.driver-usage"),
        )
        hashes = {identifier: verify_code(path, executable, identifier, architecture, minimum, team)
                  for path, executable, identifier in code_items}
        identity = plistlib.loads((support / "service.plist").read_bytes())

        def requirement(identifier):
            return f'identifier "{identifier}" and cdhash H"{hashes[identifier]}"'

        require(identity["appBuild"] == build and identity["clientRequirement"] ==
                f'({requirement("local.ezntfs.app")}) or ({requirement("local.ezntfs.tool")})' and
                identity["serviceRequirement"] == requirement("local.ezntfs.mount"),
                "Service requirements do not match signed executables")
        manifest = plistlib.loads((driver.parent.parent / "candidate.plist").read_bytes())
        require(manifest["files"]["bin/ntfs-3g"] == digest(driver) and
                not (driver.parent.parent / "lib/libfuse.2.dylib").exists(),
                "Incorrect driver manifest or unexpectedly bundled macFUSE")
        repair = app / "Contents/Resources/ezNTFS-Driver.pkg"
        cached = root / "package/Reinstall.pkg/Payload/Library/Application Support/ezNTFS/ezNTFS-Reinstall.pkg"
        for item in (repair, cached):
            verify_package(item, team)
        require(digest(repair) == digest(setup / "Contents/Resources/ezNTFS-Driver.pkg"),
                "Setup and main app driver repair packages differ")
        run("/usr/sbin/pkgutil", "--expand-full", repair, root / "repair")
        run("/usr/sbin/pkgutil", "--expand-full", cached, root / "cached")
        repair_component = root / "repair/Driver.pkg"
        cached_component = root / "cached/ezNTFS.pkg"
        verify_component_version(repair_component, version)
        verify_component_version(cached_component, version)
        for component in (repair_component, cached_component):
            require(digest(component / "Payload" / driver.relative_to(payload)) == digest(driver) and
                    digest(component / "Scripts/check-driver-usage") == digest(helper),
                    f"Driver or installer helper differs in {component}")
        for path in (app / "Contents/MacOS/ezNTFS", tool, service / "Contents/MacOS/ezntfs-service",
                     support / "service.plist", repair):
            require(digest(cached_component / "Payload" / path.relative_to(payload)) == digest(path),
                    f"Cached installer payload differs: {path}")
        gatekeeper = subprocess.run(["/usr/sbin/spctl", "--status"], text=True,
                                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        print(gatekeeper.stdout, end="")
        if "assessments enabled" in gatekeeper.stdout:
            for item in (package, repair, cached):
                run("/usr/sbin/spctl", "--assess", "--type", "install", "--verbose=4", item)
            run("/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=4", setup)
            run("/usr/sbin/spctl", "--assess", "--type", "execute", "--verbose=4", app)
        else:
            print("Gatekeeper assessments are unavailable; default-policy installation is pending.")
    print("Notarized distribution files verified.")


if __name__ == "__main__":
    main()
