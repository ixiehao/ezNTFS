#!/usr/bin/env python3
"""Check localized public download and installation documents against the stable website release."""

import argparse
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import unicodedata
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parent.parent
REPO = "https://github.com/ixiehao/ezNTFS"
FUSE_RELEASE = "https://github.com/macfuse/macfuse/releases/tag/macfuse-"
READMES = ("README.md", *(f"docs/i18n/README.{lang}.md" for lang in (
    "zh-CN", "zh-TW", "fr", "ru", "es", "ja", "ko")))
GUIDES = ("docs/INSTALL-INTEL.md", "docs/INSTALL-INTEL.zh-CN.md", "docs/INSTALL-INTEL.ja.md")
VERSION = r"\d+\.\d+\.\d+"
LINK = re.compile(r'\]\(([^)\s]+)\)|\b(?:href|src)=["\']([^"\']+)["\']')
RELEASE_LINK = re.compile(
    rf'{re.escape(REPO)}/releases/(?:tag/v{VERSION}|download/v{VERSION}/[^\s)"\'<>]+)'
)


def release_links(data):
    version = data["version"]
    if not re.fullmatch(VERSION, version):
        raise ValueError(f"Invalid stable website version: {version}")
    packages = data["setupPackages"]
    apple = f"ezNTFS-{version}-Mac-AppleSilicon-Setup.zip"
    intel = f"ezNTFS-{version}-Mac-Intel-Monterey-Setup.zip"
    if packages != {"appleSilicon": apple, "intel": intel}:
        raise ValueError("Website setup filenames do not match the stable version and platforms")
    base = f"{REPO}/releases/download/v{version}/"
    common = {f"{REPO}/releases/tag/v{version}", base + "SHA256SUMS.txt", base + intel}
    return common | {base + apple}, common | {base + intel.removesuffix("-Setup.zip") + ".pkg"}


def anchors(path):
    """GitHub-style anchors for the plain ATX headings used by these documents."""
    result = set()
    for heading in re.findall(r"^#{1,6}\s+(.+)$", path.read_text(encoding="utf-8"), re.MULTILINE):
        slug = "".join(char for char in heading.lower() if char in " -_" or
                       unicodedata.category(char)[0] in "LNM").replace(" ", "-")
        candidate = slug
        suffix = 1
        while candidate in result:
            candidate = f"{slug}-{suffix}"
            suffix += 1
        result.add(candidate)
    return result


def local_target(document, url_path, root):
    if not url_path:
        return document
    relative = Path(unquote(url_path))
    if relative.is_absolute():
        return None
    target = document.parent
    for part in relative.parts:
        if part == "..":
            target = target.parent
        else:
            # GitHub URLs are case-sensitive even on a case-insensitive local filesystem.
            if not target.is_dir() or part not in {child.name for child in target.iterdir()}:
                return None
            target /= part
    if not target.exists() or not target.resolve().is_relative_to(root.resolve()):
        return None
    return target


def check_document(path, content, expected, fuse, root=ROOT):
    links = {markdown or html for markdown, html in LINK.findall(content)}
    releases = {url for url in links if RELEASE_LINK.fullmatch(url)}
    problems = [f"missing release link {url}" for url in sorted(expected - releases)]
    problems += [f"unexpected release link {url}" for url in sorted(releases - expected)]
    fuse_links = {url for url in links if url.startswith(FUSE_RELEASE)}
    if fuse_links != {FUSE_RELEASE + fuse}:
        problems.append(f"expected macFUSE download link for {fuse}, found {sorted(fuse_links)}")
    for link in sorted(links):
        url = urlsplit(link)
        if url.scheme or url.netloc:
            continue
        target = local_target(path, url.path, root)
        if target is None:
            problems.append(f"missing or invalid local target {link}")
        elif url.fragment and target.suffix == ".md" and unquote(url.fragment) not in anchors(target):
            problems.append(f"missing Markdown heading {link}")
    return problems


def check_readme_download_table(content, data):
    problems = []
    for platform, package_key, system_key in (("Apple", "appleSilicon", "minimumMacOS"),
                                               ("Intel", "intel", "minimumIntelMacOS")):
        rows = [line for line in content.splitlines() if line.startswith("|")
                and platform in line.split("|")[1] and REPO + "/releases/" in line]
        url = f"{REPO}/releases/download/v{data['version']}/{data['setupPackages'][package_key]}"
        minimum = rf"macOS {re.escape(data[system_key])}(?![\d.])"
        row_links = [markdown or html for markdown, html in LINK.findall(rows[0])] if len(rows) == 1 else []
        setup_links = [link for link in row_links if link.endswith("-Setup.zip")]
        if len(rows) != 1 or setup_links != [url] or not re.search(minimum, rows[0]):
            problems.append(f"{platform} download table row must match its platform, Setup ZIP and minimum macOS")
    return problems


def sync_release_links(content, expected):
    """Replace only recognized stable release URLs (no prose or dependency changes)."""
    def role(url):
        # Strip the tag version and the version in the artifact filename independently.
        url = re.sub(rf"/v{VERSION}(?=/|$)", "/vVERSION", url)
        return re.sub(rf"/ezNTFS-{VERSION}-", "/ezNTFS-VERSION-", url)

    replacements = {role(url): url for url in expected}

    def replace(match):
        url = match[1] or match[2]
        if RELEASE_LINK.fullmatch(url):
            return match[0].replace(url, replacements.get(role(url), url), 1)
        return match[0]

    return LINK.sub(replace, content)


def replace_document(path, original, updated):
    # Write a complete sibling before replacing the document, preserving its mode.
    with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", delete=False) as handle:
        pending = Path(handle.name)
        try:
            handle.write(updated.encode("utf-8"))
            handle.close()
            pending.chmod(stat.S_IMODE(path.stat().st_mode))
            if path.is_symlink() or path.read_bytes() != original.encode("utf-8"):
                raise SystemExit(f"{path}: changed during release-link sync; rerun the command")
            os.replace(pending, path)
        finally:
            pending.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sync-release-links", action="store_true",
                        help="Update recognized ezNTFS download and release URLs from website/content.json")
    args = parser.parse_args()
    data = json.loads((ROOT / "website/content.json").read_text(encoding="utf-8"))
    readme_links, guide_links = release_links(data)
    errors = []
    changes = {}
    for names, expected in ((READMES, readme_links), (GUIDES, guide_links)):
        for name in names:
            path = ROOT / name
            if not path.is_file():
                errors.append(f"{name}: missing document")
                continue
            if args.sync_release_links and path.is_symlink():
                errors.append(f"{name}: cannot sync a symbolic link")
                continue
            content = path.read_bytes().decode("utf-8")
            updated = sync_release_links(content, expected) if args.sync_release_links else content
            problems = check_document(path, updated, expected, data["macFUSE"])
            if name in READMES:
                problems.extend(check_readme_download_table(updated, data))
            errors.extend(f"{name}: {problem}" for problem in problems)
            if updated != content:
                changes[path] = (content, updated)
    if errors:
        raise SystemExit("\n".join(errors))
    if args.sync_release_links:
        for path, (original, updated) in changes.items():
            replace_document(path, original, updated)
            print(f"Updated {path.relative_to(ROOT)}")
        print(f"Updated {len(changes)} documents. Review localized version and release text separately.")
    print(f"{len(READMES)} README files and {len(GUIDES)} Intel guides: stable {data['version']} links, macFUSE links, images and local references passed.")


if __name__ == "__main__":
    main()
