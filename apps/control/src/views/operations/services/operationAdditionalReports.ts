import type {
  OperationCashDrawer,
  OperationCurrency,
  OperationReportType,
  OperationSummaryReport,
} from "../../../../../../shared/posOperations";
import { formatPosAmount } from "../../../utils/currency";
import { saleReferenceLabel } from "../../../utils/saleReference";
import { formatSaleTimestamp } from "../../../utils/salesTable";
import type {
  OperationReportSection,
  OperationSummaryContent,
  ReportValue,
} from "./operationSummaryDocument";

export function additionalOperationReportContent(
  report: OperationSummaryReport,
  content: OperationSummaryContent,
  type: OperationReportType,
  locale: string,
  t: (key: string) => string,
): OperationSummaryContent {
  const text = (key: string) => t("operations.report." + key);
  const quantity = (units: number) =>
    new Intl.NumberFormat(locale === "km" ? "km-KH" : "en-US", {
      maximumFractionDigits: 3,
    }).format(units / 1000);
  if (type === "transactions")
    return {
      ...content,
      title: text("transactions"),
      tables: content.tables.filter(
        (table) => table.key === "transactions" || table.key === "voids",
      ),
    };
  if (type === "products") {
    const products = report.products ?? [];
    const groups = new Map<string, typeof products>();
    for (const product of products) {
      const key = JSON.stringify([
        product.currency,
        product.category_id,
        product.category_name,
      ]);
      const items = groups.get(key) ?? [];
      items.push(product);
      groups.set(key, items);
    }
    const description = (product: (typeof products)[number]) => {
      const modifiers = (product.modifiers ?? [])
        .map(
          (modifier) =>
            (locale === "km" ? modifier.label_km : modifier.label_en) ||
            modifier.label ||
            modifier.label_en ||
            modifier.label_km ||
            modifier.id,
        )
        .filter(Boolean)
        .sort();
      return [
        [
          product.product_name || product.product_id,
          product.portion_name || product.portion_id,
        ]
          .filter(Boolean)
          .join(" · "),
        modifiers.join(", "),
      ]
        .filter(Boolean)
        .join("\n");
    };
    const columns = [
      { label: text("product") },
      { label: text("quantity"), numeric: true },
      { label: text("amount"), numeric: true },
    ];
    const tables = [...groups.values()]
      .map((items) => {
        const currency = items[0].currency;
        const category = items[0].category_name || text("uncategorized");
        return {
          title: category + " · " + currency,
          columns,
          rows: [...items]
            .sort((a, b) => description(a).localeCompare(description(b)))
            .map((product) => [
              description(product),
              quantity(product.quantity_units),
              formatPosAmount(product.subtotal_minor, currency),
            ]),
          total: [
            text("categoryTotal"),
            quantity(items.reduce((sum, item) => sum + item.quantity_units, 0)),
            formatPosAmount(
              items.reduce((sum, item) => sum + item.subtotal_minor, 0),
              currency,
            ),
          ],
          empty: text("noProducts"),
        };
      })
      .sort((a, b) => a.title.localeCompare(b.title));
    return {
      ...content,
      title: text("saleProductSummary"),
      note: text("productAmountBasis"),
      breakdownTitle: text("productBreakdown"),
      counts: [
        {
          label: text("totalQuantity"),
          value: quantity(
            products.reduce((sum, product) => sum + product.quantity_units, 0),
          ),
        },
      ],
      breakdowns: [],
      tables: tables.length
        ? tables
        : [
            {
              title: text("products"),
              columns,
              rows: [],
              empty: text("noProducts"),
            },
          ],
      summaries: content.breakdowns.map((group) => ({
        title: text("saleSummary") + " · " + group.currency,
        rows: group.rows.filter((row) => row.label !== text("averagePaidBill")),
      })),
    };
  }
  if (type === "cash-drawer") {
    const drawers = report.cash_drawers ?? [];
    const moneyRows = (
      drawer: Pick<
        OperationCashDrawer,
        | "opening_minor"
        | "sales_minor"
        | "cash_in_minor"
        | "cash_out_minor"
        | "expected_minor"
        | "declared_minor"
        | "variance_minor"
        | "currency"
      >,
    ): ReportValue[] => {
      const money = (value: number | null) =>
        value === null
          ? "—"
          : formatPosAmount(value === 0 ? 0 : value, drawer.currency);
      return [
        { label: text("openingCash"), value: money(drawer.opening_minor) },
        { label: text("cashSales"), value: money(drawer.sales_minor) },
        {
          label: t("operations.movementKinds.cash_in"),
          value: money(drawer.cash_in_minor),
        },
        {
          label: t("operations.movementKinds.cash_out"),
          value: money(-drawer.cash_out_minor),
        },
        {
          label: t("operations.expected"),
          value: money(drawer.expected_minor),
          emphasis: true,
        },
        {
          label: t("operations.declared"),
          value: money(drawer.declared_minor),
        },
        {
          label: t("operations.variance"),
          value: money(drawer.variance_minor),
          emphasis: true,
        },
      ];
    };
    const sections = drawers.map((drawer) => ({
      title: [
        drawer.profile_name,
        saleReferenceLabel({
          id: drawer.shift_id,
          document_number: drawer.shift_number,
        }),
        drawer.payment_type_name,
        drawer.currency,
      ].join(" · "),
      rows: [
        ...moneyRows(drawer),
        ...(drawer.note
          ? [{ label: t("sales.columns.note"), value: drawer.note }]
          : []),
      ],
    }));
    const summaries: OperationReportSection[] = [];
    if (drawers.length > 1) {
      for (const currency of [
        ...new Set(drawers.map((drawer) => drawer.currency)),
      ].sort() as OperationCurrency[]) {
        const rows = drawers.filter((drawer) => drawer.currency === currency);
        const sum = (
          key:
            | "opening_minor"
            | "sales_minor"
            | "cash_in_minor"
            | "cash_out_minor"
            | "expected_minor",
        ) => rows.reduce((total, row) => total + row[key], 0);
        summaries.push({
          title: text("drawerTotal") + " · " + currency,
          rows: moneyRows({
            currency,
            opening_minor: sum("opening_minor"),
            sales_minor: sum("sales_minor"),
            cash_in_minor: sum("cash_in_minor"),
            cash_out_minor: sum("cash_out_minor"),
            expected_minor: sum("expected_minor"),
            declared_minor: rows.every((row) => row.declared_minor !== null)
              ? rows.reduce((sum, row) => sum + row.declared_minor!, 0)
              : null,
            variance_minor: rows.every((row) => row.variance_minor !== null)
              ? rows.reduce((sum, row) => sum + row.variance_minor!, 0)
              : null,
          }),
        });
      }
    }
    return {
      ...content,
      title: text("cashDrawerSummary"),
      breakdownTitle: "",
      counts: [],
      breakdowns: [],
      note: drawers.length ? undefined : text("noCashDrawers"),
      sections,
      summaries,
      tables: [
        {
          title: t("operations.cashMovements"),
          columns: [
            { label: text("time") },
            { label: t("operations.movement") },
            { label: text("reason") },
            { label: text("amount"), numeric: true },
          ],
          rows: (report.cash_movements ?? []).map((movement) => [
            formatSaleTimestamp(movement.created_at, report.record.timezone) ||
              "—",
            [
              t("operations.movementKinds." + movement.kind),
              movement.profile_name,
              movement.payment_type_name,
            ].join("\n"),
            movement.reason || "—",
            formatPosAmount(
              (movement.kind === "cash_out" ? -1 : 1) * movement.amount_minor,
              movement.currency,
            ),
          ]),
          empty: text("noCashMovements"),
        },
      ],
    };
  }
  return content;
}
