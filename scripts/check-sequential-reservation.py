#!/usr/bin/env python3
"""Exercise the normal FUSE write callback using only freshly formatted images."""

import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import time
from contextlib import contextmanager

MIB = 1024 * 1024
payload = hashlib.shake_256(b"ezNTFS sequential reservation").digest(4 * MIB)


def mount_entry(mount):
    table = subprocess.check_output(["/sbin/mount"], text=True)
    return next((line for line in table.splitlines() if f" on {mount} (" in line), None)


def wait_until(check, description, timeout=8):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if check():
            return
        time.sleep(0.025)
    raise AssertionError(description)


@contextmanager
def mounted_image(driver, image, mount, log, reserve):
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C",
           "EZNTFS_TRACE_ALLOC": "1"}
    if not reserve:
        env["EZNTFS_SEQUENTIAL_RESERVE"] = "0"
    options = f"no_detach,nobrowse,noatime,norecover,attr_timeout=0,uid={os.getuid()},gid={os.getgid()}"
    with log.open("wb") as output:
        process = subprocess.Popen([driver, "-o", options, image, mount],
                                   env=env, stdout=output, stderr=output)
        try:
            wait_until(lambda: mount_entry(mount) or process.poll() is not None, "Fixture mount did not appear")
            assert (mount_entry(mount) or "").startswith(f"{image} on {mount} (macfuse,"), log.read_text()
            yield
        finally:
            if mount_entry(mount):
                subprocess.run(["/sbin/umount", mount], check=True)
            elif process.poll() is None:
                process.terminate()
            code = process.wait(timeout=15)
            assert code == 0, log.read_text()


def new_image(mkntfs, directory, space_mib):
    directory.mkdir()
    image = directory / "fixture.img"
    with image.open("xb") as file:
        file.truncate(space_mib * MIB)
    subprocess.run([mkntfs, "-F", "-Q", "-s", "512", "-L", "EZNTFS-QA", image],
                   stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True)
    mount = directory / "mount"
    mount.mkdir()
    return image, mount, directory / "driver.log"


def write_blocks(fd, blocks):
    for _ in range(blocks):
        assert os.write(fd, payload) == len(payload)
    os.fsync(fd)


def digest(path):
    with path.open("rb") as file:
        h = hashlib.sha256()
        while block := file.read(MIB):
            h.update(block)
        return h.hexdigest()


def free_bytes(path):
    stat = os.statvfs(path)
    return stat.f_bfree * stat.f_frsize


def counts(log):
    match = re.search(r"^EZTRACE A (\d+) (\d+) (\d+) (\d+)$", log.read_text(), re.MULTILINE)
    assert match, log.read_text()
    return tuple(map(int, match.groups()))


def check_file_sizes(ntfsinfo, image, name, written, allocation=None):
    flags = ["-f"] if allocation is not None else []
    info = subprocess.check_output([ntfsinfo, *flags, "-F", "/" + name, image], text=True)
    data = info.split("Dumping attribute $DATA", 1)[1]
    for key in ("Data size", "Initialized size"):
        assert re.search(rf"^\s*{key}:\s*{written} \(", data, re.MULTILINE), data
    if allocation is not None:
        match = re.search(r"^\s*Allocated size:\s*(\d+) \(", data, re.MULTILINE)
        assert match and int(match[1]) >= allocation, data


def compare_writes(args, root, enabled):
    name = "candidate" if enabled else "baseline"
    image, mount, log = new_image(args.mkntfs, root / name, 1280)
    written = 16 * MIB
    with mounted_image(args.driver, image, mount, log, enabled):
        target = mount / "sequential.bin"
        free_before = free_bytes(mount)
        with target.open("x+b", buffering=0) as file:
            write_blocks(file.fileno(), 4)
            info = os.fstat(file.fileno())
            assert info.st_size == written
            assert os.pread(file.fileno(), 16, written) == b""
            used = free_before - free_bytes(mount)
            if enabled:
                assert used > written + 256 * MIB, (used, info, log.read_text())
                # Clone the fsynced image before close so ntfsinfo never competes for its lock.
                snapshot = image.with_name("fsynced-snapshot.img")
                subprocess.run(["/bin/cp", "-c", image, snapshot], check=True)
                check_file_sizes(args.ntfsinfo, snapshot, target.name, written, written + 256 * MIB)
                snapshot.unlink()
            else:
                assert written <= used < written + 2 * MIB, used
        wait_until(lambda: written <= free_before - free_bytes(mount) < written + 2 * MIB,
                   "Close did not release unused clusters")
        assert digest(target) == hashlib.sha256(payload * 4).hexdigest()
    check_file_sizes(args.ntfsinfo, image, "sequential.bin", written)
    return counts(log)


def verify_close_after_cancel(args, root):
    image, mount, log = new_image(args.mkntfs, root / "cancel", 1280)
    written = 12 * MIB
    with mounted_image(args.driver, image, mount, log, True):
        partial = mount / "cancelled.bin"
        renamed = mount / "renamed.bin"
        free_before = free_bytes(mount)
        with partial.open("x+b", buffering=0) as file:
            write_blocks(file.fileno(), 3)
            assert free_before - free_bytes(mount) > written + 256 * MIB
            partial.rename(renamed)
            partial.write_bytes(b"other inode")
        wait_until(lambda: written <= free_before - free_bytes(mount) < written + 2 * MIB,
                   "Early close did not reclaim the renamed file's tail")
        assert partial.read_bytes() == b"other inode"
        assert digest(renamed) == hashlib.sha256(payload * 3).hexdigest()
    check_file_sizes(args.ntfsinfo, image, "renamed.bin", written)


def verify_no_space_fallback(args, root):
    image, mount, log = new_image(args.mkntfs, root / "full", 64)
    written = 16 * MIB
    with mounted_image(args.driver, image, mount, log, True):
        target = mount / "fits.bin"
        free_before = free_bytes(mount)
        with target.open("x+b", buffering=0) as file:
            write_blocks(file.fileno(), 4)
            assert os.fstat(file.fileno()).st_size == written
            assert os.pread(file.fileno(), 16, written) == b""
            assert written <= free_before - free_bytes(mount) < written + 2 * MIB
        assert digest(target) == hashlib.sha256(payload * 4).hexdigest()
    check_file_sizes(args.ntfsinfo, image, "fits.bin", written)
    assert counts(log)[1] == 0, log.read_text()


def verify_existing_and_nonsequential(args, root):
    image, mount, log = new_image(args.mkntfs, root / "other-writes", 1280)
    with mounted_image(args.driver, image, mount, log, True):
        existing = mount / "existing.bin"
        with existing.open("xb", buffering=0) as file:
            write_blocks(file.fileno(), 1)
        free_before = free_bytes(mount)
        with existing.open("ab", buffering=0) as file:
            write_blocks(file.fileno(), 3)
            assert free_before - free_bytes(mount) < 14 * MIB
        assert digest(existing) == hashlib.sha256(payload * 4).hexdigest()

        nonsequential = mount / "nonsequential.bin"
        free_before = free_bytes(mount)
        with nonsequential.open("x+b", buffering=0) as file:
            write_blocks(file.fileno(), 2)
            assert os.pwrite(file.fileno(), payload, 0) == len(payload)
            write_blocks(file.fileno(), 2)
            assert free_before - free_bytes(mount) < 18 * MIB
        assert digest(nonsequential) == hashlib.sha256(payload * 4).hexdigest()
    for name in ("existing.bin", "nonsequential.bin"):
        check_file_sizes(args.ntfsinfo, image, name, 16 * MIB)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for executable in ("driver", "mkntfs", "ntfsinfo"):
        parser.add_argument(executable, type=Path)
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Run as the logged-in user on private test images.")
    for executable in ("driver", "mkntfs", "ntfsinfo"):
        path = getattr(args, executable).resolve(strict=True)
        assert path.is_file() and os.access(path, os.X_OK)
        setattr(args, executable, path)
    root = Path(tempfile.mkdtemp(prefix="ezntfs-reserve-images-")).resolve()
    try:
        baseline = compare_writes(args, root, False)
        candidate = compare_writes(args, root, True)
        assert 0 < candidate[0] < baseline[0] and candidate[1] == baseline[1] == 0
        print(f"EOF, VDL, SHA-256 and close passed. DATA allocations: {baseline[0]} → {candidate[0]}.")
        print(f"DATA allocator time on the images: {baseline[3]/1e6:.2f} → {candidate[3]/1e6:.2f} ms.")
        verify_close_after_cancel(args, root)
        print("Early close reclaimed the reservation by inode identity after rename.")
        verify_no_space_fallback(args, root)
        print("Low space skipped speculation; the fitting write and SHA-256 passed.")
        verify_existing_and_nonsequential(args, root)
        print("Existing-file append and a new nonsequential writer used ordinary allocation.")
    finally:
        try:
            mounted = any(mount_entry(directory / "mount") for directory in root.iterdir())
        except Exception:
            mounted = True
        if mounted:
            print(f"Fixture remains mounted; preserved {root}")
        else:
            shutil.rmtree(root)


if __name__ == "__main__":
    main()
