#!/usr/bin/env python3
"""Run ezNTFS maintenance checks locally using the same entry points as CI."""

import argparse
import os
from pathlib import Path
import platform
import shlex
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent


def run(*command, env=None):
    print(f"\n$ {shlex.join(map(str, command))}", flush=True)
    started = time.monotonic()
    subprocess.run(command, cwd=ROOT, env=env, check=True)
    print(f"Passed in {time.monotonic() - started:.1f}s", flush=True)


def app_checks(args):
    run(sys.executable, "scripts/check-localizations.py")
    run("node", "--test", "scripts/check-installer.mjs")
    with tempfile.TemporaryDirectory(prefix="ezntfs-sector-") as scratch:
        binary = str(Path(scratch) / "sector-prefetch")
        run("clang", "-Wall", "-Wextra", "-Werror", "-pthread", "-Iscripts/direct-io",
            "Tests/Driver/sector-prefetch.c", "scripts/direct-io/sector.c", "-o", binary)
        run(binary)
    target_flags = ["-Xswiftc", "-DEZNTFS_MONTEREY"] if args.target == "monterey" else []
    scratch_flags = ["--scratch-path", str(args.swift_scratch_path.resolve())] if args.swift_scratch_path else []
    run("swift", "test", *scratch_flags, *target_flags)
    run("swift", "build", "-c", "release", *scratch_flags, *target_flags)


def docs_checks():
    run(sys.executable, "scripts/test-maintenance.py")
    run(sys.executable, "scripts/test-public-docs.py")
    run(sys.executable, "scripts/check-public-docs.py")


def website_checks(output):
    run(sys.executable, "scripts/build-website.py", "--output", str(output))
    run(sys.executable, "scripts/build-website.py", "--output", str(output), "--check")
    run("npm", "test", "--prefix", "website",
        env={**os.environ, "EZNTFS_WEBSITE_TEST_DIR": str(output)})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scope", choices=("app", "docs", "website", "all"),
                        help="App and installer checks, public docs, website checks, or all three")
    parser.add_argument("--target", choices=("standard", "monterey"),
                        default="monterey" if platform.machine() == "x86_64" else "standard",
                        help="Swift test/build configuration (default: Monterey on Intel, standard otherwise)")
    parser.add_argument("--swift-scratch-path", type=Path, help="Optional separate Swift build cache")
    parser.add_argument("--website-output", type=Path,
                        help="Keep website output here; defaults to a private temporary directory")
    args = parser.parse_args()
    started = time.monotonic()
    try:
        if args.scope in ("docs", "website", "all"):
            docs_checks()
        if args.scope in ("app", "all"):
            app_checks(args)
        if args.scope in ("website", "all"):
            if args.website_output:
                website_checks(args.website_output.resolve())
            else:
                with tempfile.TemporaryDirectory(prefix="ezntfs-website-") as scratch:
                    website_checks(Path(scratch))
    except (subprocess.CalledProcessError, OSError) as error:
        print(f"Maintenance checks failed: {error}", file=sys.stderr)
        return 1
    print(f"\n{args.scope} maintenance checks passed in {time.monotonic() - started:.1f}s.", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
