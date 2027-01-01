#!/usr/bin/env python3
"""Build the static ezNTFS Pages artifact from one content file."""

import argparse
from datetime import date
from hashlib import sha256
from html import escape
import json
import os
from pathlib import Path
import re
from string import Template
from struct import unpack_from
from urllib.parse import quote
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "website"
SITE = "https://ixiehao.github.io/ezNTFS/"
REPO = "https://github.com/ixiehao/ezNTFS"
LANG_TAGS = {"en": "en", "zh-Hans": "zh-CN", "zh-Hant": "zh-TW", "fr": "fr", "ru": "ru", "es": "es", "ja": "ja", "ko": "ko"}
WORKFLOW = (("mount", "plug-connected"), ("copy", "copy"), ("eject", "player-eject"), ("auto-mount", "settings"))

data = json.loads((SOURCE / "content.json").read_text(encoding="utf-8"))
languages = data["languages"]
other_apps = data["otherApps"]
if set(languages) != set(LANG_TAGS) or any(
    copy.keys() != languages["en"].keys() for copy in languages.values()
):
    raise SystemExit("Website translation keys must match the English page.")
if any(copy["appDescriptions"].keys() != other_apps.keys() or not all(copy["appDescriptions"].values())
       for copy in languages.values()):
    raise SystemExit("Each other app needs a description in every language.")
if any(not set(app.get("names", {})) <= set(languages) for app in other_apps.values()):
    raise SystemExit("Localized app names must use website language codes.")
version = data["version"]
if not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit("Expected a stable release version.")
last_modified = date.fromisoformat(data["lastModified"]).isoformat()
release = f"{REPO}/releases/tag/v{version}"
assets = f"{REPO}/releases/download/v{version}"
apple_setup = data["setupPackages"]["appleSilicon"]
intel_setup = data["setupPackages"]["intel"]
if apple_setup != f"ezNTFS-{version}-Mac-AppleSilicon-Setup.zip" or intel_setup != f"ezNTFS-{version}-Mac-Intel-Monterey-Setup.zip":
    raise SystemExit("Setup filenames must match the published version and their respective Mac targets.")
download = f"{assets}/{apple_setup}"
intel_download = f"{assets}/{intel_setup}"
apple_pkg = f"{assets}/{apple_setup.removesuffix('-Setup.zip')}.pkg"
intel_pkg = f"{assets}/{intel_setup.removesuffix('-Setup.zip')}.pkg"
intel_guide_paths = {
    "en": "docs/INSTALL-INTEL.md",
    "zh-Hans": "docs/INSTALL-INTEL.zh-CN.md",
    "ja": "docs/INSTALL-INTEL.ja.md",
}
for path in intel_guide_paths.values():
    if not (ROOT / path).is_file():
        raise SystemExit(f"Missing Intel installation guide: {path}")
intel_guides = {lang: f"{REPO}/blob/main/{path}" for lang, path in intel_guide_paths.items()}
readme_paths = {
    "en": "README.md", "zh-Hans": "docs/i18n/README.zh-CN.md", "zh-Hant": "docs/i18n/README.zh-TW.md", "fr": "docs/i18n/README.fr.md",
    "ru": "docs/i18n/README.ru.md", "es": "docs/i18n/README.es.md", "ja": "docs/i18n/README.ja.md", "ko": "docs/i18n/README.ko.md",
}
for path in readme_paths.values():
    if not (ROOT / path).is_file():
        raise SystemExit(f"Missing localized README: {path}")
checksum = f"{assets}/SHA256SUMS.txt"
macfuse = f"https://github.com/macfuse/macfuse/releases/tag/macfuse-{data['macFUSE']}"
macfuse_extension = "https://github.com/macfuse/macfuse/wiki/Getting-Started#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs"
drive_help = "https://support.apple.com/en-us/101830"
privacy_doc = f"{REPO}/blob/main/docs/PRIVACY.md"
permission_guides = {
    "zh-Hans": privacy_doc + "#" + quote("将挂载服务加入完全磁盘访问权限"),
    "zh-Hant": privacy_doc + "#" + quote("将挂载服务加入完全磁盘访问权限"),
}
default_permission_guide = f"{privacy_doc}#add-the-mount-service-to-full-disk-access"
template = Template((SOURCE / "index.template.html").read_text(encoding="utf-8"))
css = (SOURCE / "styles.css").read_bytes()
stars_script = (SOURCE / "stars.js").read_bytes()
language_script = (SOURCE / "language-picker.js").read_bytes()
stars_snapshot = os.environ.get("EZNTFS_GITHUB_STARS", "")
stars_observed_at = os.environ.get("EZNTFS_GITHUB_STARS_AT", "")
if stars_snapshot and not re.fullmatch(r"[0-9]+", stars_snapshot):
    raise SystemExit("Expected a nonnegative GitHub star count.")
files = {
    ".nojekyll": b"",
    "styles.css": css,
    "stars.js": stars_script,
    "language-picker.js": language_script,
    "assets/ezntfs.svg": (ROOT / "Resources/Brand/AppIcon.svg").read_bytes(),
    "assets/Tabler-Icons-LICENSE.txt": (ROOT / "Resources/Tabler/LICENSE").read_bytes(),
}
for app in other_apps.values():
    image_path = f"assets/apps/{app['icon']}"
    files[image_path] = (SOURCE / image_path).read_bytes()
asset_key = sha256(css).hexdigest()[:12]
stars_key = sha256(stars_script).hexdigest()[:12]
language_key = sha256(language_script).hexdigest()[:12]


def inline_icon(path):
    svg = path.read_text(encoding="utf-8")
    return svg[svg.index("<svg"):].replace("<svg", '<svg aria-hidden="true" focusable="false"', 1)


def icon(name):
    return inline_icon(ROOT / "Resources/Tabler.xcassets" / f"{name}.imageset" / f"{name}.svg")


def screenshot_size(path):
    image = (SOURCE / path).read_bytes()
    if len(image) < 25 or image[:4] != b"RIFF" or image[8:16] != b"WEBPVP8L" or image[20] != 0x2f:
        raise SystemExit(f"Expected a lossless WebP screenshot: {path}")
    dimensions = unpack_from("<I", image, 21)[0]
    files[path] = image
    return (dimensions & 0x3fff) + 1, ((dimensions >> 14) & 0x3fff) + 1


def webp_size(path):
    """Read the pixel size of any WebP variant and publish it with the site."""
    image = (SOURCE / path).read_bytes()
    if len(image) < 30 or image[:4] != b"RIFF" or image[8:12] != b"WEBP":
        raise SystemExit(f"Expected a WebP image: {path}")
    kind = image[12:16]
    if kind == b"VP8X":
        width, height = int.from_bytes(image[24:27], "little") + 1, int.from_bytes(image[27:30], "little") + 1
    elif kind == b"VP8L":
        bits = unpack_from("<I", image, 21)[0]
        width, height = (bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1
    elif kind == b"VP8 ":
        width, height = unpack_from("<H", image, 26)[0] & 0x3fff, unpack_from("<H", image, 28)[0] & 0x3fff
    else:
        raise SystemExit(f"Unknown WebP chunk {kind!r} in {path}")
    files[path] = image
    return width, height


def app_url(app, lang):
    return app["site"] + app["languagePaths"].get(lang, "")


def app_name(app, lang):
    return app.get("names", {}).get(lang, app["name"])


featured_app = next(((app_id, app) for app_id, app in other_apps.items() if app.get("featured")), None)
if featured_app and not languages["en"]["featuredBanner"]:
    raise SystemExit("A featured app needs a banner sentence.")


def canonical(lang):
    return SITE + languages[lang]["directory"]


def alternate_links():
    links = [f'<link rel="alternate" hreflang="{LANG_TAGS[lang]}" href="{canonical(lang)}">'
             for lang in languages]
    return "\n  ".join(links + [f'<link rel="alternate" hreflang="x-default" href="{SITE}">'])


def language_links(lang):
    prefix = "../" if languages[lang]["directory"] else "./"
    return "\n        ".join(
        f'<a href="{prefix}{copy["directory"]}" hreflang="{LANG_TAGS[code]}" lang="{LANG_TAGS[code]}"'
        + (' aria-current="page"' if lang == code else "")
        + f'>{escape(copy["name"])}</a>'
        for code, copy in languages.items()
    )


def render(lang, copy):
    intel_guide = intel_guides.get(lang, intel_guides["en"])
    readme = f"{REPO}/blob/main/{readme_paths[lang]}"
    screenshot = f"assets/ezntfs-{lang}.webp"
    setup_screenshot = f"assets/guide/setup-{lang}.webp"
    share_image = f"assets/social/ezntfs-{lang}.png"
    screenshot_width, screenshot_height = screenshot_size(screenshot)
    setup_width, setup_height = screenshot_size(setup_screenshot)
    screenshot_bytes = len(files[screenshot]) + len(files[setup_screenshot])
    files[share_image] = (SOURCE / share_image).read_bytes()
    schema = {
        "@context": "https://schema.org",
        "@graph": [
            {
                "@type": "SoftwareApplication",
                "@id": canonical(lang) + "#software",
                "name": "ezNTFS", "description": copy["description"], "url": canonical(lang),
                "inLanguage": LANG_TAGS[lang], "softwareVersion": version, "downloadUrl": [download, intel_download],
                "operatingSystem": (f"macOS {data['minimumMacOS']}+ (Apple Silicon), "
                                    f"macOS {data['minimumIntelMacOS']}+ (Intel)"),
                "screenshot": SITE + screenshot, "applicationCategory": "UtilitiesApplication",
                "license": f"{REPO}/blob/main/LICENSE", "sameAs": REPO,
                "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
            },
            {
                "@type": "FAQPage",
                "@id": canonical(lang) + "#faq",
                "url": canonical(lang),
                "inLanguage": LANG_TAGS[lang],
                "mainEntity": [
                    {
                        "@type": "Question",
                        "name": question,
                        "acceptedAnswer": {"@type": "Answer", "text": answer},
                    }
                    for question, answer in copy["questions"]
                ],
            },
        ],
    }
    prefix = ".." if copy["directory"] else "."
    promo = ""
    if featured_app:
        featured_id, featured = featured_app
        promo = (
            '<div class="promo"><a class="wrap promo-inner" href="'
            f'{escape(app_url(featured, lang))}">'
            f'<img src="{prefix}/assets/apps/{escape(featured["icon"])}" width="26" height="26" alt="">'
            f'<span class="promo-text"><strong>{escape(copy["newAppLabel"])} · {escape(app_name(featured, lang))}</strong>'
            f'<span class="promo-banner">{escape(copy["featuredBanner"])}</span></span>'
            '<span class="promo-arrow" aria-hidden="true">→</span></a></div>'
        )
    app_cards = []
    app_markdown = []
    for app_id, app in other_apps.items():
        name = app_name(app, lang)
        url = app_url(app, lang)
        description = copy["appDescriptions"][app_id]
        image_url = f"{prefix}/assets/apps/{app['icon']}"
        featured = app.get("featured", False)
        badge = f'<span class="more-app-badge">{escape(copy["newAppLabel"])}</span>' if featured else ""
        if featured:
            shot = ""
            if app.get("shot"):
                shot_path = f"assets/apps/{app['shot']}"
                shot_width, shot_height = webp_size(shot_path)
                shot = (
                    f'<img class="more-app-shot" src="{prefix}/{escape(shot_path)}" width="{shot_width}"'
                    f' height="{shot_height}" alt="{escape(copy["featuredShotAlt"])}" loading="lazy" decoding="async">'
                )
            app_cards.append(
                '<a class="more-app-card more-app-featured" href="' + escape(url) + '">'
                '<span class="more-app-featured-copy">'
                f'<img class="more-app-icon" src="{escape(image_url)}" width="48" height="48" alt="" loading="lazy" decoding="async">'
                f'<span class="more-app-copy">{badge}<strong>{escape(name)}</strong>'
                f'<span class="more-app-desc">{escape(description)}</span></span></span>'
                f'{shot}'
                '<span class="more-app-arrow" aria-hidden="true">↗</span></a>'
            )
        else:
            app_cards.append(
                f'<a class="more-app-card" href="{escape(url)}">'
                f'<img class="more-app-icon" src="{escape(image_url)}" width="48" height="48" alt="" loading="lazy" decoding="async">'
                f'<span class="more-app-copy"><strong>{escape(name)}</strong>'
                f'<span class="more-app-desc">{escape(description)}</span></span>'
                '<span class="more-app-arrow" aria-hidden="true">↗</span></a>'
            )
        app_markdown.append(f'- [{name}]({url}) — {description}')
    if len(copy["workflow"]) != len(WORKFLOW):
        raise SystemExit(f"Expected {len(WORKFLOW)} workflow steps for {lang}.")
    workflow_steps = []
    workflow_markdown = []
    for (step, icon_name), (title, body, alt) in zip(WORKFLOW, copy["workflow"]):
        image_path = f"assets/guide/{step}-{lang}.webp"
        width, height = screenshot_size(image_path)
        screenshot_bytes += len(files[image_path])
        image_url = f"{prefix}/{image_path}"
        image = (
            f'<img class="step-shot" src="{image_url}" width="{width}" height="{height}"'
            f' alt="{escape(alt)}" loading="lazy" decoding="async">'
        )
        step_icon = f'<span class="card-icon">{icon(icon_name)}</span>'
        if step == "copy":
            copy_feature = (
                '<article class="workflow-step copy-feature" id="copy" aria-labelledby="copy-title">'
                f'<div><h2 id="copy-title">{step_icon}{escape(title)}</h2><p>{escape(body)}</p></div>'
                f'{image}</article>'
            )
            copy_markdown = [f'## {title}', "", body, "", f'![{alt}]({image_url})', ""]
            continue
        workflow_steps.append(
            f'<article class="workflow-step" id="{step}"><div><h3>{step_icon}{escape(title)}</h3>'
            f'<p>{escape(body)}</p></div>{image}</article>'
        )
        workflow_markdown.extend([f'### {title}', "", body, "", f'![{alt}]({image_url})', ""])
    if screenshot_bytes > 140 * 1024:
        raise SystemExit(f"Screenshots for {lang} total {screenshot_bytes} bytes, above the 140 KiB page budget.")
    question_html = [
        f"<details><summary>{escape(question)}</summary><p>{escape(answer)}</p></details>"
        for question, answer in copy["questions"]
    ]
    steps = list(zip(copy["installStepTitles"],
                     (step.format(fuse=data["macFUSE"]) for step in copy["installSteps"]), strict=True))
    heading_first, heading_second = copy["heading"]
    compatibility = (f"{copy['stableChip']} · macOS {data['minimumMacOS']}+ / "
                     f"Intel Mac · macOS {data['minimumIntelMacOS']}+")
    release_install = copy["releaseInstall"].format(fuse=data["macFUSE"])
    stable_app_languages = copy["stableAppLanguages"].format(version=version)
    permission_guide = permission_guides.get(lang, default_permission_guide)
    text = {key: escape(value) for key, value in copy.items() if isinstance(value, str)}
    stars_attrs = (
        f' title="{text["starCountSnapshot"]}" data-snapshot-at="{escape(stars_observed_at)}"'
        if stars_snapshot else " hidden"
    )
    stars_text = f"{int(stars_snapshot):,}" if stars_snapshot else ""
    document = template.substitute(
        **{
            **text,
            "lang": LANG_TAGS[lang], "canonical": canonical(lang),
            "prefix": prefix, "alternates": alternate_links(),
            "language_links": language_links(lang), "share_image": SITE + share_image,
            "screenshot": screenshot, "screenshot_alt": text["screenshotAlt"],
            "screenshot_width": screenshot_width, "screenshot_height": screenshot_height,
            "screenshot_label": text["screenshotLabel"].format(version=version),
            "setup_screenshot": setup_screenshot, "setup_width": setup_width, "setup_height": setup_height,
            "schema": json.dumps(schema, ensure_ascii=False).replace("<", "\\u003c"),
            "repository": REPO, "asset_key": asset_key, "version": version,
            "promo": promo, "app_cards": "\n          ".join(app_cards),
            "star_icon": inline_icon(SOURCE / "star.svg"), "stars_key": stars_key,
            "language_icon": inline_icon(SOURCE / "world.svg"), "language_key": language_key,
            "language_readme": readme,
            "stars_attrs": stars_attrs, "stars_text": stars_text,
            "requirements": text["requirements"].format(macos=data["minimumMacOS"]),
            "heading_first": escape(heading_first), "heading_second": escape(heading_second),
            "release_url": release, "download_url": download, "checksum_url": checksum,
            "apple_pkg_url": apple_pkg, "intel_pkg_url": intel_pkg,
            "macfuse_extension_url": macfuse_extension, "permission_guide_url": permission_guide,
            "drive_help_url": drive_help,
            "release_install": escape(release_install),
            "stable_app_languages": escape(stable_app_languages),
            "compatibility": escape(compatibility),
            "intel_download_url": intel_download, "intel_guide_url": intel_guide,
            "intel_requirements": text["requirements"].format(macos=data["minimumIntelMacOS"]),
            "copy_feature": copy_feature, "workflow_title": text["workflowTitle"],
            "workflow_steps": "\n        ".join(workflow_steps), "questions": "\n      ".join(question_html),
            "install_title": text["installTitle"], "sign_title": text["signTitle"],
            "macfuse_link": text["macfuseLink"],
            "macfuse_manual_title": text["macfuseManualTitle"],
            "macfuse_manual": text["macfuseManual"].format(fuse=data["macFUSE"]), "macfuse_url": macfuse,
            "install_steps": "\n            ".join(
                f"<li><strong>{escape(title)}</strong><p>{escape(step)}</p></li>" for title, step in steps
            ),
        }
    )
    markdown = [
        f'# {copy["title"]}', "", f'> {copy["description"]}', "", f'<{canonical(lang)}>',
        "", copy["intro"], "", f'[{copy["githubStars"]}]({REPO})',
        "", f'## {copy["downloadTitle"]}', "",
        f'- {copy["stableChip"]} · {copy["stableLabel"]} · v{version} · '
        f'{copy["requirements"].format(macos=data["minimumMacOS"])} · [{copy["download"]}]({download})',
        f'- Intel Mac · {copy["stableLabel"]} · v{version} · '
        f'{copy["requirements"].format(macos=data["minimumIntelMacOS"])} · [{copy["intelDownload"]}]({intel_download})',
        "", copy["downloadTrust"], "", copy["chipHint"], "", f'[{copy["intelGuide"]}]({intel_guide})',
        "", f'## {copy["release"]} · v{version}', "", f'**{copy["releaseSummary"]}**', "",
        compatibility, "", release_install, "", copy["releaseValidation"], "",
        f'[GitHub · v{version}]({release})',
        "", *copy_markdown, f'## {copy["workflowTitle"]}', "", copy["guideNote"], "",
        *workflow_markdown,
        f'## {copy["installTitle"]}', "", compatibility,
        "", *[f"{i}. **{title}**  \n   {step}" for i, (title, step) in enumerate(steps, 1)], "",
        f'![{copy["setupImageAlt"]}]({prefix}/{setup_screenshot})', "",
        f'[{copy["extensionGuide"]}]({macfuse_extension})',
        f'[{copy["permissionGuide"]}]({permission_guide})', "",
        f'### {copy["macfuseManualTitle"]}', "", copy["macfuseManual"].format(fuse=data["macFUSE"]),
        f'[{copy["macfuseLink"]}]({macfuse})', "",
        f'- [{copy["stableChip"]} · PKG]({apple_pkg})', f'- [Intel Mac · PKG]({intel_pkg})', "",
        copy["signing"], "", copy["upgrade"], "",
        f'[{copy["checksum"]}]({checksum})',
        f'## {copy["appLanguagesTitle"]}', "", stable_app_languages, "", copy["appLanguageSelection"], "",
        f'[{copy["languageReadmes"]}]({readme})', "",
        "", f'## {copy["faq"]}', "",
        *[f"**{question}**  \n{answer}\n" for question, answer in copy["questions"]],
        f'[{copy["driveHelpLink"]}]({drive_help})',
        "", f'## {copy["moreAppsTitle"]}', "",
        *app_markdown,
        f'- [{copy["allApps"]}](https://ixiehao.github.io/)',
        "", f'[{copy["donate"]}](https://ifdian.net/a/ixiehao)',
    ]
    files[copy["directory"] + "index.html"] = document.encode()
    files[copy["directory"] + "index.md"] = ("\n".join(markdown) + "\n").encode()


for lang, copy in languages.items():
    render(lang, copy)

XHTML = "http://www.w3.org/1999/xhtml"
ET.register_namespace("xhtml", XHTML)
sitemap = ET.Element("urlset", xmlns="http://www.sitemaps.org/schemas/sitemap/0.9")
sitemap_alternates = [(LANG_TAGS[lang], canonical(lang)) for lang in languages] + [("x-default", SITE)]
for lang in languages:
    entry = ET.SubElement(sitemap, "url")
    ET.SubElement(entry, "loc").text = canonical(lang)
    for hreflang, href in sitemap_alternates:
        ET.SubElement(entry, f"{{{XHTML}}}link", rel="alternate", hreflang=hreflang, href=href)
    ET.SubElement(entry, "lastmod").text = last_modified
files["sitemap.xml"] = ET.tostring(sitemap, encoding="utf-8", xml_declaration=True) + b"\n"
AI_CRAWLERS = ("GPTBot", "OAI-SearchBot", "ChatGPT-User", "ClaudeBot", "Claude-SearchBot",
               "Claude-User", "PerplexityBot", "Google-Extended", "Applebot-Extended", "CCBot")
files["robots.txt"] = (
    "# Public product pages: AI search and answer crawlers are explicitly welcome.\n"
    "# The same agents are listed in the domain-root robots.txt: https://ixiehao.github.io/robots.txt\n"
    "User-agent: *\nAllow: /\n\n"
    + "".join(f"User-agent: {bot}\nAllow: /\n\n" for bot in AI_CRAWLERS)
    + f"Sitemap: {SITE}sitemap.xml\n"
).encode()
files["llms.txt"] = (
    f'# ezNTFS\n\n> {languages["en"]["description"]}\n\n'
    + "## Pages\n\n"
    + "\n".join(f'- [{copy["name"]}]({canonical(lang)}index.md)' for lang, copy in languages.items())
    + "\n\n## Documentation\n"
    + f"\n- [Source and documentation]({REPO})\n- [Stable release for Apple silicon and Intel]({release})"
    + f"\n- [Intel Mac installation guide]({intel_guides['en']})\n"
    + f"- [Full Disk Access instructions]({default_permission_guide})\n"
    + f"- [macFUSE extension approval for Apple silicon]({macfuse_extension})\n"
    + (
        f'\n## Optional\n\n- New app from the same developer: [{featured_app[1]["name"]}]({featured_app[1]["site"]}) — '
        f'{languages["en"]["appDescriptions"][featured_app[0]]}\n'
        if featured_app else ""
    )
).encode()
verification_key = (SOURCE / "indexnow-key.txt").read_text(encoding="utf-8").strip()
if not re.fullmatch(r"[0-9a-f]{32}", verification_key):
    raise SystemExit("Invalid IndexNow verification key.")
files[f"{verification_key}.txt"] = verification_key.encode()
files["404.html"] = (
    '<!doctype html><html lang="en"><meta charset="utf-8">'
    '<meta name="viewport" content="width=device-width, initial-scale=1">'
    '<title>Page not found · ezNTFS</title>'
    f'<link rel="stylesheet" href="{SITE}styles.css"><main class="wrap questions">'
    '<h1>Page not found</h1><div><p>ページが見つかりません · 找不到页面</p><nav>'
    + "".join(f'<a href="{canonical(lang)}" lang="{LANG_TAGS[lang]}">{escape(copy["name"])}</a>'
              for lang, copy in languages.items())
    + "</nav></div></main></html>\n"
).encode()

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--output", type=Path, default=ROOT / "dist/website")
parser.add_argument("--check", action="store_true", help="Check without rewriting generated files.")
args = parser.parse_args()
existing = {p.relative_to(args.output).as_posix() for p in args.output.rglob("*") if p.is_file()}
if existing - files.keys():
    raise SystemExit(f"Unexpected site output files: {sorted(existing - files.keys())}")
for name, content in files.items():
    target = args.output / name
    if args.check:
        if not target.is_file() or target.read_bytes() != content:
            raise SystemExit(f"Missing or stale site output: {name}")
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(content)
print(f"{len(languages)} localized pages, {len(files)} publishable files.")
