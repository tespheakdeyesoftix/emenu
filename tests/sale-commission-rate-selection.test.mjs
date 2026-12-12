import assert from "node:assert/strict";
import { createRequire } from "node:module";
import { before, test } from "node:test";
import { reactive, ref } from "vue";
const require = createRequire(import.meta.url);
let useSaleCommissionRate;
before(async () => {
  const result = await require("esbuild").build({
    entryPoints: [
      "apps/control/src/views/sales/composables/useSaleCommissionRate.ts",
    ],
    bundle: true,
    platform: "node",
    format: "cjs",
    write: false,
    external: ["vue"],
    plugins: [
      {
        name: "form-context",
        setup(build) {
          build.onResolve({ filter: /useSaleForm$/ }, () => ({
            path: "context",
            namespace: "adapter",
          }));
          build.onLoad({ filter: /.*/, namespace: "adapter" }, () => ({
            contents:
              "export const useSaleFormContext=()=>globalThis.__commissionRateTestContext;",
            loader: "js",
          }));
        },
      },
    ],
  });
  const module = { exports: {} };
  new Function("require", "module", "exports", result.outputFiles[0].text)(
    require,
    module,
    module.exports,
  );
  ({ useSaleCommissionRate } = module.exports);
});
function fixture(t, currency = "USD") {
  const amount = currency === "USD" ? 300 : 12000;
  const context = ref({
    commission_rates: {
      currency,
      standard_rates: [
        { label: "60-minute service", duration_min: 60, rate_minor: amount },
      ],
      overtime_rates: [
        {
          label: "30-minute overtime",
          duration_min: 30,
          rate_minor: currency === "USD" ? 200 : 8000,
        },
      ],
    },
  });
  globalThis.__commissionRateTestContext = {
    context,
    currency: ref(currency),
    money: (n) =>
      currency === "USD" ? `$${(n / 100).toFixed(2)}` : `${n} KHR`,
    t: (key, args) =>
      key === "portions.durationShort" ? `${args.minutes} min` : key,
  };
  t.after(() => delete globalThis.__commissionRateTestContext);
  const assignment = reactive({
    employeeId: "one",
    employeeName: "Therapist",
    rateType: "standard_rate",
    amount: "4.25",
    durationMin: 60,
  });
  const state = useSaleCommissionRate({ assignment });
  return { state, assignment, context };
}
test("commission type filters duration choices and choosing a duration fills the configured amount", (t) => {
  const { state, assignment } = fixture(t);
  assert.equal(
    assignment.amount,
    "4.25",
    "opening the selector preserves the current commission",
  );
  assert.deepEqual(
    state.typeOptions.value.map((option) => option.value),
    ["standard_rate", "ot_rate"],
  );
  assert.equal(state.selectedDuration.value, "current");
  assert.equal(state.durationOptions.value.length, 2);
  const standard = state.durationOptions.value.find(
    (option) => option.value !== "current",
  );
  assert.equal(standard.label, "60 min");
  assert.match(standard.description, /60-minute service · \$3.00/);
  state.selectDuration(standard.value);
  assert.equal(state.selectedDuration.value, standard.value);
  assert.equal(assignment.rateType, "standard_rate");
  assert.equal(Number(assignment.amount), 3);
  assert.equal(assignment.durationMin, 60);
  state.selectType("ot_rate");
  assert.equal(assignment.durationMin, null);
  assert.equal(
    assignment.amount,
    "",
    "switching to a type without the same duration clears the old rate",
  );
  assert.equal(state.selectedDuration.value, "");
  assert.equal(state.durationOptions.value.length, 1);
  const overtime = state.durationOptions.value[0];
  assert.equal(overtime.label, "30 min");
  state.selectDuration(overtime.value);
  assert.equal(state.selectedDuration.value, overtime.value);
  assert.equal(assignment.rateType, "ot_rate");
  assert.equal(Number(assignment.amount), 2);
  assert.equal(assignment.durationMin, 30);
});
test("commission selector keeps whole-riel amounts and does not rewrite an existing selection when branch rates change", (t) => {
  const { state, assignment, context } = fixture(t, "KHR");
  const standard = state.durationOptions.value.find(
    (option) => option.value !== "current",
  );
  state.selectDuration(standard.value);
  assert.equal(Number(assignment.amount), 12000);
  context.value.commission_rates.standard_rates[0].rate_minor = 16000;
  assert.equal(Number(assignment.amount), 12000);
  assert.equal(assignment.durationMin, 60);
  context.value.commission_rates.standard_rates = [];
  assert.equal(state.selectedDuration.value, "current");
  assert.equal(
    Number(assignment.amount),
    12000,
    "historical amounts are preserved when a rate is removed",
  );
});
test("zero commission rates are selectable and unavailable converted rates are disabled", (t) => {
  const { state, assignment, context } = fixture(t);
  context.value.commission_rates.standard_rates[0].rate_minor = 0;
  const free = state.durationOptions.value.find(
    (option) => option.value !== "current",
  );
  state.selectDuration(free.value);
  assert.equal(Number(assignment.amount), 0);
  context.value.commission_rates.overtime_rates[0].rate_minor = null;
  state.selectType("ot_rate");
  const unavailable = state.durationOptions.value[0];
  assert.equal(unavailable.disabled, true);
  state.selectDuration(unavailable.value);
  assert.equal(assignment.rateType, "ot_rate");
  assert.equal(assignment.amount, "");
  assert.equal(assignment.durationMin, null);
});

test("changing commission type recalculates the amount when that type has the current duration", (t) => {
  const { state, assignment, context } = fixture(t);
  context.value.commission_rates.overtime_rates.push({
    label: "60-minute overtime",
    duration_min: 60,
    rate_minor: 600,
  });
  state.selectType("ot_rate");
  assert.equal(assignment.rateType, "ot_rate");
  assert.equal(assignment.durationMin, 60);
  assert.equal(Number(assignment.amount), 6);
  assert.equal(assignment.employeeId, "one");
  assert.equal(state.durationOptions.value.length, 2);
});

test("duration choices distinguish multiple prices for the same duration and reject options from another type", (t) => {
  const { state, assignment, context } = fixture(t);
  context.value.commission_rates.standard_rates.push({
    label: "Premium 60-minute service",
    duration_min: 60,
    rate_minor: 500,
  });
  const premium = state.durationOptions.value.find((option) =>
    option.description.includes("Premium"),
  );
  state.selectDuration(premium.value);
  assert.equal(Number(assignment.amount), 5);
  assert.equal(state.selectedDuration.value, premium.value);
  state.selectType("ot_rate");
  state.selectDuration(premium.value);
  assert.equal(assignment.rateType, "ot_rate");
  assert.equal(assignment.amount, "");
  state.selectType(null);
  state.selectType("unknown");
  assert.equal(assignment.rateType, "ot_rate");
});
