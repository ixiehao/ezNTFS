#!/usr/bin/env python3
"""Regression tests for the public documentation checks and release URL updates."""

from pathlib import Path
import runpy
import tempfile
import unittest


checker = runpy.run_path(str(Path(__file__).with_name("check-public-docs.py")))
release_links = checker["release_links"]
check_document = checker["check_document"]
check_readme_download_table = checker["check_readme_download_table"]
sync_release_links = checker["sync_release_links"]
replace_document = checker["replace_document"]
REPO = checker["REPO"]
FUSE_RELEASE = checker["FUSE_RELEASE"]
DATA = {
    "version": "1.0.0",
    "macFUSE": "5.5.0",
    "setupPackages": {
        "appleSilicon": "ezNTFS-1.0.0-Mac-AppleSilicon-Setup.zip",
        "intel": "ezNTFS-1.0.0-Mac-Intel-Monterey-Setup.zip",
    },
    "minimumMacOS": "14",
    "minimumIntelMacOS": "12.7",
}


class PublicDocsTests(unittest.TestCase):
    def setUp(self):
        self.readme_links, self.guide_links = release_links(DATA)
        self.links = "\n".join(f"[download]({url})" for url in sorted(self.readme_links))
        self.links += f"\n[macFUSE]({FUSE_RELEASE}5.5.0)"

    def test_readme_manifest_matches_public_layout(self):
        paths = checker["READMES"]
        self.assertEqual(paths[0], "README.md")
        self.assertTrue(all(name.startswith("docs/i18n/README.") for name in paths[1:]))
        self.assertTrue(all((checker["ROOT"] / name).is_file() for name in paths))

    def test_stable_metadata_matches_the_two_release_platforms(self):
        self.assertIn(f"{REPO}/releases/tag/v1.0.0", self.readme_links)
        self.assertIn(f"{REPO}/releases/download/v1.0.0/ezNTFS-1.0.0-Mac-Intel-Monterey.pkg",
                      self.guide_links)

    def test_sync_is_idempotent_and_only_updates_recognized_link_targets(self):
        previous = self.links.replace("1.0.0", "0.5.13")
        unchanged = "\nVersion 0.5.13\n[other](https://example.com/v0.5.13)"
        updated = sync_release_links(previous + unchanged, self.readme_links)
        self.assertEqual(updated, self.links + unchanged)
        self.assertEqual(sync_release_links(updated, self.readme_links), updated)

    def test_sync_preserves_exact_content_and_refuses_concurrent_changes(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "README.md"
            original = "old version\r\n"
            updated = "new version\r\n"
            path.write_bytes(original.encode())
            path.chmod(0o640)
            replace_document(path, original, updated)
            self.assertEqual(path.read_bytes(), updated.encode())
            self.assertEqual(path.stat().st_mode & 0o777, 0o640)
            with self.assertRaises(SystemExit):
                replace_document(path, original, "overwritten")
            self.assertEqual(path.read_bytes(), updated.encode())
            self.assertEqual(list(path.parent.iterdir()), [path])

    def test_wrong_architecture_in_download_table(self):
        base = f"{REPO}/releases/download/v1.0.0/"
        apple = DATA["setupPackages"]["appleSilicon"]
        intel = DATA["setupPackages"]["intel"]
        table = f"| Apple | macOS 14 | [ZIP]({base}{apple}) |\n| Intel | macOS 12.7 | [ZIP]({base}{intel}) |"
        self.assertEqual(check_readme_download_table(table, DATA), [])
        swapped = table.replace(apple, "SWAP").replace(intel, apple).replace("SWAP", intel)
        self.assertEqual(len(check_readme_download_table(swapped, DATA)), 2)
        self.assertEqual(len(check_readme_download_table(table.replace("macOS 14", "macOS 15"), DATA)), 1)
        duplicate = table.replace(f"[ZIP]({base}{apple})", f"[ZIP]({base}{apple}) [extra]({base}{intel})")
        self.assertEqual(len(check_readme_download_table(duplicate, DATA)), 1)
        deceptive = table.replace(f"[ZIP]({base}{apple})", f"[ZIP](https://example.com/{apple}) {base}{apple}")
        self.assertEqual(len(check_readme_download_table(deceptive, DATA)), 1)

    def test_missing_and_stale_links_and_images(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "README.md"
            path.write_text(self.links, encoding="utf-8")
            (path.parent / "guide.md").write_text("## 将挂载服务加入完全磁盘访问权限\n", encoding="utf-8")
            content = self.links + "\n[guide](guide.md#将挂载服务加入完全磁盘访问权限)"
            self.assertEqual(check_document(path, content, self.readme_links, "5.5.0", root=path.parent), [])
            broken = content.replace("v1.0.0/", "v0.5.13/", 1).replace("#将挂载服务加入完全磁盘访问权限", "#missing")
            broken += '\n<img src="missing.webp">'
            problems = check_document(path, broken, self.readme_links, "5.5.0", root=path.parent)
            for message in ("missing release link", "unexpected release link", "missing Markdown heading", "missing or invalid local target"):
                self.assertTrue(any(problem.startswith(message) for problem in problems), problems)


    def test_local_paths_require_exact_case_and_stay_inside_repository(self):
        with tempfile.TemporaryDirectory() as folder:
            outside = Path(folder) / "outside.png"
            outside.touch()
            root = Path(folder) / "repo"
            root.mkdir()
            path = root / "README.md"
            path.write_text(self.links, encoding="utf-8")
            (root / "Screenshot.webp").touch()
            (root / "Escape.png").symlink_to(outside)
            good = self.links + '\n<img src="Screenshot.webp">'
            self.assertEqual(check_document(path, good, self.readme_links, "5.5.0", root=root), [])
            bad = good + '\n<img src="screenshot.webp"><img src="../outside.png"><img src="Escape.png">'
            problems = check_document(path, bad, self.readme_links, "5.5.0", root=root)
            self.assertEqual(len(problems), 3)
            self.assertTrue(all(problem.startswith("missing or invalid local target") for problem in problems))


if __name__ == "__main__":
    unittest.main()
