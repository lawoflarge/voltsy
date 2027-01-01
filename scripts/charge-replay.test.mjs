import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import { firstNudge } from "../web/charge-replay.js";

test("first reading, crossing, exact match and repeated reading", () => {
  assert.equal(firstNudge([], 80), -1);
  assert.equal(firstNudge([85], 80), -1);
  assert.equal(firstNudge([80, 85, 85], 80), -1);
  assert.equal(firstNudge([75, 80, 80], 80), 1);
  assert.equal(firstNudge([75, 85, 85], 80), 1);
  assert.equal(firstNudge([75, 85, 85], 90), -1);
});

test("the example mirrors Voltsy’s charging comparison at every available setting", () => {
  const readings = [55, 60, 75, 85, 85, 92, 96];
  const native = readings.map(level => Math.fround(level / 100));
  for (let target = 50; target <= 100; target += 5) {
    const expected = native.findIndex((level, i) =>
      i > 0 && level >= target / 100 && native[i - 1] < target / 100);
    assert.equal(firstNudge(readings, target), expected);
  }
});

for (const [guide, channel] of [
  ["unplug-at-80-percent-reminder", "unplug"],
  ["de/iphone-ladeerinnerung-80-prozent", "unplug-de"],
]) {
  test("the Safari banner preserves the " + channel + " guide and has its own App Store campaign", () => {
    const html = readFileSync(new URL("../web/" + guide + ".html", import.meta.url), "utf8");
    const banners = [...html.matchAll(/<meta name="apple-itunes-app" content="([^"]+)"/g)];
    assert.equal(banners.length, 1);
    const [app, tracking, link] = banners[0][1].split(", ");
    assert.equal(app, "app-id=6778094814");
    assert.equal(link, "app-argument=https://voltsy.vercel.app/" + guide + ".html");
    const params = new URLSearchParams(tracking.replaceAll("&amp;", "&").replace(/^affiliate-data=/, ""));
    assert.deepEqual(Object.fromEntries(params), { pt: "128877661", ct: channel + "-banner", mt: "8" });
    assert.ok(html.includes("?ct=" + channel + "&amp;mt=8&amp;pt=128877661"));
  });

  test(channel + " offers the free reminder before the replay and keeps a download for direct demo links", () => {
    const html = readFileSync(new URL("../web/" + guide + ".html", import.meta.url), "utf8");
    const [lead, replay] = html.split("<main>")[1].split('<div id="replay"');
    const german = channel === "unplug-de";
    assert.match(lead, german ? /<h1>Ladealarm bei 80\s%/ : /<h1>.*80%/);
    assert.match(lead, german ? /ausbleiben/ : /missed|miss it/);
    assert.match(lead, german ? /kostenlos/i : /free/i);
    assert.match(lead, /iOS\s26/);
    assert.ok(lead.includes('href="#replay"'));
    for (const [section, placement] of [[lead, channel + "-top"], [replay, channel]]) {
      const links = [...section.matchAll(/<a class="aso-badge" data-aso-cta="([^"]+)" href="([^"]+)"/g)];
      assert.equal(links.length, 1);
      assert.equal(links[0][1], placement);
      assert.equal(links[0][2], "https://apps.apple.com/app/id6778094814?ct=" + channel + "&amp;mt=8&amp;pt=128877661");
    }
  });
}

test("the charge example and both visible answers agree with the home page metadata", () => {
  const page = name => readFileSync(new URL("../web/" + name + ".html", import.meta.url), "utf8");
  const home = page("index");
  const guide = page("iphone-battery-percentage-widget");
  const faqs = [...home.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)]
    .map(match => JSON.parse(match[1])).find(record => record["@type"] === "FAQPage");
  for (const q of ["Does Voltsy show my battery percentage?", "Why does Voltsy read a different number than the status bar?"]) {
    const entry = faqs.mainEntity.find(row => row.name === q);
    assert.ok(home.includes("<h3>" + q + "</h3>\n        <p>" + entry.acceptedAnswer.text + "</p>"));
  }
  assert.ok(home.includes('href="/iphone-battery-percentage-widget.html#charging-time"'));
  assert.ok(guide.includes('id="charging-time"'));
  assert.match(guide, /Live Activities enabled/);
  assert.match(guide, /at least five minutes/);
  assert.match(guide, /60% to 65% in ten minutes[\s\S]+about 30 minutes/);
});
