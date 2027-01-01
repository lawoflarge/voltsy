import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const home = read("web/index.html");

test("the ring explanation and its FAQ count readings, including both endpoints", () => {
  const faq = [...home.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)]
    .map(match => JSON.parse(match[1])).find(record => record["@type"] === "FAQPage");
  const entry = faq.mainEntity.find(row => row.name === "What is the 20% to 80% zone?");
  const answer = entry.acceptedAnswer.text;
  assert.match(answer, /known readings/);
  assert.match(answer, /20% and 80% both count/);
  assert.ok(home.includes("<h3>" + entry.name + "</h3>\n        <p>" + answer + "</p>"));
  assert.ok(!home.includes("share of today you spent") && !home.includes("Volt stays green here"));
  assert.ok(home.includes("Volt’s color comes from the separate Battery Care score"));
});

test("the ring is available while the app is still gathering data for the score", () => {
  const warmup = "Getting to know your battery…";
  assert.ok(read("apps/Voltsy/Sources/Home/HomeView.swift").includes(warmup));
  assert.ok(home.includes(warmup));
  assert.ok(home.includes("three full discharges in the past 30 days"));
  assert.ok(home.includes("Partial discharges count"));
});

test("the optional sample preserves the early download and uses local, labeled choices", () => {
  const start = home.indexOf('class="charge-example"');
  assert.ok(start > home.indexOf('data-aso-cta="hero"'), "offer the app before the exercise");
  assert.deepEqual([...home.matchAll(/data-aso-cta="([^"]+)"/g)].map(m => m[1]), ["hero", "features", "faq", "footer"]);
  const sample = home.slice(start, home.indexOf("</fieldset>", start));
  assert.match(sample, /<legend>Choose the last reading<\/legend>/);
  assert.match(sample, /<output aria-live="polite" aria-atomic="true">/);
  assert.equal((sample.match(/\bchecked\b/g) ?? []).length, 1);
  assert.doesNotMatch(sample, /<form|<script|https?:|onchange=/);
  assert.ok(home.includes('href="/charge-samples.css"'));
});

test("changing only the last sample mirrors GreenZoneEngine and the Goldilocks threshold", () => {
  const engine = read("packages/VoltsyKit/Sources/BatteryEngines/GreenZoneEngine.swift");
  const badges = read("packages/VoltsyKit/Sources/BatteryEngines/Achievements.swift");
  const lower = Number(engine.match(/let lower = ([0-9.]+)/)[1]);
  const upper = Number(engine.match(/let upper = ([0-9.]+)/)[1]);
  const target = Number(badges.match(/greenShare\(daySamples: known\) >= ([0-9.]+)/)[1]);
  assert.deepEqual([lower, upper, target], [0.2, 0.8, 0.9]);
  assert.ok(home.includes("eight readings in range and one at 15%"));
  const css = read("web/charge-samples.css");
  for (const [choice, label, final] of [["80", "80%", 80], ["85", "85%", 85], ["unknown", "Unknown", null]]) {
    const known = [15, 20, 25, 30, 40, 50, 60, 70, 75, final].filter(x => x !== null);
    const inside = known.filter(x => x / 100 >= lower && x / 100 <= upper).length;
    const share = inside / known.length;
    const id = "reading-" + choice;
    assert.ok(home.includes('type="radio" name="charge-sample" id="' + id + '"'));
    assert.ok(home.includes('<label for="' + id + '">' + label + '</label>'));
    assert.ok(css.includes("#" + id + ":checked ~ output ." + id));
    const result = home.split('<span class="' + id + '">')[1].split("</span></span>")[0];
    assert.ok(result.includes(inside + " of " + known.length + " in range"));
    assert.ok(result.includes("--arc: " + Math.round(360 * share) + "deg"));
    assert.ok(result.includes(Math.round(100 * share) + "%"));
    assert.equal(result.includes("qualifies for Goldilocks"), share >= target);
  }
});

test("the score tracks the current stretch at full charge and points to both Settings labels", () => {
  const sessions = read("packages/VoltsyKit/Sources/BatteryEngines/SessionEngine.swift");
  const score = read("packages/VoltsyKit/Sources/BatteryEngines/CareScoreEngine.swift");
  assert.ok(sessions.includes("last.state == .full else { return 0 }"));
  assert.ok(score.includes("overchargeGraceMinutes = 60.0"));
  assert.ok(home.includes("current stretch at full charge"));
  const faq = [...home.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)]
    .map(match => JSON.parse(match[1])).find(record => record["@type"] === "FAQPage");
  const answer = faq.mainEntity.find(row => row.name.startsWith("Can Voltsy show")).acceptedAnswer.text;
  assert.ok(!answer.includes("Low Power Mode"));
  assert.ok(answer.includes("Battery Health on iPhone 15 or later"));
  assert.ok(answer.includes("Battery Health & Charging on iPhone 14 or earlier"));
  assert.ok(home.includes("<p>" + answer.replaceAll("&", "&amp;") + "</p>"));
});
