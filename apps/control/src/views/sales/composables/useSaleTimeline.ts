import { computed, ref, toRef } from "vue";
import { useI18n } from "vue-i18n";
import {
  formatPosAmount,
  type SupportedCurrency,
} from "../../../utils/currency";
import {
  formatSaleTimestamp,
  parseSaleTimestamp,
} from "../../../utils/salesTable";
import {
  saleModifierLabel,
  type SaleDetail,
  type SaleDetailLine,
} from "../saleDetail";
import {
  buildSaleTimeline,
  sortSaleTimeline,
  type SaleTimelineEvent,
} from "../saleTimeline";

export function useSaleTimeline(
  props: Readonly<{ detail: SaleDetail; timezone: string }>,
) {
  const { t, locale } = useI18n();
  const sort = ref("oldest");
  const detail = toRef(props, "detail");
  const events = computed(() =>
    sortSaleTimeline(buildSaleTimeline(detail.value), sort.value === "newest"),
  );
  const sortOptions = computed(() => [
    { value: "oldest", label: t("saleDetail.timeline.oldest") },
    { value: "newest", label: t("saleDetail.timeline.newest") },
  ]);
  function money(value: number, currency?: SupportedCurrency) {
    return formatPosAmount(value, currency || detail.value.sale.currency);
  }
  function time(value: string | null) {
    return (
      formatSaleTimestamp(value, props.timezone) ||
      t("saleDetail.timeline.unknownTime")
    );
  }
  function isoTime(value: string | null) {
    return parseSaleTimestamp(value)?.toISOString();
  }
  function title(event: SaleTimelineEvent) {
    return event.kind === "order"
      ? t("saleDetail.timeline.order", { number: event.orderNumber })
      : t("saleDetail.timeline." + event.kind);
  }
  function lineTheme(line: SaleDetailLine): "gray" | "red" | "green" | "blue" {
    return line.status === "void" || line.status === "cancelled"
      ? "red"
      : line.status === "paid"
        ? "green"
        : line.status === "submitted"
          ? "blue"
          : "gray";
  }
  function itemCount(event: SaleTimelineEvent) {
    return t("saleDetail.itemCount", {
      count: event.lines.reduce((sum, line) => sum + line.quantity, 0),
    });
  }
  function modifiers(line: SaleDetailLine) {
    return line.modifiers
      .map((modifier) => saleModifierLabel(modifier, locale.value))
      .join(" · ");
  }
  return {
    t,
    sort,
    sortOptions,
    events,
    title,
    time,
    isoTime,
    money,
    lineTheme,
    itemCount,
    modifiers,
  };
}
