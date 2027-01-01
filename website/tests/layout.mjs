import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFile } from "node:fs/promises";
import { extname, resolve, sep } from "node:path";
import { fileURLToPath } from "node:url";
import { chromium, webkit } from "playwright";

const directory = process.env.EZNTFS_WEBSITE_TEST_DIR
  ? resolve(process.env.EZNTFS_WEBSITE_TEST_DIR)
  : fileURLToPath(new URL("../../dist/website/", import.meta.url));
const types = { ".html": "text/html; charset=utf-8", ".css": "text/css", ".js": "text/javascript", ".svg": "image/svg+xml", ".png": "image/png", ".webp": "image/webp" };
const server = createServer(async (request, response) => {
  try {
    const requestPath = new URL(request.url, "http://localhost").pathname;
    const sitePath = decodeURIComponent(requestPath.replace(/^\/ezNTFS\//, ""));
    const file = resolve(directory, sitePath.endsWith("/") || !sitePath ? sitePath + "index.html" : sitePath);
    assert(requestPath.startsWith("/ezNTFS/") && file.startsWith(resolve(directory) + sep));
    const content = await readFile(file);
    response.writeHead(200, { "Content-Type": types[extname(file)] || "application/octet-stream" });
    response.end(content);
  } catch {
    response.writeHead(404).end();
  }
});
await new Promise((done) => server.listen(0, "127.0.0.1", done));
const base = "http://127.0.0.1:" + server.address().port + "/ezNTFS/";
const site = "https://ixiehao.github.io/ezNTFS/";
const { languages, otherApps } = JSON.parse(await readFile(new URL("../content.json", import.meta.url), "utf8"));
const chineseTags = { "zh-Hans": "zh-CN", "zh-Hant": "zh-TW" };
const locales = Object.entries(languages).map(([code, { directory }]) => [directory, chineseTags[code] ?? code, code]);
const intelGuides = {
  en: "INSTALL-INTEL.md",
  "zh-CN": "INSTALL-INTEL.zh-CN.md",
  ja: "INSTALL-INTEL.ja.md",
};
const alternatePages = Object.fromEntries(locales.map(([path, locale]) => [locale, site + path]));
alternatePages["x-default"] = site;
const browserTypes = { chromium, webkit };
const starsAPI = "https://api.github.com/repos/ixiehao/ezNTFS";
const starsSnapshot = /^https:\/\/raw\.githubusercontent\.com\/ixiehao\/ezNTFS\/website-data\/stars\.json\?v=/;
const repository = "https://github.com/ixiehao/ezNTFS";

async function checkLiveStars(browser) {
  const page = await browser.newPage();
  try {
    const started = Date.now() + 60_000;
    await page.clock.install({ time: new Date(started) });
    let count = 301;
    let status = 200;
    let apiRequests = 0;
    let snapshot = { stargazers_count: 309, sampled_at: new Date(started - 60_000).toISOString() };
    await page.route(starsAPI, (route) => {
      apiRequests += 1;
      return route.fulfill({ status, headers: { "retry-after": "600" }, json: { stargazers_count: count } });
    });
    await page.route(starsSnapshot, (route) => snapshot
      ? route.fulfill({ json: snapshot })
      : route.abort("internetdisconnected"));
    await page.goto(base + "zh/");
    const displayed = page.locator(".stars-count");
    await page.waitForFunction(() => document.querySelector(".stars-count").textContent === "301");
    assert.equal(await displayed.getAttribute("title"), null);

    count = 315;
    await page.clock.fastForward(120_000);
    await page.waitForFunction(() => document.querySelector(".stars-count").textContent === "315");

    status = 403;
    const stale = page.waitForResponse((response) => starsSnapshot.test(response.url()));
    await page.clock.fastForward(120_000);
    await stale;
    assert.equal(await displayed.textContent(), "315");

    snapshot = { stargazers_count: 321, sampled_at: new Date(started + 350_000).toISOString() };
    await page.clock.fastForward(120_000);
    await page.waitForFunction(() => document.querySelector(".stars-count").textContent === "321");
    assert.equal(apiRequests, 3);
    assert.equal(await displayed.getAttribute("title"), languages["zh-Hans"].starCountSnapshot);

    snapshot = null;
    const offline = page.waitForEvent("requestfailed", (request) => starsSnapshot.test(request.url()));
    await page.clock.fastForward(120_000);
    await offline;
    assert.equal(await displayed.textContent(), "321");
    assert.equal(await page.locator(".repo-stars").getAttribute("href"), repository);
  } finally {
    await page.close();
  }
}

async function checkLanguageDismissal(browser) {
  const page = await browser.newPage();
  try {
    await page.route(starsAPI, (route) => route.abort());
    await page.goto(base);
    const trigger = page.locator(".language-picker summary");
    const links = page.locator("#language-links");
    await trigger.press("ArrowDown");
    assert(await links.isVisible());
    assert.equal(await page.evaluate(() => document.activeElement.getAttribute("hreflang")), "en");
    await page.keyboard.press("ArrowDown");
    assert.equal(await page.evaluate(() => document.activeElement.getAttribute("hreflang")), "zh-CN");
    await page.keyboard.press("Escape");
    assert(!(await links.isVisible()));
    assert(await trigger.evaluate((item) => item === document.activeElement));
    await trigger.click();
    assert(await links.isVisible());
    await page.locator("h1").click();
    assert(!(await links.isVisible()));
  } finally {
    await page.close();
  }
}

try {
  for (const name of (process.env.EZNTFS_BROWSERS ?? "chromium,webkit").split(",")) {
    const browser = await browserTypes[name].launch();
    try {
      await checkLiveStars(browser);
      await checkLanguageDismissal(browser);
      for (const [path, locale, contentLanguage] of locales) {
        for (const width of [320, 768, 1440]) {
          const smallPhone = width === 320;
          const page = await browser.newPage({
            viewport: { width, height: smallPhone ? 568 : 1000 },
            isMobile: smallPhone,
            hasTouch: smallPhone,
            javaScriptEnabled: false,
          });
          try {
            assert.equal((await page.goto(base + path)).status(), 200);
            assert.equal(await page.locator("html").getAttribute("lang"), locale);
            assert.equal(await page.locator("link[rel=canonical]").getAttribute("href"), site + path);
            assert.deepEqual(
              await page.locator('link[rel="alternate"][hreflang]').evaluateAll((links) =>
                Object.fromEntries(links.map((link) => [link.hreflang, link.href]))),
              alternatePages,
            );
            const languageMenu = page.locator("#language-links");
            const languageButton = page.locator(".language-picker summary");
            assert.equal(await languageButton.getAttribute("aria-label"), languages[contentLanguage].language);
            assert(!(await languageMenu.isVisible()));
            assert.equal(await languageMenu.locator('[aria-current="page"]').getAttribute("hreflang"), locale);
            assert.deepEqual(await languageMenu.locator("a").evaluateAll((links) => links.map((link) => [link.hreflang, link.lang, new URL(link.href).pathname, link.textContent])),
              locales.map(([directory, tag, code]) => [tag, tag, `/ezNTFS/${directory}`, languages[code].name]));
            assert(await page.locator("h1").isVisible());
            const featuredEntry = Object.entries(otherApps).find(([, app]) => app.featured);
            if (featuredEntry) {
              const [featuredId, featured] = featuredEntry;
              const promo = page.locator(".promo");
              assert(await promo.isVisible());
              const promoLink = promo.locator("a.promo-inner");
              assert.equal(await promoLink.getAttribute("href"), featured.site + (featured.languagePaths?.[contentLanguage] ?? ""));
              assert.equal(await promoLink.locator("strong").textContent(),
                `${languages[contentLanguage].newAppLabel} · ${featured.names?.[contentLanguage] ?? featured.name}`);
              assert.equal(await promoLink.locator("img").evaluate((img) => new URL(img.src).pathname),
                `/ezNTFS/assets/apps/${featured.icon}`);
              const banner = promoLink.locator(".promo-banner");
              assert.equal(await banner.textContent(), languages[contentLanguage].featuredBanner);
              assert.equal(await banner.isVisible(), !smallPhone);
              const promoBox = await promo.boundingBox();
              const headerBox = await page.locator("body > header").boundingBox();
              assert(promoBox.y >= headerBox.y + headerBox.height - 1, "the promo clears the header");
              assert(promoBox.height <= 56, `the promo is ${promoBox.height}px tall`);
            }
            const starLink = page.locator(".hero .repo-stars");
            assert.equal(await starLink.getAttribute("href"), repository);
            assert.equal(await starLink.locator('svg[aria-hidden="true"]').count(), 1);
            assert.equal(await page.locator(".workflow article").count(), 4);
            const copyFeature = page.locator("#workflow > #copy:first-child");
            const [copyTitle, copyDescription] = languages[contentLanguage].workflow[1];
            assert.equal((await copyFeature.getByRole("heading", { level: 2 }).textContent()).trim(), copyTitle);
            assert.equal(await copyFeature.locator("p").textContent(), copyDescription);
            assert.equal(await page.locator(".installation li").count(), 3);
            assert.deepEqual(await page.locator(".install-steps strong").allTextContents(), languages[contentLanguage].installStepTitles);
            assert(await page.locator(".install-help .depend-install summary").isVisible());
            const moreApps = page.locator(".more-apps");
            assert.equal(await moreApps.locator("h2").textContent(), languages[contentLanguage].moreAppsTitle);
            const appCards = moreApps.locator(".more-app-card");
            assert.equal(await appCards.count(), Object.keys(otherApps).length);
            for (const [index, [appId, app]] of Object.entries(otherApps).entries()) {
              const card = appCards.nth(index);
              assert.equal(await card.getAttribute("href"), app.site + (app.languagePaths[contentLanguage] ?? ""));
              assert.equal(await card.locator("strong").textContent(), app.names?.[contentLanguage] ?? app.name);
              assert.equal(await card.locator(".more-app-desc").textContent(), languages[contentLanguage].appDescriptions[appId]);
              assert.equal(await card.locator(".more-app-icon").evaluate((img) => new URL(img.src).pathname), `/ezNTFS/assets/apps/${app.icon}`);
              if (app.featured) {
                assert(await card.evaluate((node) => node.classList.contains("more-app-featured")));
                const badge = card.locator(".more-app-badge");
                assert.equal(await badge.textContent(), languages[contentLanguage].newAppLabel);
                assert(await badge.isVisible());
                const [cardBox, sectionBox] = await Promise.all([card.boundingBox(), moreApps.boundingBox()]);
                assert(cardBox.width > sectionBox.width * 0.75, "the featured app card spans the apps section");
                if (app.shot) {
                  const shot = card.locator(".more-app-shot");
                  assert.equal(await shot.evaluate((img) => new URL(img.src).pathname), `/ezNTFS/assets/apps/${app.shot}`);
                  assert.equal(await shot.getAttribute("alt"), languages[contentLanguage].featuredShotAlt);
                  assert.equal(await shot.getAttribute("loading"), "lazy");
                  assert.equal(await card.locator("img").count(), 2);
                }
              } else {
                assert.equal(await card.locator(".more-app-badge").count(), 0);
                assert.equal(await card.locator("img").count(), 1);
              }
            }
            assert.equal(await moreApps.locator(".more-apps-link").getAttribute("href"), "https://ixiehao.github.io/");
            if (smallPhone) {
              await page.evaluate(() => document.fonts.ready);
              const downloads = await page.locator("#download .download-card").evaluateAll((links) =>
                links.map((link) => link.getBoundingClientRect().bottom));
              assert.equal(downloads.length, 2);
              assert(downloads.every((bottom) => bottom <= 568),
                `${name} ${locale} download buttons end at ${downloads.join(", ")}px, expected 568px or less`);
            }
            await page.locator('.section-links a[href="#download"]').click();
            assert.equal(page.url(), base + path + "#download");
            assert.equal(await page.locator(".hero #download .download-card").count(), 2);
            const downloadTrust = page.locator("#download .download-trust");
            assert(await downloadTrust.isVisible());
            assert.equal(await downloadTrust.textContent(), languages[contentLanguage].downloadTrust);
            const apple = page.locator("[data-download]");
            assert(await apple.isVisible());
            assert.match(await apple.textContent(), /macOS 14\b/);
            const zip = await apple.getAttribute("href");
            const stable = zip.match(/^https:\/\/github\.com\/ixiehao\/ezNTFS\/releases\/download\/v([\d.]+)\/ezNTFS-\1-Mac-AppleSilicon-Setup\.zip$/);
            assert(stable);
            const structured = JSON.parse(await page.locator('script[type="application/ld+json"]').textContent());
            const graph = structured["@graph"] ?? [structured];
            const app = graph.find((node) => node["@type"] === "SoftwareApplication");
            assert(app, "the page publishes a SoftwareApplication node");
            const faqNode = graph.find((node) => node["@type"] === "FAQPage");
            assert(faqNode && faqNode.mainEntity.length > 0, "the page publishes a FAQPage node");
            assert.equal(faqNode.mainEntity.length, await page.locator("#faq details").count());
            const questions = languages[contentLanguage].questions;
            assert.deepEqual(faqNode.mainEntity.map((entry) => [entry.name, entry.acceptedAnswer.text]), questions);
            assert.deepEqual(await page.locator("#faq details summary").allTextContents(),
              questions.map(([question]) => question));
            assert.deepEqual(await page.locator("#faq details p").allTextContents(),
              questions.map(([, answer]) => answer));
            assert.match(questions[2][1], /SHA-256/);
            for (const entry of faqNode.mainEntity) {
              assert.equal(entry["@type"], "Question");
              assert(entry.name.trim());
              assert.equal(entry.acceptedAnswer["@type"], "Answer");
              assert(entry.acceptedAnswer.text.trim());
            }
            const intel = page.locator("[data-intel-download]");
            assert(await intel.isVisible());
            assert.match(await intel.textContent(), /Intel Mac.*macOS 12\.7\b/);
            const baseURL = `https://github.com/ixiehao/ezNTFS/releases`;
            const version = stable[1];
            assert.equal(await intel.getAttribute("href"),
              `${baseURL}/download/v${version}/ezNTFS-${version}-Mac-Intel-Monterey-Setup.zip`);
            const notes = page.locator("#download details#release-notes");
            const notesToggle = notes.locator("summary");
            const notesBody = notes.locator(".release-notes-content");
            const notesRelease = notes.locator('a[href*="/releases/tag/"]');
            assert(await notesToggle.isVisible());
            assert.equal(await notes.getAttribute("open"), null);
            assert(!(await notesBody.isVisible()));
            assert(!(await notesRelease.isVisible()));
            await notesToggle.press("Enter");
            assert(await notesBody.isVisible());
            assert.equal(await notesBody.locator("strong").textContent(), languages[contentLanguage].releaseSummary);
            const notesText = await notesBody.textContent();
            for (const [language, copy] of Object.entries(languages)) {
              assert.equal(notesText.includes(copy.releaseSummary), language === contentLanguage);
            }
            assert(await notesRelease.isVisible());
            assert.equal(await notesRelease.getAttribute("href"), `${baseURL}/tag/v${version}`);
            const appLanguages = page.locator("#app-languages");
            assert.deepEqual(await appLanguages.locator("p").allTextContents(), [
              languages[contentLanguage].stableAppLanguages.replace("{version}", version),
              languages[contentLanguage].appLanguageSelection,
            ]);
            assert.equal(await appLanguages.locator("a").getAttribute("href"),
              `${repository}/blob/main/${locale === "en" ? "README.md" : `docs/i18n/README.${locale}.md`}`);
            assert(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth <= 1));
            await notesToggle.click();
            assert(!(await notesBody.isVisible()));
            assert.deepEqual(app.downloadUrl, [zip, await intel.getAttribute("href")]);
            assert.equal(app.softwareVersion, version);
            assert.match(app.operatingSystem, /macOS 14.*Apple Silicon/);
            assert.match(app.operatingSystem, /macOS 12\.7.*Intel/);
            const installGuide = page.locator('.installation a[href*="/docs/INSTALL-INTEL"]');
            assert(await installGuide.isVisible());
            assert.equal(await installGuide.getAttribute("href"),
              `${repository}/blob/main/docs/${intelGuides[locale] ?? intelGuides.en}`);
            const extensionGuide = page.locator('.installation a[href*="macfuse/wiki/Getting-Started#"]');
            assert(await extensionGuide.isVisible());
            assert.equal(await extensionGuide.textContent(), languages[contentLanguage].extensionGuide);
            assert.match(await extensionGuide.getAttribute("href"), /#enabling-support-for-third-party-kernel-extensions-apple-silicon-macs$/);
            const permissionGuide = page.locator('.installation a[href*="/docs/PRIVACY.md#"]');
            assert(await permissionGuide.isVisible());
            assert.equal(await permissionGuide.textContent(), languages[contentLanguage].permissionGuide);
            for (const [step, parent] of [
              ["mount", "#mount"], ["copy", "#copy"], ["eject", "#eject"],
              ["auto-mount", "#auto-mount"], ["setup", ".install-aside"],
            ]) {
              const screenshot = page.locator(`${parent} > img.step-shot[src$="/guide/${step}-${contentLanguage}.webp"]`);
              await screenshot.scrollIntoViewIfNeeded();
              await screenshot.evaluate((img) => img.decode());
              assert(await screenshot.evaluate((img) => img.width > 0 && img.naturalWidth === Number(img.getAttribute("width")) && img.naturalHeight === Number(img.getAttribute("height"))));
              assert(await screenshot.getAttribute("alt"));
              assert(await screenshot.evaluate((img) => !img.closest("a") && getComputedStyle(img).borderStyle === "none"));
            }
            const description = await page.locator('meta[name="description"]').getAttribute("content");
            assert.match(description, /NTFS/);
            assert.equal(await page.title(), languages[contentLanguage].title);
            assert.equal(description, languages[contentLanguage].description);
            assert.equal(await page.locator("h1").count(), 1);
            assert.equal((await page.locator("h1").textContent()).trim(), languages[contentLanguage].heading.join(" "));
            assert.equal(await page.locator(".intro").textContent(), languages[contentLanguage].intro);
            if (locale === "en") {
              assert.match(await page.title(), /Free NTFS for Mac.*Write to Read-Only Drives/);
              assert.match(description, /read-only on Mac.*Finder without reformatting/);
            }
            if (locale === "zh-CN") {
              assert.match(await page.locator("h1").textContent(), /Mac 上 NTFS 硬盘\s+只能读不能写？/);
              assert.match(description, /拷不进去.*访达直接读写 NTFS，无需格式化/);
            }
            assert.equal(await page.locator('meta[property="og:title"]').getAttribute("content"), await page.title());
            assert.equal(await page.locator('meta[property="og:description"]').getAttribute("content"), description);
            assert.equal(await page.locator('meta[name="twitter:title"]').getAttribute("content"), await page.title());
            assert.equal(await page.locator('meta[name="twitter:description"]').getAttribute("content"), description);
            const driveHelp = page.locator('#faq a[href="https://support.apple.com/en-us/101830"]');
            assert.equal(await driveHelp.textContent(), languages[contentLanguage].driveHelpLink);
            assert(await driveHelp.isVisible());
            const shareImage = `assets/social/ezntfs-${contentLanguage}.png`;
            assert.equal(await page.locator('meta[property="og:image"]').getAttribute("content"), site + shareImage);
            assert.equal(await page.locator('meta[property="og:image:type"]').getAttribute("content"), "image/png");
            assert.equal(await page.locator('meta[property="og:image:width"]').getAttribute("content"), "1200");
            assert.equal(await page.locator('meta[property="og:image:height"]').getAttribute("content"), "630");
            assert.equal(await page.locator('meta[name="twitter:image"]').getAttribute("content"), site + shareImage);
            assert.equal(await page.locator('meta[property="og:image:alt"]').getAttribute("content"),
              languages[contentLanguage].shareImageAlt);
            assert.equal(app.screenshot, `${site}assets/ezntfs-${contentLanguage}.webp`);
            if (width === 1440) {
              const share = await page.request.get(base + shareImage);
              assert.equal(share.headers()["content-type"], "image/png");
              const png = await share.body();
              assert.equal(png.readUInt32BE(16), 1200);
              assert.equal(png.readUInt32BE(20), 630);
              const markdown = await (await page.request.get(base + path + "index.md")).text();
              assert(markdown.startsWith(`# ${languages[contentLanguage].title}\n`));
              assert(markdown.includes(`> ${description}\n`));
              assert(markdown.includes(`<${site + path}>`));
              assert(markdown.includes(questions[2][0]) && markdown.includes(questions[2][1]));
              assert(markdown.includes(`[${languages[contentLanguage].driveHelpLink}](https://support.apple.com/en-us/101830)`));
              if (locale === "en") {
                const llms = await (await page.request.get(base + "llms.txt")).text();
                assert(llms.includes(`> ${description}\n`));
                assert(llms.includes("## Pages") && llms.includes("## Documentation"));
                assert(llms.includes("## Optional") === Object.values(otherApps).some((entry) => entry.featured));
                assert(locales.every(([directory]) => llms.includes(`${site + directory}index.md`)));
              }
            }
            assert.equal(app.description, description);
            assert.equal(app.inLanguage, locale);
            assert.equal(app.url, site + path);
            assert.equal(app.sameAs, "https://github.com/ixiehao/ezNTFS");
            const metrics = await page.evaluate(() => ({
              overflow: document.documentElement.scrollWidth - innerWidth,
              photo: document.querySelector(".app-preview img").naturalWidth,
              css: getComputedStyle(document.querySelector(".hero-inner")).display,
            }));
            assert(metrics.overflow <= 1, name + " " + locale + " at " + width + "px overflows");
            assert(metrics.photo > 0);
            assert.equal(await page.locator(".app-preview > img").count(), 1);
            assert.equal(metrics.css, "grid");
            await moreApps.locator("h2").scrollIntoViewIfNeeded();
            for (const image of await appCards.locator("img").all()) {
              await image.scrollIntoViewIfNeeded();
              await image.evaluate((img) => img.decode());
            }
            const featureShot = appCards.locator(".more-app-shot");
            if (await featureShot.count()) {
              assert(await featureShot.evaluate((img) => img.naturalWidth > 0 && img.naturalWidth === Number(img.getAttribute("width")) && img.naturalHeight === Number(img.getAttribute("height"))),
                "the featured screenshot keeps its declared pixel size");
            }
            const dependency = page.locator(".depend-install");
            const macfuseLink = dependency.locator('a[href*="/macfuse/releases/tag/"]');
            assert(!(await macfuseLink.isVisible()));
            await dependency.locator("summary").press("Enter");
            assert(await macfuseLink.isVisible());
            assert.match(await macfuseLink.getAttribute("href"), /^https:\/\/github\.com\/macfuse\/macfuse\/releases\/tag\/macfuse-[\d.]+$/);
            const pkgLinks = dependency.locator('a[href$=".pkg"]');
            assert.equal(await pkgLinks.count(), 2);
            assert.deepEqual(await pkgLinks.evaluateAll((links) => links.map((link) => link.getAttribute("href"))), [
              zip.replace("-Setup.zip", ".pkg"),
              (await intel.getAttribute("href")).replace("-Setup.zip", ".pkg"),
            ]);
            for (const link of await pkgLinks.all()) assert(await link.isVisible());
            assert(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth <= 1));
            const faq = page.locator("#faq details").first();
            await faq.locator("summary").press("Enter");
            assert(await faq.locator("p").isVisible());
            if (process.env.EZNTFS_SCREENSHOT && name === "chromium" && locale === "en" && width === 1440) {
              await page.screenshot({ path: process.env.EZNTFS_SCREENSHOT, fullPage: true });
            }
            await languageButton.press("Enter");
            assert(await languageMenu.isVisible());
            assert(await languageMenu.evaluate((menu) => {
              const { left, right } = menu.getBoundingClientRect();
              return left >= 0 && right <= innerWidth;
            }));
            await languageMenu.locator(`a[hreflang="${locale === "en" ? "zh-TW" : "en"}"]`).click();
            assert.equal(page.url(), base + (locale === "en" ? "zh-tw/" : ""));
            console.log(name + " · " + locale + " · " + width + "px");
          } finally {
            await page.close();
          }
        }
      }
    } finally {
      await browser.close();
    }
  }
} finally {
  server.close();
}
