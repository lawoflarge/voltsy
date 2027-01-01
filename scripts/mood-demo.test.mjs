import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const page = read("web/battery-pet-app.html");

test("the guide distinguishes all eight Home names from the screenshot captions", () => {
  const preview = read("apps/Voltsy/Sources/Screenshots/ScreenshotHost.swift");
  const names = [...preview.matchAll(/\("([^"]+)",\s+VoltState\(mood: \.(\w+),/g)];
  assert.equal(names.length, 8);
  const catalog = JSON.parse(read("apps/Voltsy/Resources/Localizable.xcstrings")).strings;
  for (const [, alias, key] of names) {
    const name = key[0].toUpperCase() + key.slice(1);
    assert.equal(catalog[name].localizations.en.stringUnit.value, name);
    const heading = name === alias ? name : name + " (" + alias + " in the preview)";
    assert.ok(page.includes("<b>" + heading + "</b>"), heading);
  }
  assert.ok(page.includes("at least 60 minutes"));
  assert.ok(page.includes("80% or higher"));
  assert.ok(page.includes("before rounding"));
  assert.match(page, /three full discharges in the past 30 days/);
});

test("the optional sample sits beside the existing download offer and leaves a static guide", () => {
  const demo = page.indexOf('id="mood-demo" hidden');
  const badge = page.indexOf('data-aso-cta="pet-guide"');
  assert.ok(badge > 0 && badge < demo, "the native download stays above the sample controls on short screens");
  assert.ok(page.includes('type="module" src="/mood-demo.js"'));
  assert.ok(page.includes('role="status"'));
  assert.ok(page.includes("doesn’t read your battery"));
  assert.deepEqual([...page.matchAll(/data-aso-cta="([^"]+)"/g)].map(m => m[1]), ["pet-guide", "pet", "pet-footer"]);
  assert.ok(page.includes('href="/shots/ui-02.webp"'));
});

test("the sample follows VoltStateMapper precedence and inclusive boundaries", async () => {
  const swift = read("packages/VoltsyKit/Sources/BatteryEngines/VoltStateMapper.swift");
  const threshold = name => Number(swift.match(new RegExp(name + " = ([0-9.]+)"))[1]);
  const critical = threshold("criticalCeiling");
  const tired = threshold("tiredCeiling");
  const energetic = threshold("healthyFloor");
  const full = threshold("overchargedThresholdMinutes");
  assert.deepEqual([critical, tired, energetic, full], [0.1, 0.3, 0.8, 60]);
  assert.ok(page.includes('src="/mood-demo.js"'), "load the interactive example");
  const { mood } = await import("../web/mood-demo.js");
  assert.equal(mood(0.25), "Tired");
  assert.equal(mood(0.25, "unplugged", true), "Zen");
  assert.equal(mood(0.25, "charging", true), "Charging");
  assert.equal(mood(0.25, "charging", true, true), "Overheating");
  assert.equal(mood(critical, "unplugged", true), "Critical");
  assert.equal(mood(critical, "charging"), "Charging");
  assert.equal(mood(Math.fround(critical)), "Tired");
  assert.equal(mood(tired), "Tired");
  assert.equal(mood(Math.fround(tired)), "Content");
  assert.equal(mood(energetic - 0.01), "Content");
  assert.equal(mood(energetic), "Energetic");
  assert.equal(mood(1, "unplugged", true), "Zen");
  assert.equal(mood(1, "full", true, false, full - 1), "Energetic");
  assert.equal(mood(1, "full", true, false, full), "Overcharged");
  assert.equal(mood(1, "full", true, true, full), "Overheating");
});
