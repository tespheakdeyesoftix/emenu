import { parseSaleTimestamp } from "../../utils/salesTable";
import type {
  SaleDetail,
  SaleDetailLine,
  SaleDetailPayment,
} from "./saleDetail";

export type SaleTimelineKind =
  "created" | "order" | "draft" | "reopened" | "closed" | "cancelled";
export type SaleTimelineEvent = {
  id: string;
  kind: SaleTimelineKind;
  at: string | null;
  actor: string | null;
  lines: SaleDetailLine[];
  payments: SaleDetailPayment[];
  reason?: string | null;
  amount?: number;
  orderNumber?: number;
};
const rank: Record<SaleTimelineKind, number> = {
  created: 0,
  order: 1,
  draft: 2,
  reopened: 3,
  closed: 4,
  cancelled: 5,
};
function timestamp(value: string | null | undefined) {
  return parseSaleTimestamp(value)?.getTime() ?? null;
}
function compareEvents(a: SaleTimelineEvent, b: SaleTimelineEvent) {
  const left = timestamp(a.at),
    right = timestamp(b.at);
  if (left == null || right == null)
    return left == null && right == null
      ? rank[a.kind] - rank[b.kind]
      : left == null
        ? 1
        : -1;
  return left - right || rank[a.kind] - rank[b.kind];
}

/** Uses recorded order times; undated and draft lines never inherit a guessed date. */
export function buildSaleTimeline(detail: SaleDetail): SaleTimelineEvent[] {
  const sale = detail.sale;
  const events: SaleTimelineEvent[] = [
    {
      id: "created",
      kind: "created",
      at: sale.created_at,
      actor: sale.created_by_name,
      lines: [],
      payments: [],
    },
  ];
  const batches = new Map<string, SaleTimelineEvent>();
  for (const line of [...detail.lines, ...detail.voided_lines]) {
    const kind = line.status === "new" ? "draft" : "order";
    const at =
      kind === "order" && timestamp(line.ordered_at) != null
        ? line.ordered_at
        : null;
    // Separate submissions at the same second, while supporting older lines without a session.
    const key = JSON.stringify([
      kind,
      line.order_session || null,
      timestamp(at),
      line.ordered_by_name || null,
    ]);
    let batch = batches.get(key);
    if (!batch) {
      batch = {
        id: "order:" + key,
        kind,
        at,
        actor: line.ordered_by_name,
        lines: [],
        payments: [],
      };
      batches.set(key, batch);
    }
    batch.lines.push(line);
  }
  events.push(...batches.values());
  for (const reopen of detail.reopens)
    events.push({
      id: "reopened:" + reopen.paid_revision,
      kind: "reopened",
      at: reopen.reopened_at,
      actor: reopen.reopened_by_name,
      reason: reopen.reason,
      lines: [],
      payments: detail.previous_payments.filter(
        (payment) => payment.cancelled_at_revision === reopen.paid_revision,
      ),
    });
  if (sale.status === "paid" && sale.settled_at)
    events.push({
      id: "closed",
      kind: "closed",
      at: sale.settled_at,
      actor: sale.settled_by_name,
      amount: sale.total_minor + sale.tip_minor + (sale.currency_rounding_minor ?? 0),
      lines: [],
      payments: detail.payments,
    });
  if (sale.status === "cancelled")
    events.push({
      id: "cancelled",
      kind: "cancelled",
      at: sale.updated_at,
      actor: sale.updated_by_name || null,
      reason: sale.reason,
      lines: [],
      payments: [],
    });
  events.sort(compareEvents);
  let orderNumber = 0;
  for (const event of events)
    if (event.kind === "order") event.orderNumber = ++orderNumber;
  return events;
}

export function sortSaleTimeline(
  events: SaleTimelineEvent[],
  newestFirst: boolean,
) {
  return [...events].sort((a, b) => {
    // Missing times always remain at the end, including when newest is first.
    if (timestamp(a.at) == null || timestamp(b.at) == null)
      return compareEvents(a, b);
    return newestFirst ? compareEvents(b, a) : compareEvents(a, b);
  });
}
