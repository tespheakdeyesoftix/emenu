import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { test } from "node:test";

const require = createRequire(new URL("../apps/control/package.json", import.meta.url));
const source = new URL("../apps/control/src/views/bookings/bookingHours.ts", import.meta.url);
const { outputFiles } = await require("esbuild").build({
  entryPoints: [fileURLToPath(source)], bundle: true, format: "esm", platform: "node", write: false,
});
const { openingWindows, arrivalOptions, isOpenAt } = await import(
  "data:text/javascript;base64," + Buffer.from(outputFiles[0].contents).toString("base64")
);
const schedule = (day, open, close) => ({ day, enabled: true, open, close });
function times(date, hours, timezone = "Asia/Phnom_Penh") {
  return arrivalOptions(openingWindows(date, hours), 30, date, timezone).map(({value}) => value);
}

test("staff arrival suggestions start at opening and exclude the closing instant", () => {
  const monday = "2026-12-07";
  const hours = [schedule(1, "09:10", "10:15")];
  assert.deepEqual(times(monday, hours), ["09:10", "09:40", "10:10"]);
  const windows = openingWindows(monday, hours);
  assert.equal(isOpenAt(windows, "09:17"), true);
  assert.equal(isOpenAt(windows, "10:15"), false);
  assert.deepEqual(times("2026-12-08", hours), []);
  assert.deepEqual(times(monday, [{ ...hours[0], enabled: false }]), []);
});

test("overnight openings retain their interval after midnight", () => {
  const hours = [schedule(1, "22:15", "02:00"), schedule(2, "12:00", "13:00")];
  assert.deepEqual(times("2026-12-08", hours), ["00:15","00:45","01:15","01:45","12:00","12:30"]);
});

test("arrival suggestions skip nonexistent local times at the daylight saving transition", () => {
  assert.deepEqual(times("2026-03-08", [schedule(0,"01:30","04:00")], "America/New_York"),
    ["01:30","03:00","03:30"]);
});
