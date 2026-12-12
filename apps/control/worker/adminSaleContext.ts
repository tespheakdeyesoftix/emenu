import type { Env } from "./index";
import { posExchangeRateSql } from "./currencyExchanges";
import {
  digest,
  missing,
  profileColumns,
  recordId,
  registerTaxSettings,
  sql,
  type PosContext,
  type PosDependencies,
  type PosIdentity,
  type PosProfile,
  type ProfileConfig,
} from "./posApiCore";
import { registerConfig } from "./posApi";
import { branchTaxSettings } from "./branchTaxSettings";
import { duplicateSaleDocuments } from "./adminSaleNumbering";
import { readSaleActivity } from "../../../shared/saleActivity";
import { saleProductCommissionsJson } from "./saleCommissionStorage";
import type {
  SpaCommissionCurrency,
  SpaCommissionRates,
} from "../../../shared/spaCommission";
import { convertDashboardMoney } from "./posDashboardMath";

export function adminSaleCommissionRates(
  encoded: string,
  currency: SpaCommissionCurrency,
  exchangeRate: string,
) {
  const settings = JSON.parse(encoded) as SpaCommissionRates & {
    currency: SpaCommissionCurrency | null;
  };
  const source = settings.currency ?? currency;
  const rates = (section: keyof SpaCommissionRates) =>
    (settings[section] ?? []).map((rate) => ({
      ...rate,
      rate_minor:
        rate.rate_minor === 0
          ? 0
          : convertDashboardMoney(
              rate.rate_minor,
              source,
              currency,
              currency,
              exchangeRate,
            ),
    }));
  return {
    currency,
    standard_rates: rates("standard_rates"),
    overtime_rates: rates("overtime_rates"),
  };
}
import {
  paidInSaleCurrency,
  adminPaymentState,
  type AdminPayment,
} from "./adminSalePayments";

export type SaleAdmin = { userId: string; businessId: string; role: string };
export type AdminSaleRow = Record<string, any> & {
  id: string;
  branch_id: string;
  profile_id: string | null;
  revision: number;
  created_source: "admin" | "pos";
  origin: "admin" | "pos";
  status: string;
  reverses_sale_id: string | null;
  currency: "USD" | "KHR";
  secondary_exchange_rate: string;
  total_minor: number;
};
export async function findAdminSale(
  db: D1Database,
  businessId: string,
  id: string,
) {
  const sale = await sql(
    db,
    "SELECT * FROM sales WHERE business_id=? AND id=?",
    businessId,
    recordId(id, "sale ID"),
  ).first<AdminSaleRow>();
  if (!sale) missing("Sale");
  return sale;
}
export async function adminSaleRecord(
  db: D1Database,
  businessId: string,
  id: string,
) {
  const sale = await findAdminSale(db, businessId, id);
  const [lines, payments] = await db.batch<Record<string, any>>([
    sql(
      db,
      `SELECT l.*,(SELECT require_select_employee FROM products WHERE business_id=? AND id=l.product_id) AS require_select_employee,
        ${saleProductCommissionsJson("l.id", true)} AS commissions_json
        FROM sale_products l WHERE l.sale_id=? AND l.status<>'void' ORDER BY l.line_number,l.id`,
      businessId,
      id,
    ),
    sql(
      db,
      "SELECT * FROM active_sale_payments WHERE sale_id=? ORDER BY line_number,id",
      id,
    ),
  ]);
  const normalizedPayments = payments.results.map((payment) => ({
    ...payment,
    payment_date:
      payment.payment_date || (sale.settled_at || sale.created_at).slice(0, 10),
  }));
  const paid = paidInSaleCurrency(
    normalizedPayments as AdminPayment[],
    sale.currency,
    sale.secondary_exchange_rate,
  );
  const payable =
    sale.total_minor + sale.tip_minor + sale.currency_rounding_minor;
  const duplicates = await duplicateSaleDocuments(
    db,
    businessId,
    sale.document_number,
    id,
  );
  return {
    ...sale,
    ...duplicates,
    created_by_name: JSON.parse(sale.receipt_json).created_by_name,
    receipt: JSON.parse(sale.receipt_json),
    activity: readSaleActivity(sale.activity_json),
    bill_discount: JSON.parse(sale.bill_discount_json ?? "null"),
    ...adminPaymentState(payable, Math.min(paid, payable)),
    lines: lines.results.map(
      (line): Record<string, any> & { is_free: boolean; modifiers: any[] } => ({
        ...line,
        is_free: Boolean(line.is_free),
        modifiers: JSON.parse(line.modifiers_json),
        commissions: JSON.parse(line.commissions_json ?? "[]"),
      }),
    ),
    payments: normalizedPayments,
  };
}

export async function adminSaleContext(
  request: Request,
  env: Env,
  auth: SaleAdmin,
  deps: PosDependencies,
  branchId?: string | null,
  profileId?: string | null,
) {
  // Old callers may supply only a profile. The form always sends its explicit branch.
  if (!branchId && profileId)
    branchId = await sql(
      env.DB,
      "SELECT branch_id FROM pos_profiles WHERE business_id=? AND id=?",
      auth.businessId,
      recordId(profileId, "profile ID"),
    ).first<string>("branch_id");
  if (!branchId)
    branchId = await sql(
      env.DB,
      "SELECT id FROM branches WHERE business_id=? AND is_active=1 ORDER BY is_default DESC,name,id LIMIT 1",
      auth.businessId,
    ).first<string>("id");
  const branch = branchId
    ? await sql(
        env.DB,
        "SELECT id,name,table_options_token,spa_commission_settings_json FROM branches WHERE business_id=? AND id=? AND is_active=1",
        auth.businessId,
        recordId(branchId, "branch ID"),
      ).first<{
        id: string;
        name: string;
        table_options_token: string | null;
        spa_commission_settings_json: string;
      }>()
    : null;
  if (!branch) missing("Active branch");
  let profile: PosProfile | null = null;
  if (profileId) {
    profile = await sql(
      env.DB,
      `SELECT ${profileColumns} FROM pos_profiles p JOIN branches b ON b.id=p.branch_id AND b.business_id=p.business_id
      WHERE p.business_id=? AND p.branch_id=? AND p.id=? AND p.is_active=1`,
      auth.businessId,
      branch.id,
      recordId(profileId, "profile ID"),
    ).first<PosProfile>();
    if (!profile) missing("Active POS profile in this branch");
  }
  const identity = await sql(
    env.DB,
    `SELECT b.id AS business_id,b.name AS business_name,b.logo_url AS business_logo_url,
    u.id AS user_id,u.display_name,u.permissions,m.role,b.timezone,b.currency,${posExchangeRateSql()} AS secondary_exchange_rate,
    b.menu_cache_version AS catalog_version,b.customer_directory_version,b.online_orders_version,b.pricing_mode,b.default_price_list_id,u.password_salt AS credential_version,
    sub.status AS subscriptionStatus,sub.current_period_end_at AS currentPeriodEndAt
    FROM businesses b JOIN memberships m ON m.business_id=b.id JOIN users u ON u.id=m.user_id
    LEFT JOIN business_subscriptions sub ON sub.business_id=b.id WHERE b.id=? AND u.id=?`,
    auth.businessId,
    auth.userId,
  ).first<PosIdentity>();
  if (!identity) missing("Business membership");
  const token =
    request.headers.get("authorization")?.replace(/^Bearer\s+/i, "") ||
    request.headers.get("cookie")?.match(/(?:^|;\s*)mf_session=([^;]+)/)?.[1] ||
    "";
  identity.token_hash = await digest(token);
  identity.profile_id = profile?.id ?? null;
  const branchTaxes = profile
    ? null
    : await branchTaxSettings(env.DB, auth.businessId, branch.id);
  const defaults = profile
    ? registerConfig(profile)
    : ({
        tax_rules: branchTaxes!.tax_rules,
        default_tax_rule_id: branchTaxes!.default_tax_rule_id,
      } as ProfileConfig);
  // This profile is an in-memory pricing scope. No register is created or required.
  const scope = {
    ...defaults,
    catalog_mode: "category",
    selected_ids: null,
    table_mode: "optional",
    table_group_ids: null,
    prompt_guest_cover: true,
    working_day_enabled: false,
    cashier_shift_enabled: false,
    default_customer_id:
      defaults.default_customer_id || `walkin_${auth.businessId}`,
    default_sale_type: defaults.default_sale_type || "dine_in",
    allowed_sale_types: null,
    tax_rules: defaults.tax_rules ?? [],
    tax_mode: defaults.tax_mode ?? "disabled",
    tax_rate_bps: defaults.tax_rate_bps ?? 0,
    payment_types: defaults.payment_types ?? [],
  } as ProfileConfig;
  const pricingProfile: PosProfile = {
    id: profile?.id ?? "admin",
    branch_id: branch.id,
    branch_name: branch.name,
    name: profile?.name ?? "",
    is_active: 1,
    version: profile?.version ?? 1,
    config_json: JSON.stringify(scope),
    pending_config_json: profile?.pending_config_json ?? null,
  };
  const now = new Date();
  const context: PosContext = {
    db: env.DB,
    identity,
    profile: pricingProfile,
    config: scope,
    now: now.toISOString(),
    localDate: deps.localDate(now, identity.timezone),
  };
  return {
    context,
    branch,
    selectedProfile: profile,
    taxes: registerTaxSettings(pricingProfile),
  };
}
