import { execFileSync } from "node:child_process";
import { mkdtemp, readFile, rename, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium } from "playwright";

const root = fileURLToPath(new URL("../", import.meta.url));
const setupOnly = process.argv.includes("--setup-only");
const site = JSON.parse(await readFile(join(root, "website/content.json"), "utf8"));
const guide = join(root, "website/assets/guide");
const settings = await readFile(join(root, "Resources/Tabler.xcassets/settings.imageset/settings.svg"), "utf8");
const appIcon = (await readFile(join(root, "Resources/Brand/AppIcon.svg"))).toString("base64");
const escape = (text) => text.replace(/[&<>]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;" }[c]));

const styles = `
* { box-sizing: border-box; }
body { margin: 0; font: 16px/1.35 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; color: #15213d; }
main { width: 512px; padding: 1px; }
.panel { padding: 22px 26px; background: #fff; border: 1px solid #dbe3f1; border-radius: 18px; }
header { display: flex; align-items: center; gap: 12px; font-size: 19px; font-weight: 730; }
.badge { width: 36px; height: 36px; display: grid; place-items: center; flex: none; border-radius: 10px; background: #eaf1ff; color: #1248bc; }
.badge svg { width: 20px; height: 20px; }
.rows { margin-top: 14px; }
.row { display: flex; align-items: center; justify-content: space-between; gap: 16px; padding: 12px 0; }
.row + .row { border-top: 1px solid #e1e8f4; }
strong { font-weight: 670; }
small { display: block; margin-top: 3px; font-size: 14px; color: #4b5871; }
.switch { width: 38px; height: 22px; border-radius: 12px; background: #1248bc; padding: 3px; flex: none; display: flex; justify-content: end; }
.switch::after { content: ""; width: 16px; height: 16px; border-radius: 50%; background: white; }
.status { display: flex; gap: 12px; align-items: center; }
.status::before { content: "!"; display: grid; place-items: center; width: 21px; height: 21px; border-radius: 50%; background: #fff2df; color: #86500a; font-size: 14px; font-weight: 750; flex: none; }
.row > small { flex-shrink: 0; }
.action { background: #1248bc; color: #fff; padding: 9px 13px; font-size: 15px; font-weight: 660; border-radius: 8px; display: table; margin: 12px 0 0 auto; text-align: center; }
`;

const temporary = await mkdtemp(join(tmpdir(), "ezntfs-guide-art-"));
let browser;
try {
  browser = await chromium.launch();
  const page = await browser.newPage({viewport: {width: 512, height: 600}, deviceScaleFactor: 2});
  const outputs = [];
  for (const [locale, {setupService}] of Object.entries(site.languages)) {
    const strings = JSON.parse(execFileSync("/usr/bin/plutil", [
      "-convert", "json", "-o", "-", join(root, "Sources/EzNTFSApp/Resources", locale + ".lproj/Localizable.strings"),
    ]));
    const label = (key) => escape(strings[key]);
    const toggle = (title, hint) =>
      `<div class="row"><div><strong>${title}</strong><small>${hint}</small></div><span class="switch"></span></div>`;
    const state = (title, hint = "") =>
      `<div class="row"><div class="status"><div><strong>${title}</strong>${hint ? `<small>${hint}</small>` : ""}</div></div><small>${label("health.missing")}</small></div>`;
    const panels = {
      "auto-mount": `<header><span class="badge">${settings.slice(settings.indexOf("<svg"))}</span>${label("settings.title")}</header>
        <div class="rows">${toggle(label("settings.autoMount"), label("settings.autoMountHint"))}
          ${toggle(label("settings.diskAutoMount"), "Demo Archive")}</div>`,
      setup: `<header><img width="36" height="36" src="data:image/svg+xml;base64,${appIcon}">${label("health.title")}</header>
        <div class="rows">${state("macFUSE")}${state("NTFS-3G")}
          ${state(escape(setupService.name), escape(setupService.bundled))}</div>
        <span class="action">${label("health.install")}</span>`,
    };
    for (const [type, markup] of Object.entries(panels)) {
      if (setupOnly && type !== "setup") continue;
      const name = `${type}-${locale}`;
      const png = join(temporary, name + ".png");
      const webp = join(temporary, name + ".webp");
      await page.setContent(`<!doctype html><html lang="${locale}"><meta charset="utf-8"><style>${styles}</style><main><div class="panel">${markup}</div></main></html>`);
      await page.evaluate(() => document.fonts.ready);
      await page.locator("main").screenshot({path: png, omitBackground: true});
      execFileSync("cwebp", ["-quiet", "-lossless", "-z", "9", "-metadata", "none", png, "-o", webp]);
      outputs.push([webp, join(guide, name + ".webp")]);
    }
  }
  for (const [input, output] of outputs) await rename(input, output);
} finally {
  await browser?.close();
  await rm(temporary, {recursive: true, force: true});
}
