import type { HostBooking, QuoteLine } from "../../../shared/bookingHost";
import type { Env } from "./index";
import { fail, reply } from "./bookingHost";
import { bookingEnabled, bookingPolicyJoins } from "./bookingSettings";
import { getCatalog, priceMinor, secondaryToPrimary } from "./posApiCatalog";
import { posExchangeRateSql } from "./currencyExchanges";
import { Command, digest, list, newId, object, optionalText, PosError, recordId, sql, string, type PosContext, type PosDependencies } from "./posApiCore";
import { customerEmail } from "./posApiCustomers";
import { saveSale, type BookingDraft } from "./posApiSales";
import { operatingContext } from "./posApiShifts";
import { storeAuthority } from "./posApiStore";
import { captureWebhook } from "./webhookEvents";
import { scheduleBranchWebhooks } from "./webhookDelivery";

type Product = {
  id: string;
  price_minor: number;
  is_open_product?: boolean;
  allow_send_to_kitchen?: boolean;
  printers?: unknown[];
  label_printers?: unknown[];
  portions: { id: string; price_minor: number }[];
  modifier_groups: { id: string; required: boolean; multiple: boolean;
    options: { id: string; price_minor: number }[] }[];
};
type CustomerMatch = { id: string; name: string; phone: string | null; email: string | null };

const occupied = `EXISTS(SELECT 1 FROM sales s
  WHERE s.business_id=t.business_id AND s.branch_id=t.branch_id AND s.table_id=t.id
    AND s.status IN ('open','submitted','bill_requested'))
  OR EXISTS(SELECT 1 FROM booking_holds h WHERE h.business_id=t.business_id
    AND h.branch_id=t.branch_id AND h.assigned_table=t.id AND h.id<>?
    AND ((h.status='confirmed' AND h.checkin_key IS NOT NULL)
      OR (h.status='checked_in' AND (h.estimate_at IS NOT NULL OR COALESCE(h.release_at,'9999')>?))))`;
const eligibleTable = `JOIN table_groups g
  ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
  WHERE t.is_active=1 AND g.is_active=1
    AND (? IS NULL OR t.group_id IN (SELECT value FROM json_each(?)))`;

function checkInState(ctx: PosContext, booking: HostBooking, readOnly: boolean) {
  if (readOnly) throw new PosError(403, "BOOKING_READ_ONLY", "This register is read-only.");
  if (booking.status !== "confirmed" || booking.checkinPending)
    throw new PosError(409, "BOOKING_CHECKIN_STATUS", "Only confirmed bookings with no check-in in progress can be checked in.");
  if (!booking.tableId || ctx.config.table_mode === "disabled")
    throw new PosError(409, "BOOKING_CHECKIN_TABLE", "Assign a primary table and use a table-service register.");
}

async function checkInTable(ctx: PosContext, booking: HostBooking) {
  const { db, identity, profile, config, now } = ctx;
  const scope = config.table_group_ids == null ? null : JSON.stringify(config.table_group_ids);
  const table = await sql(db, `SELECT t.id,COALESCE(NULLIF(t.label,''),t.code) AS label,
    (${occupied}) AS occupied FROM restaurant_tables t ${eligibleTable}
    AND t.id=? AND t.business_id=? AND t.branch_id=?`,
    booking.id, now, scope, scope, booking.tableId, identity.business_id, profile.branch_id)
    .first<{ id: string; label: string; occupied: number }>();
  if (!table) throw new PosError(409, "BOOKING_CHECKIN_TABLE", "Assign a primary table available to this register.");
  return { id: table.id, label: table.label, occupied: table.occupied === 1 };
}

function phoneDigits(value: string) {
  return value.replace(/[០-៩]/g, digit => String(digit.charCodeAt(0) - 0x17e0))
    .replace(/[ +().\-\t]/g, "");
}

async function customers(ctx: PosContext, name: string, phone: string, email: string | null = null) {
  const stripped = Array.from("០១២៣៤៥៦៧៨៩").reduce((sql, digit, i) =>
    `replace(${sql},'${digit}','${i}')`, "coalesce(phone_number,'')");
  const digits = ["' '", "'+'", "'('", "')'", "'.'", "'-'", "char(9)"]
    .reduce((sql, char) => `replace(${sql},${char},'')`, stripped);
  const input = phoneDigits(phone);
  const kh = /^(?:0|855|00855)([1-9]\d{7,8})$/.exec(input)?.[1];
  const phones = kh ? [input, "0" + kh, "855" + kh, "00855" + kh] : [input];
  const { results } = await sql(ctx.db, `SELECT id,name,phone_number AS phone,email
    FROM pos_customers WHERE business_id=? AND is_walk_in=0 AND
    ((?<>'' AND trim(name)=? COLLATE NOCASE) OR
      (?<>'' AND ${digits} IN (SELECT value FROM json_each(?))) OR
      (? IS NOT NULL AND email=? COLLATE NOCASE))
    ORDER BY name COLLATE NOCASE,id`,
    ctx.identity.business_id, name, name, input, JSON.stringify(phones), email, email)
    .all<CustomerMatch>();
  return results;
}

function quoteInRegister(ctx: PosContext, line: QuoteLine, amount: number) {
  return line.currency === ctx.identity.currency
    ? priceMinor(amount, "KHR")
    : secondaryToPrimary(amount, ctx.identity.currency, String(ctx.identity.secondary_exchange_rate));
}

function currentLine(ctx: PosContext, line: QuoteLine, product?: Product) {
  const portion = product?.portions.find(option => option.id === line.portionId);
  const base = line.portionId ? portion?.price_minor :
    product?.portions.length ? undefined : product?.price_minor;
  const selected = line.modifiers ?? [];
  const options = product?.modifier_groups.flatMap(group => {
    const matches = group.options.filter(option => selected.some(m => group.id === m.groupId && m.id === option.id));
    return (group.required && !matches.length) || (!group.multiple && matches.length > 1) ? [null] : matches;
  }) ?? [];
  const unavailableReason = !product ? "product" : base == null ? "portion" :
    options.length !== selected.length || options.includes(null) ? "modifiers" : null;
  const available = unavailableReason == null && base != null;
  const quotePrice = quoteInRegister(ctx, line, line.unitPrice);
  const currentPrice = available
    ? line.isFree ? 0 : base + options.reduce((total, option) => total + (option?.price_minor ?? 0), 0)
    : null;
  return {
    ...line, available: available && currentPrice != null && currentPrice >= 0,
    unavailableReason, quotePrice, currentPrice, currentBase: base ?? null, openProduct: product?.is_open_product === true,
    priceChanged: !line.isFree &&
      (line.currency !== ctx.identity.currency || quotePrice !== currentPrice),
  };
}

async function reviewCheckIn(request: Request, env: Env, deps: PosDependencies, ctx: PosContext,
  booking: HostBooking, readOnly: boolean) {
  checkInState(ctx, booking, readOnly);
  const { identity } = ctx;
  const [table, matches, store] = await Promise.all([
    checkInTable(ctx, booking), customers(ctx, booking.guestName, booking.guestPhone), storeAuthority(ctx).then(async authority => {
      if (!authority) await operatingContext(ctx);
      return authority;
    }),
  ]);
  const products = new Map(await Promise.all([...new Set(booking.quote.map(line => line.productId))].map(async id => {
    const url = new URL(request.url);
    url.search = new URLSearchParams({ product_id: id }).toString();
    const read = async (context: PosContext) => {
      const result = await getCatalog(env, deps, context, url);
      if (!result.ok) throw new PosError(503, "BOOKING_CHECKIN_CATALOG", "The catalog is temporarily unavailable.");
      const data = await result.json<{ products: Product[] }>();
      return data.products.find(product => product.id === id);
    };
    let product = await read(ctx);
    // A confirmed booking can contain a product from outside the register's browse selection.
    for (const mode of ["category", "menu"] as const) {
      if (product) break;
      if (ctx.config.catalog_mode === mode && ctx.config.selected_ids == null) continue;
      product = await read({ ...ctx, config: { ...ctx.config, catalog_mode: mode, selected_ids: null } });
    }
    return [id, product] as const;
  })));
  const items = booking.quote.map(line => currentLine(ctx, line, products.get(line.productId)));
  const priceKey = await digest(JSON.stringify([identity.currency, identity.secondary_exchange_rate,
    identity.catalog_version, items.map(line => [line.available, line.quotePrice, line.currentPrice])]));
  return {
    storeEpoch: store?.epoch ?? null,
    products,
    data: { revision: booking.revision, table, matches, items, currency: identity.currency, priceKey },
  };
}

export async function posBookingCheckIn(request: Request, env: Env, deps: PosDependencies,
  ctx: PosContext, booking: HostBooking, readOnly: boolean, execution: ExecutionContext | undefined) {
  if (request.method === "GET") {
    const { data, storeEpoch } = await reviewCheckIn(request, env, deps, ctx, booking, readOnly);
    return reply({ ...data, storeHandoff: storeEpoch != null, customerForm: true });
  }
  if (request.method !== "POST") fail(405, "Method not allowed");
  if (readOnly) checkInState(ctx, booking, readOnly);
  const command = await Command.read(request, ctx);
  if (command instanceof Response) return command;
  if (command.body.revision !== booking.revision)
    throw new PosError(409, "BOOKING_CHANGED", "Reload this booking.");
  const { data: review, storeEpoch, products } = await reviewCheckIn(request, env, deps, ctx, booking, readOnly);
  const shareTable = command.body.shareTable === true;
  if (review.table.occupied && !shareTable)
    throw new PosError(409, "BOOKING_TABLE_OCCUPIED", "Confirm that this table can have a separate bill.");
  if (command.body.priceKey !== review.priceKey)
    throw new PosError(409, "BOOKING_PRICES_CHANGED", "Review the current preorder prices again.");
  const { db, identity, profile, config, now } = ctx;
  const { customerId, newCustomer, useSelectedCustomer } = command.body;
  if (useSelectedCustomer === true && newCustomer == null) {
    const id = recordId(customerId, "customer_id");
    if (!await sql(db, "SELECT 1 FROM pos_customers WHERE id=? AND business_id=? AND is_walk_in=0",
      id, identity.business_id).first())
      throw new PosError(409, "BOOKING_CUSTOMER_CHANGED", "This customer is unavailable. Review the customer selection.");
  } else if (review.matches.length
    ? newCustomer != null || !review.matches.some(match => match.id === customerId)
    : customerId != null) {
    throw new PosError(409, "BOOKING_CUSTOMER_CHANGED", "Review the matching customers and choose one.");
  }
  let customer: { id: string; name: string; phone: string | null; email: string | null } | undefined;
  if (newCustomer != null) {
    const details = object(newCustomer);
    const name = string(details.name, "customer name");
    const phone = optionalText(details.phone_number, "phone number", 50);
    const email = customerEmail(details.email);
    if ((await customers(ctx, name, phone ?? "", email)).length)
      throw new PosError(409, "BOOKING_NEW_CUSTOMER_MATCH", "These details match an existing customer.");
    customer = { id: newId("posc"), name, phone, email };
  } else if (customerId == null && !review.matches.length) {
    customer = {
      id: newId("posc"),
      name: booking.guestName || booking.guestPhone || booking.id,
      phone: booking.guestPhone || null,
      email: null,
    };
  }

  const prices: BookingDraft["prices"] = [];
  const seen = new Set<number>();
  const lines = list(command.body.items, "preorder selection", 60).map(selected => {
    const { index, price } = object(selected);
    if (typeof index !== "number" || !Number.isInteger(index) || seen.has(index))
      fail(400, "Choose each preorder item once");
    const line = review.items[index];
    if (!line?.available || (price !== "quote" && price !== "current"))
      fail(400, "Choose available preorder items and a price for each");
    seen.add(index);
    const modifiers = line.modifiers ?? [];
    const keepQuote = price === "quote" && (line.priceChanged || line.priceOverride != null) && !line.isFree;
    const modifierPrices = keepQuote
      ? new Map(modifiers.map(option => [option.id, quoteInRegister(ctx, line, option.price)]))
      : undefined;
    let override = line.openProduct ? line.currentBase ?? undefined : undefined;
    if (modifierPrices) {
      const modifierTotal = [...modifierPrices.values()].reduce((sum, amount) => sum + amount, 0);
      override = Math.max(0, line.quotePrice - modifierTotal);
      if (modifierTotal > line.quotePrice && modifiers.length) {
        const id = modifiers[modifiers.length - 1].id;
        modifierPrices.set(id, modifierPrices.get(id)! - (modifierTotal - line.quotePrice));
      }
    }
    prices.push({ unit: line.unit || undefined, modifierPrices });
    return {
      product_id: line.productId, portion_id: line.portionId || null, quantity: line.quantity,
      ...(line.openProduct ? { product_name: line.productName } : {}),
      modifier_ids: modifiers.map(option => option.id), note: line.note, is_free: Boolean(line.isFree),
      discount_minor: line.isFree || line.discountBps ? 0 : quoteInRegister(ctx, line, line.discountMinor ?? 0),
      discount_bps: line.isFree ? null : line.discountBps || null,
      ...(override == null ? {} : {
        base_price_override_minor: override,
        price_change_reason: keepQuote ? "Booking quote" : "Booking check-in",
      }),
    };
  });

  const scope = config.table_group_ids == null ? null : JSON.stringify(config.table_group_ids);
  const guard = {
    allowStoreAuthority: storeEpoch != null,
    query: `(SELECT epoch FROM pos_store_authorities WHERE business_id=? AND branch_id=?) IS ?
      AND EXISTS(SELECT 1 FROM bookings bk JOIN businesses b ON b.id=bk.business_id
      ${bookingPolicyJoins}
      JOIN branch_booking_settings bs ON bs.business_id=b.id AND bs.branch_id=bk.branch_id
      WHERE bk.id=? AND bk.business_id=? AND bk.branch_id=? AND bk.revision=?
        AND bk.status='confirmed' AND bk.checkin_key IS NULL AND bk.sale_id IS NULL
        AND b.customer_directory_version=? AND b.currency=? AND ${posExchangeRateSql()} IS ?
        AND bs.enabled=1 AND (${bookingEnabled})
        AND EXISTS(SELECT 1 FROM restaurant_tables t ${eligibleTable} AND t.id=bk.table_id
          AND t.business_id=bk.business_id AND t.branch_id=bk.branch_id AND (? OR NOT (${occupied}))))`,
    params: [identity.business_id, profile.branch_id, storeEpoch,
      booking.id, identity.business_id, profile.branch_id, booking.revision,
      identity.customer_directory_version, identity.currency, identity.secondary_exchange_rate,
      scope, scope, Number(shareTable), booking.id, now],
  };
  try {
    const response = await saveSale(env, deps, ctx, command, undefined, false, {
      body: {
        booking_id: booking.id, table_id: review.table.id, additional_table_bill: shareTable,
        guest_cover: booking.pax, customer_id: customer?.id ?? customerId, lines,
      },
      guard,
      storeEpoch,
      customer: customer && {
        ...customer,
        write: sql(db, "INSERT INTO pos_customers(id,business_id,name,phone_number,email) VALUES(?,?,?,?,?)",
          customer.id, identity.business_id, customer.name, customer.phone, customer.email),
      },
      prices,
      routing: Object.fromEntries([...new Set(lines.map(line => line.product_id))].map(id => {
        const product = products.get(id)!;
        return [id, {
          allow_send_to_kitchen: product.allow_send_to_kitchen,
          printers: product.printers,
          label_printers: product.label_printers,
        }];
      })),
      finish: saleId => [
        captureWebhook(db, "bookings", "updated", "r.id=?1 AND r.business_id=?2", [booking.id, identity.business_id, "checked_in"], "?3"),
        sql(db, `UPDATE bookings SET status='checked_in',checked_in_at=?,sale_id=?,
          editor=?,revision=revision+1,updated_at=CURRENT_TIMESTAMP
          WHERE id=? AND business_id=? AND branch_id=?`,
          now, saleId, "pos:" + identity.user_id, booking.id, identity.business_id, profile.branch_id),
      ],
    });
    if (execution) scheduleBranchWebhooks(env, execution, identity.business_id);
    return response;
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    if (/POS_STATE_CONFLICT|POS_TABLE_OCCUPIED/.test(String(error))) {
      if (!shareTable && (await checkInTable(ctx, booking)).occupied)
        throw new PosError(409, "BOOKING_TABLE_OCCUPIED", "Confirm that this table can have a separate bill.");
      throw new PosError(409, "BOOKING_CHANGED", "The booking, register, or customer list changed. Reload and try again.");
    }
    throw error;
  }
}
