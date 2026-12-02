import { invoiceInformation } from "../invoiceInformation";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  formatPosAmount,
  type SupportedCurrency,
} from "../../../utils/currency";
import { fullSaleReference } from "../../../utils/saleReference";
import {
  displaySaleStatus,
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import {
  saleDetailTotals,
  saleModifierLabel,
  salePaymentTotals,
  type SaleDetailLine,
} from "../saleDetail";
import type { InvoiceDocumentProps } from "../invoiceDocument";

export function useInvoiceDocument(props: Readonly<InvoiceDocumentProps>) {
  const i18n = useI18n();
  const locale = computed(() => props.locale || i18n.locale.value);
  const t = (key: string) => i18n.t(key, {}, { locale: locale.value });
  const sale = computed(() => props.detail.sale);
  const title = computed(() =>
    t(props.format === "tax" ? "saleDetail.taxInvoice" : "saleDetail.invoice"),
  );
  const reference = computed(() => fullSaleReference(sale.value));
  const issuedAt = computed(() =>
    formatSaleTimestamp(
      sale.value.settled_at || sale.value.created_at,
      sale.value.timezone,
    ),
  );
  const status = computed(() =>
    t("selling.statuses." + displaySaleStatus(sale.value)),
  );
  const totals = computed(() => saleDetailTotals(props.detail, t));
  const payments = computed(() => salePaymentTotals(props.detail.payments));
  const table = computed(() =>
    [
      sale.value.table_group_name,
      sale.value.table_label || sale.value.table_code,
    ]
      .filter(Boolean)
      .join(" · "),
  );
  const logo = computed(() => {
    const value = props.business.logoUrl;
    return /^(https?:\/\/|\/[^/])/i.test(value) ? value : "";
  });
  function money(value: number, currency?: SupportedCurrency) {
    return formatPosAmount(value, currency || sale.value.currency);
  }
  function amount(line: SaleDetailLine) {
    return props.format === "tax"
      ? line.subtotal_minor - line.discount_minor
      : line.total_minor;
  }
  function modifiers(line: SaleDetailLine) {
    return line.modifiers
      .map((modifier) => saleModifierLabel(modifier, locale.value))
      .join(" · ");
  }
  return {
    t,
    sale,
    title,
    reference,
    issuedAt,
    status,
    totals,
    payments,
    table,
    logo,
    money,
    amount,
    modifiers,
    formatBusinessDate,
    information: computed(() => invoiceInformation(props.detail, t)),
  };
}
