import { spaMassageBusinessType } from "../../../shared/businessTypes";
import type {
  SpaCommissionCurrency,
  SpaCommissionRate,
  SpaCommissionRates,
  SpaCommissionSettings,
} from "../../../shared/spaCommission";
import type { EmployeeActor } from "./employeeRecords";
import {
  bodyOf,
  conflict,
  currencyOf,
  digest,
  integer,
  invalid,
  missing,
  object,
  PosError,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";
import { readWorkspaceBranch } from "./workspaceBranch";

type StoredRates = SpaCommissionRates & {
  currency: SpaCommissionCurrency | null;
};

function ratesFrom(input: unknown): SpaCommissionRate[] {
  if (!Array.isArray(input)) invalid("Provide a list of spa commission rates.");
  return input.map((entry) => {
    const row = object(entry);
    return {
      label: string(row.label, "commission label"),
      duration_min: integer(
        row.duration_min,
        "commission duration",
        1,
        Number.MAX_SAFE_INTEGER,
      ),
      rate_minor: integer(row.rate_minor, "commission rate", 0),
    };
  });
}

export async function manageSpaCommissionRates(
  request: Request,
  url: URL,
  db: D1Database,
  actor: EmployeeActor & { role: string },
) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Only owners can manage spa commission rates.",
    );
  if (request.method !== "GET" && request.method !== "PUT")
    return new Response(null, { status: 405, headers: { Allow: "GET, PUT" } });

  let branchId = url.searchParams.get("branchId");
  if (!branchId) {
    const { branches } = await readWorkspaceBranch(db, actor);
    if (branches.length === 0) missing("Active branch");
    if (branches.length !== 1)
      invalid("Choose an active branch for spa commission rates.");
    branchId = branches[0].id;
  }
  recordId(branchId, "branch");

  const branch = await sql(
    db,
    `SELECT branch.spa_commission_settings_json AS encoded,business.currency
    FROM branches branch JOIN businesses business ON business.id=branch.business_id
    WHERE branch.business_id=? AND branch.id=? AND branch.is_active=1 AND business.business_type=?`,
    actor.businessId,
    branchId,
    spaMassageBusinessType,
  ).first<{ encoded: string; currency: string }>();
  if (!branch) missing("Active branch");
  const stored: StoredRates = JSON.parse(branch.encoded);
  const businessCurrency = currencyOf(branch.currency);
  const currency = stored.currency ?? businessCurrency;
  const revisionFor = (encoded: string, rateCurrency: SpaCommissionCurrency) =>
    digest(JSON.stringify([branchId, encoded, rateCurrency]));
  const revision = await revisionFor(branch.encoded, currency);
  const view = (
    rates: SpaCommissionRates,
    rateCurrency: SpaCommissionCurrency,
    version: string,
  ): SpaCommissionSettings => ({
    branchId,
    currency: rateCurrency,
    revision: version,
    standard_rates: rates.standard_rates,
    overtime_rates: rates.overtime_rates,
  });
  if (request.method === "GET")
    return respond(view(stored, currency, revision));

  const changed = () =>
    conflict(
      "Spa commission rates or branch access changed. Refresh and try again.",
      "SPA_COMMISSION_CHANGED",
    );
  const body = await bodyOf(request);
  if (body.revision !== revision || body.currency !== currency) changed();
  const standard_rates = ratesFrom(body.standard_rates);
  const overtime_rates = ratesFrom(body.overtime_rates);
  const settings: StoredRates = {
    currency: standard_rates.length || overtime_rates.length ? currency : null,
    standard_rates,
    overtime_rates,
  };
  const encoded = JSON.stringify(settings);
  const result = await sql(
    db,
    `UPDATE branches SET spa_commission_settings_json=?
    WHERE business_id=? AND id=? AND is_active=1 AND spa_commission_settings_json=?
      AND EXISTS (SELECT 1 FROM memberships WHERE business_id=? AND user_id=? AND role='owner')
      AND EXISTS (SELECT 1 FROM businesses WHERE id=? AND currency=? AND business_type=? AND is_active=1)`,
    encoded,
    actor.businessId,
    branchId,
    branch.encoded,
    actor.businessId,
    actor.userId,
    actor.businessId,
    businessCurrency,
    spaMassageBusinessType,
  ).run();
  if (result.meta.changes !== 1) changed();
  const nextCurrency = settings.currency ?? businessCurrency;
  return respond(
    view(settings, nextCurrency, await revisionFor(encoded, nextCurrency)),
  );
}
