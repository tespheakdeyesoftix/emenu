import { registerAssignmentEmployeePhoto, registerEmployeeAssignment } from "./saleCommissionStorage";
import { workingDayLimitStatus, workingDayTimeSettings } from "../../../shared/workingDayLimits";
import { readTherapistBoard, readTherapistCommissions } from "./therapistBoard";
import { changeSaleServiceTiming } from "./saleServiceTiming";
import { enableRegisterTable, manageRegisterTable, readDisabledRegisterTables } from "./posTableManagement";
import {posBookings} from "./posBookings";
import { branchScopedEnvironment } from "./branchAccess";
import { bookingEnabled, bookingPolicyJoins } from "./bookingSettings";
import { readPosFeatureSetting } from "../../../shared/posFeatureSetting";
import { changeRegisterExchangeRate, posExchangeRateSql, posExchangeRateString } from './currencyExchanges';
import { readPosTelegramSettings } from "./posProfileTelegram";
import { manageProducts, type CatalogManagement } from "./posManageProducts";
import { manageCategories } from "./posManageCategories";
import { handleScopedPosOrders } from './posOrders';
import { customerDisplaySettings, uploadCustomerDisplayMedia } from './posCustomerDisplay';
import { connectNativePosOrderEvents } from './orderEvents';
import { readPosAppRelease } from "./posAppReleases";
import { isAccountIdentifier, normalizeAccountIdentifier } from "../../../shared/accountIdentifier";
import { handlePosMiniApps } from "./miniApps";
import { migrateProfileReceiptImages, normalizeReceiptImages, receiptImagePng, receiptImageUrls, uploadReceiptImage } from "./posReceiptImages";
import { receiptBillFields } from "../../../shared/posProfile";
import { enabledProfileSaleTypes } from "../../../shared/saleTypes";
import { businessDeliveryCompanies } from "./posDeliveryCompanies";
import { businessSaleTypes } from "./posSaleTypes";
import { registerPrinters } from "./posApiPrinters";
import { userPermissions } from "../../../shared/userPermissions";
import { profileNumbering, reserveDocumentNumbers } from "./posDocumentNumbers";
import type { Env } from "./index";
import { getCatalog } from "./posApiCatalog";
import { readRegisterCustomerPhoto, registerCustomerDirectory } from "./posApiCustomers";
import {
  activeDeviceSession,
  requireManager,
  integer,
  choice,
  invalid,
  allowsCashFloat,
  bodyOf,
  boolean,
  Command,
  conflict,
  digest,
  errorResponse,
  missing,
  object,
  pageOf,
  pagination,
  paymentTypes,
  PosError,
  posApiPath,
  privileged,
  profileColumns,
  profileView,
  recordId,
  requirePosPlan,
  respond,
  sql,
  string,
  type PosContext,
  type PosDependencies,
  type PosIdentity,
  type PosProfile,
  registerTaxSettings,
  registerPaymentSettings,
  type ProfileConfig,
} from "./posApiCore";
import {
  accessLifetime,
  issuePosToken,
  listDevices,
  registerDevice,
  renewDeviceSession,
  revokeDevice,
} from "./posApiDevices";
import { readSales, readStoreBookingDrafts, saleAction, appendOrderItems, requestTableBills, saveSale } from "./posApiSales";
import { manageRegisterSaleProductCommissions, saleProductCommissionRoute } from "./saleProductCommissions";
import { splitSale } from "./posApiSplit";
import {
  listStaffUsernames,
  resolveStaffUsername,
  setStaffUsername,
  staffUsername,
} from "./posApiStaff";
import {
  importStoreOperation,
  listStoreRecoveries,
  manageStoreAuthority,
  recoverStoreOperation,
  storeAuthority,
} from "./posApiStore";
import {
  currentOperations,
  readOperations,
  reviewShift,
  writeDay,
  writeShift,
} from "./posApiShifts";
import { openOperatorAdmin, openSetupAdmin } from "./posSetupAdmin";
import { posPlanEnabled } from "./subscriptionPlans";
import { createRegisterTable, createRegisterTableGroup, readTableGroups, reorderRegisterTableGroups, tableGroupLayout, tableGroupImage } from "./posTableLayouts";

function unauthenticated(): never {
  throw new PosError(401, "INVALID_POS_SESSION", "Sign in to the POS API");
}

function receiptBillInfo(value: unknown) {
  const grid = object(value);
  const rows = grid.cells;
  if (!Array.isArray(rows) || !rows.length || rows.length > 8) invalid("Choose 1–8 bill information rows");
  const width = Array.isArray(rows[0]) ? rows[0].length : 0;
  if (width < 1 || width > 3) invalid("Choose 1–3 bill information columns");
  const alignments = ["left", "center", "right"] as const;
  const segmenter = new Intl.Segmenter(undefined, {granularity:"grapheme"});
  let columnWidths: number[] | undefined;
  if ("column_widths" in grid) {
    const widths = grid.column_widths;
    if (!Array.isArray(widths) || widths.length !== 3) invalid("Choose three bill column widths");
    columnWidths = widths.map(w => integer(w, "column_widths", 10, 60));
  }
  return {...("equal_label_widths" in grid ? {equal_label_widths:boolean(grid.equal_label_widths,"equal_label_widths")} : {}),
    ...(columnWidths ? {column_widths: columnWidths} : {}), cells: rows.map(row => {
    if (!Array.isArray(row) || row.length !== width) invalid("Bill information rows must have equal widths");
    return row.map(entry => {
      if (entry === null) return null;
      const cell = object(entry);
      const field = choice(cell.field, "field", receiptBillFields);
      const label = cell.label;
      if (typeof label !== "string" || Array.from(segmenter.segment(label)).length > 60) invalid("Invalid cell label");
      const formats = ["date","timeIn","timeOut"].includes(field) ? ["standard","dateTime","date","isoDate","time24","time12"]
        : ["subtotal","discount","tax","tip","total"].includes(field) ? ["standard","amountOnly","currencyCode"]
        : field === "guests" ? ["standard","grouped"] : ["standard"];
      return {field, label:label.trim(), label_align:choice(cell.label_align,"label_align",alignments),
        value_align:choice(cell.value_align,"value_align",alignments), stacked:boolean(cell.stacked,"stacked"),
        format:choice(cell.format,"format",formats)};
    });
  })};
}

function receiptSettings(body: Record<string, unknown>) {
  if (body.template_id !== "pos_receipt" || (body.paper_mm !== 58 && body.paper_mm !== 80))
    invalid("Choose a thermal receipt and a supported paper width");
  if (typeof body.heading !== "string" || body.heading.length > 100 ||
      typeof body.footer !== "string" || body.footer.length > 160)
    invalid("Invalid receipt heading or footer");
  // Merge optional header fields so older registers can still save their copy counts.
  const header: Record<string, string | number | boolean | null> = {};
  for (const [field, limit] of Object.entries({
    business_name_km: 100, business_name_en: 100, address: 300, phone: 80, vatin: 64,
  })) {
    if (!(field in body)) continue;
    const value = body[field];
    if (typeof value !== "string" || value.length > limit) invalid("Invalid " + field);
    header[field] = value.trim();
  }
  if ("khmer_size_pt" in body) header.khmer_size_pt = body.khmer_size_pt === null
    ? null : integer(body.khmer_size_pt, "khmer_size_pt", 8, 30);
  for (const key of ["draft_title", "paid_title"] as const) {
    if (!(key in body)) continue;
    const title = body[key];
    if (typeof title !== "string" || Array.from(new Intl.Segmenter(undefined, {granularity:"grapheme"}).segment(title)).length > 100)
      invalid("Invalid " + key);
    header[key] = title.trim();
  }
  if ("title_font" in body) header.title_font = choice(body.title_font, "title_font", ["noto_khmer", "battambang", "kh_muol"] as const);
  if ("title_size_pt" in body) header.title_size_pt = body.title_size_pt === null ? null : integer(body.title_size_pt, "title_size_pt", 6, 30);
  for(const [legacy,url,maxEdge] of [['logo_png','logo_url',192],['bank_qr_png','bank_qr_url',512]] as const){
    if(body[legacy]!=null&&body[url]!=null)invalid('Send a receipt image URL or a legacy PNG, not both');
    if(legacy in body){header[legacy]=receiptImagePng(body[legacy],maxEdge);header[url]=null;}
    if(url in body){if(body[url]!==null&&typeof body[url]!=="string")invalid('Invalid '+url);header[url]=body[url] as string|null;header[legacy]=null;}
  }
  if ("summary_margin_percent" in body) header.summary_margin_percent = integer(body.summary_margin_percent, "summary_margin_percent", 0, 50);
  for (const key of ["show_secondary_total", "show_exchange_rate", "rate_in_secondary_currency", "total_divider_top", "total_divider_bottom"] as const) {
    if (key in body) header[key] = boolean(body[key], key);
  }
  if ("receipt_number_code" in body) header.receipt_number_code = choice(body.receipt_number_code, "receipt_number_code", ["none", "barcode", "qr"] as const);
  if ("product_language" in body) header.product_language = choice(body.product_language, "product_language", ["default","en","km"] as const);
  if ("template_name" in body) {
    if (typeof body.template_name !== "string" || body.template_name.length > 80) invalid("Invalid receipt template name");
    header.template_name = body.template_name.trim();
  }
  if ("show_bill_note" in body) header.show_bill_note = boolean(body.show_bill_note, "show_bill_note");
  if ("show_business_name" in body) header.show_business_name = boolean(body.show_business_name, "show_business_name");
  if ("show_logo" in body) header.show_logo = boolean(body.show_logo, "show_logo");
  for (const field of ["logo_width_mm", "logo_height_mm", "bank_qr_width_mm", "bank_qr_height_mm"] as const) {
    if (field in body) header[field] = body[field] === null ? null : integer(body[field], field, 1, 60);
  }
  if ("logo_position" in body) header.logo_position = choice(body.logo_position, "logo_position", ["top", "left"] as const);
  return {
    template_id: "pos_receipt", paper_mm: body.paper_mm,
    header_font: choice(body.header_font, "header_font", ["noto_khmer", "kh_muol"] as const),
    heading: body.heading.trim(), footer: body.footer.trim(), ...header,
    ...("summary_labels" in body ? { summary_labels: receiptLabels(body.summary_labels,
      ["subtotal", "discount", "billDiscount", "tip", "total", "secondaryTotal", "payment", "change", "exchangeRate"], 60) } : {}),
    ...("items" in body ? { items: receiptItemSettings(body.items) } : {}),
    ...("bill_info" in body ? { bill_info: receiptBillInfo(body.bill_info) } : {}),
    request_bill_copies: integer(body.request_bill_copies, "request_bill_copies", 1, 10),
    close_sale_copies: integer(body.close_sale_copies, "close_sale_copies", 1, 10),
  };
}

function receiptLabels(value: unknown, allowed: readonly string[], maxLength: number) {
  const segmenter = new Intl.Segmenter(undefined, {granularity:"grapheme"});
  return Object.fromEntries(Object.entries(object(value)).map(([key, title]) => {
    if (!allowed.includes(key) || typeof title !== "string" || Array.from(segmenter.segment(title)).length > maxLength)
      invalid("Invalid receipt label");
    return [key, title.trim()];
  }));
}

function receiptItemSettings(value: unknown) {
  const items = object(value);
  const result: Record<string, unknown> = {};
  const allowed = ["number", "description", "quantity", "price", "discount", "amount"];
  if ("titles" in items) {
    result.titles = receiptLabels(items.titles, allowed, 40);
  }
  if ("widths" in items) {
    const widths = object(items.widths);
    result.widths = Object.fromEntries(Object.entries(widths).map(([key, width]) => {
      if (!allowed.includes(key)) invalid("Unknown receipt column");
      return [key, integer(width, key, 5, 60)];
    }));
  }
  for (const [key, allowed] of Object.entries({
    hidden_columns: ["number", "discount"], hidden_details: ["code", "modifiers", "note", "free"],
  })) {
    if (!(key in items)) continue;
    const list = items[key];
    if (!Array.isArray(list) || list.length > allowed.length ||
        list.some(item => typeof item !== "string" || !allowed.includes(item)) ||
        new Set(list).size !== list.length) invalid("Invalid " + key);
    result[key] = list;
  }
  for (const key of ["header_background", "header_border_top", "header_border_bottom", "item_divider"]) {
    if (key in items) result[key] = boolean(items[key], key);
  }
  for (const key of ["header_font", "item_font"]) {
    if (key in items) result[key] = choice(items[key], key, ["noto_khmer", "battambang", "kh_muol"] as const);
  }
  for (const key of ["header_size_pt", "item_size_pt"]) {
    if (key in items) result[key] = items[key] === null ? null : integer(items[key], key, 6, 18);
  }
  return result;
}

function methodNotAllowed() {
  return respond(
    { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
    405,
  );
}

const managerOrGrant = `(? IN ('owner','manager') OR EXISTS (
  SELECT 1 FROM pos_profile_grants g WHERE g.profile_id=p.id AND g.business_id=p.business_id AND g.user_id=?
))`;

async function throttle(db: D1Database, request: Request, email: string) {
  const address = request.headers.get("cf-connecting-ip") ?? "local";
  const keys = await Promise.all([
    digest("address:" + address),
    digest("account:" + address + ":" + email),
  ]);
  const now = Math.floor(Date.now() / 1000);
  const windowStart = now - (now % 600);
  const rows = await db.batch<{ attempts: number }>(
    keys.map((key) =>
      sql(
        db,
        `INSERT INTO pos_login_limits
    (bucket,window_start,attempts) VALUES (?,?,1) ON CONFLICT(bucket) DO UPDATE SET
    attempts=CASE WHEN pos_login_limits.window_start=excluded.window_start THEN min(pos_login_limits.attempts+1,121) ELSE 1 END,
    window_start=excluded.window_start RETURNING attempts`,
        key,
        windowStart,
      ),
    ),
  );
  if (rows[0].results[0].attempts > 120 || rows[1].results[0].attempts > 20) {
    throw new PosError(
      429,
      "LOGIN_RATE_LIMIT",
      "Too many login attempts. Retry after the current ten-minute window.",
    );
  }
}

async function login(request: Request, env: Env, deps: PosDependencies, activating = false) {
  const body = await bodyOf(request);
  const email = normalizeAccountIdentifier(string(body.email, "email", 254));
  let slug = activating && body.business_slug === undefined
    ? null : string(body.business_slug, "business_slug", 100).toLowerCase();
  if (activating && (!isAccountIdentifier(email) || body.username !== undefined))
    throw new PosError(400, "OWNER_REQUIRED", "Use the registered owner email or phone number.");
  const proof = string(body.password_proof, "password_proof", 64).toLowerCase();
  const version = string(body.auth_version, "auth_version", 80);
  const username =
    body.username === undefined ? null : staffUsername(body.username);
  await throttle(env.DB, request, email);
  const account = await deps.verifyCredentials(email, proof, version, env);
  if (!account)
    throw new PosError(
      401,
      "INVALID_CREDENTIALS",
      "Invalid email, password, or business",
    );
  if (activating && slug === null) {
    const { results } = await sql(env.DB,
      `SELECT b.slug,b.name FROM businesses b JOIN memberships m ON m.business_id=b.id
       WHERE m.user_id=? AND m.role='owner' AND b.is_active=1 ORDER BY b.name,b.slug`,
      account.id,
    ).all<{ slug: string; name: string }>();
    if (!results.length) throw new PosError(403, "OWNER_REQUIRED", "The owner must activate this register.");
    if (results.length > 1) return respond({ businesses: results });
    slug = results[0].slug;
  }
  const membership = await sql(
    env.DB,
    `SELECT b.id,b.slug, ${posPlanEnabled("b.id")} AS pos_enabled FROM businesses b
    JOIN memberships m ON m.business_id=b.id AND m.user_id=?
    WHERE b.is_active=1 AND (b.slug=? OR b.id=(SELECT business_id FROM business_slug_aliases WHERE slug=?))
      AND (? IS NULL OR m.pos_username=?) AND (?=0 OR m.role='owner')`,
    account.id, slug, slug, username, username, Number(activating),
  ).first<{ id: string; slug: string; pos_enabled: number }>();
  if (membership) requirePosPlan(membership.pos_enabled);
  const { token, expiresAt } = issuePosToken(900);
  const result = membership && await sql(
    env.DB,
    `INSERT INTO pos_sessions
    (token_hash,business_id,user_id,credential_version,expires_at,owner_activation)
    SELECT ?,b.id,m.user_id,u.password_salt,?,? FROM businesses b
    JOIN memberships m ON m.business_id=b.id AND m.user_id=?
    JOIN users u ON u.id=m.user_id AND u.password_salt=?
    WHERE b.is_active=1 AND b.id=? AND ${posPlanEnabled("b.id")}
      AND (? IS NULL OR m.pos_username=?) AND (?=0 OR m.role='owner')
    RETURNING business_id,user_id`,
    await digest(token),
    expiresAt,
    Number(activating),
    account.id,
    account.passwordSalt,
    membership.id,
    username,
    username,
    Number(activating),
  ).first<{ business_id: string; user_id: string }>();
  if (!result)
    throw new PosError(
      401,
      "INVALID_CREDENTIALS",
      "Invalid email, password, or business",
    );
  return respond({
    token,
    expires_at: new Date(expiresAt * 1000).toISOString(),
    ...result,
    ...(activating ? { business_slug: membership!.slug } : {}),
  });
}

async function authenticate(request: Request, db: D1Database) {
  const token = request.headers
    .get("authorization")
    ?.match(/^Bearer (possession_[0-9a-f]{64})$/i)?.[1];
  if (!token) unauthenticated();
  return authenticatePosSessionHash(db, await digest(token));
}

export async function authenticatePosSessionHash(db: D1Database, tokenHash: string) {
  const identity = await sql(
    db,
    `SELECT s.business_id,b.name AS business_name,b.business_type,b.business_type_group,b.logo_url AS business_logo_url,s.user_id,u.display_name,u.permissions,m.role,s.profile_id,
    b.timezone,b.currency,${posExchangeRateSql()} AS secondary_exchange_rate,b.menu_cache_version AS catalog_version,b.customer_directory_version,b.online_orders_version,b.pricing_mode,
    b.default_price_list_id,s.credential_version,s.token_hash,sub.status AS subscriptionStatus,
    sub.current_period_end_at AS currentPeriodEndAt,
    COALESCE(plan.pos_enabled,1) AS pos_enabled
    FROM pos_sessions s JOIN memberships m ON m.business_id=s.business_id AND m.user_id=s.user_id
    JOIN users u ON u.id=m.user_id AND u.password_salt=s.credential_version
    JOIN businesses b ON b.id=m.business_id AND b.is_active=1
    LEFT JOIN business_subscriptions sub ON sub.business_id=b.id
    LEFT JOIN subscription_plans plan ON plan.id=sub.plan_id
    WHERE s.token_hash=? AND s.expires_at>unixepoch() AND ${activeDeviceSession}`,
    tokenHash,
  ).first<PosIdentity & { pos_enabled: number }>();
  if (!identity) unauthenticated();
  return identity;
}

async function startSession(
  request: Request,
  db: D1Database,
  identity: PosIdentity,
) {
  const source = identity.profile_id ? await activeProfile(db, identity) : null;
  const caller = await sql(db,
    "SELECT issued_by_device,expires_at FROM pos_sessions WHERE token_hash=?",
    identity.token_hash,
  ).first<{ issued_by_device: number; expires_at: number }>();
  if (!caller) unauthenticated();
  // A renewed device session must not become a password-authorized session
  // capable of enrolling another device/profile. Ask for the password again.
  if (source && caller.issued_by_device)
    throw new PosError(403, "PASSWORD_SESSION_REQUIRED", "Sign in with a password to switch POS profiles");
  const body = await bodyOf(request);
  const profileId = recordId(body.profile_id, "profile_id");
  const issued = issuePosToken(accessLifetime);
  const token = issued.token;
  const expiresAt = source ? Math.min(issued.expiresAt, caller.expires_at) : issued.expiresAt;
  const result = await sql(
    db,
    `INSERT INTO pos_sessions
    (token_hash,business_id,user_id,profile_id,credential_version,expires_at)
    SELECT ?,p.business_id,m.user_id,p.id,u.password_salt,? FROM pos_profiles p
    JOIN branches b ON b.id=p.branch_id AND b.is_active=1
    JOIN businesses business ON business.id=p.business_id AND business.is_active=1
    JOIN pos_sessions discovery ON discovery.business_id=p.business_id AND discovery.token_hash=?
      AND discovery.expires_at>unixepoch() AND discovery.issued_by_device=0
      AND ${activeDeviceSession.replaceAll("s.", "discovery.")}
    JOIN memberships m ON m.business_id=p.business_id AND m.user_id=discovery.user_id
    JOIN users u ON u.id=m.user_id AND u.password_salt=discovery.credential_version
    WHERE p.business_id=? AND p.id=? AND p.is_active=1
      AND (discovery.profile_id IS NULL OR EXISTS (
        SELECT 1 FROM pos_profiles source WHERE source.id=discovery.profile_id
          AND source.business_id=p.business_id AND source.branch_id=p.branch_id AND source.is_active=1
          AND (m.role IN ('owner','manager') OR EXISTS (
            SELECT 1 FROM pos_profile_grants g WHERE g.business_id=m.business_id
              AND g.profile_id=source.id AND g.user_id=m.user_id
          ))
      ))
      AND ${posPlanEnabled("p.business_id")}
      AND (m.role IN ('owner','manager') OR EXISTS (
        SELECT 1 FROM pos_profile_grants g WHERE g.business_id=m.business_id AND g.profile_id=p.id AND g.user_id=m.user_id
      )) RETURNING profile_id`,
    await digest(token),
    expiresAt,
    identity.token_hash,
    identity.business_id,
    profileId,
  ).first<{ profile_id: string }>();
  if (!result) missing("Available POS profile");
  return respond(
    {
      token,
      expires_at: new Date(expiresAt * 1000).toISOString(),
      profile_id: profileId,
    },
    201,
  );
}

export async function activeProfile(db: D1Database, identity: PosIdentity) {
  if (!identity.profile_id)
    throw new PosError(
      403,
      "PROFILE_REQUIRED",
      "Start a session with a POS profile first",
    );
  const profile = await sql(
    db,
    `SELECT ${profileColumns},b.pos_feature_setting,
      b.business_type AS branch_business_type,b.business_type_group AS branch_business_type_group
    FROM pos_profiles p JOIN branches b ON b.id=p.branch_id AND b.business_id=p.business_id
    WHERE p.business_id=? AND p.id=? AND p.is_active=1 AND b.is_active=1 AND ${managerOrGrant}
      AND EXISTS (SELECT 1 FROM memberships access WHERE access.business_id=p.business_id AND access.user_id=?4
        AND (access.role='owner' OR access.branch_access_restricted=0 OR EXISTS (
          SELECT 1 FROM user_branch_grants grant_branch WHERE grant_branch.business_id=p.business_id
            AND grant_branch.user_id=access.user_id AND grant_branch.branch_id=p.branch_id)))`,
    identity.business_id,
    identity.profile_id,
    identity.role,
    identity.user_id,
  ).first<PosProfile & { pos_feature_setting: string; branch_business_type: string; branch_business_type_group: string }>();
  if (!profile)
    throw new PosError(
      403,
      "PROFILE_ACCESS_REVOKED",
      "This POS profile is no longer available to this operator",
    );
  return profile;
}

async function tables(context: PosContext, url: URL, showBookings: boolean) {
  if (context.config.table_mode === "disabled") {
    const { page, limit } = pagination(url);
    return respond({ tables: [], page, page_size: limit, has_more: false });
  }
  const result = await pageOf(
    context.db,
    url,
    "tables",
    `WITH table_sales AS (
      SELECT table_id,MIN(id) AS open_sale_id,
        json_group_array(json_object(
          'id',id,'document_number',document_number,'status',status,'customer_name',customer_name,'currency',currency,
          'guest_cover',guest_cover,'total_minor',total_minor,
          'created_at',created_at,'updated_at',updated_at
        ) ORDER BY updated_at DESC,id) AS pending_sales
      FROM sales WHERE business_id=?2 AND profile_id=?1 AND origin='pos' AND table_id IS NOT NULL AND status IN ('open','submitted','bill_requested')
      GROUP BY table_id
    ), booking_branch AS (
      SELECT bs.branch_id FROM businesses b ${bookingPolicyJoins}
      JOIN branch_booking_settings bs ON bs.business_id=b.id
      WHERE ?7 AND b.id=?2 AND bs.branch_id=?3 AND bs.enabled=1 AND (${bookingEnabled})
    )
    SELECT t.id,t.code,t.label,t.group_id,g.name AS group_name,t.layout_appearance,
    s.id AS open_sale_id,s.guest_cover,bk.arrival_at AS booking_arrival_at,bk.pax AS booking_pax,
    CASE WHEN bk.id IS NOT NULL THEN json_object(
      'id',bk.id,'status',bk.status,'arrivalDate',bk.arrival_date,'arrivalTime',bk.arrival_time,
      'guestName',bk.guest_name,'pax',bk.pax,
      'releaseAt',COALESCE(bk.release_at,strftime('%Y-%m-%dT%H:%M:%fZ',bk.arrival_at,'+2 hours'))
    ) END AS booking,
    COALESCE(ts.pending_sales,'[]') AS pending_sales,
    CASE WHEN s.id IS NOT NULL THEN 'occupied' WHEN bk.id IS NOT NULL THEN 'booked' ELSE 'available' END AS status
    FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id AND g.business_id=t.business_id AND g.branch_id=t.branch_id
    LEFT JOIN table_sales ts ON ts.table_id=t.id
    LEFT JOIN sales s ON s.id=ts.open_sale_id
    LEFT JOIN bookings bk ON bk.id=(
      SELECT reservation.id FROM booking_holds reservation
      WHERE reservation.business_id=t.business_id AND reservation.branch_id=t.branch_id
        AND reservation.assigned_table=t.id AND reservation.status='confirmed'
        AND EXISTS (SELECT 1 FROM booking_branch)
        AND (reservation.arrival_date=?6 OR julianday(reservation.arrival_at)<=julianday(?5,'+30 minutes'))
        AND COALESCE(julianday(reservation.release_at),julianday(reservation.arrival_at,'+2 hours'))>julianday(?5)
      ORDER BY julianday(reservation.arrival_at),reservation.id LIMIT 1
    )
    LEFT JOIN json_each(?4) selected ON selected.value=g.id
    WHERE t.business_id=?2 AND t.branch_id=?3 AND t.is_active=1 AND g.is_active=1
      AND (?4 IS NULL OR selected.key IS NOT NULL)
    ORDER BY selected.key,g.sort_order,g.name,g.id,t.sort_order,t.id`,
    [
      context.profile.id,
      context.identity.business_id,
      context.profile.branch_id,
      context.config.table_group_ids ? JSON.stringify(context.config.table_group_ids) : null,
      context.now,
      context.localDate,
      Number(showBookings),
    ],
  );
  return respond({
    ...result,
    tables: (result.tables as { booking: string | null; pending_sales: string; layout_appearance: string | null }[]).map(row => {
      const pending = JSON.parse(row.pending_sales) as {
        id: string; status: string; guest_cover: number | null; total_minor: number;
      }[];
      return {
        ...row,
        booking: row.booking === null ? null : JSON.parse(row.booking),
        layout_appearance: row.layout_appearance === null ? null : JSON.parse(row.layout_appearance),
        pending_sales: pending,
        submitted_sales: pending
          .filter(sale => sale.status === "submitted" || sale.status === "bill_requested")
          .map(({ id, guest_cover, total_minor }) => ({ id, guest_cover, total_minor })),
      };
    }),
  });
}

function saleNumberTiming(active: ProfileConfig, pending: ProfileConfig | null) {
  return pending?.sale_document_number_on ?? active.sale_document_number_on ?? "print_bill";
}

function posProfileView(profile: PosProfile, origin: string) {
  const settings = profileView(profile);
  if(settings.config.pos_receipt)settings.config.pos_receipt=receiptImageUrls(settings.config.pos_receipt,origin);
  const { tax_mode: _mode, tax_rate_bps: _rate, ...config } = settings.config;
  const pending: ProfileConfig | null = profile.pending_config_json
    ? JSON.parse(profile.pending_config_json)
    : null;
  const { allowed_sale_types, default_sale_type, default_delivery_company } = registerConfig(profile);
  const { tax_mode, tax_rate_bps, ...taxSettings } = registerTaxSettings(profile);
  return {
    ...settings,
    config: {
      ...config,
      sale_document_number_on: saleNumberTiming(settings.config, pending),
      allowed_sale_types: allowed_sale_types ?? null,
      default_sale_type,
      default_delivery_company: default_delivery_company ?? null,
      prompt_guest_cover: pending?.prompt_guest_cover ?? config.prompt_guest_cover,
      // Order intake visibility can change without closing accounting sessions.
      accept_online_order: pending?.accept_online_order ?? config.accept_online_order,
      ...taxSettings,
      ...registerPaymentSettings(profile),
      table_status_colors: { ...config.table_status_colors, ...pending?.table_status_colors },
      ...(!taxSettings.default_tax_rule && tax_mode !== "disabled" && tax_rate_bps > 0
        ? { legacy_tax: { tax_mode, tax_rate_bps } }
        : {}),
    },
  };
}

export function registerConfig(profile: PosProfile): ProfileConfig {
  const active: ProfileConfig = JSON.parse(profile.config_json);
  if (!profile.pending_config_json) return active;
  const pending: ProfileConfig = JSON.parse(profile.pending_config_json);
  active.accept_online_order = pending.accept_online_order ?? active.accept_online_order ?? false;
  active.sale_document_number_on = saleNumberTiming(active, pending);
  active.prompt_guest_cover = pending.prompt_guest_cover ?? active.prompt_guest_cover;
  // Catalog browsing uses the saved selection while accounting settings may
  // still be waiting for outstanding orders and shifts to close.
  return {
    ...active,
    ...workingDayTimeSettings({ ...active, ...pending }),
    catalog_mode: pending.catalog_mode,
    selected_ids: pending.selected_ids ?? null,
    default_menu_id: pending.default_menu_id ?? null,
    // Sale choices can refresh during an open shift or while a bill is open.
    allowed_sale_types: pending.allowed_sale_types === undefined ? active.allowed_sale_types : pending.allowed_sale_types,
    default_sale_type: pending.default_sale_type ?? active.default_sale_type,
    default_delivery_company: pending.default_delivery_company === undefined
      ? active.default_delivery_company
      : pending.default_delivery_company,
  };
}

export async function handlePosApi(
  request: Request,
  env: Env,
  deps: PosDependencies,
  catalogManagement: CatalogManagement,
  execution?: ExecutionContext,
) {
  try {
    const url = new URL(request.url);
    const path = url.pathname.slice(posApiPath.length);
    if (path === "/app-release")
      return request.method === "GET"
        ? await readPosAppRelease(env.CATALOG_CACHE, url.searchParams)
        : methodNotAllowed();
    if (path === "/auth/login" || path === "/auth/activate")
      return request.method === "POST"
        ? await login(request, env, deps, path === "/auth/activate")
        : methodNotAllowed();
    let db = env.DB;
    if (path === "/auth/business") {
      if (request.method !== "GET") return methodNotAllowed();
      const slug = (url.searchParams.get("slug") ?? "").trim().toLowerCase();
      if (!/^[a-z0-9-]{1,100}$/.test(slug))
        throw new PosError(400, "INVALID_BUSINESS_SLUG", "Enter a valid business slug.");
      const business = await sql(
        db,
        `SELECT b.slug,b.name FROM businesses b WHERE b.is_active=1 AND
         (b.slug=? OR b.id=(SELECT business_id FROM business_slug_aliases WHERE slug=?))`,
        slug, slug,
      ).first<{ slug: string; name: string }>();
      if (!business) throw new PosError(404, "BUSINESS_NOT_FOUND", "Business not found.");
      return respond({ business });
    }
    if (path === "/auth/device-session")
      return request.method === "POST"
        ? await renewDeviceSession(db, request)
        : methodNotAllowed();
    const identity = await authenticate(request, db);
    env = await branchScopedEnvironment(env, identity.business_id, identity.user_id);
    db = env.DB;
    if (path === "/sessions/current") {
      if (request.method !== "DELETE") return methodNotAllowed();
      await sql(
        db,
        "DELETE FROM pos_sessions WHERE token_hash=?",
        identity.token_hash,
      ).run();
      return respond({ ok: true });
    }
    requirePosPlan(identity.pos_enabled);
    if (path === "/auth/admin-control") {
      if (request.method !== "POST" && request.method !== "DELETE") return methodNotAllowed();
      if (request.method === "POST") await activeProfile(db, identity);
      return await openOperatorAdmin(request, env, identity);
    }
    if (path === "/auth/setup-admin")
      return ["POST", "DELETE"].includes(request.method) ? await openSetupAdmin(request, env, identity) : methodNotAllowed();
    if (path === "/sessions")
      return request.method === "POST"
        ? await startSession(request, db, identity)
        : methodNotAllowed();
    if (path === "/profiles") {
      if (request.method !== "GET") return methodNotAllowed();
      if (identity.profile_id) await activeProfile(db, identity);
      const page = await pageOf(
        db,
        url,
        "profiles",
        `SELECT ${profileColumns} FROM pos_profiles p
        JOIN branches b ON b.id=p.branch_id AND b.is_active=1
        WHERE p.business_id=? AND p.is_active=1 AND ${managerOrGrant} ORDER BY b.name,p.name,p.id`,
        [identity.business_id, identity.role, identity.user_id],
      );
      return respond({
        ...page,
        profiles: (page.profiles as PosProfile[]).map((profile) =>
          posProfileView(profile,url.origin),
        ),
      });
    }

    const { branch_business_type, branch_business_type_group, ...profile } = await activeProfile(db, identity);
    const features = readPosFeatureSetting(profile.pos_feature_setting);
    const requireFeature = (feature: keyof typeof features) => {
      if (!features[feature]) throw new PosError(403, "POS_FEATURE_DISABLED", "This POS feature is disabled for this branch");
    };
    const now = new Date();
    const context: PosContext = {
      db,
      identity,
      profile,
      config: registerConfig(profile),
      now: now.toISOString(),
      localDate: deps.localDate(now, identity.timezone),
    };
    const { readOnly } = deps.subscription(identity);
    if (path === "/store-booking-drafts" && request.method === "GET") return await readStoreBookingDrafts(context, url);
    if (path === "/bookings" || path.startsWith("/bookings/")) {
      requireFeature("booking");
      return await posBookings(request, env, deps, context, path, readOnly, execution);
    }
    if (path.startsWith("/manage/")) requireFeature("manage");
    const category = path.match(/^\/manage\/categories(?:\/([a-zA-Z0-9_-]{1,80}))?$/);
    if (category && (category[1] || request.method !== "GET" || url.searchParams.get("management") === "1")) {
      return await manageCategories(request, env, context, category[1], readOnly, catalogManagement);
    }
    if (["/manage/products", "/manage/categories"].includes(path) || /^\/manage\/products\/[a-zA-Z0-9_-]{1,80}$/.test(path))
      return await manageProducts(request, env, context, path, readOnly, catalogManagement);
    if (path === '/online-orders/ws') return connectNativePosOrderEvents(request, env, context);
    const onlineOrder = path.match(/^\/online-orders(?:\/([a-zA-Z0-9_-]{1,80}))?$/);
    if (onlineOrder) {
      requireFeature("online_order");
      return await handleScopedPosOrders(
        request, env, execution, identity.business_id, readOnly, identity.online_orders_version, onlineOrder[1], profile.branch_id,
      );
    }
    if(path === "/mini-apps" || path.startsWith("/mini-apps/")) return await handlePosMiniApps(context,request,path,env);
    const pendingCommand = path.match(/^\/commands\/([a-zA-Z0-9_-]{8,128})$/);
    if (pendingCommand && request.method === "GET") {
      const row = await sql(db, `SELECT response_json,response_status FROM pos_commands
        WHERE business_id=? AND profile_id=? AND actor_id=? AND idempotency_key=?`,
        identity.business_id, profile.id, identity.user_id, pendingCommand[1])
        .first<{ response_json: string; response_status: number }>();
      if (!row) missing("Command");
      return respond({ result: JSON.parse(row.response_json), status: row.response_status });
    }
    if (path === "/auth/resolve-username")
      return request.method === "POST"
        ? await resolveStaffUsername(context, request)
        : methodNotAllowed();
    if (path === "/operator/profile" && request.method === "PUT")
      return await setStaffUsername(context, request, identity.user_id, true);
    if (path === "/operator/username") {
      if (request.method === "PUT") return await setStaffUsername(context, request, identity.user_id);
      if (request.method !== "GET") return methodNotAllowed();
      const row = await sql(db, "SELECT m.user_id,m.pos_username AS username,u.display_name FROM memberships m JOIN users u ON u.id=m.user_id WHERE m.business_id=? AND m.user_id=?",
        identity.business_id, identity.user_id).first();
      if (!row) missing("Operator");
      return respond(row);
    }
    if (path === "/staff")
      return request.method === "GET"
        ? await listStaffUsernames(context, url)
        : methodNotAllowed();
    const staff = path.match(/^\/staff\/([a-zA-Z0-9_-]{1,80})\/username$/);
    if (staff)
      return request.method === "PUT"
        ? await setStaffUsername(context, request, staff[1])
        : methodNotAllowed();
    if (path === "/store-authority")
      return ["GET", "POST", "DELETE"].includes(request.method)
        ? await manageStoreAuthority(context, request)
        : methodNotAllowed();
    if (path === "/store-operations")
      return request.method === "POST"
        ? await importStoreOperation(context, request, deps, readOnly)
        : methodNotAllowed();
    if (path === "/store-operations/recover")
      return request.method === "POST"
        ? await recoverStoreOperation(context, request, deps, readOnly)
        : methodNotAllowed();
    if (path === "/store-operations/recoveries")
      return request.method === "GET"
        ? await listStoreRecoveries(context, url)
        : methodNotAllowed();
    if (path === "/document-number-ranges") {
      if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
      return request.method === "POST" ? await reserveDocumentNumbers(context, request) : methodNotAllowed();
    }
    if(path==="/settings/pos-receipt/images"||path==="/settings/pos-receipt/migrate-images") {
      if(request.method!=="POST")return methodNotAllowed();requireManager(identity.role);
      if(readOnly)throw new PosError(402,"READ_ONLY","The profile is read only.");
      return path.endsWith('/images')?await uploadReceiptImage(request,env,identity.business_id):respond(await migrateProfileReceiptImages(env,identity.business_id,profile.id));
    }
    if (path === '/settings/telegram-notifications') return await readPosTelegramSettings(request, env, context);
    if (path === "/settings/customer-display" || path === "/settings/customer-display/media") {
      requireFeature("customer_display");
      return path === "/settings/customer-display"
        ? await customerDisplaySettings(request, env, context, readOnly)
        : await uploadCustomerDisplayMedia(request, env, context, readOnly);
    }
    if (path === "/settings/exchange-rate") {
      if (request.method === "GET") return respond({
        business_id: identity.business_id,
        base_currency: identity.currency,
        secondary_exchange_rate: posExchangeRateString(identity.secondary_exchange_rate),
      });
      if (request.method !== "POST") return methodNotAllowed();
      if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
      if (!await catalogManagement.enabled(db, identity.business_id, "currencyExchange"))
        throw new PosError(403, "CONTROL_PAGE_DISABLED", "Exchange rate management is disabled for this business.");
      return await changeRegisterExchangeRate(request, env, identity, execution);
    }
    if (path === "/settings/currency-rounding") {
      if (identity.role !== "owner") throw new PosError(403, "OWNER_REQUIRED", "Only the owner may change currency rounding.");
      if (request.method === "GET") return respond({enabled: context.config.currency_rounding_enabled === true, version: profile.version});
      if (request.method !== "PUT") return methodNotAllowed();
      if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
      const body = await bodyOf(request);
      const enabled = boolean(body.enabled, "enabled");
      const version = integer(body.version, "version", 0);
      const saved = await sql(db, `UPDATE pos_profiles SET
        config_json=json_set(config_json,'$.currency_rounding_enabled',json(?)),
        pending_config_json=CASE WHEN pending_config_json IS NULL THEN NULL ELSE json_set(pending_config_json,'$.currency_rounding_enabled',json(?)) END,
        version=version+1 WHERE id=? AND business_id=? AND version=? RETURNING version`,
        JSON.stringify(enabled), JSON.stringify(enabled), profile.id, identity.business_id, version).first<{version:number}>();
      if (!saved) throw new PosError(409, "SETTINGS_CHANGED", "Refresh settings and try again.");
      return respond({enabled, version: saved.version});
    }
    if (path === "/settings/pos-receipt") {
      if(request.method==="GET"){const receipt=JSON.parse(profile.config_json).pos_receipt;return respond({pos_receipt:receipt?receiptImageUrls(receipt,url.origin):null});}
      if (request.method !== "PUT") return methodNotAllowed();
      requireManager(identity.role);
      if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
      const body = await bodyOf(request, 1536 * 1024);
      const receipt: Record<string, unknown> = receiptSettings(body);
      const expectedVersion = "expected_variants_version" in body
        ? integer(body.expected_variants_version, "expected_variants_version", 0, Number.MAX_SAFE_INTEGER - 1) : null;
      if (expectedVersion !== null) receipt.variants_version = expectedVersion + 1;
      if ("variants" in body) {
        if (!Array.isArray(body.variants)) invalid("Expected receipt templates");
        const names = new Set([String(receipt.template_name || "Classic thermal receipt").toLowerCase()]);
        receipt.variants = body.variants.map(value => {
          const variant = object(value);
          if ("variants" in variant) invalid("Nested receipt templates are not supported");
          const name = typeof variant.template_name === "string" ? variant.template_name.trim().toLowerCase() : "";
          if (!name || names.has(name)) invalid("Receipt templates need distinct names");
          names.add(name);
          return receiptSettings(variant);
        });
      }
      const previous=JSON.parse(profile.config_json).pos_receipt??{};
      const merged=await sql(db,"SELECT json_patch(?1,?2) AS receipt",JSON.stringify(previous),JSON.stringify(receipt)).first<string>('receipt');
      const canonical=await normalizeReceiptImages(env,identity.business_id,JSON.parse(merged!));
      const saved = await sql(db, `UPDATE pos_profiles SET config_json=json_set(config_json,'$.pos_receipt',json(?1)),
        pending_config_json=CASE WHEN pending_config_json IS NULL THEN NULL ELSE json_set(pending_config_json,'$.pos_receipt',json(?1)) END,
        version=version+1 WHERE business_id=?2 AND id=?3 AND is_active=1
          AND version=?5 AND (?4 IS NULL OR coalesce(json_extract(config_json,'$.pos_receipt.variants_version'),0)=?4)
        RETURNING json_extract(config_json,'$.pos_receipt') AS receipt`,
        JSON.stringify(canonical), identity.business_id, profile.id, expectedVersion, profile.version).first<string>("receipt");
      if (!saved) conflict("Refresh the profile and reopen receipt settings before saving.");
      return respond({ pos_receipt: receiptImageUrls(JSON.parse(saved),url.origin) });
    }
    if (path === "/printers") {
      if (request.method !== "GET") return methodNotAllowed();
      return respond({ printers: await registerPrinters(env, identity.business_id, identity.catalog_version), has_more: false });
    }
    if (path === "/context") {
      if (request.method !== "GET") return methodNotAllowed();
      const settings = posProfileView(profile,url.origin);
      const [current, accepted, authority, numbering, printers, saleTypes, deliveryCompanies, employeeAssignment] = await Promise.all([
        currentOperations(context),
        paymentTypes(context),
        storeAuthority(context),
        profileNumbering(context),
        registerPrinters(env, identity.business_id, identity.catalog_version),
        businessSaleTypes(db,identity.business_id),
        businessDeliveryCompanies(db,identity.business_id,url.origin),
        registerEmployeeAssignment(context),
      ]);
      return respond({
        employee_assignment: employeeAssignment,
        profile: {
          ...settings,
          config: {
            ...settings.config,
            ...workingDayTimeSettings(context.config),
            receipt_logo_url: identity.business_logo_url,
            catalog_mode: context.config.catalog_mode,
            selected_ids: context.config.selected_ids ?? null,
            default_menu_id: context.config.catalog_mode === "menu"
              ? context.config.default_menu_id ?? null
              : null,
            payment_types: accepted.map((type) => ({
              id: type.id,
              payment_type: type.name,
              currency: type.currency,
              allow_cash_float: allowsCashFloat(type),
              require_customer: type.require_customer ?? false,
            })),
          },
        },
        operator: {
          id: identity.user_id,
          name: identity.display_name,
          role: identity.role,
          permissions: userPermissions(identity.permissions, identity.role),
        },
        business: {
          id: identity.business_id,
          name: identity.business_name,
          business_type: identity.business_type,
          business_type_group: identity.business_type_group,
          sale_types: saleTypes.types,
          delivery_companies: deliveryCompanies.companies,
          timezone: identity.timezone,
          currency: identity.currency,
          secondary_currency: identity.currency === "USD" ? "KHR" : "USD",
          // Display precision only; POS storage remains USD cents and whole KHR.
          currency_precision: { USD: 2, KHR: 0 },
          secondary_exchange_rate: posExchangeRateString(identity.secondary_exchange_rate),
        },
        branch: {
          id: profile.branch_id,
          name: profile.branch_name,
          business_type: branch_business_type,
          business_type_group: branch_business_type_group,
        },
        pos_feature_setting: features,
        delivery_companies: deliveryCompanies.companies.filter(company=>company.enabled),
        allowed_sale_types: enabledProfileSaleTypes(saleTypes.types,context.config.allowed_sale_types),
        payment_types: accepted,
        printers,
        local_date: context.localDate,
        document_numbering: numbering,
        read_only: readOnly,
        store_authority_required: authority !== null,
        capabilities: {
          exchange_rate_settings: true,
          customer_display: true,
          customer_display_appearance: true,
          mini_apps: true,
          additional_table_bills: true,
          table_layout_config: true,
          table_creation: true,
          table_group_management: true,
          table_management: true,
          table_reactivation: true,
          table_bill_changes: true,
          direct_sale_checkout: true,
          split_bill: true,
          repeat_bill_split: true,
          table_bill_split: true,
          user_permissions: true,
          bill_request_lock: true,
          sale_context_guard: true,
          append_order_items: true,
          edit_order_items: true,
          device_sessions: true,
          store_operations: true,
          store_recovery: true,
          reversal_context_guard: true,
          reopen_paid_sale: true,
          staff_usernames: true,
          cart_line_edits: true,
          open_products: true,
          price_list_rules: true,
          bill_information: true,
          submit_orders: true,
          order_line_history: true,
          order_line_void_reasons: true,
          price_change_reasons: true,
          free_item_reasons: true,
          item_discount_details: true,
          bill_discount: true,
          sale_tips: true,
          currency_rounding: true,
          sale_notes: true,
          shift_management: true,
          customer_directory: true,
          customer_photo_upload: true,
          customer_credit: true,
        },
        ...current,
        working_day_limits: workingDayLimitStatus(context.config, current.working_day, context.now),
      });
    }
    if (path === "/devices") {
      if (request.method === "POST")
        return await registerDevice(context, request);
      if (request.method === "GET") return await listDevices(context, url);
      return methodNotAllowed();
    }
    const device = path.match(/^\/devices\/([a-zA-Z0-9_-]{1,80})$/);
    if (device)
      return request.method === "DELETE"
        ? await revokeDevice(context, device[1])
        : methodNotAllowed();
    if (path === "/catalog")
      return request.method === "GET"
        ? await getCatalog(env, deps, context, url, request.headers.get("if-none-match"))
        : methodNotAllowed();
    const layoutImage = path.match(/^\/table-groups\/([a-zA-Z0-9_-]{1,80})\/layout\/images(?:\/([0-9a-f]{64}))?$/);
    if (layoutImage) return await tableGroupImage(context, request, layoutImage[1], layoutImage[2], readOnly, env);
    if (path === "/table-groups") {
      if (request.method === "GET") return await readTableGroups(context, url);
      if (request.method === "POST") return await createRegisterTableGroup(context, request, readOnly);
      return methodNotAllowed();
    }
    if (path === "/table-groups/order")
      return request.method === "PUT"
        ? await reorderRegisterTableGroups(context, request, readOnly)
        : methodNotAllowed();
    const tableLayout = path.match(/^\/table-groups\/([a-zA-Z0-9_-]{1,80})\/layout$/);
    if (tableLayout)
      return ["GET", "PUT"].includes(request.method)
        ? await tableGroupLayout(context, request, tableLayout[1], readOnly, env)
        : methodNotAllowed();
    if (path === "/tables") {
      if (request.method === "GET") return await tables(context, url, features.booking);
      if (request.method === "POST") return await createRegisterTable(context, request, readOnly);
      return methodNotAllowed();
    }
    if (path === "/tables/disabled" && request.method === "GET")
      return await readDisabledRegisterTables(context, url);
    const tableManagement = path.match(/^\/tables\/([a-zA-Z0-9_-]{1,80})(?:\/(removal|enable))?$/);
    if (tableManagement?.[2] === "enable")
      return request.method === "POST"
        ? await enableRegisterTable(context, request, tableManagement[1], readOnly)
        : methodNotAllowed();
    if (tableManagement)
      return (tableManagement[2] ? request.method === "GET" : ["PUT", "DELETE"].includes(request.method))
        ? await manageRegisterTable(context, request, tableManagement[1], readOnly)
        : methodNotAllowed();
    const timing = path.match(/^\/therapists\/([a-zA-Z0-9_-]{1,80})\/service-timing\/(start|finish)$/);
    if (timing) return request.method === "POST"
      ? await changeSaleServiceTiming(context, request, timing[1], timing[2] === "start" ? "start" : "finish", readOnly)
      : methodNotAllowed();
    const therapist = path.match(/^\/therapists\/([a-zA-Z0-9_-]{1,80})\/commissions$/);
    if (path === "/therapists" || therapist) {
      if (request.method !== "GET") return methodNotAllowed();
      const storeDay = {
        date: url.searchParams.get("working_day_date"),
        id: url.searchParams.get("working_day_id"),
      };
      return therapist
        ? respond(await readTherapistCommissions(context, storeDay, therapist[1]))
        : respond(await readTherapistBoard(context, storeDay, !readOnly));
    }
    if (path === "/employee-assignments") {
      if (request.method !== "GET") return methodNotAllowed();
      const saleId = url.searchParams.get("sale_id");
      const lineKey = url.searchParams.get("line_key");
      const editing = saleId !== null || lineKey !== null
        ? { saleId: recordId(saleId, "sale"), lineKey: recordId(lineKey, "sale line") }
        : undefined;
      return respond(await registerEmployeeAssignment(context, editing));
    }
    const employeePhoto = path.match(/^\/employee-assignments\/([a-zA-Z0-9_-]{1,80})\/photo$/);
    if (employeePhoto) {
      return request.method === "GET"
        ? await registerAssignmentEmployeePhoto(context, env.SALE_ATTACHMENTS, employeePhoto[1])
        : methodNotAllowed();
    }
    const customerPhoto = path.match(/^\/customers\/([a-zA-Z0-9_-]{1,80})\/photo$/);
    if (customerPhoto)
      return request.method === "GET"
        ? await readRegisterCustomerPhoto(context, customerPhoto[1])
        : methodNotAllowed();
    const customer = path.match(/^\/customers(?:\/([a-zA-Z0-9_-]{1,80}))?$/);
    if (customer || path === "/customer-groups")
      return await registerCustomerDirectory(
        request, url, context, customer ? "customers" : "customer-groups", customer?.[1], readOnly,
      );
    const commission = path.match(saleProductCommissionRoute);
    if (commission) {
      if (request.method === "PUT") {
        if (readOnly) throw new PosError(402, "SUBSCRIPTION_EXPIRED", "The subscription allows reads and closing existing activity");
        if (await storeAuthority(context)) conflict("Use the designated store register for this branch", "STORE_REGISTER_REQUIRED");
      }
      return await manageRegisterSaleProductCommissions(request, context, commission[1], commission[2]);
    }
    const match = path.match(
      /^\/(working-days|cashier-shifts|sales)(?:\/([a-zA-Z0-9_-]{1,80})(?:\/([a-z-]+))?)?$/,
    );
    if (!match) missing("Endpoint");
    const [, resource, id, action] = match;
    if (resource === "sales") {
      if (action && !["checkout", "cancel", "reverse", "reopen", "submit", "append-items", "edit-items", "request-bill", "request-table-bills", "cancel-print-bill", "split"].includes(action))
        missing("Endpoint");
      if (request.method === "GET" && !action) {
        if (!id && url.searchParams.get("history") === "active" &&
            !context.config.cashier_shift_enabled && !context.config.working_day_enabled) {
          context.localDateStart = deps.startOfLocalDate(context.localDate, identity.timezone);
        }
        return await readSales(context, url, id);
      }
      if (
        (!id && request.method !== "POST") ||
        (id && request.method !== (action ? "POST" : "PATCH"))
      ) {
        return methodNotAllowed();
      }
    } else {
      const actions =
        resource === "working-days"
          ? ["close", "summary"]
          : ["close", "cash-floats", "reconciliation", "summary", "reopen"];
      if (action && !actions.includes(action)) missing("Endpoint");
      if (request.method === "GET" && action !== "close" && action !== "reopen")
        return await readOperations(context, url, resource, id, action);
      if (resource === "cashier-shifts" && id && action === "reconciliation" && request.method === "POST")
        return await reviewShift(context, id, await bodyOf(request));
      if (
        request.method !== "POST" ||
        (id && (!action || action === "reconciliation" || action === "summary"))
      )
        return methodNotAllowed();
    }
    const command = await Command.read(request, context);
    if (command instanceof Response) return command;
    try {
      if (await storeAuthority(context)) {
        conflict(
          "Use the designated store register for this branch",
          "STORE_REGISTER_REQUIRED",
        );
      }
      if (readOnly && action !== "close" && action !== "cancel") {
        throw new PosError(
          402,
          "SUBSCRIPTION_EXPIRED",
          "The subscription allows reads and closing existing activity",
        );
      }
      if (resource === "working-days")
        return await writeDay(context, command, id);
      if (resource === "cashier-shifts")
        return await writeShift(context, command, id, action);
      const result = action === "append-items" || action === "edit-items"
        ? await appendOrderItems(env, deps, context, command, id, action === "edit-items")
        : action === "submit" ? await saveSale(env, deps, context, command, id, true)
        : action === "split" ? await splitSale(context, command, id)
        : action === "request-table-bills" ? await requestTableBills(context, command, id)
        : action ? await saleAction(context, command, id, action)
        : await saveSale(env, deps, context, command, id);
      const channel = env.ORDER_EVENTS?.getByName(identity.business_id);
      if (result.ok && channel) {
        const notify = channel.broadcast(identity.business_id, {
          type: "sale.changed", profile_id: profile.id, branch_id: profile.branch_id,
        }).catch(error => console.error("POS sale notification failed", error));
        if (execution) execution.waitUntil(notify);
        else await notify;
      }
      return result;
    } catch (error) {
      const replay = await command.replay();
      if (replay) return replay;
      if (id && action === "close" && String(error).includes("POS_STATE_CONFLICT")) {
        if (resource === "cashier-shifts") {
          const current = await sql(db, `SELECT activity_revision FROM cashier_shifts
            WHERE business_id=? AND profile_id=? AND id=? AND closed_at IS NULL`,
            identity.business_id, profile.id, id).first<number>("activity_revision");
          if (current != null && current !== command.body.activity_revision)
            conflict("Refresh the shift reconciliation", "RECONCILIATION_CHANGED");
        } else if (resource === "working-days") {
          const blocked = await sql(db, `SELECT 1 FROM working_days d
            WHERE d.business_id=? AND d.branch_id=? AND d.id=? AND d.closed_at IS NULL
              AND (EXISTS(SELECT 1 FROM cashier_shifts WHERE working_day_id=d.id AND closed_at IS NULL)
                OR EXISTS(SELECT 1 FROM sales WHERE working_day_id=d.id AND status IN ('open','submitted','bill_requested')))`,
            identity.business_id, profile.branch_id, id).first();
          if (blocked) conflict("Close the working day's shifts and bills", "WORKING_DAY_HAS_ACTIVITY");
        }
      }
      throw error;
    }
  } catch (error) {
    return errorResponse(error);
  }
}
