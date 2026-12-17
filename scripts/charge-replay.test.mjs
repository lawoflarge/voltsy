import assert from "node:assert/strict";
import test from "node:test";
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
