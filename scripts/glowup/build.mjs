// Voltsy App Store posters. Capture and upload are both opt-in.
// The default renderer uses the committed screen captures.
//   node build.mjs --app voltsy                             # validate en-US
//   node build.mjs --app voltsy --all-locales               # validate English and German
//   node build.mjs --app voltsy --locale de-DE --frames 06-pro
//   node build.mjs --app voltsy --capture                   # regenerate before rendering
// Upload also requires --upload --version <x.y.z> and a complete set for each locale.

import fs from "node:fs";
import { parseArgs } from "node:util";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { execFileSync } from "node:child_process";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const OUT = path.join(__dirname, "out");

const { values, tokens } = parseArgs({
  strict: true, tokens: true,
  options: {
    app: { type: "string" },
    frames: { type: "string" },
    locale: { type: "string" },
    "all-locales": { type: "boolean" },
    "device-type": { type: "string" },
    capture: { type: "boolean" },
    upload: { type: "boolean" },
    version: { type: "string" },
    "no-replace": { type: "boolean" },
  },
});
const seen = new Set();
for (const token of tokens) {
  if (token.kind !== "option" || seen.has(token.name) || token.value?.trim() === "") {
    throw new Error("Provide each option once and use nonempty values.");
  }
  seen.add(token.name);
}
const APP          = values.app;
const FRAMES       = values.frames;
const LOCALE_ARG   = values.locale;
const ALL_LOCALES  = values["all-locales"];
const DEVICE_TYPE  = values["device-type"] ?? "IPHONE_67";
const DO_CAPTURE   = values.capture;
const DO_UPLOAD    = values.upload;
const UPLOAD_VER   = values.version;
const REPLACE      = !values["no-replace"];

if (APP !== "voltsy" || DEVICE_TYPE !== "IPHONE_67") {
  throw new Error("These 1290 × 2796 posters require --app voltsy and IPHONE_67.");
}
if (LOCALE_ARG && ALL_LOCALES) throw new Error("Choose either --locale or --all-locales.");

const config = JSON.parse(fs.readFileSync(path.join(__dirname, "config.json"), "utf8"))[APP];
if (!config) throw new Error(`No config for app "${APP}"`);
const APP_ID = config.appId;
if (DO_UPLOAD && process.env.ASC_APP_ID && process.env.ASC_APP_ID !== APP_ID) {
  throw new Error("ASC_APP_ID must match the configured app.");
}
if (DO_UPLOAD && !/^\d+(?:\.\d+){0,2}$/.test(UPLOAD_VER ?? "")) {
  throw new Error("--upload requires an explicit --version.");
}

// Determine which locales to process
const ALL_LOCALE_KEYS = Object.keys(config.locales || {});
let locales;
if (ALL_LOCALES) {
  locales = ALL_LOCALE_KEYS;
} else if (LOCALE_ARG) {
  locales = [LOCALE_ARG];
} else {
  locales = ["en-US"];
}

if (!locales.length || locales.some((key) => !/^[a-z]{2}-[A-Z]{2}$/.test(key) || !ALL_LOCALE_KEYS.includes(key))) {
  throw new Error("Choose a supported locale before rendering.");
}
if (FRAMES && (DO_UPLOAD || FRAMES.split(",").some((id) => !config.frames.some((f) => f.id === id.trim())))) {
  throw new Error("Use existing frame IDs for previews only. Upload requires a fresh complete render.");
}

const selected = new Set(FRAMES?.split(",").map((id) => id.trim()) ?? config.frames.map((f) => f.id));
const expected = [...selected].map((id) => id + ".png").sort();
if (DO_UPLOAD && expected.length !== 6) throw new Error("Upload requires all six posters.");

const run = (cmd, cmdArgs, opts = {}) => {
  console.log(`\n$ ${cmd} ${cmdArgs.join(" ")}`);
  return execFileSync(cmd, cmdArgs, { stdio: "inherit", cwd: __dirname, ...opts });
};

// ── state guard for upload ────────────────────────────────────────────────────
function editableVersionID(appId, version) {
  const response = execFileSync("asc", [
    "versions", "list", "--app", appId, "--version", version,
    "--platform", "IOS", "--output", "json",
  ]);
  const { data } = JSON.parse(response.toString());
  const entry = data?.[0];
  const info = entry?.attributes;
  if (data?.length !== 1 || entry?.type !== "appStoreVersions" || !entry.id ||
      info?.platform !== "IOS" || info.versionString !== version ||
      !["PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED"].includes(info.appStoreState)) {
    throw new Error("Expected one editable iOS version for this app.");
  }
  return entry.id;
}

// ── Stage A: capture ──────────────────────────────────────────────────────────
if (DO_CAPTURE) {
  console.log("== Stage A: capture native screens ==");
  run("node", ["capture.mjs"]);
} else {
  console.log("== Stage A: capture SKIPPED (using committed ./screens) ==");
}

// Stage B/C: render each locale directly into its own clean set.
if (fs.lstatSync(OUT, { throwIfNoEntry: false })?.isSymbolicLink()) {
  throw new Error("Use a local output directory for staging.");
}
fs.mkdirSync(OUT, { recursive: true });
// The CLI scans all children. A separate directory per run keeps validated files isolated.
const ascRoot = fs.mkdtempSync(path.join(OUT, "asc-"));
for (const locale of locales) {
  const compArgs = ["compositor.mjs", "--app", APP, "--locale", locale, "--stage", path.basename(ascRoot)];
  if (FRAMES) compArgs.push("--frames", FRAMES);
  run("node", compArgs);
}

// ── Stage D: validate each locale ────────────────────────────────────────────
console.log("\n== Stage D: validate (asc preflight) ==");
for (const locale of locales) {
  const ascDir = path.join(ascRoot, locale);
  const files = fs.readdirSync(ascDir, { withFileTypes: true });
  const names = files.map((item) => item.name).sort();
  if (!files.every((item) => item.isFile()) || names.length !== expected.length ||
      names.some((name, i) => name !== expected[i])) {
    throw new Error("Unexpected screenshots staged for " + locale);
  }
  run("asc", ["screenshots", "validate", "--path", ascDir, "--device-type", DEVICE_TYPE, "--output", "table"]);
}

// ── Stage E: upload (state-gated, opt-in) ────────────────────────────────────
if (DO_UPLOAD) {
  console.log("\n== Stage E: upload to App Store Connect ==");
  const versionId = editableVersionID(APP_ID, UPLOAD_VER);
  const upArgs = [
    "screenshots", "upload", "--app", APP_ID, "--version-id", versionId,
    "--platform", "IOS", "--device-type", DEVICE_TYPE, "--path", ascRoot,
  ];
  if (REPLACE) upArgs.push("--replace");
  run("asc", upArgs);
  console.log(`\nUploaded ${locales.length} locale(s) to ${APP_ID} v${UPLOAD_VER} (${DEVICE_TYPE}).`);
} else {
  console.log("\n== Stage E: upload SKIPPED (pass --upload --version <x.y.z>) ==");
}

console.log(`\nDone. Posters staged in ${ascRoot}/`);
