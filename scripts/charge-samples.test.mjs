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
  assert.match(sessions, /observedMinutes\(in: sorted, latestRunOnly: true\) \{ \$0\.state == \.full \}/);
  assert.ok(score.includes("SessionEngine.minutesAtFull(from: sorted)"));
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

test("support and the comparison guide give the correct Settings label for each model", () => {
  for (const file of ["support.html", "battery-health-apps-compared.html"]) {
    const page = read("web/" + file).replace(/\s+/g, " ");
    assert.ok(page.includes("Battery Health on iPhone 15 or later"), file);
    assert.ok(page.includes("Battery Health &amp; Charging on iPhone 14 or earlier"), file);
  }
});

test("the charging guide separates the daily ring from Volt’s color", () => {
  const guide = read("web/extend-iphone-battery-life.html").replace(/\s+/g, " ");
  assert.ok(!guide.includes("Volt stays green here"));
  assert.ok(guide.includes("Below 20%") && guide.includes("Above 80%"));
  assert.ok(guide.includes("today’s known readings"));
  assert.ok(guide.includes("Volt’s color comes from the separate Battery Care score"));
});

test("the charging guide links to the instructions before the sample choices", () => {
  const guide = read("web/extend-iphone-battery-life.html");
  assert.ok(guide.includes('href="/#goldilocks"'));
  assert.equal(home.split('id="goldilocks"').length - 1, 1);
  assert.match(home, /<h2 id="goldilocks">[^<]+<\/h2>[\s\S]*?<fieldset class="charge-example">/);
});

test("the guide explains Apple's controls before offering the optional reminder", () => {
  const page = read("web/extend-iphone-battery-life.html");
  const lead = page.slice(page.indexOf("<h1>"), page.indexOf("<h2>1."));
  assert.ok(lead.includes("iPhone 15 or later"));
  assert.ok(lead.includes("Battery Health &amp; Charging"));
  assert.ok(lead.indexOf('data-aso-cta="charging-guide"') > lead.indexOf("Battery Health"));
  assert.ok(lead.includes("late or") && lead.includes("missed"));
  assert.equal(page.split('data-aso-cta="charging-guide"').length - 1, 1);
});
