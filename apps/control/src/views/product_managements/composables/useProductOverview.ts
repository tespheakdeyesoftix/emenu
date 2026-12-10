import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useRouter } from "vue-router";
import { useI18n } from "vue-i18n";
import {
  Package,
  CircleCheck,
  ShoppingBag,
  Globe,
  ImageOff,
  BadgeDollarSign,
  ListTree,
  Printer,
  Tags,
  Star,
  Layers,
  EyeOff,
  Ban,
} from "lucide-vue-next";
import { useAdminStore } from "../../../stores/admin";
import { useWorkspaceCommandStore } from "../../../stores/workspaceCommands";
import { formatCurrency } from "../../../utils/currency";
import { saleTimeAgo } from "../../../utils/salesTable";
import type {
  ProductOverview,
  ProductOverviewCounts,
} from "../../../../../../shared/productOverview";
import {
  controlPages,
  type ControlPage,
} from "../../../../../../shared/controlPages";

export function useProductOverview() {
  const store = useAdminStore(),
    router = useRouter(),
    commands = useWorkspaceCommandStore(),
    { t, locale } = useI18n();
  const data = ref<ProductOverview | null>(null),
    loading = ref(false),
    error = ref(""),
    updated = ref("");
  const now = ref(Date.now());
  let request: AbortController | undefined,
    timer: ReturnType<typeof setInterval>;
  const canList = computed(() => store.canAccessPage("products"));
  const listRoute = (query: Record<string, string | undefined> = {}) => ({
    path: "/products",
    query,
  });
  const breakdownRoute = (kind: "categories" | "revenueGroups", id: string) =>
    listRoute({
      [kind === "categories" ? "category_id" : "revenue_group"]: id,
    });
  const count = (key: keyof ProductOverviewCounts) =>
    data.value?.counts[key] ?? 0;
  const percent = (value: number) =>
    count("total") ? Math.round((value / count("total")) * 100) : 0;
  const stats = computed(() => [
    {
      key: "total",
      icon: Package,
      value: count("total"),
      query: {},
      color: "bg-blue-50 text-blue-700",
    },
    {
      key: "active",
      icon: CircleCheck,
      value: count("active"),
      query: { active: "1" },
      color: "bg-emerald-50 text-emerald-700",
    },
    {
      key: "sellable",
      icon: ShoppingBag,
      value: count("sellable"),
      query: { active: "1", allow_sale: "1" },
      color: "bg-violet-50 text-violet-700",
    },
    {
      key: "published",
      icon: Globe,
      value: count("published"),
      query: { published: "1" },
      color: "bg-amber-50 text-amber-700",
    },
  ]);
  const checks = computed(() => [
    {
      key: "missingPhoto",
      value: count("missingPhoto"),
      query: { missing_photo: "1" },
      icon: ImageOff,
    },
    {
      key: "missingPrice",
      value: count("missingPrice"),
      query: { missing_price: "1" },
      icon: BadgeDollarSign,
    },
    {
      key: "missingMenu",
      value: count("missingMenu"),
      query: { menu_assignment: "unassigned" },
      icon: ListTree,
    },
    {
      key: "saleDisabled",
      value: count("saleDisabled"),
      query: { allow_sale: "0" },
      icon: Ban,
    },
  ]);
  const coverage = computed(() => [
    {
      key: "photos",
      value: count("total") - count("missingPhoto"),
      query: { missing_photo: "0" },
    },
    {
      key: "prices",
      value: count("total") - count("missingPrice"),
      query: { missing_price: "0" },
    },
    {
      key: "menus",
      value: count("total") - count("missingMenu"),
      query: { menu_assignment: "assigned" },
    },
    {
      key: "printers",
      value: count("total") - count("missingPrinter"),
      query: { printer_assignment: "assigned" },
    },
  ]);
  const signals = computed(() => [
    {
      key: "featured",
      value: count("featured"),
      icon: Star,
      query: { featured: "1" },
    },
    {
      key: "unpublished",
      value: count("unpublished"),
      icon: EyeOff,
      query: { published: "0" },
    },
    {
      key: "missingPrinter",
      value: count("missingPrinter"),
      icon: Printer,
      query: { printer_assignment: "unassigned" },
    },
  ]);
  const resources = computed(() =>
    [
      { page: "productCategories", key: "categories", icon: ListTree },
      { page: "menus", key: "menus", icon: Layers },
      { page: "revenueGroups", key: "revenueGroups", icon: Tags },
      { page: "priceLists", key: "priceLists", icon: BadgeDollarSign },
      { page: "printers", key: "printers", icon: Printer },
    ]
      .filter((item) => store.canAccessPage(item.page as ControlPage))
      .map((item) => ({
        ...item,
        path: controlPages[item.page as ControlPage].path,
        value:
          data.value?.structure[
            item.key as keyof ProductOverview["structure"]
          ] ?? 0,
      })),
  );
  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result: ProductOverview = await store.request(
        "/api/admin/products/overview",
        { signal: controller.signal },
      );
      if (!controller.signal.aborted) {
        data.value = result;
        updated.value = new Date().toISOString();
      }
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("productOverview.failed");
    } finally {
      if (request === controller) loading.value = false;
    }
  }
  async function addProduct() {
    if (!canList.value || store.isReadOnly) return;
    commands.pending = {
      page: "products",
      action: "new-product",
      businessId: store.business.id,
      userId: store.user.id,
    };
    await router.push("/products");
  }
  function dateTime(value: string) {
    const normalized = /(?:Z|[+-]\d\d:\d\d)$/.test(value)
      ? value
      : value.replace(" ", "T") + "Z";
    const date = new Date(normalized);
    return Number.isNaN(date.getTime())
      ? "—"
      : new Intl.DateTimeFormat("en-GB", {
          day: "2-digit",
          month: "2-digit",
          year: "numeric",
          hour: "2-digit",
          minute: "2-digit",
        }).format(date);
  }
  watch(
    () => store.business.id,
    () => {
      data.value = null;
      void load();
    },
  );
  onMounted(() => {
    void load();
    timer = setInterval(() => (now.value = Date.now()), 30000);
  });
  onBeforeUnmount(() => {
    request?.abort();
    clearInterval(timer);
  });
  return {
    store,
    t,
    data,
    loading,
    error,
    updated,
    load,
    canList,
    listRoute,
    breakdownRoute,
    stats,
    checks,
    signals,
    coverage,
    resources,
    percent,
    addProduct,
    dateTime,
    money: (value: number) => formatCurrency(value, store.business.currency),
    timeAgo: (value: string) =>
      saleTimeAgo(
        { settled_at: null, created_at: value },
        now.value,
        locale.value,
      ),
  };
}
