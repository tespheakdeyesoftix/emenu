import { cachedBranchTableOptions } from "./bookingOptions";
import { posProfileTelegramView } from "../../../shared/posProfileTelegram";
import type { Env } from "./index";
import {
  bodyOf,
  invalid,
  missing,
  optionalText,
  respond,
  sql,
  type PosDependencies,
} from "./posApiCore";
import { getCatalog } from "./posApiCatalog";
import { businessSaleTypes } from "./posSaleTypes";
import { businessDeliveryCompanies } from "./posDeliveryCompanies";
import {
  adminSaleContext,
  adminSaleRecord,
  adminSaleCommissionRates,
  findAdminSale,
  type SaleAdmin,
} from "./adminSaleContext";
import { quoteAdminSale, saveAdminSale } from "./adminSaleInvoice";
import { AdminSaleCommand } from "./adminSaleCommand";
import { cancelAdminSale } from "./adminSaleCancellation";
import {
  duplicateSaleDocuments,
  saleDocumentNumber,
} from "./adminSaleNumbering";
import { documentSeriesOptions } from "./posDocumentSeries";
import { saleAttachmentRequest } from "./adminSaleActivity";
import { posAssignableEmployeeSql } from "./saleCommissionStorage";

export async function handleAdminSaleForm(
  request: Request,
  url: URL,
  env: Env,
  auth: SaleAdmin,
  path: string,
  deps: PosDependencies,
) {
  const db = env.DB;
  const attachment = path.match(
    /^\/sales\/attachments(?:\/([a-zA-Z0-9_-]{1,80}))?$/,
  );
  if (attachment)
    return saleAttachmentRequest(request, env, auth, attachment[1]);
  const cancellation = path.match(/^\/sales\/([a-zA-Z0-9_-]{1,80})\/cancel$/);
  if (cancellation) {
    if (request.method !== "POST") return respond({ error: "Method not allowed" }, 405);
    const sale = await findAdminSale(db, auth.businessId, cancellation[1]);
    const { context } = await adminSaleContext(request, env, auth, deps, sale.branch_id);
    return cancelAdminSale(request, context, sale, await bodyOf(request, 4000));
  }
  if (path === "/sales/document-number-matches" && request.method === "GET") {
    return respond(
      await duplicateSaleDocuments(
        db,
        auth.businessId,
        saleDocumentNumber(url.searchParams.get("document_number")),
        url.searchParams.get("exclude_id") || "",
      ),
    );
  }
  if (path === "/sales/form-options" && request.method === "GET") {
    const [branches, profiles, customers] = await db.batch([
      sql(
        db,
        "SELECT id,name,is_default FROM branches WHERE business_id=? AND is_active=1 ORDER BY is_default DESC,name,id",
        auth.businessId,
      ),
      sql(
        db,
        `SELECT p.id,p.name,p.branch_id,b.name AS branch_name FROM pos_profiles p
        JOIN branches b ON b.id=p.branch_id AND b.business_id=p.business_id
        WHERE p.business_id=? AND p.is_active=1 AND b.is_active=1 ORDER BY b.name,p.name,p.id`,
        auth.businessId,
      ),
      sql(
        db,
        "SELECT id,name,phone_number,is_walk_in FROM pos_customers WHERE business_id=? ORDER BY is_walk_in DESC,name,id",
        auth.businessId,
      ),
    ]);
    return respond({
      document_series: (
        await documentSeriesOptions(db, auth.businessId)
      ).filter((series) => series.table_name === "sales"),
      branches: branches.results,
      profiles: profiles.results,
      customers: customers.results,
    });
  }
  const edit = path.match(/^\/sales\/([a-zA-Z0-9_-]{1,80})\/form$/);
  if (edit && request.method === "GET")
    return respond(await adminSaleRecord(db, auth.businessId, edit[1]));
  const body = ["POST", "PATCH"].includes(request.method)
    ? await bodyOf(request, 2_000_000)
    : {};
  const existing = edit
    ? await findAdminSale(db, auth.businessId, edit[1])
    : body.sale_id
      ? await findAdminSale(db, auth.businessId, String(body.sale_id))
      : null;
  const branchId = String(
    body.branch_id ||
      url.searchParams.get("branch_id") ||
      existing?.branch_id ||
      "",
  );
  const profileId =
    "profile_id" in body
      ? String(body.profile_id || "")
      : (url.searchParams.get("profile_id") ?? existing?.profile_id ?? "");
  const { context, branch, selectedProfile, taxes } = await adminSaleContext(
    request,
    env,
    auth,
    deps,
    branchId,
    profileId,
  );
  if (path === "/sales/products" && request.method === "GET")
    return getCatalog(env, deps, context, url);
  if (path === "/sales/assignment-employees" && request.method === "GET") {
    const search = optionalText(url.searchParams.get("query"), "employee search", 120) ?? "";
    const pattern = '%' + search.replace(/[\\%_]/g, '\\$&') + '%';
    const { results } = await sql(db, `SELECT e.id,e.employee_name AS name,e.employee_code AS code
      FROM employee e JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
      WHERE e.business_id=? AND eb.branch_id=? AND ${posAssignableEmployeeSql}
        AND (?='' OR e.employee_name LIKE ? ESCAPE '\\' OR e.employee_code LIKE ? ESCAPE '\\')
      ORDER BY e.employee_name COLLATE NOCASE,e.id LIMIT 20`, auth.businessId, branch.id, search, pattern, pattern).all();
    return respond({ employees: results });
  }
  if (path === "/sales/form-context" && request.method === "GET") {
    const [types, tables, companies, paymentTypes, days, shifts] =
      await Promise.all([
        businessSaleTypes(db, auth.businessId),
        cachedBranchTableOptions(env, auth.businessId, branch.id, branch.table_options_token, "sale-form", async () => (await sql(
          db,
          `SELECT t.id,t.code,t.label,g.name AS group_name FROM restaurant_tables t
        LEFT JOIN table_groups g ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
        WHERE t.business_id=? AND t.branch_id=? AND t.is_active=1 ORDER BY g.sort_order,t.sort_order,t.code`,
          auth.businessId,
          branch.id,
        ).all()).results),
        businessDeliveryCompanies(db, auth.businessId),
        sql(
          db,
          "SELECT id,name,kind,currency,payment_type_group FROM pos_payment_types WHERE business_id=? ORDER BY name,id",
          auth.businessId,
        ).all(),
        sql(
          db,
          "SELECT id,document_number,business_date FROM working_days WHERE business_id=? AND branch_id=? AND closed_at IS NULL ORDER BY opened_at DESC",
          auth.businessId,
          branch.id,
        ).all(),
        sql(
          db,
          `SELECT s.id,s.document_number,s.profile_id,s.working_day_id,p.name AS profile_name FROM cashier_shifts s
        LEFT JOIN pos_profiles p ON p.id=s.profile_id AND p.business_id=s.business_id
        WHERE s.business_id=? AND s.branch_id=? AND s.closed_at IS NULL ORDER BY s.opened_at DESC`,
          auth.businessId,
          branch.id,
        ).all(),
      ]);
    return respond({
      branch_id: branch.id,
      commission_rates: adminSaleCommissionRates(branch.spa_commission_settings_json, context.identity.currency,
        String(context.identity.secondary_exchange_rate)),
      config: { ...context.config, telegram_notifications: posProfileTelegramView(context.config.telegram_notifications) },
      taxes,
      currency: context.identity.currency,
      secondary_exchange_rate: Number(context.identity.secondary_exchange_rate),
      business_date: context.localDate,
      unavailable: "",
      sale_types: types.types.filter((type) => type.enabled),
      tables,
      delivery_companies: companies.companies.filter(
        (company) => company.enabled,
      ),
      payment_types: paymentTypes.results,
      working_days: days.results,
      cashier_shifts: shifts.results,
    });
  }
  if (request.method !== (edit ? "PATCH" : "POST"))
    return respond({ error: "Method not allowed" }, 405);
  if (path === "/sales/quote")
    return respond(
      await quoteAdminSale(env, deps, context, taxes, body, existing),
    );
  if (path !== "/sales" && !edit) missing("Endpoint");
  const allowed = new Set([
    "document_number",
    "document_series_id",
    "branch_id",
    "profile_id",
    "working_day_id",
    "shift_id",
    "revision",
    "lines",
    "customer_id",
    "table_id",
    "guest_cover",
    "sale_type",
    "delivery_company",
    "note",
    "posting_date",
    "tax_rule_id",
    "apply_tax",
    "bill_discount",
    "expected_total_minor",
    "payments",
    "activity",
  ]);
  if (Object.keys(body).some((key) => !allowed.has(key)))
    invalid("Unsupported sale form field");
  const command = await AdminSaleCommand.read(request, context, body);
  const replay = await command.replay();
  if (replay)
    return respond(
      await adminSaleRecord(
        db,
        auth.businessId,
        String(((await replay.json()) as { id: string }).id),
      ),
      replay.status,
    );
  const quote = await quoteAdminSale(env, deps, context, taxes, body, existing);
  const saved = await saveAdminSale(
    request,
    env,
    context,
    selectedProfile,
    body,
    existing,
    quote,
    command,
  );
  return respond(
    await adminSaleRecord(db, auth.businessId, saved.id),
    saved.status,
  );
}
