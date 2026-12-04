import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { outputFiles } = await require("esbuild").build({
  entryPoints: [
    fileURLToPath(
      new URL(
        "../apps/control/src/views/bookings/bookingTableSchedule.ts",
        import.meta.url,
      ),
    ),
  ],
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { bookingTableSchedule } = await import(
  "data:text/javascript;base64," +
    Buffer.from(outputFiles[0].contents).toString("base64")
);
const table = { id: "T1", label: "Window", groupId: "Dining", occupied: 1 };
const live = "2026-12-03T11:00:00.000Z",
  day = "2026-12-04",
  zone = "Asia/Phnom_Penh";
const hold = (date, hour, releaseAt, status = "confirmed") => ({
  arrivalDate: date,
  arrivalAt: date + "T" + hour + ":00:00.000Z",
  releaseAt,
  status,
});
const now = hold("2026-12-03", "10", "2026-12-03T17:00:00.000Z", "checked_in");
const overnight = hold("2026-12-03", "10", "2026-12-03T17:30:00.000Z");
const first = hold(day, "04", "2026-12-04T06:00:00.000Z");
const second = hold(day, "07", "2026-12-04T09:00:00.000Z", "requested");
const later = hold("2026-12-05", "05", "2026-12-05T06:00:00.000Z");

test("live tables keep current occupancy and all later arrivals in booking order", () => {
  const result = bookingTableSchedule(
    table,
    [now, first, second, later],
    live,
    zone,
  );
  assert.equal(result.state, "occupied");
  assert.deepEqual(result.current, [now]);
  assert.deepEqual(result.upcoming, [first, second, later]);
});
test("a planning day counts only its arrivals and carries holds across local midnight", () => {
  const result = bookingTableSchedule(
    table,
    [now, overnight, first, second, later],
    live,
    zone,
    day,
  );
  assert.equal(result.occupied, 0);
  assert.equal(result.state, "booked");
  assert.deepEqual(result.current, [overnight]);
  assert.deepEqual(result.upcoming, [first, second]);
  assert.equal(result.overlap, false);
});
test("a current POS bill and a hold ending at midnight leave the next day available", () => {
  const result = bookingTableSchedule(table, [now, later], live, zone, day);
  assert.equal(result.state, "available");
  assert.deepEqual(result.current, []);
  assert.deepEqual(result.upcoming, []);
  const held = bookingTableSchedule(
    table,
    [{ ...overnight, releaseAt: null }],
    live,
    zone,
    day,
  );
  assert.equal(held.state, "booked");
  assert.equal(held.current.length, 1);
});
