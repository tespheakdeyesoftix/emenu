import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import {
  fullSaleReference,
  saleReferenceLabel,
} from "../../../utils/saleReference";
import {
  defaultSaleColumns,
  normalizeSaleColumns,
  orderedSaleColumns,
  displaySaleStatus,
  formatSaleTimestamp,
  saleActivityTimestamp,
  saleColumnDefinitions,
  saleColumnValue,
  saleTimeAgo,
  type SaleColumnKey,
  type SaleRow,
} from "../../../utils/salesTable";

export function useSalesColumns() {
  const { t, locale } = useI18n();
  const store = useAdminStore();

  const columnsOpen = ref(false);
  const preferenceKey = computed(
    () => "sales-columns-v1:" + store.business.id + ":" + store.user.id,
  );
  function readColumnPreferences(): SaleColumnKey[] {
    try {
      const saved: unknown = JSON.parse(
        localStorage.getItem(preferenceKey.value) || "null",
      );
      return normalizeSaleColumns(saved);
    } catch {
      /* Unavailable browser storage keeps the defaults. */
    }
    return [...defaultSaleColumns];
  }
  const visibleColumns = ref<SaleColumnKey[]>(readColumnPreferences());
  watch(preferenceKey, () => {
    visibleColumns.value = readColumnPreferences();
  });
  watch(visibleColumns, (value) => {
    try {
      localStorage.setItem(preferenceKey.value, JSON.stringify(value));
    } catch {
      /* Optional preferences. */
    }
  });
  const activeColumnDefinitions = computed(() =>
    orderedSaleColumns(visibleColumns.value),
  );
  const saleColumns = computed(() =>
    activeColumnDefinitions.value.map((column) => ({
      key: column.key,
      label: t(column.label),
      width:
        column.key === "profile_name" || column.key === "customer_name"
          ? "minmax(" + column.width + "px, 1fr)"
          : column.width + "px",
      align:
        column.kind === "money" || column.kind === "number" ? "end" : "start",
    })),
  );
  const gridMinWidth = computed(() =>
    activeColumnDefinitions.value.reduce(
      (width, column) => width + column.width + 16,
      16,
    ),
  );
  const saleListOptions = {
    selectable: false,
    rowHeight: 64,
    getRowRoute: () => null,
  };
  function columnKind(key: string) {
    return saleColumnDefinitions.find((column) => column.key === key)?.kind;
  }
  function cellValue(row: SaleRow, key: string) {
    return saleColumnValue(
      row,
      key as SaleColumnKey,
      t,
      store.business.timezone,
    );
  }
  const relativeNow = ref(Date.now());
  let relativeTimer = 0;
  function activityTitle(row: SaleRow) {
    return (
      t(row.settled_at ? "sales.columns.closedAt" : "sales.columns.createdAt") +
      ": " +
      formatSaleTimestamp(saleActivityTimestamp(row), store.business.timezone) +
      " (" +
      store.business.timezone +
      ")"
    );
  }
  function statusTheme(
    sale: SaleRow,
  ): "green" | "red" | "amber" | "blue" | "gray" {
    switch (displaySaleStatus(sale)) {
      case "paid":
        return "green";
      case "cancelled":
      case "reversed":
        return "red";
      case "bill_requested":
      case "reversal":
        return "amber";
      case "submitted":
        return "blue";
      default:
        return "gray";
    }
  }

  function activityLabel(row: SaleRow) {
    return saleTimeAgo(row, relativeNow.value, locale.value);
  }
  onMounted(() => {
    relativeTimer = window.setInterval(() => {
      relativeNow.value = Date.now();
    }, 30000);
  });
  onBeforeUnmount(() => {
    window.clearInterval(relativeTimer);
  });

  return {
    columnsOpen,
    visibleColumns,
    saleColumns,
    gridMinWidth,
    saleListOptions,
    columnKind,
    cellValue,
    activityTitle,
    activityLabel,
    statusTheme,
    formatPosAmount,
    fullSaleReference,
    saleReferenceLabel,
    displaySaleStatus,
  };
}
