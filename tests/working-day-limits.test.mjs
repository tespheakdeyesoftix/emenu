import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { test } from "node:test";
import { reactive } from "vue";
const require = createRequire(import.meta.url);
const output = require("esbuild").buildSync({
  stdin: {
    contents: `export * from './shared/workingDayLimits';export * from './apps/control/src/composables/usePosWorkingDayLimits';`,
    resolveDir: process.cwd(),
    loader: "ts",
  },
  bundle: true,
  platform: "node",
  format: "cjs",
  write: false,
  external: ["vue"],
});
const module = { exports: {} };
new Function("require", "module", "exports", output.outputFiles[0].text)(
  require,
  module,
  module.exports,
);
const {
  workingDayTimeSettings,
  workingDayLimitStatus,
  usePosWorkingDayLimits,
} = module.exports;
const config = {
  working_day_enabled: true,
  working_day_warning_enabled: true,
  working_day_warning_hours: 12,
  working_day_stop_sales_enabled: true,
  working_day_stop_sales_hours: 20,
};
const day = { id: "day", opened_at: "2026-12-11 08:00:00", closed_at: null };
test("working-day time settings default to enabled with 12-hour warning and 20-hour cutoff", () => {
  assert.deepEqual(workingDayTimeSettings(), {
    working_day_warning_enabled: true,
    working_day_warning_hours: 12,
    working_day_stop_sales_enabled: true,
    working_day_stop_sales_hours: 20,
  });
});
test("warning and sales cutoff use the exact opening timestamp across midnight", () => {
  assert.equal(
    workingDayLimitStatus(config, day, "2026-12-11T19:59:59.999Z").warning_due,
    false,
  );
  assert.equal(
    workingDayLimitStatus(config, day, "2026-12-11T20:00:00.000Z").warning_due,
    true,
  );
  assert.equal(
    workingDayLimitStatus(config, day, "2026-12-12T03:59:59.999Z")
      .sales_blocked,
    false,
  );
  const expired = workingDayLimitStatus(config, day, "2026-12-12T04:00:00Z");
  assert.equal(expired.sales_blocked, true);
  assert.equal(expired.stop_sales_at, "2026-12-12T04:00:00.000Z");
  const offset = { ...day, opened_at: "2026-12-11T15:00:00+07:00" };
  assert.equal(
    workingDayLimitStatus(config, offset, "2026-12-12T04:00:00Z").sales_blocked,
    true,
  );
});
test("disabled settings, closed days and profiles without working days do not block sales", () => {
  assert.equal(
    workingDayLimitStatus(
      { ...config, working_day_enabled: false },
      day,
      "2026-12-13T00:00:00Z",
    ),
    null,
  );
  assert.equal(
    workingDayLimitStatus(
      config,
      { ...day, closed_at: "2026-12-11T10:00:00Z" },
      "2026-12-13T00:00:00Z",
    ),
    null,
  );
  assert.equal(
    workingDayLimitStatus(
      {
        working_day_enabled: true,
        working_day_warning_enabled: false,
        working_day_stop_sales_enabled: false,
      },
      day,
      "2026-12-13T00:00:00Z",
    ).sales_blocked,
    false,
  );
  assert.equal(
    workingDayLimitStatus(config, null, "2026-12-13T00:00:00Z"),
    null,
  );
});
test("profile form toggles use defaults and numeric inputs retain the other setting", () => {
  const props = reactive({
    modelValue: { working_day_enabled: true, name: "unchanged" },
  });
  const ui = usePosWorkingDayLimits(
    props,
    (value) => (props.modelValue = value),
  );
  ui.setWarning(true);
  assert.equal(props.modelValue.working_day_warning_hours, 12);
  ui.setStopSales(true);
  assert.equal(props.modelValue.working_day_stop_sales_hours, 20);
  ui.setHours("working_day_warning_hours", "10");
  assert.equal(props.modelValue.working_day_warning_hours, 10);
  assert.equal(props.modelValue.working_day_stop_sales_hours, 20);
  ui.setWarning(false);
  assert.equal(props.modelValue.working_day_warning_enabled, false);
  assert.equal(props.modelValue.name, "unchanged");
});
