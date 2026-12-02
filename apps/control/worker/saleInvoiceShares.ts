import type { Env } from "./index";
import { readBusinessSaleDetail } from "./posApiSales";
import {
  bodyOf,
  choice,
  missing,
  newId,
  recordId,
  respond,
  sql,
} from "./posApiCore";

// Copy an explicit customer-facing projection. Never serialize receipt_json,
// user IDs, payment references, correction reasons or the admin's bill history.
function pick(source: Record<string, unknown>, keys: string) {
  return Object.fromEntries(
    keys.split(" ").map((key) => [key, source[key] ?? null]),
  );
}
export function invoiceSnapshot(
  detail: Record<string, any>,
  business: Record<string, unknown>,
  format: string,
  locale: string,
) {
  return {
    format,
    locale,
    business,
    detail: {
      sale: {
        ...pick(
          detail.sale,
          "id document_number business_date created_at settled_at timezone status currency customer_name branch_name profile_name table_label table_code table_group_name sale_type_name delivery_company_name tax_mode subtotal_minor discount_minor bill_discount_amount_minor tax_minor total_tax_amount tax_1_amount tax_2_amount tax_3_amount tax_1_name tax_2_name tax_3_name total_minor tip_minor currency_rounding_minor currency_rounding_rule reverses_sale_id reversed_by_sale_id",
        ),
        created_by_name: null,
        settled_by_name: null,
        note: null,
      },
      lines: detail.lines.map((line: Record<string, unknown>) => ({
        ...pick(
          line,
          "id product_name product_code portion_name quantity unit_price_minor subtotal_minor discount_minor tax_minor total_minor is_free",
        ),
        note: null,
        modifiers: (Array.isArray(line.modifiers) ? line.modifiers : []).map(
          (modifier: Record<string, unknown>) =>
            pick(modifier, "label_en label_km label_zh name prefix"),
        ),
      })),
      payments: detail.payments.map((payment: Record<string, unknown>) => ({
        ...pick(
          payment,
          "id payment_type_name currency entry_type amount_minor",
        ),
        reference: null,
      })),
      voided_lines: [],
      previous_payments: [],
      related_sales: [],
      reopens: [],
    },
  };
}
async function hashToken(token: string) {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(token),
  );
  return Array.from(new Uint8Array(digest), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
}
function logoUrl(row: Record<string, unknown>, env: Env, origin: string) {
  let value = String(row.logo_url || "");
  if (row.logo_media_id) {
    value =
      env.PUBLIC_MEDIA_BASE && row.object_key
        ? env.PUBLIC_MEDIA_BASE.replace(/\/$/, "") +
          "/" +
          String(row.object_key).split("/").map(encodeURIComponent).join("/")
        : env.PUBLIC_ASSET_BASE.replace(/\/$/, "") + "/" + row.logo_media_id;
  }
  try {
    const url = new URL(value, origin);
    return value && ["http:", "https:"].includes(url.protocol) ? url.href : "";
  } catch {
    return "";
  }
}
export async function manageInvoiceShares(
  request: Request,
  env: Env,
  businessId: string,
  userId: string,
  saleId: string,
  shareId?: string,
) {
  recordId(saleId, "sale_id");
  if (shareId) recordId(shareId, "share_id");
  const exists = await sql(
    env.DB,
    "SELECT id FROM sales WHERE business_id=? AND id=?",
    businessId,
    saleId,
  ).first();
  if (!exists) missing("Sale");
  if (request.method === "GET" && !shareId) {
    const { results } = await sql(
      env.DB,
      "SELECT id,format,locale,created_at,expires_at FROM sale_invoice_shares WHERE business_id=? AND sale_id=? AND revoked_at IS NULL AND expires_at>unixepoch() ORDER BY created_at DESC,id DESC LIMIT 100",
      businessId,
      saleId,
    ).all();
    return respond({ shares: results });
  }
  if (request.method === "DELETE" && shareId) {
    const result = await sql(
      env.DB,
      "UPDATE sale_invoice_shares SET revoked_at=unixepoch() WHERE business_id=? AND sale_id=? AND id=? AND revoked_at IS NULL",
      businessId,
      saleId,
      shareId,
    ).run();
    if (!result.meta.changes) missing("Invoice link");
    return respond({ ok: true });
  }
  if (request.method !== "POST" || shareId)
    return respond({ error: "Method not allowed" }, 405);
  const input = await bodyOf(request);
  const format = choice(input.format, "format", ["a4", "a5", "tax"] as const);
  const locale = choice(input.locale ?? "en", "locale", ["en", "km"] as const);
  const detail = await (
    await readBusinessSaleDetail(env.DB, businessId, saleId)
  ).json<Record<string, any>>();
  const business = await sql(
    env.DB,
    "SELECT b.name,b.address,b.phone,b.email,b.logo_url,b.logo_media_id,m.object_key,COALESCE(json_extract(b.contact_numbers_json,'$[0].number'),'') AS first_phone FROM businesses b LEFT JOIN media m ON m.id=b.logo_media_id AND m.business_id=b.id WHERE b.id=?",
    businessId,
  ).first<Record<string, unknown>>();
  if (!business) missing("Business");
  const snapshot = invoiceSnapshot(
    detail,
    {
      ...pick(business, "name address email"),
      phone: business.phone || business.first_phone || "",
      logoUrl: logoUrl(business, env, new URL(request.url).origin),
    },
    format,
    locale,
  );
  const token = Array.from(crypto.getRandomValues(new Uint8Array(32)), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
  const id = newId("invshare");
  const createdAt = Math.floor(Date.now() / 1000);
  const expiresAt = createdAt + 30 * 86400;
  await sql(
    env.DB,
    "INSERT INTO sale_invoice_shares(id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,created_at,expires_at) VALUES (?,?,?,?,?,?,?,?,?,?)",
    id,
    businessId,
    saleId,
    await hashToken(token),
    format,
    locale,
    JSON.stringify(snapshot),
    userId,
    createdAt,
    expiresAt,
  ).run();
  return respond(
    { id, token, format, locale, created_at: createdAt, expires_at: expiresAt },
    201,
  );
}
export async function readPublicInvoice(
  request: Request,
  db: D1Database,
  token: string,
) {
  const headers = {
    "cache-control": "no-store",
    "referrer-policy": "no-referrer",
    "x-robots-tag": "noindex, nofollow, noarchive",
  };
  if (request.method !== "GET")
    return new Response(JSON.stringify({ error: "Method not allowed" }), {
      status: 405,
      headers: { ...headers, "content-type": "application/json", allow: "GET" },
    });
  const row = /^[a-f0-9]{64}$/.test(token)
    ? await sql(
        db,
        "SELECT x.snapshot_json FROM sale_invoice_shares x JOIN sales s ON s.id=x.sale_id AND s.business_id=x.business_id JOIN businesses b ON b.id=x.business_id WHERE x.token_hash=? AND x.revoked_at IS NULL AND x.expires_at>unixepoch() AND b.is_active=1",
        await hashToken(token),
      ).first<{ snapshot_json: string }>()
    : null;
  return new Response(
    row?.snapshot_json ??
      JSON.stringify({
        error: "Invoice link is unavailable or expired",
        code: "INVOICE_LINK_UNAVAILABLE",
      }),
    {
      status: row ? 200 : 404,
      headers: {
        ...headers,
        "content-type": "application/json; charset=utf-8",
      },
    },
  );
}
