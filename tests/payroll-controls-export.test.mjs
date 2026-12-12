import assert from "node:assert/strict";
import { before, test } from "node:test";
import { createRequire } from "node:module";
import { mkdir, readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const require = createRequire(import.meta.url);
let api, vue;
const messages = {};
before(async () => {
  const dir = resolve(".wrangler/payroll-controls-tests");
  await mkdir(dir, { recursive: true });
  const outfile = resolve(dir, "controls.mjs");
  await require("esbuild").build({
    stdin: {
      resolveDir: process.cwd(),
      contents: `
      export * from './apps/control/src/views/employees/payrollExportTable';
      export * from './apps/control/src/views/employees/payrollPresentation';
      export * from './apps/control/src/views/employees/reports/payrollSummaryPresentation';
      export * from './apps/control/src/views/employees/composables/usePayrollPaymentSelection';
      export * from './apps/control/src/views/employees/composables/usePayrollPaymentCancellationForm';
      export * from './apps/control/src/views/reports/sale_reports/services/saleSummaryPrintHtml';
      export * from './apps/control/src/utils/tableExport';`,
    },
    bundle: true,
    platform: "node",
    format: "esm",
    outfile,
    external: ["vue", "jszip"],
  });
  api = await import(pathToFileURL(outfile));
  vue = await import("vue");
  for (const language of ["en", "km"]) {
    messages[language] = JSON.parse(
      await readFile(`apps/control/src/locales/${language}.json`, "utf8"),
    );
    for (const name of ["payroll", "attendance"])
      messages[language][name] = JSON.parse(
        await readFile(
          `apps/control/src/locales/${name}.${language}.json`,
          "utf8",
        ),
      );
  }
});
const translate =
  (language = "en") =>
  (key) => {
    const value = key.split(".").reduce((o, k) => o?.[k], messages[language]);
    assert.equal(typeof value, "string", `Missing ${language} label ${key}`);
    return value;
  };
const slip = (id, overrides = {}) => ({
  id,
  employeeId: id,
  employeeCode: `00${id}`,
  employeeName: `Employee ${id}`,
  branchId: "branch",
  branchName: "Main",
  currency: "USD",
  netMinor: 22800,
  grossMinor: 23600,
  deductionMinor: 800,
  paidOn: null,
  componentAmounts: { BASIC_SALARY: 20000, BONUS: 3600, DEDUCTION: 800 },
  ...overrides,
});
const payroll = () => ({
  run: {
    id: "run",
    periodStart: "2026-12-01",
    periodEnd: "2027-01-01",
    revision: 4,
    finalizedAt: "2026-12-12T00:00:00Z",
    allowedActions: ["record-payment", "cancel-payment"],
  },
  components: [
    { code: "BASIC_SALARY", label: "Basic salary" },
    { code: "BONUS", label: "Bonus" },
    { code: "DEDUCTION", label: "Deduction" },
  ],
  payslips: [
    slip("1", { paidOn: "2026-12-11", employeeName: "=SUM(A1:A2)" }),
    slip("2"),
    slip("3", {
      currency: "KHR",
      grossMinor: 100000,
      netMinor: 98000,
      deductionMinor: 2000,
      componentAmounts: { BASIC_SALARY: 100000, DEDUCTION: 2000 },
    }),
  ],
});

test("payroll Excel exports numeric amounts, dates, all payslips and currency-separated totals", async () => {
  const data = payroll();
  for (const language of ["en", "km"]) {
    const t = translate(language);
    const { headers, rows } = api.payrollExportTable(
      data,
      { 1: { present: 2, absent: 0 } },
      t,
      (c) => t(`payroll.codes.${c.code}`),
    );
    assert.equal(rows.length, 5);
    assert.ok(rows.every((row) => row.length === headers.length));
    assert.equal(rows[0][0], "001");
    assert.equal(rows[0][3], "01/12/2026 – 31/12/2026");
    assert.equal(rows[0][6], "11/12/2026");
    assert.deepEqual(rows[0].slice(7, 9), [2, 0]);
    assert.deepEqual(rows[1].slice(7, 9), ["", ""]);
    assert.equal(rows[0].at(-1), 228);
    assert.equal(rows[2].at(-1), 98000);
    assert.equal(rows[3][4], "USD");
    assert.equal(rows[3].at(-1), 456);
    assert.equal(rows[4][4], "KHR");
    assert.equal(rows[4].at(-1), 98000);
    const blob = await api.createTableExport(
      "xlsx",
      headers,
      rows,
      [],
      "Payroll",
    );
    const zip = await require("jszip").loadAsync(await blob.arrayBuffer());
    const xml = await zip.file("xl/worksheets/sheet1.xml").async("string");
    assert.match(xml, /<v>228<\/v>/);
    assert.match(xml, /<v>98000<\/v>/);
    assert.match(xml, /11\/12\/2026/);
    assert.match(
      xml,
      /t="inlineStr"><is><t xml:space="preserve">=SUM\(A1:A2\)/,
    );
    assert.doesNotMatch(xml, /<f>/);
    assert.match(xml, /state="frozen"/);
  }
});

test("payroll selection supports paid and unpaid rows and clears only operated rows", async () => {
  const scope = vue.effectScope();
  const current = vue.shallowRef(payroll());
  const readOnly = vue.ref(false);
  const controls = scope.run(() =>
    api.usePayrollPaymentSelection(current, () => readOnly.value),
  );
  controls.selectedPaymentIds.value = ["1", "2", "missing"];
  assert.deepEqual(
    controls.selectedRecordedPayments.value.map((p) => p.id),
    ["1"],
  );
  assert.deepEqual(
    controls.selectedPayments.value.map((p) => p.id),
    ["2"],
  );
  controls.clearPaymentSelection(["1"]);
  assert.deepEqual(
    controls.selectedPayments.value.map((p) => p.id),
    ["2"],
  );
  readOnly.value = true;
  await vue.nextTick();
  assert.equal(controls.canSelectPayments.value, false);
  assert.deepEqual(controls.selectedPaymentIds.value, []);
  scope.stop();
});

test("payroll summary detail columns format recorded amounts and split wide print tables", () => {
  const row = {
    currency: "USD",
    label: "01/12/2026",
    attendance: { present: 7, absent: 1 },
    componentAmounts: { BASIC_SALARY: 12000, BONUS: 2500 },
  };
  const cell = (key) => api.payrollSummaryCell(row, key, "period", String);
  assert.equal(cell("attendance.present"), "7");
  assert.equal(cell("attendance.absent"), "1");
  assert.equal(cell("component:BASIC_SALARY"), "$120.00");
  assert.equal(api.payrollSummaryColumnValue(row, "component:BONUS"), 2500);
  assert.equal(cell("component:OT_COMMISSION"), "$0.00");
  const columns = [
    { key: "label", label: "Pay period", numeric: false },
    { key: "attendance.present", label: "Present", numeric: true },
    { key: "attendance.absent", label: "Absent", numeric: true },
    { key: "component:BASIC_SALARY", label: "Basic salary", numeric: true },
    { key: "component:BONUS", label: "Bonus", numeric: true },
  ];
  const html = api.saleSummaryPrintHtml({
    title: "Payroll Summary Report", locale: "en",
    columns, columnBandSize: 3,
    rows: [Object.fromEntries(columns.map(({ key }) => [key, cell(key)]))],
    totals: [], empty: "No payroll matches",
  }, {
    header: false, filters: false, kpis: false, chart: false, footer: false,
    columns: columns.filter(({ key }) => key !== "attendance.absent").map(({ key }) => key),
  });
  assert.equal((html.match(/<th>Pay period<\/th>/g) || []).length, 2);
  assert.equal((html.match(/<table class="banded-summary">/g) || []).length, 2);
  assert.doesNotMatch(html, /data-column-band="next"/);
  assert.match(html, /<td class="number">\$120\.00<\/td>/);
  assert.match(html, /<td class="number">\$25\.00<\/td>/);
  assert.doesNotMatch(html, /<th[^>]*>Absent<\/th>/);
});

test("payroll summary reuses detail already present in the report snapshot", () => {
  const totals = [{ currency: "USD", attendance: { present: 0, absent: 0 } }];
  assert.equal(api.payrollSummaryIncludesColumns({ totals }, ["label", "attendance.present"]), true);
  assert.equal(api.payrollSummaryIncludesColumns({ totals }, ["component:BONUS"]), false);
  assert.equal(api.payrollSummaryIncludesColumns({ totals }, ["net_minor"]), true);
  assert.equal(api.payrollSummaryIncludesColumns({ totals: [] }, ["component:BONUS", "attendance.absent"]), true);
});

test("payment cancellation requires a reason, blocks duplicate clicks and reuses request ID on retry", async () => {
  const calls = [];
  let complete;
  let closed = false;
  const props = vue.reactive({
    revision: 4,
    payslips: [slip("1")],
    saving: false,
    error: "",
    save: (input) => {
      calls.push(input);
      return new Promise((resolve) => {
        complete = resolve;
      });
    },
  });
  const form = api.usePayrollPaymentCancellationForm(props, () => {
    closed = true;
  });
  await form.submit();
  assert.equal(calls.length, 0);
  form.note.value = " Wrong bank reference ";
  const first = form.submit();
  await form.submit();
  assert.equal(calls.length, 1);
  complete(false);
  await first;
  const retry = form.submit();
  assert.deepEqual(calls[1], calls[0]);
  assert.equal(calls[0].note, "Wrong bank reference");
  complete(true);
  await retry;
  assert.equal(closed, true);
});

test("commission sale descriptions hide branch and Normal portion and show service duration", () => {
  const describe = (line) =>
    api.payrollCommissionSaleDescription(line, (n) => `${n} min`);
  assert.equal(
    describe({
      serviceName: "MASSAGE",
      portionName: "2H",
      durationMin: 120,
      earningBranchName: "Hidden",
    }),
    "MASSAGE · 2H · 120 min",
  );
  assert.equal(
    describe({
      serviceName: "MASSAGE",
      portionName: " Normal ",
      durationMin: 60,
    }),
    "MASSAGE · 60 min",
  );
  assert.equal(
    describe({
      serviceName: "MASSAGE",
      portionName: "NORMAL",
      durationMin: null,
    }),
    "MASSAGE",
  );
  assert.equal(
    describe({ serviceName: "MASSAGE", portionName: null, durationMin: 0 }),
    "MASSAGE",
  );
});
