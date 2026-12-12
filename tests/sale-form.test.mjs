import assert from "node:assert/strict";
import { mkdir } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { before, test } from "node:test";

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { build } = require("esbuild");
const {
  computed,
  createRenderer,
  effectScope,
  nextTick,
  reactive,
  ref,
  watch,
} = require("vue");
let model,
  useSaleItems,
  useSaleForm,
  useSaleItemsPaging,
  useSaleDocumentDuplicates,
  useSalePayments;
let useSaleItemsBulkActions;
let saleMath;
before(async () => {
  const outdir = resolve(root, ".wrangler/sale-form-tests");
  await mkdir(outdir, { recursive: true });
  await build({
    entryPoints: [
      resolve(root, "apps/control/src/views/sales/saleForm.ts"),
      resolve(root, "apps/control/src/views/sales/composables/useSaleItems.ts"),
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSaleItemsBulkActions.ts",
      ),
      resolve(root, "apps/control/src/views/sales/composables/useSaleForm.ts"),
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSalePayments.ts",
      ),
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSaleItemsPaging.ts",
      ),
      resolve(
        root,
        "apps/control/src/views/sales/composables/useSaleDocumentDuplicates.ts",
      ),
    ],
    outdir,
    bundle: true,
    platform: "node",
    format: "cjs",
    external: ["vue"],
    outExtension: { ".js": ".cjs" },
    plugins: [
      {
        name: "sale-form-dependencies",
        setup(build) {
          build.onResolve(
            { filter: /stores\/admin$|^vue-i18n$|^frappe-ui$/ },
            (args) => ({ path: args.path, namespace: "sale-form-mock" }),
          );
          build.onLoad(
            { filter: /.*/, namespace: "sale-form-mock" },
            (args) => ({
              contents:
                args.path === "vue-i18n"
                  ? 'import { ref } from "vue"; export const useI18n = () => ({ t: key => key, locale: ref("en") });'
                  : args.path === "frappe-ui"
                    ? "export const toast = { success() {} };"
                    : "export const useAdminStore = () => globalThis.__saleFormTestStore;",
              loader: "js",
            }),
          );
        },
      },
    ],
  });
  await build({
    stdin: {
      contents:
        'export { saleLineTotals, lineGross } from "./apps/control/worker/posApiCatalog"; export { discountedSaleAmounts, billDiscountBase } from "./apps/control/worker/posApiSales";',
      resolveDir: root,
      loader: "ts",
    },
    outfile: resolve(outdir, "quote-math.cjs"),
    bundle: true,
    platform: "node",
    format: "cjs",
    treeShaking: true,
    external: ["cloudflare:workers"],
  });
  saleMath = require(resolve(outdir, "quote-math.cjs"));
  model = require(resolve(outdir, "saleForm.cjs"));
  ({ useSaleItems } = require(resolve(outdir, "composables/useSaleItems.cjs")));
  ({ useSaleItemsBulkActions } = require(
    resolve(outdir, "composables/useSaleItemsBulkActions.cjs"),
  ));
  ({ useSaleForm } = require(resolve(outdir, "composables/useSaleForm.cjs")));
  ({ useSalePayments } = require(
    resolve(outdir, "composables/useSalePayments.cjs"),
  ));
  ({ useSaleItemsPaging } = require(
    resolve(outdir, "composables/useSaleItemsPaging.cjs"),
  ));
  ({ useSaleDocumentDuplicates } = require(
    resolve(outdir, "composables/useSaleDocumentDuplicates.cjs"),
  ));
});
function fixture(currency = "USD") {
  const draft = ref({ lines: [model.emptySaleLine()] });
  return {
    draft,
    items: useSaleItems(draft, ref(currency)),
    line: draft.value.lines[0],
  };
}
const product = {
  id: "coffee",
  name: "Coffee",
  code: "CF",
  price_minor: 200,
  price_list_id: "normal",
  allow_discount: true,
  portions: [
    { id: "small", label: "Small", price_minor: 200, price_list_id: "normal" },
    { id: "large", label: "Large", price_minor: 350, price_list_id: "happy" },
  ],
  modifier_groups: [
    {
      id: "milk",
      required: true,
      multiple: false,
      options: [{ id: "oat" }, { id: "soy" }],
    },
  ],
};
test("product changes reset stale edits while preserving the repeating row identity", () => {
  const { line, items } = fixture();
  const key = line.key;
  Object.assign(line, {
    quantity: 9,
    modifierIds: ["old"],
    discount: 10,
    note: "Old",
    isFree: true,
  });
  items.selectProduct(line, product);
  assert.equal(line.key, key);
  assert.equal(line.productId, "coffee");
  assert.equal(line.quantity, 1);
  assert.equal(line.price, 2);
  assert.equal(line.portionId, "small");
  assert.deepEqual([...line.modifierIds], []);
  assert.equal(line.discount, 0);
  assert.equal(line.isFree, false);
  items.selectPortion(line, "large");
  assert.equal(line.price, 3.5);
  assert.equal(line.priceListId, "happy");
  items.changePrice(line, "4.25");
  assert.equal(line.basePriceOverride, 425);
});
test("line validation enforces fractional quantities, required portions and modifier rules", () => {
  const { line, items } = fixture();
  items.selectProduct(line, product);
  assert.equal(model.validSaleLine(line, "USD"), false);
  items.toggleModifier(line, product.modifier_groups[0], "oat", true);
  assert.equal(model.validSaleLine(line, "USD"), true);
  items.toggleModifier(line, product.modifier_groups[0], "soy", true);
  assert.deepEqual([...line.modifierIds], ["soy"]);
  for (const quantity of ["", 0, -1, 1000, 0.0001, "invalid"]) {
    line.quantity = quantity;
    assert.equal(model.validSaleLine(line, "USD"), false, String(quantity));
  }
  line.quantity = "0.125";
  assert.equal(model.validSaleLine(line, "USD"), true);
  line.portionId = "";
  assert.equal(model.validSaleLine(line, "USD"), false);
});
test("edit payload retains historical modifiers, price overrides, percentage discounts and order attribution", () => {
  const line = {
    ...model.emptySaleLine(),
    key: "existing",
    productId: "coffee",
    productName: "Custom coffee",
    portionId: "large",
    quantity: "1.25",
    priceListId: "normal",
    basePriceOverride: 375,
    modifierIds: ["oat"],
    discount: 0.47,
    discountBps: 1000,
    discountNote: "Member",
    note: "Warm",
    priceReason: "Agreed price",
    orderedAt: "2026-12-01T03:00:00Z",
    orderSession: "original",
  };
  const payload = model.saleLinePayload(line, "USD");
  assert.equal(payload.quantity, 1.25);
  assert.equal(payload.discount_minor, 0);
  assert.equal(payload.discount_bps, 1000);
  assert.equal(payload.base_price_override_minor, 375);
  assert.equal(payload.line_key, "existing");
  assert.equal(payload.order_session, "original");
  assert.equal(payload.ordered_at, line.orderedAt);
  assert.deepEqual(payload.modifier_ids, ["oat"]);
  assert.equal(payload.price_change_reason, "Agreed price");
});
test("KHR amounts retain whole riel and clearing discounts removes stale percentage fields", () => {
  const { line, items } = fixture("KHR");
  items.changePrice(line, "12500");
  assert.equal(line.basePriceOverride, 12500);
  line.discountBps = 500;
  line.discountNote = "Previous";
  items.changeDiscount(line, "0");
  assert.equal(line.discountBps, null);
  assert.equal(line.discountNote, "");
  assert.equal(model.saleMinorAmount("1.25", "USD"), 125);
  assert.ok(Number.isNaN(model.saleMinorAmount("", "USD")));
});
test("repeating rows have independent keys, keep one blank row, and cap at the API limit", () => {
  const { draft, items, line } = fixture();
  items.addLine();
  assert.notEqual(draft.value.lines[1].key, line.key);
  items.removeLine(line.key);
  items.removeLine(draft.value.lines[0].key);
  assert.equal(draft.value.lines.length, 1);
  assert.equal(draft.value.lines[0].productId, "");
  for (let index = 0; index < 65; index++) items.addLine();
  assert.equal(draft.value.lines.length, 60);
});

const settle = async () => {
  await new Promise((resolve) => setImmediate(resolve));
  await nextTick();
};

test("required service editor stages employee assignments and inherits portion or product duration", async t => {
  const { form } = mountedForm(t);
  await settle();
  const service = { ...product, require_select_employee: true, service_duration_min: 60, modifier_groups: [],
    portions: [
      { id: 'long', label: '', label_en: '90-minute massage', price_minor: 2500, price_list_id: 'normal', duration_min: 90 },
      { id: 'normal', label: '', label_en: '', label_km: '', price_minor: 1500, price_list_id: 'normal', duration_min: null },
    ] };
  const line = form.draft.value.lines[0];
  form.selectProduct(line, service);
  assert.equal(form.itemEditorOpen.value, true);
  assert.equal(line.portionName, '90-minute massage');
  assert.equal(form.itemDraft.value.serviceDurationMin, 90);
  assert.equal(form.itemValid.value, false);
  form.itemDraft.value.commissions.push({ employeeId: 'therapist', employeeName: 'Therapist', rateType: 'standard_rate', amount: '4.25', durationMin: 90 });
  assert.equal(form.itemValid.value, true);
  form.applyItemEdit();
  assert.deepEqual(model.saleLinePayload(line, 'USD').commissions, [{ employee_id: 'therapist', rate_type: 'standard_rate', rate: 425, duration_min: 90, note: null }]);
  await form.editItem(line);
  form.itemDraft.value.commissions[0].amount = 99;
  form.closeItemEditor();
  assert.equal(line.commissions[0].amount, '4.25', 'cancelling does not mutate saved item assignments');
  await form.editItem(line);
  form.selectPortion(form.itemDraft.value, 'normal');
  assert.equal(form.itemDraft.value.portionName, 'Normal', 'blank portion labels have a readable fallback');
  assert.equal(form.itemDraft.value.serviceDurationMin, 60);
  assert.equal(form.itemDraft.value.commissions[0].durationMin, 60);
  form.itemDraft.value.commissions.push({ ...form.itemDraft.value.commissions[0] });
  assert.equal(form.itemValid.value, false, 'duplicate employee/type assignments are rejected');
  form.itemDraft.value.commissions[1].rateType = 'ot_rate';
  assert.equal(form.itemValid.value, true);
  form.itemDraft.value.commissions[1].amount = '-1';
  assert.equal(form.itemValid.value, false);
  form.itemDraft.value.commissions[1].amount = 1000;
  form.applyItemEdit();
  assert.equal(line.commissions.length, 2);
  assert.equal(model.saleLinePayload(line, 'KHR').commissions[1].rate, 1000, 'KHR amounts retain whole riel');
});
const quoteDelay = async () => {
  await new Promise((resolve) => setTimeout(resolve, 740));
  await settle();
};
function mountedForm(
  t,
  { record = null, quoteHandler, saveHandler, uploadHandler } = {},
) {
  const events = [],
    calls = [];
  const formContext = {
    config: {
      default_customer_id: "member",
      default_sale_type: "take_away",
      table_mode: "disabled",
    },
    taxes: { tax_rules: [], default_tax_rule_id: null },
    currency: "USD",
    branch_id: "main",
    secondary_exchange_rate: 4000,
    payment_types: [
      { id: "cash", name: "Cash", currency: "USD", kind: "cash" },
    ],
    working_days: [],
    cashier_shifts: [],
    business_date: "2026-12-02",
    unavailable: "",
    sale_types: [{ code: "take_away", name: "Take Away" }],
    tables: [],
    delivery_companies: [],
  };
  globalThis.__saleFormTestStore = {
    preferredBranchId: branches => branches[0]?.id ?? "",
    business: { currency: "USD", name: "Cafe", contactNumbers: [] },
    async request(path, init) {
      calls.push({ path, ...init });
      if (path.endsWith("/attachments") && init?.method === "POST")
        return uploadHandler(path, init);
      if (path.includes("/document-number-matches?"))
        return { duplicate_sales: [], duplicate_count: 0 };
      if (
        !init?.method &&
        !path.endsWith("/form-options") &&
        /^\/api\/admin\/pos\/sales\/[^/?]+$/.test(path)
      )
        return {
          sale: {
            id: path.split("/").at(-1),
            document_number: "Saved invoice",
          },
          lines: [],
          payments: [],
          voided_lines: [],
          previous_payments: [],
          related_sales: [],
          reopens: [],
        };
      if (path.endsWith("form-options"))
        return {
          document_series: [
            {
              id: "invoice-series",
              name: "Sales",
              table_name: "sales",
              template: "INV-",
              reset: "continues",
              digits: 4,
            },
          ],
          branches: [{ id: "main", name: "Main", is_default: 1 }],
          profiles: [
            {
              id: "register",
              name: "Register",
              branch_name: "Main",
              branch_id: "main",
            },
          ],
          customers: [
            { id: "walkin", name: "Walk in", is_walk_in: 1 },
            { id: "member", name: "Member" },
          ],
        };
      if (path.includes("form-context")) return formContext;
      if (path.includes("/quote?"))
        return quoteHandler
          ? quoteHandler(path, init)
          : {
              lines: JSON.parse(init.body).lines.map((line) => ({
                line_key: line.line_key,
                total_minor: 200,
                unit_price_minor: 200,
              })),
              paid_minor: 0,
              balance_minor: 200,
              payment_status: "unpaid",
              totals: {
                subtotal_minor: 200,
                discount_minor: 0,
                tax_minor: 0,
                total_minor: 200,
                payable_minor: 200,
              },
            };
      if (path.endsWith("/form") && !init?.method) return record;
      const result = saveHandler
        ? await saveHandler(path, init)
        : { id: "saved-sale" };
      const body = JSON.parse(init.body);
      return {
        document_series_id: body.document_series_id,
        document_number: body.document_number || "INV-0001",
        branch_id: body.branch_id,
        profile_id: body.profile_id,
        origin: "admin",
        status: "open",
        revision: (body.revision || 0) + 1,
        currency: "USD",
        customer_id: body.customer_id,
        table_id: body.table_id,
        sale_type: body.sale_type,
        business_date: body.posting_date,
        working_day_id: body.working_day_id,
        shift_id: body.shift_id,
        note: body.note,
        activity: {
          attachments: [],
          comments: body.activity.comments.map((comment) => ({
            ...comment,
            created_at: "2026-12-03T03:00:00Z",
            created_by: "staff",
            created_by_name: "Staff",
          })),
        },
        bill_discount: body.bill_discount,
        receipt: { tax_rule_id: body.tax_rule_id, apply_tax: body.apply_tax },
        tax_mode: body.apply_tax ? "exclusive" : "disabled",
        payments: [],
        paid_minor: 0,
        balance_minor: 200,
        payment_status: "unpaid",
        lines: body.lines.map((line) => ({
          ...line,
          unit_price_minor: 200,
          discount_minor: 0,
          base_price_override_minor: line.base_price_override_minor ?? null,
          modifiers: [],
        })),
        ...result,
      };
    },
  };
  const node = () => ({ children: [], parent: null });
  const renderer = createRenderer({
    patchProp() {},
    createElement: node,
    createText: node,
    createComment: node,
    setText() {},
    setElementText() {},
    parentNode: (child) => child.parent,
    nextSibling: () => null,
    insert(child, parent) {
      child.parent = parent;
      parent.children.push(child);
    },
    remove() {},
  });
  let form;
  const props = reactive({
    open: true,
    ...(record ? { saleId: record.id } : {}),
  });
  const app = renderer.createApp({
    setup() {
      form = useSaleForm(props, (...event) => events.push(event));
      return () => null;
    },
  });
  app.mount(node());
  t.after(() => app.unmount());
  return { form, props, events, calls, formContext };
}
test("sale comments save without extra quotes, preserve history, and clear on clone and new sale", async (t) => {
  const { form, calls } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  const quotes = () =>
    calls.filter((call) => call.path.includes("/quote?")).length;
  const originalQuotes = quotes();
  form.commentText.value = "First internal comment";
  form.requestClose();
  assert.equal(form.discardOpen.value, true);
  form.discardOpen.value = false;
  assert.equal(form.canSave.value, true);
  form.addComment();
  assert.equal(form.draft.value.newComments.length, 1);
  form.commentText.value = "Typed comment is saved even without Add";
  await quoteDelay();
  assert.equal(
    quotes(),
    originalQuotes,
    "comments must not trigger financial API calls",
  );
  assert.equal(form.canSave.value, true);
  await form.save();
  assert.deepEqual(
    form.record.value.activity.comments.map((comment) => comment.text),
    ["First internal comment", "Typed comment is saved even without Add"],
  );
  assert.equal(form.commentText.value, "");
  assert.deepEqual(form.draft.value.newComments, []);
  form.requestClose();
  assert.equal(form.discardOpen.value, false);
  await quoteDelay();
  form.commentText.value = "x".repeat(2001);
  assert.equal(form.canSave.value, false);
  form.commentText.value = "Remove me";
  form.addComment();
  form.removeComment(form.draft.value.newComments[0].id);
  assert.deepEqual(form.draft.value.newComments, []);
  form.draft.value.attachments.push({
    id: "attachment-test",
    name: "Proof.pdf",
  });
  form.commentText.value = "Do not clone activity";
  form.cloneSale();
  assert.deepEqual(form.draft.value.attachments, []);
  assert.deepEqual(form.draft.value.newComments, []);
  assert.equal(form.commentText.value, "");
  assert.deepEqual(form.savedComments.value, []);
  form.commentText.value = "New invoice clears this";
  form.newSale();
  assert.equal(form.commentText.value, "");
});

test("sale attachment uploads block save, validate limits, and do not recalculate totals", async (t) => {
  let resolveUpload;
  const attachment = {
    id: "attachment-proof",
    name: "Proof.pdf",
    size: 5,
    content_type: "application/pdf",
    added_at: "2026-12-03T00:00:00Z",
    added_by: "staff",
    added_by_name: "Staff",
  };
  const { form, calls, events } = mountedForm(t, {
    uploadHandler: async () =>
      new Promise((resolve) => {
        resolveUpload = resolve;
      }),
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  const count = calls.filter((call) => call.path.includes("/quote?")).length;
  const picker = {
    files: [new File(["proof"], "Proof.pdf", { type: "application/pdf" })],
    value: "file",
  };
  const upload = form.uploadAttachments({ target: picker });
  assert.equal(picker.value, "");
  assert.equal(form.uploadingAttachments.value, true);
  assert.equal(form.canSave.value, false);
  form.requestClose();
  assert.deepEqual(events, []);
  resolveUpload(attachment);
  await upload;
  assert.equal(form.uploadingAttachments.value, false);
  assert.deepEqual(
    form.draft.value.attachments.map((file) => file.id),
    [attachment.id],
  );
  assert.equal(form.canSave.value, true);
  await quoteDelay();
  assert.equal(
    calls.filter((call) => call.path.includes("/quote?")).length,
    count,
  );
  form.removeAttachment(attachment.id);
  assert.deepEqual(form.draft.value.attachments, []);
  await form.uploadAttachments({
    target: { files: [new File([], "empty.pdf")], value: "" },
  });
  assert.equal(form.attachmentError.value, "saleForm.attachmentSizeLimit");
  form.draft.value.attachments = Array.from({ length: 20 }, (_, i) => ({
    ...attachment,
    id: "file-" + i,
  }));
  await form.uploadAttachments({ target: picker });
  assert.equal(form.attachmentError.value, "saleForm.attachmentLimit");
});

test("form lifecycle respects profile defaults and saves only the current validated quote", async (t) => {
  const { form, events, calls } = mountedForm(t);
  await settle();
  assert.equal(form.loading.value, false);
  assert.equal(form.draft.value.customerId, "member");
  assert.equal(form.canSave.value, false);
  assert.equal(form.draft.value.branchId, "main");
  assert.equal(form.draft.value.profileId, "", "a POS profile is optional");
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  assert.equal(form.canSave.value, true);
  await form.save();
  assert.deepEqual(events, [["saved", "saved-sale"]]);
  assert.equal(
    form.record.value.id,
    "saved-sale",
    "saving retains the open invoice",
  );
  const request = calls.find(
    (call) => call.method === "POST" && !call.path.includes("quote"),
  );
  assert.equal(JSON.parse(request.body).expected_total_minor, 200);
  assert.ok(request.headers["Idempotency-Key"]);
  form.requestClose();
  assert.deepEqual(events.at(-1), ["close"]);
});
test("changing a row cancels stale quotes and prevents saving until fresh totals arrive", async (t) => {
  const pending = [];
  const { form } = mountedForm(t, {
    quoteHandler: (path, init) =>
      new Promise((resolve) => pending.push({ init, resolve })),
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  assert.equal(pending.length, 1);
  form.draft.value.lines[0].quantity = 2;
  assert.equal(pending[0].init.signal.aborted, true);
  assert.equal(form.canSave.value, false);
  pending[0].resolve({ lines: [], totals: { total_minor: 999 } });
  await settle();
  assert.equal(form.quote.value, null);
  await quoteDelay();
  pending[1].resolve({
    lines: [{ total_minor: 400 }],
    totals: { total_minor: 400 },
  });
  await settle();
  assert.equal(form.quote.value.totals.total_minor, 400);
  assert.equal(form.canSave.value, true);
  form.requestClose();
  assert.equal(form.discardOpen.value, true);
});
test("save retries retain draft values and reuse the idempotency key", async (t) => {
  let attempts = 0;
  const keys = [];
  const { form } = mountedForm(t, {
    saveHandler: (path, init) => {
      keys.push(init.headers["Idempotency-Key"]);
      if (++attempts === 1) throw Error("Connection lost");
      return { id: "retry-sale" };
    },
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  await form.save();
  assert.equal(form.saveError.value, "Connection lost");
  assert.equal(form.draft.value.lines[0].productId, "coffee");
  await form.save();
  assert.equal(keys[0], keys[1]);
});

test("editing preserves saved fields and loading product metadata does not mark a sale dirty", async (t) => {
  const record = {
    id: "existing-sale",
    branch_id: "main",
    origin: "pos",
    profile_id: "register",
    revision: 4,
    status: "submitted",
    currency: "USD",
    business_date: "2026-12-01",
    customer_id: "walkin",
    table_id: null,
    sale_type: "take_away",
    guest_cover: null,
    receipt: {},
    note: "Saved note",
    lines: [
      {
        line_key: "saved-key",
        product_id: "coffee",
        product_name: "Saved coffee",
        product_code: "CF",
        portion_id: null,
        portion_name: null,
        price_list_id: "normal",
        quantity: 2,
        unit_price_minor: 200,
        base_price_override_minor: null,
        modifiers: [],
        discount_minor: 0,
        discount_bps: null,
        ordered_at: "2026-12-01T02:00:00Z",
        order_session: "saved-order",
      },
    ],
  };
  const { form, events, calls } = mountedForm(t, { record });
  await settle();
  assert.equal(form.draft.value.customerId, "walkin");
  assert.equal(form.draft.value.postingDate, "2026-12-01");
  form.draft.value.lines[0].product = {
    ...product,
    portions: [],
    modifier_groups: [],
  };
  await settle();
  form.requestClose();
  assert.deepEqual(events, [["close"]]);
  assert.equal(form.discardOpen.value, false);
  await quoteDelay();
  await form.save();
  const body = JSON.parse(calls.find((call) => call.method === "PATCH").body);
  assert.equal(body.revision, 4);
  assert.equal(body.lines[0].line_key, "saved-key");
  assert.equal(body.lines[0].order_session, "saved-order");
  assert.equal(body.note, "Saved note");
});

test("Save and New keeps the form open with a fresh draft; Clone never copies payments", async (t) => {
  const { form, events } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  await form.save();
  const originalKey = form.draft.value.lines[0].key;
  form.draft.value.payments.push({
    key: "deposit",
    paymentTypeId: "cash",
    currency: "USD",
    amount: 1,
    paymentDate: "2026-11-30",
    reference: "Deposit",
  });
  form.cloneSale();
  assert.equal(form.record.value, null);
  assert.equal(form.draft.value.branchId, "main");
  assert.equal(form.draft.value.lines[0].productId, "coffee");
  assert.notEqual(form.draft.value.lines[0].key, originalKey);
  assert.equal(form.draft.value.payments.length, 0);
  assert.equal(form.draft.value.workingDayId, "");
  assert.equal(form.draft.value.shiftId, "");
  await quoteDelay();
  await form.saveAndNew();
  assert.equal(form.record.value, null);
  assert.equal(form.draft.value.lines[0].productId, "");
  assert.equal(form.draft.value.branchId, "main");
  assert.equal(
    events.some((event) => event[0] === "close"),
    false,
  );
  assert.equal(events.filter((event) => event[0] === "saved").length, 2);
});
test("the item dialog stages changes, applies quantity/price/unit/free state, and cancels cleanly", async (t) => {
  const { form } = mountedForm(t);
  await settle();
  const line = form.draft.value.lines[0];
  form.selectProduct(line, {
    ...product,
    unit: "cup",
    portions: [],
    modifier_groups: [],
  });
  await form.editItem(line);
  form.itemDraft.value.quantity = 3;
  form.itemDraft.value.note = "Extra warm";
  form.itemDraft.value.unit = "glass";
  form.changePrice(form.itemDraft.value, "4.25");
  assert.equal(line.quantity, 1, "the invoice changes only when Apply is used");
  form.applyItemEdit();
  assert.equal(line.quantity, 3);
  assert.equal(line.unit, "glass");
  assert.equal(line.basePriceOverride, 425);
  assert.equal(line.note, "Extra warm");
  await form.editItem(line);
  form.itemDraft.value.quantity = 8;
  form.closeItemEditor();
  assert.equal(line.quantity, 3);
  await form.editItem(line);
  form.changeDiscount(form.itemDraft.value, "1");
  form.setItemFree(true);
  form.itemDraft.value.freeReason = "Courtesy";
  form.applyItemEdit();
  assert.equal(line.isFree, true);
  assert.equal(line.freeReason, "Courtesy");
  assert.equal(line.discount, 0);
});
test("new blank rows do not block saving and dated payment rows produce a partial balance", async (t) => {
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const body = JSON.parse(init.body);
      const paid = body.payments.reduce(
        (sum, row) => sum + row.amount_minor,
        0,
      );
      return {
        lines: body.lines.map((line) => ({
          line_key: line.line_key,
          unit_price_minor: 200,
          total_minor: 200,
        })),
        totals: {
          subtotal_minor: 200,
          discount_minor: 0,
          tax_minor: 0,
          total_minor: 200,
          payable_minor: 200,
        },
        paid_minor: paid,
        balance_minor: 200 - paid,
        payment_status:
          paid === 200 ? "paid" : paid ? "partially_paid" : "unpaid",
      };
    },
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  form.addLine();
  await quoteDelay();
  assert.equal(form.canSave.value, true);
  form.addPayment();
  form.paymentDraft.value.amount = 1;
  form.paymentDraft.value.paymentDate = "2026-11-30";
  form.applyPayment();
  await quoteDelay();
  assert.equal(form.paymentStatus.value, "partially_paid");
  assert.equal(form.quote.value.balance_minor, 100);
  await form.save();
  const body = JSON.parse(
    calls.find((call) => call.method === "POST" && !call.path.includes("quote"))
      .body,
  );
  assert.equal(body.lines.length, 1);
  assert.equal(body.payments[0].payment_date, "2026-11-30");
  assert.equal(body.profile_id, null);
  assert.equal(body.branch_id, "main");
});

test("local item paging preserves edits, follows appended rows, and clamps after removals", (t) => {
  const scope = effectScope();
  t.after(() => scope.stop());
  const draft = ref({
    lines: Array.from({ length: 45 }, () => model.emptySaleLine()),
  });
  const items = useSaleItems(draft, ref("USD"));
  const paging = scope.run(() => useSaleItemsPaging(draft, items.addLine));
  assert.equal(paging.itemPageSize.value, 20);
  assert.equal(paging.itemPages.value, 3);
  assert.equal(paging.pagedItems.value.length, 20);
  paging.setItemPage(2);
  assert.equal(paging.pagedItems.value[0].index, 20);
  paging.pagedItems.value[0].line.quantity = 7;
  assert.equal(draft.value.lines[20].quantity, 7);
  paging.setItemPageSize("50");
  assert.equal(paging.itemPage.value, 1);
  assert.equal(paging.pagedItems.value.length, 45);
  paging.setItemPageSize("20");
  paging.addPagedItem();
  assert.equal(paging.itemPage.value, 3);
  assert.equal(
    paging.pagedItems.value.at(-1).line.key,
    draft.value.lines.at(-1).key,
  );
  draft.value.lines = draft.value.lines.slice(0, 20);
  assert.equal(paging.itemPage.value, 1);
  assert.equal(paging.itemPages.value, 1);
});

test("saving a paged product table submits items from every page", async (t) => {
  const { form, calls } = mountedForm(t);
  await settle();
  for (let index = 0; index < 25; index++) {
    if (index) form.addLine();
    form.selectProduct(form.draft.value.lines[index], {
      ...product,
      portions: [],
      modifier_groups: [],
    });
  }
  const scope = effectScope();
  t.after(() => scope.stop());
  const paging = scope.run(() => useSaleItemsPaging(form.draft, form.addLine));
  paging.setItemPage(2);
  paging.pagedItems.value[0].line.quantity = 5;
  await quoteDelay();
  await form.save();
  const body = JSON.parse(
    calls.find((call) => call.method === "POST" && !call.path.includes("quote"))
      .body,
  );
  assert.equal(body.lines.length, 25);
  assert.equal(body.lines[20].quantity, 5);
  assert.equal(body.lines[0].quantity, 1);
});

test("printing saves first and opens the existing invoice preview from saved detail", async (t) => {
  const { form, calls } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  form.draft.value.documentNumber = "MANUAL-777";
  await quoteDelay();
  await form.formPrintOptions.value[1].onClick();
  const saveIndex = calls.findIndex(
    (call) => call.method === "POST" && !call.path.includes("quote"),
  );
  const detailIndex = calls.findIndex(
    (call) => call.path === "/api/admin/pos/sales/saved-sale",
  );
  assert.ok(saveIndex >= 0 && detailIndex > saveIndex);
  assert.equal(JSON.parse(calls[saveIndex].body).document_number, "MANUAL-777");
  assert.equal(form.previewSnapshot.value.format, "a5");
  assert.equal(form.previewSnapshot.value.detail.sale.id, "saved-sale");
  assert.equal(form.record.value.id, "saved-sale");
  assert.equal(form.printLoading.value, false);
});

test("printing stops when saving fails and does not fetch or preview an older invoice", async (t) => {
  const { form, calls } = mountedForm(t, {
    saveHandler: () => {
      throw Error("Save rejected");
    },
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  await form.formPrintOptions.value[0].onClick();
  assert.equal(form.saveError.value, "Save rejected");
  assert.equal(form.previewSnapshot.value, null);
  assert.equal(
    calls.some((call) => call.path === "/api/admin/pos/sales/saved-sale"),
    false,
  );
});

test("duplicate number checks discard stale responses and exclude the current invoice", async (t) => {
  const scope = effectScope();
  t.after(() => scope.stop());
  const number = ref("DUP-1"),
    excludeId = ref("current"),
    initial = ref(null),
    pending = [];
  const state = scope.run(() =>
    useSaleDocumentDuplicates({
      number,
      excludeId,
      initial,
      request: (value, id, signal) =>
        new Promise((resolve) => pending.push({ value, id, signal, resolve })),
    }),
  );
  await quoteDelay();
  number.value = "DUP-2";
  assert.equal(pending[0].signal.aborted, true);
  pending[0].resolve({
    duplicate_sales: [{ id: "old-match" }],
    duplicate_count: 1,
  });
  await settle();
  assert.equal(state.duplicateCount.value, 0);
  await quoteDelay();
  assert.equal(pending[1].id, "current");
  pending[1].resolve({
    duplicate_sales: [{ id: "new-match" }],
    duplicate_count: 1,
  });
  await settle();
  assert.equal(state.duplicateSales.value[0].id, "new-match");
  assert.equal(state.duplicateCount.value, 1);
});

test("payment dialog stages add and edit changes, cancels cleanly, and rejects overpayment and invalid dates", async (t) => {
  const { form } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  assert.equal(form.canSave.value, true);
  form.addPayment();
  assert.equal(form.paymentEditorOpen.value, true);
  assert.equal(form.paymentDraft.value.amount, 2);
  assert.equal(form.draft.value.payments.length, 0);
  assert.equal(form.canSave.value, false);
  form.paymentDraft.value.amount = 3;
  assert.equal(form.paymentExceedsBalance.value, true);
  form.applyPayment();
  assert.equal(form.draft.value.payments.length, 0);
  form.paymentDraft.value.amount = 1;
  form.paymentDraft.value.paymentDate = "2026-02-30";
  assert.equal(form.paymentDraftValid.value, false);
  form.paymentDraft.value.paymentDate = "2026-12-03";
  form.paymentDraft.value.reference = "Bank transfer";
  assert.equal(form.paymentDraftValid.value, true);
  form.applyPayment();
  assert.equal(form.paymentEditorOpen.value, false);
  assert.equal(form.draft.value.payments.length, 1);
  assert.equal(form.paymentRows.value[0].date, "03/12/2026");
  const saved = form.draft.value.payments[0];
  form.editPayment(saved);
  form.paymentDraft.value.amount = 0.5;
  form.closePaymentEditor();
  assert.equal(saved.amount, 1);
  form.addPayment();
  form.closePaymentEditor();
  assert.equal(form.draft.value.payments.length, 1);
});

test("payment balance uses aggregate currency rounding with saved secondary payments", (t) => {
  const scope = effectScope();
  t.after(() => scope.stop());
  const draft = ref({ payments: [], postingDate: "2026-12-02" });
  const context = ref({
    payment_types: [{ id: "cash-khr", name: "Cash KHR", currency: "KHR" }],
    business_date: "2026-12-02",
    secondary_exchange_rate: 4000,
  });
  const quote = ref({ balance_minor: 199 });
  // 20 riel rounds to one US cent. Saved and new secondary tenders round together.
  const record = ref({
    payments: [
      {
        id: "saved",
        payment_type_name: "Cash",
        payment_date: "2026-12-01",
        currency: "KHR",
        amount_minor: 20,
      },
    ],
    secondary_exchange_rate: "4000",
  });
  const payments = scope.run(() =>
    useSalePayments(draft, context, quote, ref("USD"), record),
  );
  payments.addPayment();
  assert.equal(payments.paymentDraft.value.amount, 7960);
  assert.equal(payments.paymentDraftValid.value, true);
  payments.paymentDraft.value.amount = 8000;
  assert.equal(payments.paymentExceedsBalance.value, true);
  payments.fillPaymentBalance();
  payments.applyPayment();
  assert.equal(draft.value.payments.length, 1);
  quote.value = { balance_minor: 0 };
  payments.editPayment(draft.value.payments[0]);
  assert.equal(payments.paymentEditorBalance.value, 199);
  payments.paymentDraft.value.amount = 6000;
  assert.equal(payments.paymentDraftValid.value, true);
  payments.applyPayment();
  assert.equal(draft.value.payments[0].amount, 6000);
});

test("sale dates keep ISO API values, display day/month/year, and reject impossible calendar dates", async (t) => {
  for (const date of ["2026-12-03", "2024-02-29", "2026-01-01"])
    assert.equal(model.validSaleDate(date), true, date);
  for (const date of [
    "03/12/2026",
    "2026-02-29",
    "2026-04-31",
    "0000-01-01",
    "",
    "2026-13-01",
  ])
    assert.equal(model.validSaleDate(date), false, date);
  const { form } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  form.draft.value.postingDate = "2026-02-30";
  assert.equal(form.fieldsValid.value, false);
  form.draft.value.postingDate = "2026-12-03";
  assert.equal(form.fieldsValid.value, true);
  assert.equal(form.draft.value.postingDate, "2026-12-03");
  assert.equal(form.detailsOpen.value, false);
  form.draft.value.note = "Keep this note";
  form.detailsOpen.value = true;
  form.detailsOpen.value = false;
  assert.equal(form.draft.value.note, "Keep this note");
  form.draft.value.saleType = "delivery";
  await nextTick();
  assert.equal(form.detailsOpen.value, true);
});

test("item discounts update the row label, summary and save payload; tax can be toggled without losing the discount", async (t) => {
  const responses = {
    amount: { discount: 50, tax: 0, total: 150 },
    percent: { discount: 20, tax: 0, total: 180 },
    taxed: { discount: 20, tax: 18, total: 198 },
    cleared: { discount: 0, tax: 0, total: 200 },
  };
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const body = JSON.parse(init.body),
        line = body.lines[0];
      const result =
        responses[
          body.apply_tax
            ? "taxed"
            : line.discount_bps
              ? "percent"
              : line.discount_minor
                ? "amount"
                : "cleared"
        ];
      return {
        lines: [
          {
            line_key: line.line_key,
            unit_price_minor: 200,
            subtotal_minor: 200,
            discount_minor: result.discount,
            total_minor: result.total,
          },
        ],
        totals: {
          subtotal_minor: 200,
          discount_minor: result.discount,
          tax_minor: result.tax,
          total_minor: result.total,
          payable_minor: result.total,
        },
        paid_minor: 0,
        balance_minor: result.total,
        payment_status: "unpaid",
      };
    },
  });
  await settle();
  form.context.value.taxes = {
    tax_rules: [{ id: "vat", tax_name: "VAT 10%", tax_mode: "exclusive" }],
    default_tax_rule_id: "vat",
    tax_mode: "exclusive",
    tax_rate_bps: 1000,
  };
  const line = form.draft.value.lines[0];
  form.selectProduct(line, { ...product, portions: [], modifier_groups: [] });
  await quoteDelay();
  await form.editItem(line);
  form.changeDiscount(form.itemDraft.value, "0.50");
  form.applyItemEdit();
  assert.equal(form.canSave.value, false, "wait for a fresh discounted quote");
  await quoteDelay();
  assert.equal(form.lineQuote(line).total_minor, 150);
  assert.equal(form.itemDiscountMinor.value, 50);
  assert.equal(form.lineDiscountLabel(line), "-$0.50");
  await form.editItem(line);
  form.setItemDiscountMode("percent");
  form.setItemDiscountPercent("10");
  form.applyItemEdit();
  await quoteDelay();
  assert.equal(form.lineQuote(line).total_minor, 180);
  assert.equal(form.itemDiscountMinor.value, 20);
  assert.equal(form.lineDiscountLabel(line), "-$0.20 · 10%");
  form.setApplyTax(true);
  assert.equal(form.draft.value.taxRuleId, "vat");
  assert.equal(form.canSave.value, false);
  await quoteDelay();
  assert.equal(form.quote.value.totals.total_minor, 198);
  assert.equal(form.quote.value.totals.tax_minor, 18);
  assert.equal(form.itemDiscountMinor.value, 20);
  form.setApplyTax(false);
  await quoteDelay();
  assert.equal(form.quote.value.totals.total_minor, 180);
  assert.equal(form.draft.value.lines[0].discountBps, 1000);
  assert.equal(await form.save(), true);
  const saved = JSON.parse(
    calls.find(
      (call) => call.method === "POST" && !call.path.includes("/quote"),
    ).body,
  );
  assert.equal(saved.apply_tax, false);
  assert.equal(saved.tax_rule_id, null);
  assert.equal(saved.lines[0].discount_bps, 1000);
  assert.equal(saved.lines[0].discount_minor, 0);
  assert.equal(saved.expected_total_minor, 180);
  assert.equal(
    form.draft.value.applyTax,
    false,
    "saving must not restore default tax",
  );
  const reloadedLine = form.draft.value.lines[0];
  reloadedLine.discount = 0.2;
  reloadedLine.discountNote = "Previous percentage";
  await form.editItem(reloadedLine);
  form.setItemDiscountPercent("0");
  form.applyItemEdit();
  await quoteDelay();
  assert.equal(reloadedLine.discountBps, null);
  assert.equal(
    reloadedLine.discount,
    0,
    "cleared percentage must not become a fixed discount",
  );
  assert.equal(reloadedLine.discountNote, "");
  assert.equal(form.itemDiscountMinor.value, 0);
  assert.equal(form.lineQuote(reloadedLine).total_minor, 200);
});

test("whole-bill discounts retain amount/percentage, update tax and balance, and survive save and clone", async (t) => {
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const body = JSON.parse(init.body),
        discount = body.bill_discount;
      const result = discount?.percent_bps
        ? { off: 50, tax: 15, total: 165 }
        : discount?.amount_minor
          ? { off: 40, tax: 16, total: 176 }
          : { off: 0, tax: 20, total: 220 };
      return {
        lines: [
          {
            line_key: body.lines[0].line_key,
            unit_price_minor: 200,
            subtotal_minor: 200,
            discount_minor: 0,
            total_minor: 220,
          },
        ],
        bill_discount_base_minor: 200,
        totals: {
          subtotal_minor: 200,
          discount_minor: result.off,
          tax_minor: result.tax,
          total_minor: result.total,
          payable_minor: result.total,
        },
        paid_minor: 100,
        balance_minor: result.total - 100,
        payment_status: "partially_paid",
      };
    },
  });
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  form.setBillDiscountMode("amount");
  form.draft.value.billDiscountValue = 0.4;
  form.draft.value.billDiscountNote = "Loyalty";
  await quoteDelay();
  assert.equal(form.billDiscountMinor.value, 40);
  assert.equal(form.itemDiscountMinor.value, 0);
  assert.equal(form.quote.value.totals.tax_minor, 16);
  assert.equal(form.quote.value.balance_minor, 76);
  form.setBillDiscountMode("percent");
  assert.equal(form.draft.value.billDiscountValue, 0);
  form.draft.value.billDiscountValue = 25;
  await quoteDelay();
  assert.equal(form.billDiscountMinor.value, 50);
  assert.equal(form.quote.value.totals.tax_minor, 15);
  assert.equal(form.quote.value.balance_minor, 65);
  form.draft.value.billDiscountValue = 101;
  assert.equal(form.billDiscountValid.value, false);
  assert.equal(form.canSave.value, false);
  assert.equal(form.quote.value, null);
  form.draft.value.billDiscountValue = 25;
  await quoteDelay();
  form.draft.value.note = "Customer will collect tomorrow";
  await quoteDelay();
  assert.equal(await form.save(), true);
  const saved = JSON.parse(
    calls.find(
      (call) => call.method === "POST" && !call.path.includes("/quote"),
    ).body,
  );
  assert.deepEqual(saved.bill_discount, { percent_bps: 2500, note: "Loyalty" });
  assert.equal(saved.expected_total_minor, 165);
  assert.equal(saved.note, "Customer will collect tomorrow");
  assert.equal(form.draft.value.billDiscountMode, "percent");
  assert.equal(form.draft.value.billDiscountValue, 25);
  form.cloneSale();
  assert.equal(form.draft.value.billDiscountValue, 25);
  assert.equal(form.draft.value.billDiscountMode, "percent");
  form.setBillDiscountMode("none");
  await quoteDelay();
  assert.equal(form.billDiscountPayload.value, null);
  assert.equal(form.billDiscountMinor.value, 0);
  assert.equal(form.quote.value.totals.total_minor, 220);
  assert.equal(form.draft.value.note, "Customer will collect tomorrow");
});

test("sale quote waits 700 ms after the latest edit and sends only the final values", async (t) => {
  t.mock.timers.enable({ apis: ["setTimeout"] });
  const { form, calls } = mountedForm(t);
  await settle();
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  const quotes = () => calls.filter((call) => call.path.includes("/quote?"));
  t.mock.timers.tick(699);
  assert.equal(quotes().length, 0);
  form.setBillDiscountMode("amount");
  form.draft.value.billDiscountValue = 0.2;
  t.mock.timers.tick(699);
  assert.equal(quotes().length, 0);
  form.draft.value.billDiscountValue = 0.3;
  form.draft.value.lines[0].quantity = 3;
  t.mock.timers.tick(699);
  assert.equal(quotes().length, 0);
  assert.equal(form.canSave.value, false);
  t.mock.timers.tick(1);
  await settle();
  assert.equal(quotes().length, 1);
  const body = JSON.parse(quotes()[0].body);
  assert.equal(body.bill_discount.amount_minor, 30);
  assert.equal(body.lines[0].quantity, 3);
  assert.equal(form.canSave.value, true);
});

test("inline item discounts retain the chosen type and validate partial percentage input", () => {
  const { line, items } = fixture();
  items.selectProduct(line, { ...product, portions: [], modifier_groups: [] });
  items.setLineDiscountMode(line, "percent");
  items.changeLineDiscount(line, "10");
  assert.equal(line.discountBps, 1000);
  assert.equal(line.discount, 0);
  assert.equal(line.discountPercent, "10");
  assert.equal(model.validSaleLine(line, "USD"), true);
  items.changeLineDiscount(line, "");
  assert.equal(line.discountPercent, "");
  assert.equal(model.validSaleLine(line, "USD"), false);
  items.changeLineDiscount(line, "100.001");
  assert.equal(model.validSaleLine(line, "USD"), false);
  items.changeLineDiscount(line, "0");
  assert.equal(line.discountMode, "percent");
  assert.equal(line.discountBps, null);
  assert.equal(model.validSaleLine(line, "USD"), true);
  items.setLineDiscountMode(line, "amount");
  items.changeLineDiscount(line, "0.75");
  assert.equal(line.discount, "0.75");
  assert.equal(line.discountBps, null);
  assert.equal(model.saleLinePayload(line, "USD").discount_minor, 75);
  assert.equal(
    model.saleLinePayload(line, "USD").discount_mode,
    undefined,
    "UI state is not sent to the API",
  );
});

test("inline amount/percentage edits update item totals, summary, tax and partial balance after debounce", async (t) => {
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const line = JSON.parse(init.body).lines[0];
      const values = line.discount_bps
        ? { off: 20, tax: 18, total: 198 }
        : line.discount_minor
          ? { off: 50, tax: 15, total: 165 }
          : { off: 0, tax: 20, total: 220 };
      return {
        lines: [
          {
            line_key: line.line_key,
            unit_price_minor: 200,
            subtotal_minor: 200,
            discount_minor: values.off,
            total_minor: values.total,
          },
        ],
        totals: {
          subtotal_minor: 200,
          discount_minor: values.off,
          tax_minor: values.tax,
          total_minor: values.total,
          payable_minor: values.total,
        },
        paid_minor: 100,
        balance_minor: values.total - 100,
        payment_status: "partially_paid",
      };
    },
  });
  await settle();
  const line = form.draft.value.lines[0];
  form.selectProduct(line, { ...product, portions: [], modifier_groups: [] });
  await quoteDelay();
  form.changeLineDiscount(line, "0.50");
  assert.equal(form.canSave.value, false);
  await quoteDelay();
  assert.equal(form.lineQuote(line).total_minor, 165);
  assert.equal(form.itemDiscountMinor.value, 50);
  assert.equal(form.quote.value.totals.tax_minor, 15);
  assert.equal(form.quote.value.balance_minor, 65);
  form.setLineDiscountMode(line, "percent");
  form.changeLineDiscount(line, "10");
  await quoteDelay();
  assert.equal(form.itemDiscountMinor.value, 20);
  assert.equal(form.quote.value.totals.tax_minor, 18);
  assert.equal(form.quote.value.totals.total_minor, 198);
  assert.equal(form.quote.value.balance_minor, 98);
  const count = calls.filter((call) => call.path.includes("/quote")).length;
  form.changeLineDiscount(line, "");
  await quoteDelay();
  assert.equal(form.canSave.value, false);
  assert.equal(form.quote.value, null);
  assert.equal(
    calls.filter((call) => call.path.includes("/quote")).length,
    count,
  );
  form.changeLineDiscount(line, "0");
  await quoteDelay();
  assert.equal(form.itemDiscountMinor.value, 0);
  assert.equal(form.quote.value.balance_minor, 120);
  assert.equal(form.canSave.value, true);
});

test("bill discount popover opens from zero, retains live edits on dismissal, and closes when cleared", async (t) => {
  const { form } = mountedForm(t);
  await settle();
  assert.equal(form.billDiscountPopoverOpen.value, false);
  assert.equal(form.billDiscountPayload.value, null);
  form.setBillDiscountPopoverOpen(true);
  assert.equal(form.billDiscountPopoverOpen.value, true);
  assert.equal(form.draft.value.billDiscountMode, "amount");
  form.draft.value.billDiscountValue = 1;
  form.draft.value.billDiscountNote = "Member offer";
  form.setBillDiscountPopoverOpen(false);
  assert.deepEqual(form.billDiscountPayload.value, {
    amount_minor: 100,
    note: "Member offer",
  });
  form.setBillDiscountPopoverOpen(true);
  assert.equal(form.draft.value.billDiscountValue, 1);
  assert.equal(form.draft.value.billDiscountNote, "Member offer");
  form.setBillDiscountMode("none");
  assert.equal(form.billDiscountPopoverOpen.value, false);
  assert.equal(form.billDiscountPayload.value, null);
});

test("sale form uses the server calculator when switching tax modes and editing item and bill discounts", async (t) => {
  const exclusive = {
    id: "added-vat",
    tax_name: "VAT added",
    tax_mode: "exclusive",
    tax_1_name: "VAT",
    tax_1_rate: 10,
    calculate_tax_1_after_discount: true,
    tax_2_name: "",
    tax_2_rate: 0,
    calculate_tax_2_after_adding_tax_1: false,
    calculate_tax_2_after_discount: true,
    tax_3_name: "",
    tax_3_rate: 0,
    calculate_tax_3_after_adding_tax_1: false,
    calculate_tax_3_after_adding_tax_2: false,
    calculate_tax_3_after_discount: true,
  };
  const inclusive = {
    ...exclusive,
    id: "included-vat",
    tax_name: "VAT included",
    tax_mode: "inclusive",
  };
  const rules = [exclusive, inclusive];
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const body = JSON.parse(init.body);
      const rule = body.apply_tax
        ? rules.find((rule) => rule.id === body.tax_rule_id)
        : null;
      const mode = rule?.tax_mode || "disabled";
      const lines = body.lines.map((line) => {
        const price = line.base_price_override_minor ?? 11000;
        return {
          ...line,
          unit_price_minor: price,
          allow_discount: 1,
          ...saleMath.saleLineTotals(
            saleMath.lineGross(price, line.quantity),
            mode,
            0,
            rule,
            line.discount_minor,
            line.discount_bps,
          ),
        };
      });
      const totals = saleMath.discountedSaleAmounts(
        lines,
        body.bill_discount,
        mode,
        0,
        rule,
      );
      const paid = body.payments.reduce(
        (sum, payment) => sum + payment.amount_minor,
        0,
      );
      return {
        lines,
        totals: { ...totals, payable_minor: totals.total_minor },
        bill_discount_base_minor: lines.reduce(
          (sum, line) => sum + saleMath.billDiscountBase(line),
          0,
        ),
        paid_minor: paid,
        balance_minor: totals.total_minor - paid,
        payment_status: paid ? "partially_paid" : "unpaid",
      };
    },
  });
  await settle();
  form.context.value.taxes = {
    tax_rules: rules,
    default_tax_rule_id: exclusive.id,
    tax_mode: "disabled",
    tax_rate_bps: 0,
  };
  const selected = {
    ...product,
    price_minor: 11000,
    portions: [],
    modifier_groups: [],
  };
  form.selectProduct(form.draft.value.lines[0], selected);
  form.addLine();
  form.selectProduct(form.draft.value.lines[1], selected);
  const line = form.draft.value.lines[0];
  form.draft.value.payments.push({
    key: "deposit",
    paymentTypeId: "cash",
    currency: "USD",
    amount: "50",
    paymentDate: "2026-12-02",
    reference: "Deposit",
  });
  form.selectTax("rule:" + exclusive.id);
  await quoteDelay();
  const check = (item, bill, tax, total, balance) => {
    assert.equal(form.itemDiscountMinor.value, item);
    assert.equal(form.billDiscountMinor.value, bill);
    assert.equal(form.quote.value.totals.tax_minor, tax);
    assert.equal(form.quote.value.totals.total_minor, total);
    assert.equal(form.quote.value.paid_minor, 5000);
    assert.equal(form.quote.value.balance_minor, balance);
    assert.equal(form.canSave.value, true);
  };
  check(0, 0, 2200, 24200, 19200);
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, 22000);
  assert.equal(form.noBillDiscountEligibleItems.value, false);
  form.changeLineDiscount(line, "20");
  form.setBillDiscountMode("percent");
  form.draft.value.billDiscountValue = 10;
  assert.equal(form.canSave.value, false);
  await quoteDelay();
  check(2000, 1100, 1890, 20790, 15790);
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, 11000);
  form.selectTax("rule:" + inclusive.id);
  await quoteDelay();
  check(2000, 1000, 1700, 18700, 13700);
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, 10000);
  assert.equal(form.taxInclusive.value, true);
  form.setLineDiscountMode(line, "percent");
  form.changeLineDiscount(line, "20");
  form.setBillDiscountMode("amount");
  form.draft.value.billDiscountValue = "15";
  await quoteDelay();
  check(2000, 1500, 1650, 18150, 13150);
  form.selectTax("rule:" + exclusive.id);
  await quoteDelay();
  check(2200, 1500, 1830, 20130, 15130);
  assert.equal(form.taxInclusive.value, false);
  const before = calls.filter((call) => call.path.includes("/quote")).length;
  form.changeLineDiscount(line, "10");
  form.draft.value.billDiscountValue = "5";
  form.selectTax("rule:" + inclusive.id);
  await quoteDelay();
  check(1000, 500, 1850, 20350, 15350);
  assert.equal(
    calls.filter((call) => call.path.includes("/quote")).length,
    before + 1,
    "rapid edits share the 700 ms quote debounce",
  );
  form.setBillDiscountMode("none");
  form.changeLineDiscount(line, "0");
  form.selectTax("none");
  await quoteDelay();
  check(0, 0, 0, 22000, 17000);
  form.changeLineDiscount(line, "20");
  form.changeLineDiscount(form.draft.value.lines[1], "5");
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, null);
  assert.equal(
    form.noBillDiscountEligibleItems.value,
    false,
    "an unfinished quote must not show an empty eligibility warning",
  );
  await quoteDelay();
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, 0);
  assert.equal(form.noBillDiscountEligibleItems.value, true);
  form.changeLineDiscount(line, "0");
  await quoteDelay();
  assert.equal(form.billDiscountEligibleSubtotalMinor.value, 11000);
  assert.equal(form.noBillDiscountEligibleItems.value, false);
  const bulkScope = effectScope();
  t.after(() => bulkScope.stop());
  const bulk = bulkScope.run(() =>
    useSaleItemsBulkActions({
      draft: form.draft,
      currency: form.currency,
      disabled: form.disabled,
      quote: form.quote,
      pageLines: computed(() => form.draft.value.lines),
    }),
  );
  bulk.selectAll();
  bulk.openBulkEditor();
  Object.assign(bulk.bulkDraft.value, {
    applyQuantity: true,
    quantity: "2",
    applyPrice: true,
    price: "100",
    applyDiscount: true,
    discountMode: "percent",
    discountValue: "10",
  });
  const beforeBulk = calls.filter((call) =>
    call.path.includes("/quote"),
  ).length;
  bulk.applyBulkEdit();
  assert.equal(form.quote.value, null);
  assert.equal(form.canSave.value, false);
  await quoteDelay();
  check(4000, 0, 0, 36000, 31000);
  assert.equal(
    calls.filter((call) => call.path.includes("/quote")).length,
    beforeBulk + 1,
    "all bulk row changes share one debounced quote",
  );
  assert.equal(form.noBillDiscountEligibleItems.value, true);
});

test("bulk item selection spans pages, prunes removed rows, respects disabled state and retains one blank row after deletion", async (t) => {
  const scope = effectScope();
  t.after(() => scope.stop());
  const draft = ref({ lines: [model.emptySaleLine()] });
  draft.value.lines = Array.from({ length: 45 }, () => ({
    ...model.emptySaleLine(),
    productId: "coffee",
  }));
  draft.value.lines.push(model.emptySaleLine());
  const disabled = ref(false);
  const { bulk, paging } = scope.run(() => {
    const paging = useSaleItemsPaging(draft, () => {});
    return {
      paging,
      bulk: useSaleItemsBulkActions({
        draft,
        currency: ref("USD"),
        disabled,
        quote: ref(null),
        pageLines: computed(() =>
          paging.pagedItems.value.map((row) => row.line),
        ),
      }),
    };
  });
  bulk.selectPage(true);
  assert.equal(bulk.selectedCount.value, 20);
  assert.equal(bulk.allPageSelected.value, true);
  bulk.selectRow(draft.value.lines[0].key, false);
  assert.equal(bulk.somePageSelected.value, true);
  paging.setItemPage(2);
  assert.equal(bulk.somePageSelected.value, false);
  bulk.selectPage(true);
  assert.equal(bulk.selectedCount.value, 39);
  disabled.value = true;
  bulk.deleteSelected();
  bulk.selectAll();
  assert.equal(draft.value.lines.length, 46);
  assert.equal(bulk.selectedCount.value, 39);
  disabled.value = false;
  draft.value.lines.splice(1, 1);
  assert.equal(bulk.selectedCount.value, 38);
  bulk.selectAll();
  bulk.deleteSelected();
  assert.equal(draft.value.lines.length, 1);
  assert.equal(draft.value.lines[0].productId, "");
  assert.equal(bulk.selectedCount.value, 0);
  assert.equal(paging.itemPage.value, 1);
  bulk.selectAll();
  draft.value = { lines: [model.emptySaleLine()] };
  await nextTick();
  assert.equal(bulk.selectedCount.value, 0);
});

test("bulk edits stage chosen fields, replace discounts and preserve restricted, free and unselected rows", (t) => {
  const scope = effectScope();
  t.after(() => scope.stop());
  const draft = ref({ lines: [model.emptySaleLine()] });
  const base = () => ({
    ...model.emptySaleLine(),
    productId: "coffee",
    product: { ...product, portions: [], modifier_groups: [] },
    price: 2,
    note: "Original",
  });
  draft.value.lines = [
    base(),
    { ...base(), product: undefined },
    {
      ...base(),
      product: {
        ...product,
        allow_discount: false,
        portions: [],
        modifier_groups: [],
      },
    },
    { ...base(), isFree: true, freeReason: "Gift", price: 3 },
    model.emptySaleLine(),
  ];
  draft.value.lines[0].discount = 0.5;
  const quote = ref({
    lines: draft.value.lines
      .slice(0, 4)
      .map((line, index) => ({
        line_key: line.key,
        allow_discount: index === 2 ? 0 : 1,
      })),
  });
  const bulk = scope.run(() => {
    const bulk = useSaleItemsBulkActions({
      draft,
      currency: ref("USD"),
      disabled: ref(false),
      quote,
      pageLines: computed(() => draft.value.lines),
    });
    watch(
      () => JSON.stringify(draft.value.lines),
      () => {
        quote.value = null;
      },
      { flush: "sync" },
    );
    return bulk;
  });
  bulk.selectAll();
  bulk.openBulkEditor();
  Object.assign(bulk.bulkDraft.value, {
    applyQuantity: true,
    quantity: "2.5",
    applyPrice: true,
    price: "3.75",
    applyDiscount: true,
    discountMode: "percent",
    discountValue: "10",
    discountNote: "New offer",
    applyNote: true,
    note: "Kitchen note",
  });
  assert.equal(bulk.discountableCount.value, 2);
  assert.equal(bulk.bulkValid.value, true);
  assert.equal(
    draft.value.lines[0].quantity,
    1,
    "opening and editing the bulk dialog does not mutate sale rows",
  );
  bulk.applyBulkEdit();
  assert.equal(bulk.bulkEditorOpen.value, false);
  for (const [index, line] of draft.value.lines.slice(0, 4).entries()) {
    assert.equal(line.quantity, "2.5");
    assert.equal(line.note, "Kitchen note");
    assert.equal(line.price, index === 3 ? 3 : "3.75");
    assert.equal(line.discountBps, index < 2 ? 1000 : null);
    assert.equal(
      line.discount,
      0,
      "bulk percentage discounts replace an earlier amount discount",
    );
  }
  assert.equal(
    draft.value.lines[1].discountBps,
    1000,
    "eligibility from the quote survives quote invalidation during the first row update",
  );
  assert.equal(draft.value.lines[2].discountNote, "");
  assert.equal(draft.value.lines[3].freeReason, "Gift");
  assert.equal(
    draft.value.lines[4].quantity,
    1,
    "blank rows are skipped by bulk edits",
  );
  bulk.clearSelection();
  bulk.selectRow(draft.value.lines[0].key, true);
  bulk.openBulkEditor();
  Object.assign(bulk.bulkDraft.value, { applyQuantity: true, quantity: "0" });
  assert.equal(bulk.bulkValid.value, false);
  bulk.applyBulkEdit();
  assert.equal(draft.value.lines[0].quantity, "2.5");
  Object.assign(bulk.bulkDraft.value, {
    quantity: "1.25",
    applyDiscount: true,
    discountMode: "percent",
    discountValue: "101",
  });
  assert.equal(bulk.bulkValid.value, false);
  Object.assign(bulk.bulkDraft.value, {
    discountValue: "0",
    applyQuantity: false,
    applyDiscount: false,
    applyNote: true,
    note: "",
  });
  bulk.applyBulkEdit();
  assert.equal(draft.value.lines[0].note, "");
  assert.equal(
    draft.value.lines[1].note,
    "Kitchen note",
    "unselected rows retain their values",
  );
  bulk.openBulkEditor();
  Object.assign(bulk.bulkDraft.value, {
    applyNote: true,
    note: "Cancelled edit",
  });
  bulk.bulkEditorOpen.value = false;
  assert.equal(
    draft.value.lines[0].note,
    "",
    "closing without Apply discards the staged edit",
  );
});

test("tax summary popover opens without applying tax, selects rules and no-tax, and retains changes on close", async (t) => {
  const { form, calls } = mountedForm(t, {
    quoteHandler: (path, init) => {
      const body = JSON.parse(init.body),
        tax = body.apply_tax ? 20 : 0;
      return {
        lines: [
          {
            line_key: body.lines[0].line_key,
            subtotal_minor: 200,
            unit_price_minor: 200,
            discount_minor: 0,
            total_minor: 200 + tax,
          },
        ],
        totals: {
          subtotal_minor: 200,
          discount_minor: 0,
          tax_minor: tax,
          total_minor: 200 + tax,
          payable_minor: 200 + tax,
        },
        paid_minor: 100,
        balance_minor: 100 + tax,
        payment_status: "partially_paid",
      };
    },
  });
  await settle();
  form.context.value.taxes = {
    tax_rules: [
      { id: "vat", tax_name: "VAT 10%", tax_mode: "exclusive" },
      { id: "included", tax_name: "Included VAT", tax_mode: "inclusive" },
    ],
    default_tax_rule_id: "vat",
    tax_mode: "exclusive",
    tax_rate_bps: 1000,
  };
  form.selectProduct(form.draft.value.lines[0], {
    ...product,
    portions: [],
    modifier_groups: [],
  });
  await quoteDelay();
  assert.equal(form.taxSelection.value, "none");
  assert.equal(form.taxPopoverChoices.value[0].value, "none");
  form.setTaxPopoverOpen(true);
  assert.equal(form.taxPopoverOpen.value, true);
  assert.equal(
    form.draft.value.applyTax,
    false,
    "opening the picker must not change the tax",
  );
  form.selectTax("rule:vat");
  assert.equal(form.taxSelection.value, "rule:vat");
  assert.equal(form.draft.value.applyTax, true);
  assert.equal(form.canSave.value, false);
  await quoteDelay();
  assert.equal(form.quote.value.totals.tax_minor, 20);
  assert.equal(form.quote.value.totals.total_minor, 220);
  assert.equal(form.quote.value.balance_minor, 120);
  form.setTaxPopoverOpen(false);
  assert.equal(form.draft.value.taxRuleId, "vat");
  form.setTaxPopoverOpen(true);
  form.selectTax("rule:included");
  assert.equal(form.taxInclusive.value, true);
  form.selectTax("rule:unknown");
  assert.equal(form.draft.value.taxRuleId, "included");
  form.selectTax("none");
  await quoteDelay();
  assert.equal(form.taxSelection.value, "none");
  assert.equal(form.draft.value.applyTax, false);
  assert.equal(form.quote.value.totals.tax_minor, 0);
  assert.equal(form.quote.value.balance_minor, 100);
  const body = JSON.parse(
    calls.filter((call) => call.path.includes("/quote")).at(-1).body,
  );
  assert.equal(body.apply_tax, false);
  assert.equal(body.tax_rule_id, null);
  form.newSale();
  await nextTick();
  assert.equal(form.taxPopoverOpen.value, false);
  form.context.value.taxes = {
    tax_rules: [{ id: "disabled", tax_name: "VAT 10%", tax_mode: "disabled" }],
    default_tax_rule_id: "disabled",
    tax_mode: "disabled",
    tax_rate_bps: 0,
  };
  assert.equal(form.taxRulesDisabled.value, true);
  assert.equal(form.taxAvailable.value, false);
  assert.deepEqual(
    form.taxPopoverChoices.value.map((choice) => choice.value),
    ["none", "setup:disabled"],
  );
  assert.equal(form.taxPopoverChoices.value[1].disabled, true);
  form.selectTax("none");
  form.selectTax("setup:disabled");
  assert.equal(form.draft.value.applyTax, false);
});

test("branch tax setup refresh keeps the unsaved invoice and exposes configured rules", async (t) => {
  const { form, formContext } = mountedForm(t);
  globalThis.__saleFormTestStore.accessibleControlPages = ['branches', 'salesList'];
  await settle();
  const rule = { id: 'vat-branch', tax_name: '10% VAT', tax_mode: 'disabled', tax_1_rate: 0, tax_2_rate: 0, tax_3_rate: 10 };
  formContext.taxes = { tax_rules: [rule], default_tax_rule_id: rule.id, tax_mode: 'disabled', tax_rate_bps: 0 };
  form.context.value.taxes = formContext.taxes;
  form.selectProduct(form.draft.value.lines[0], { ...product, portions: [], modifier_groups: [] });
  form.draft.value.note = 'Keep this unsaved note';
  const key = form.draft.value.lines[0].key;
  assert.equal(form.branchTaxRulesNeedingSetup.value.length, 1);
  assert.equal(form.taxChoices.value.length, 0);
  form.setTaxPopoverOpen(true);
  form.openBranchTaxSettings();
  assert.equal(form.branchTaxEditorOpen.value, true);
  assert.equal(form.taxPopoverOpen.value, false);
  formContext.taxes = { ...formContext.taxes, tax_rules: [{ ...rule, tax_mode: 'exclusive' }], tax_mode: 'exclusive' };
  await form.refreshBranchTaxSettings();
  assert.equal(form.branchTaxRulesNeedingSetup.value.length, 0);
  assert.deepEqual(form.taxChoices.value.map(choice => choice.value), [rule.id]);
  assert.equal(form.draft.value.lines[0].key, key);
  assert.equal(form.draft.value.note, 'Keep this unsaved note');
  assert.equal(form.draft.value.applyTax, false, 'refreshing settings preserves the bill tax selection');
  form.selectTax('rule:' + rule.id);
  assert.equal(form.draft.value.applyTax, true);
  assert.equal(form.draft.value.taxRuleId, rule.id);
  form.draft.value.profileId = 'register';
  assert.equal(form.branchTaxRulesNeedingSetup.value.length, 0, 'POS profiles keep their own tax configuration');
  assert.equal(form.canManageBranchTax.value, false);
});
