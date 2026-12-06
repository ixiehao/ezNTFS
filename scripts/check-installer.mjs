import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { runInNewContext } from "node:vm";

const installer = new URL("./installer/", import.meta.url);
const source = readFileSync(new URL("Distribution.xml.in", installer), "utf8");
const program = source.match(/<!\[CDATA\[([\s\S]*?)\]\]>/)[1].replaceAll("@MACFUSE_VERSION@", "5.5.0");
const check = source.match(/<installation-check script="([^"]+)"/)[1].replaceAll("&amp;", "&");
const path = "/Library/Filesystems/macfuse.fs";
const components = [
  path + "/Contents/Resources/mount_macfuse",
  path + "/Contents/Frameworks/MFMount.framework/Versions/A/MFMount",
  "/usr/local/lib/libfuse.2.dylib",
];
const receipt = "/Library/Application Support/ezNTFS/Driver/installed.plist";
const service = "/Library/Application Support/ezNTFS/service.plist";

const postinstall = readFileSync(new URL("postinstall", installer), "utf8");
const startup = postinstall.match(/ezntfs_start_service\(\) \{[\s\S]*?# End service startup\./)[0]
  .replaceAll("/bin/launchctl", "qa_launchctl").replaceAll("/bin/sleep", "qa_sleep");

for (const [name, failures, disabled, expected] of [
  ["starts immediately", 0, false, "0 1 0"],
  ["retries transient bootstrap failures", 2, false, "0 3 2"],
  ["preserves a disabled background service", 3, true, "0 1 0"],
  ["reports a persistent failure after bounded retries", 3, false, "1 3 2"],
]) {
  test("service " + name, () => {
    const result = spawnSync("/bin/sh", ["-c", `
attempts=0
sleeps=0
job=/fixture/local.ezntfs.mount.plist
qa_launchctl() {
    case "$1" in
        bootstrap) attempts=$((attempts + 1)); [ "$attempts" -gt "$QA_FAILURES" ] ;;
        print-disabled) [ "$QA_DISABLED" != true ] || echo '"local.ezntfs.mount" => true'; return 0 ;;
        *) exit 99 ;;
    esac
}
qa_sleep() { sleeps=$((sleeps + 1)); }
${startup}
ezntfs_start_service
result=$?
printf '%s %s %s' "$result" "$attempts" "$sleeps"
`], { encoding: "utf8", env: { ...process.env, QA_FAILURES: String(failures), QA_DISABLED: String(disabled) } });
    assert.equal(result.status, 0);
    assert.equal(result.stdout, expected);
    if (expected.startsWith("1")) assert.match(result.stderr, /5 秒.*安装包.*日志/);
  });
}

const locales = readdirSync(new URL("Resources/", installer))
  .filter((name) => name.endsWith(".lproj"))
  .map((name) => name.slice(0, -6));

for (const lang of locales) {
  const catalog = JSON.parse(execFileSync("/usr/bin/plutil", [
    "-convert", "json", "-o", "-",
    fileURLToPath(new URL("Resources/" + lang + ".lproj/Localizable.strings", installer)),
  ], { encoding: "utf8" }));

  function preflight({ files, version, unreadable = false, busy = false, architecture = "arm64", hostArm64 = 1 }) {
    const my = { result: {} };
    const system = {
      sysctl(name) {
        assert.equal(name, "hw.optional.arm64");
        return hostArm64;
      },
      files: {
        fileExistsAtPath: (name) => files.includes(name),
        plistAtPath(name) {
          assert.equal(name, path + "/Contents/Info.plist");
          if (unreadable) throw Error("Unreadable test plist");
          return version ? { CFBundleShortVersionString: version } : null;
        },
      },
      ioregistry: {
        matchingClass: () => busy ? [{
          "BSD Name": "disk4s1", Open: 1, Whole: 0, Leaf: 1,
          "Protocol Characteristics": { "Physical Interconnect Location": "External" },
        }] : [],
        parentsOf: () => [],
      },
      localizedString: (key) => catalog[key],
      log() {},
    };
    const allowed = runInNewContext(program.replaceAll("@ARCHITECTURE@", architecture) + "\n" + check, { my, system });
    return { allowed, ...my.result };
  }

  test(lang + " compatible install skips the download prompt", () => {
    assert.deepEqual(preflight({ files: [path, ...components], version: "5.5.0" }), { allowed: true });
    assert.deepEqual(preflight({
      files: [path, ...components], version: "5.5.0", architecture: "x86_64", hostArm64: null,
    }), { allowed: true });
  });

  test(lang + " rejects a package for the other architecture before checking macFUSE", () => {
    for (const [architecture, hostArm64, expected] of [["arm64", null, "x86_64"], ["x86_64", 1, "arm64"]]) {
      const outcome = preflight({ files: [], architecture, hostArm64 });
      assert.equal(outcome.allowed, false);
      assert.equal(outcome.type, "Fatal");
      assert.equal(outcome.title, catalog["architecture.title"]);
      assert(outcome.message.includes(expected));
    }
  });

  test(lang + " absent macFUSE gives the pinned official release link", () => {
    const outcome = preflight({ files: [] });
    assert.equal(outcome.allowed, false);
    assert.equal(outcome.type, "Fatal");
    assert.equal(outcome.title, catalog["macFUSE.missingTitle"]);
    assert.match(outcome.message, /https:\/\/github\.com\/macfuse\/macfuse\/releases\/tag\/macfuse-5\.5\.0/);
    assert.doesNotMatch(outcome.message, /\{[a-z]+\}/);
  });

  test(lang + " incompatible macFUSE shows both versions", () => {
    const outcome = preflight({ files: [path, ...components], version: "5.4.0" });
    assert.equal(outcome.allowed, false);
    assert.equal(outcome.title, catalog["macFUSE.incompatibleTitle"]);
    assert.match(outcome.message, /5\.4\.0/);
    assert.match(outcome.message, /5\.5\.0/);
    assert.doesNotMatch(outcome.message, /\{[a-z]+\}|https:\/\//);
  });

  test(lang + " broken macFUSE distinguishes missing components or unreadable info", () => {
    for (const outcome of [
      preflight({ files: [path, components[0]], version: "5.5.0" }),
      preflight({ files: [path, ...components], unreadable: true }),
    ]) {
      assert.equal(outcome.allowed, false);
      assert.equal(outcome.title, catalog["macFUSE.incompleteTitle"]);
    }
  });

  test(lang + " blocks upgrades until external disks have been safely ejected", () => {
    for (const installed of [receipt, service]) {
      const existingInstall = { files: [path, ...components, installed], version: "5.5.0" };
      const outcome = preflight({ ...existingInstall, busy: true });
      assert.equal(outcome.allowed, false);
      assert.equal(outcome.title, catalog["externalDisks.title"]);
      assert.deepEqual(preflight(existingInstall), { allowed: true });
    }
  });
}
