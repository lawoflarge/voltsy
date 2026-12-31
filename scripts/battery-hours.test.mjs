import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { duration, estimate } from "../web/battery-hours.js";

const page = readFileSync(new URL("../web/de/iphone-akkulaufzeit-berechnen.html", import.meta.url), "utf8");

test("the published example agrees with the calculator and Voltsy's 80% to 75% fixture", () => {
  const readings = [...page.matchAll(/<input [^>]+value="(\d+)"/g)].map(match => match[1]);
  assert.deepEqual(readings, ["80", "75", "10"]);
  const result = estimate(...readings);
  assert.deepEqual(result, { level: 75, empty: 150, reserve: 120 });
  assert.ok(page.includes(`id="empty">${duration(result.empty)}<`));
  assert.ok(page.includes(`id="reserve">${duration(result.reserve)}<`));
});

test("two readings require a net drop in 5 through 30 minutes", () => {
  assert.equal(estimate("80", "75", "5").empty, 75);
  assert.equal(estimate("80", "75", "30").empty, 450);
  for (const [before, current, minutes, field] of [
    ["80", "80", "10", "current"], ["75", "80", "10", "current"],
    ["101", "75", "10", "before"], ["100", "0", "10", "current"],
    ["80", "75", "4", "elapsed"], ["80", "75", "31", "elapsed"],
  ]) {
    const invalid = estimate(before, current, minutes);
    assert.equal(invalid.field, field);
    assert.ok(invalid.message);
    assert.equal(invalid.empty, undefined);
    assert.equal(invalid.reserve, undefined);
  }
});

test("malformed fields never become readings through numeric coercion", () => {
  for (const invalid of ["", " ", "10%", "1e1", "+10", "10.5", "10,0", "-2", "0x0A", "NaN", "Infinity"]) {
    assert.equal(estimate(invalid, "5", "10").field, "before");
    assert.equal(estimate("80", invalid, "10").field, "current");
    assert.equal(estimate("80", "75", invalid).field, "elapsed");
  }
});

test("reserve is reached at 15%, positive estimates round to at least one minute", () => {
  assert.deepEqual(estimate("20", "15", "10"), { level: 15, empty: 30, reserve: null });
  assert.deepEqual(estimate("100", "1", "5"), { level: 1, empty: 1, reserve: null });
  assert.equal(estimate("100", "16", "5").reserve, 1);
  assert.equal(estimate("75", "55", "10").empty, 28);
  assert.equal(duration(1), "1 Min.");
  assert.equal(duration(60), "1 Std.");
  assert.equal(duration(2970), "49 Std. 30 Min.");
});

test("the sole download link carries the page campaign and no measurement", () => {
  const links = [...page.matchAll(/<a [^>]*href="(https:\/\/apps\.apple\.com\/[^"]+)"[^>]*>/g)];
  assert.equal(links.length, 1);
  const [[badge, href]] = links;
  const url = new URL(href.replaceAll("&amp;", "&"));
  assert.equal(url.pathname, "/app/id6778094814");
  assert.deepEqual([...url.searchParams], [["ct", "laufzeit-de"], ["mt", "8"], ["pt", "128877661"]]);
  assert.match(badge, /data-aso-cta="laufzeit-de"/);
  assert.doesNotMatch(page, /<form\b|<input [^>]*\bname=/);
});
