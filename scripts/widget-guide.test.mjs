import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const page = file => readFileSync(new URL("../web/" + file, import.meta.url), "utf8");
const origin = "https://voltsy.vercel.app/";
const en = "iphone-battery-percentage-widget.html";
const de = "de/iphone-akku-widget.html";
const related = ["de/iphone-ladeerinnerung-80-prozent.html", "de/iphone-akkulaufzeit-berechnen.html"];

test("widget guides link to each other, both German guides, and one canonical page per language", () => {
  for (const [file, other] of [[en, de], [de, en]]) {
    const html = page(file);
    assert.ok(html.includes(`href="/${other}"`));
    assert.ok(html.includes(`rel="canonical" href="${origin + file}"`));
    assert.equal(page("sitemap.xml").split(`<loc>${origin + file}</loc>`).length - 1, 1);
    for (const [lang, path] of [["en", en], ["de", de], ["x-default", en]]) {
      assert.ok(html.includes(`hreflang="${lang}" href="${origin + path}"`));
    }
  }
  for (const file of related) {
    assert.ok(page(file).includes(`href="/${de}"`));
    assert.ok(page(de).includes(`href="/${file}"`));
  }
});

test("German widget buttons and Safari banner share the existing provider with distinct placements", () => {
  const html = page(de);
  const provider = new URL(page(en).match(/href="(https:\/\/apps.apple.com[^"]+)"/)[1].replaceAll("&amp;", "&")).searchParams.get("pt");
  assert.ok(provider);
  const badges = [...html.matchAll(/<a [^>]*href="(https:\/\/apps.apple.com[^"]+)"[^>]*>/g)];
  assert.equal(badges.length, 2);
  for (const [i, [tag, href]] of badges.entries()) {
    const link = new URL(href.replaceAll("&amp;", "&"));
    const campaign = i ? "widget-de-end" : "widget-de";
    assert.equal(link.origin + link.pathname, "https://apps.apple.com/app/id6778094814");
    assert.deepEqual(Object.fromEntries(link.searchParams), { ct: campaign, mt: "8", pt: provider });
    assert.ok(tag.includes(`data-aso-cta="${campaign}"`));
  }
  assert.ok(html.includes(`app-id=6778094814, affiliate-data=pt=${provider}&amp;ct=widget-de-banner&amp;mt=8, app-argument=${origin + de}`));
  assert.ok(html.includes('src="/analytics.js"'));
});

test("widget troubleshooting also covers builds that show a default character before the first saved reading", () => {
  const html = page(de);
  assert.equal(/Fragezeichen/i.test(html), false);
  assert.equal(/question mark/i.test(page("llms.txt")), false);
  assert.match(html, /zuletzt gespeicherten Ladestand/);
  assert.match(html, /iOS entscheidet, wann/);
  assert.match(html, /ohne Zahl/);
});
