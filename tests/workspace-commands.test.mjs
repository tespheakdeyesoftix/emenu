import assert from "node:assert/strict";
import { test } from "node:test";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { readFileSync } from "node:fs";
import { build } from "esbuild";

const source = await build({
  stdin: {
    contents: `export * from './apps/control/src/commands/workspaceCommands'; export * from './apps/control/src/commands/workspaceCommandHistory'; export * from './shared/controlPages';`,
    resolveDir: process.cwd(),
  },
  bundle: true,
  write: false,
  platform: "node",
  format: "esm",
});
const {
  buildWorkspaceCommands,
  controlPageIds,
  workspaceActionDefinitions,
  readWorkspaceHistory,
  rememberWorkspaceCommand,
  workspaceCommandGroups,
  workspaceHistoryKey,
  workspaceSearchText,
} = await import(
  "data:text/javascript;base64," +
    Buffer.from(source.outputFiles[0].text).toString("base64")
);
const owner = {
  pages: controlPageIds,
  role: "owner",
  readOnly: false,
  canManageBookings: true,
};

test("empty search offers six suggestions initially and only recent choices afterward", () => {
  const commands = buildWorkspaceCommands(owner);
  const initial = workspaceCommandGroups(
    commands,
    [],
    "",
    workspaceSearchText.en,
  );
  assert.equal(initial.length, 1);
  assert.equal(initial[0].id, "suggested");
  assert.equal(initial[0].commands.length, 6);
  const history = ["new-printer", "catalog", "bookings-reports"];
  const recent = workspaceCommandGroups(
    commands,
    history,
    "",
    workspaceSearchText.en,
  );
  assert.equal(recent.length, 1);
  assert.equal(recent[0].id, "recent");
  assert.deepEqual(
    recent[0].commands.map((c) => c.id),
    history,
  );
});

test("typing searches every feature with matching history first and no duplicate results", () => {
  const commands = buildWorkspaceCommands(owner);
  const groups = workspaceCommandGroups(
    commands,
    ["saleTransactionReport", "catalog"],
    "report",
    workspaceSearchText.en,
  );
  assert.equal(groups[0].id, "recent");
  assert.deepEqual(
    groups[0].commands.map((c) => c.id),
    ["saleTransactionReport"],
  );
  const ids = groups.flatMap((g) => g.commands.map((c) => c.id));
  assert.equal(ids.length, new Set(ids).size);
  assert.ok(ids.includes("hourlySaleSummary"));
  assert.ok(ids.includes("paymentTypeBreakdown"));
  const reversedWords = workspaceCommandGroups(
    commands,
    [],
    "product new",
    workspaceSearchText.en,
  );
  assert.ok(
    reversedWords
      .flatMap((g) => g.commands)
      .some((c) => c.id === "new-product"),
  );
  assert.deepEqual(
    workspaceCommandGroups(
      commands,
      [],
      "not-a-real-option",
      workspaceSearchText.en,
    ),
    [],
  );
});

test("local history is bounded, deduplicated, scoped to user/business, and tolerates broken/blocked storage", () => {
  assert.notEqual(
    workspaceHistoryKey("a", "user"),
    workspaceHistoryKey("b", "user"),
  );
  assert.notEqual(
    workspaceHistoryKey("a", "user"),
    workspaceHistoryKey("a", "other"),
  );
  let ids = [];
  for (let i = 0; i < 20; i++)
    ids = rememberWorkspaceCommand(ids, `command-${i}`);
  ids = rememberWorkspaceCommand(ids, "command-15");
  assert.equal(ids.length, 8);
  assert.equal(ids[0], "command-15");
  assert.equal(new Set(ids).size, ids.length);
  assert.deepEqual(
    readWorkspaceHistory({ getItem: () => "{broken" }, "key"),
    [],
  );
  assert.deepEqual(
    readWorkspaceHistory(
      {
        getItem() {
          throw new Error("blocked");
        },
      },
      "key",
    ),
    [],
  );
  assert.deepEqual(
    readWorkspaceHistory(
      { getItem: () => '["catalog",null,"catalog",123,"printers"]' },
      "key",
    ),
    ["catalog", "printers"],
  );
  const allowed = buildWorkspaceCommands({ ...owner, pages: ["catalog"] });
  const visible = workspaceCommandGroups(
    allowed,
    ["new-printer", "catalog"],
    "",
    workspaceSearchText.en,
  );
  assert.deepEqual(
    visible[0].commands.map((c) => c.id),
    ["catalog"],
  );
});

test("search covers every available page and real creation/tool action, without duplicate price-list shortcuts", () => {
  const commands = buildWorkspaceCommands(owner);
  assert.deepEqual(
    new Set(commands.map((c) => c.page)),
    new Set(controlPageIds),
  );
  assert.equal(commands.length, new Set(commands.map((c) => c.id)).size);
  assert.equal(commands.filter((c) => c.id === "priceLists").length, 1);
  assert.equal(
    commands.filter((c) => c.page === "bookings" && !c.action).length,
    6,
  );
  assert.equal(
    commands.filter((c) => c.action).length,
    workspaceActionDefinitions.length,
  );
  assert.ok(
    commands.every((c) =>
      ["menu", "products", "service", "selling", "employees", "business"].includes(c.module),
    ),
  );
  for (const [action] of workspaceActionDefinitions) {
    const files = {
      catalog: "views/product_managements/CatalogView.vue",
      products: "views/product_managements/composables/useProducts.ts",
      productCategories: "views/product_managements/composables/useProductCategories.ts",
      menus: "views/product_managements/MenusView.vue",
      salesList: "views/sales/composables/useSalesList.ts",
      bookings: "views/bookings/BookingWorkspace.vue",
      tables: "components/TableManager.vue",
      currencyExchange: "views/currency_exchange/CurrencyExchangeView.vue",
      users: "views/UsersView.vue",
      tags: "views/TagsView.vue",
      posProfiles: "views/PosProfilesView.vue",
      printers: "views/PrintersView.vue",
      posCustomers: "views/PosCustomersView.vue",
      documentSeries: "views/DocumentSeriesView.vue",
      revenueGroups: "views/product_managements/RevenueGroupsView.vue",
      deliveryCompanies: "views/DeliveryCompaniesView.vue",
      priceLists: "views/product_managements/PriceListsView.vue",
      posSaleTypes: "views/PosSaleTypesView.vue",
      posPaymentTypes: "views/PosPaymentTypesView.vue",
      banners: "views/BannersView.vue",
      qrDesigns: "views/QrDesignsView.vue",
    };
    const command = commands.find((c) => c.action === action);
    assert.ok(
      readFileSync(
        resolve("apps/control/src", files[command.page]),
        "utf8",
      ).includes(`"${action}"`),
      `Missing real page handler for ${action}`,
    );
  }
});

test("business/user page access is authoritative for both navigation and actions", () => {
  const commands = buildWorkspaceCommands({
    ...owner,
    pages: ["catalog", "reports"],
  });
  assert.ok(commands.length > 2);
  assert.ok(commands.every((c) => ["catalog", "reports"].includes(c.page)));
  assert.ok(
    !commands.some((c) => c.module === "selling" || c.id === "new-user"),
  );
  assert.deepEqual(buildWorkspaceCommands({ ...owner, pages: [] }), []);
});

test("read-only and history-only booking access omit mutation commands", () => {
  const readOnly = buildWorkspaceCommands({ ...owner, readOnly: true });
  assert.ok(!readOnly.some((c) => c.kind === "create"));
  assert.ok(readOnly.some((c) => c.id === "saleTransactionReport"));
  const viewer = buildWorkspaceCommands({
    ...owner,
    role: "editor",
    canManageBookings: false,
    pages: ["bookings"],
  });
  assert.equal(viewer.length, 5);
  assert.ok(!viewer.some((c) => c.id === "bookings-settings" || c.action));
  const bookingStaff = buildWorkspaceCommands({
    ...owner,
    role: "editor",
    pages: ["bookings"],
  });
  assert.ok(bookingStaff.some((c) => c.id === "new-booking"));
  assert.ok(!bookingStaff.some((c) => c.id === "bookings-settings"));
});

test("Khmer search retains English aliases, and nested features are discoverable", () => {
  const commands = buildWorkspaceCommands(owner, (page) => `KM ${page}`, "km");
  assert.equal(
    commands.find((c) => c.id === "new-pos-profile").label,
    "បន្ថែម POS Profile",
  );
  assert.ok(
    commands
      .find((c) => c.id === "new-product")
      .keywords.includes("New product"),
  );
  assert.ok(
    commands
      .find((c) => c.id === "posProfiles")
      .keywords.join(" ")
      .includes("tax rule"),
  );
  assert.ok(
    commands
      .find((c) => c.id === "posCustomers")
      .keywords.join(" ")
      .includes("repayment"),
  );
});

const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { createRenderer, reactive, ref, nextTick } = require("vue");
const { createPinia, setActivePinia } = require("pinia");
const outfile = resolve(".wrangler/workspace-command-tests/actions.cjs");
await build({
  entryPoints: ["apps/control/src/composables/useWorkspacePageActions.ts"],
  outfile,
  bundle: true,
  platform: "node",
  format: "cjs",
  external: ["vue", "pinia"],
  plugins: [
    {
      name: "command-mocks",
      setup(b) {
        const mocks = {
          "../stores/admin":
            "export const useAdminStore=()=>globalThis.commandTest.admin",
          "vue-router":
            "export const useRoute=()=>globalThis.commandTest.route",
          "vue-i18n": "export const useI18n=()=>({locale:{value:'en'}})",
          "frappe-ui":
            "export const toast={error:message=>globalThis.commandTest.errors.push(message)}",
        };
        b.onResolve(
          { filter: /^(\.\.\/stores\/admin|vue-router|vue-i18n|frappe-ui)$/ },
          (args) => ({ path: args.path, namespace: "mock" }),
        );
        b.onLoad({ filter: /.*/, namespace: "mock" }, (args) => ({
          contents: mocks[args.path],
          loader: "js",
        }));
      },
    },
  ],
});
const { useWorkspacePageActions } = require(outfile);
// Load the same bundled store, so there is one Pinia registration per test.
const storeBundle = await build({
  stdin: {
    contents:
      'export { useWorkspaceCommandStore } from "./apps/control/src/stores/workspaceCommands";',
    resolveDir: process.cwd(),
  },
  bundle: true,
  write: false,
  platform: "node",
  format: "cjs",
  external: ["pinia"],
});
const storeFile = resolve(".wrangler/workspace-command-tests/store.cjs");
const { writeFileSync } = await import("node:fs");
writeFileSync(storeFile, storeBundle.outputFiles[0].text);
const { useWorkspaceCommandStore } = require(storeFile);
const settle = async () => {
  await nextTick();
  await new Promise((r) => setImmediate(r));
  await nextTick();
};

function fixture(t, handler = () => {}) {
  const pinia = createPinia();
  setActivePinia(pinia);
  const commands = useWorkspaceCommandStore();
  const ready = ref(false);
  globalThis.commandTest = {
    admin: reactive({
      business: { id: "business-a" },
      user: { id: "user-a" },
      isReadOnly: false,
      canAccessPage: () => true,
    }),
    route: reactive({ name: "printers" }),
    errors: [],
  };
  const node = () => ({});
  const renderer = createRenderer({
    patchProp() {},
    insert() {},
    remove() {},
    createElement: node,
    createText: node,
    createComment: node,
    setText() {},
    setElementText() {},
    parentNode: () => null,
    nextSibling: () => null,
  });
  const app = renderer.createApp({
    setup() {
      useWorkspacePageActions(
        "printers",
        { "new-printer": handler },
        () => ready.value,
      );
      return () => null;
    },
  });
  app.use(pinia).mount(node());
  t.after(() => {
    app.unmount();
    delete globalThis.commandTest;
  });
  const run = (overrides = {}) => {
    commands.pending = {
      page: "printers",
      action: "new-printer",
      businessId: "business-a",
      userId: "user-a",
      ...overrides,
    };
  };
  return { commands, ready, run, state: globalThis.commandTest };
}

test("cross-page commands wait for loaded data, run once, and can run again on the same page", async (t) => {
  let opened = 0;
  const f = fixture(t, () => {
    opened++;
  });
  f.run();
  await settle();
  assert.equal(opened, 0);
  f.ready.value = true;
  await settle();
  assert.equal(opened, 1);
  assert.equal(f.commands.pending, null);
  await settle();
  assert.equal(opened, 1);
  f.run();
  await settle();
  assert.equal(opened, 2);
});

test("pending actions cannot cross business/user, revoked access, read-only state, or destination", async (t) => {
  let opened = 0;
  const f = fixture(t, () => {
    opened++;
  });
  f.ready.value = true;
  for (const overrides of [
    { businessId: "foreign" },
    { userId: "other-user" },
  ]) {
    f.run(overrides);
    await settle();
  }
  f.state.admin.isReadOnly = true;
  f.run();
  await settle();
  f.state.admin.isReadOnly = false;
  f.state.admin.canAccessPage = () => false;
  f.run();
  await settle();
  f.state.admin.canAccessPage = () => true;
  f.state.route.name = "catalog";
  f.run();
  await settle();
  assert.equal(opened, 0);
});

test("unavailable forms explain their state instead of silently doing nothing", async (t) => {
  const f = fixture(t, () => false);
  f.ready.value = true;
  f.run();
  await settle();
  assert.equal(f.state.errors.length, 1);
  assert.equal(f.commands.pending, null);
});
