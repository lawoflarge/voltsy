import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { spawnSync } from "node:child_process";

// These are the only executables on the fixture PATH. No Apple calls or simulator.
const fakeRenderer = `
const fs = require("node:fs");
const args = process.argv.slice(2);
if (args[0] !== "compositor.mjs" || !args.includes("--stage")) process.exit(1);
const locale = args[args.indexOf("--locale") + 1];
const ids = args.includes("--frames") ? args[args.indexOf("--frames") + 1].split(",")
  : require("./config.json").voltsy.frames.map(f => f.id);
const folder = "out/" + args[args.indexOf("--stage") + 1] + "/" + locale;
fs.mkdirSync(folder, { recursive: true });
for (const id of ids) fs.writeFileSync(folder + "/" + id + ".png", locale);
`;

const fakeASC = `
const fs = require("node:fs");
const args = process.argv.slice(2);
const value = key => args[args.indexOf(key) + 1];
if (args[1] === "validate") process.exit(process.env.FAIL_VALIDATION ? 1 : 0);
if (args[1] === "list") {
  const attributes = { versionString: "1.3.8", platform: "IOS", appStoreState: process.env.STATE };
  console.log(JSON.stringify({data: [{type: "appStoreVersions", id: "fixture", attributes}]}));
} else if (args[1] === "upload") {
  const root = value("--path");
  const locales = fs.readdirSync(root).sort();
  for (const locale of locales) {
    const dir = root + "/" + locale;
    if (fs.readdirSync(dir).length !== 6 || fs.readFileSync(dir + "/06-pro.png", "utf8") !== locale) process.exit(1);
  }
  fs.writeFileSync("attempt", JSON.stringify({ locales, versionId: value("--version-id"), app: value("--app") }), {flag: "wx"});
} else process.exit(1);
`;

function fixture(t) {
  const cwd = fs.mkdtempSync(path.join(os.tmpdir(), "voltsy-posters-"));
  t.after(() => fs.rmSync(cwd, { force: true, recursive: true }));
  for (const file of ["build.mjs", "config.json"]) {
    fs.copyFileSync(new URL(file, import.meta.url), path.join(cwd, file));
  }
  for (const [command, body] of [["node", fakeRenderer], ["asc", fakeASC]]) {
    fs.writeFileSync(path.join(cwd, command), "#!" + process.execPath + "\n" + body, {mode: 0o700});
  }
  const run = (args, env = {}) => {
    const result = spawnSync(process.execPath, ["build.mjs", "--app", "voltsy", ...args], {
      cwd, env: { PATH: cwd, STATE: "PREPARE_FOR_SUBMISSION", ...env }, encoding: "utf8",
    });
    if (result.error) throw result.error;
    return result.status;
  };
  return { run, at: file => path.join(cwd, file) };
}

const publish = ["--upload", "--version", "1.3.8"];

test("each locale gets fresh frames and previews exclude stale posters", t => {
  const { run, at } = fixture(t);
  assert.equal(run(["--all-locales"]), 0);
  const first = fs.readdirSync(at("out"))[0];
  assert.equal(run(["--locale", "de-DE", "--frames", "06-pro"]), 0);
  const runs = fs.readdirSync(at("out"));
  assert.equal(runs.length, 2);
  const preview = runs.find(dir => dir !== first);
  assert.deepEqual(fs.readdirSync(at("out/" + preview + "/de-DE")), ["06-pro.png"]);
  for (const locale of ["en-US", "de-DE"]) {
    const file = at("out/" + first + "/" + locale + "/06-pro.png");
    assert.equal(fs.readFileSync(file, "utf8"), locale);
    assert.equal(fs.readdirSync(path.dirname(file)).length, 6);
  }
  assert.equal(fs.existsSync(at("attempt")), false);
});

test("one fan-out includes only requested locales even after a bilingual preview", t => {
  const { run, at } = fixture(t);
  assert.equal(run(["--all-locales"]), 0);
  assert.equal(run([...publish, "--locale", "de-DE"]), 0);
  assert.deepEqual(JSON.parse(fs.readFileSync(at("attempt"))), {
    locales: ["de-DE"], versionId: "fixture", app: "6778094814",
  });
});

test("equals syntax selects the named locale and never the default", t => {
  const { run, at } = fixture(t);
  assert.equal(run([...publish, "--locale=de-DE"]), 0);
  assert.deepEqual(JSON.parse(fs.readFileSync(at("attempt"))).locales, ["de-DE"]);
});

test("unknown, duplicate, incomplete or conflicting arguments cannot publish", t => {
  const { run, at } = fixture(t);
  for (const flags of [
    ["--frames=06-pro"], ["--locale", "de-DE", "--locale", "en-US"],
    ["--locale=de-DE", "--all-locales"], ["--local=de-DE"], ["--locale"],
    ["--device-type=IPHONE_65"], ["--frames="], ["--upload=false"], ["unexpected"],
  ]) {
    assert.equal(run([...publish, ...flags]), 1);
  }
  assert.equal(fs.existsSync(at("attempt")), false);
});

test("partial, invalid, wrong-app and uneditable sets cannot reach upload", t => {
  const { run, at } = fixture(t);
  assert.equal(run([...publish, "--frames", "06-pro"]), 1);
  assert.equal(run([...publish, "--locale", "../bad"]), 1);
  assert.equal(run(publish, { ASC_APP_ID: "another" }), 1);
  assert.equal(run(publish, { STATE: "WAITING_FOR_REVIEW" }), 1);
  assert.equal(run(publish, { FAIL_VALIDATION: "yes" }), 1);
  assert.equal(run(["--upload", "--version", "1.3.9"]), 1);
  assert.equal(fs.existsSync(at("attempt")), false);
});
