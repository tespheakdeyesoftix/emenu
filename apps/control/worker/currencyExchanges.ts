import type { Env } from "./index";
import { storedExchangeRate } from "../exchangeRate";
import { permissionSql } from "./posPermissions";
import {
  bodyOf,
  conflict,
  currencyOf,
  invalid,
  missing,
  newId,
  pageOf,
  PosError,
  respond,
  sql,
  string,
  type PosCurrency,
  type PosIdentity,
} from "./posApiCore";

type ExchangeActor = { businessId: string; userId: string; sessionType?: string };
function exchangePermission(auth: ExchangeActor) {
  return auth.sessionType === "support" ? "1" : `EXISTS (SELECT 1 FROM users u JOIN memberships m ON m.user_id=u.id
    WHERE m.business_id=?1 AND u.id=?2 AND ${permissionSql("allow_change_currency_exchange_rate")})`;
}
async function canChangeExchange(db: D1Database, auth: ExchangeActor) {
  if (auth.sessionType === "support") return true;
  return Boolean(await sql(db, `SELECT ${exchangePermission(auth)} AS allowed`, auth.businessId, auth.userId).first<number>("allowed"));
}
function deniedExchange() {
  throw new PosError(403, "PERMISSION_DENIED", "You do not have permission to change the currency exchange rate.");
}

// Resolve in the existing identity query: one indexed latest-row lookup, no
// separately cached financial value. The public menu keeps the business rate.
export function posExchangeRateSql(business = "b") {
  return `COALESCE((SELECT CASE WHEN fx.from_currency=${business}.currency THEN COALESCE(fx.exchange_rate_decimal,fx.exchange_rate) ELSE COALESCE(fx.inverse_rate_decimal,1.0/fx.exchange_rate) END
    FROM currency_exchanges fx WHERE fx.business_id=${business}.id
    ORDER BY fx.created_at DESC,fx.rowid DESC LIMIT 1),${business}.secondary_exchange_rate_decimal,${business}.secondary_exchange_rate)`;
}

const fields =
  "id,from_currency,to_currency,exchange_rate,exchange_rate_decimal,inverse_rate_decimal,created_at,created_by,created_by_name";
// Keep the existing POS decimal-string contract, including very small rates.
export function posExchangeRateString(value: number | string) {
  const text = String(value);
  if (!/[eE]/.test(text)) return text;
  const [coefficient, exponent] = text.toLowerCase().split("e");
  const digits = coefficient!.replace(".", ""),
    point = coefficient!.split(".")[0]!.length + Number(exponent);
  return point <= 0
    ? "0." + "0".repeat(-point) + digits
    : point >= digits.length
      ? digits + "0".repeat(point - digits.length)
      : digits.slice(0, point) + "." + digits.slice(point);
}
type Exchange = {
  id: string;
  from_currency: PosCurrency;
  to_currency: PosCurrency;
  exchange_rate: number;
  exchange_rate_decimal: string | null;
  inverse_rate_decimal: string | null;
  created_at: string;
  created_by: string;
  created_by_name: string;
};

function rateOf(value: unknown) {
  const rate = storedExchangeRate(value);
  if (!rate)
    invalid("Enter an exchange rate between 0.000000001 and 1,000,000,000");
  return rate;
}

export async function manageCurrencyExchanges(
  request: Request,
  url: URL,
  env: Env,
  auth: ExchangeActor,
  execution?: ExecutionContext,
) {
  const db = env.DB;
  const businessId = auth.businessId;
  if (request.method === "GET") {
    const [page, business, latest, canChange] = await Promise.all([
      pageOf(
        db,
        url,
        "currency_exchanges",
        `SELECT ${fields} FROM currency_exchanges WHERE business_id=? ORDER BY created_at DESC,rowid DESC`,
        [businessId],
      ),
      sql(
        db,
        "SELECT currency,secondary_exchange_rate,secondary_exchange_rate_decimal FROM businesses WHERE id=?",
        businessId,
      ).first<{
        currency: PosCurrency;
        secondary_exchange_rate: number;
        secondary_exchange_rate_decimal: string | null;
      }>(),
      sql(
        db,
        `SELECT ${fields} FROM currency_exchanges WHERE business_id=? ORDER BY created_at DESC,rowid DESC LIMIT 1`,
        businessId,
      ).first<Exchange>(),
      canChangeExchange(db, auth),
    ]);
    if (!business) missing("Business");
    const forward = latest?.from_currency === business.currency;
    const current = latest
      ? forward
        ? latest.exchange_rate
        : 1 / latest.exchange_rate
      : business.secondary_exchange_rate;
    const currentDecimal =
      (latest
        ? forward
          ? latest.exchange_rate_decimal
          : latest.inverse_rate_decimal
        : business.secondary_exchange_rate_decimal) ??
      posExchangeRateString(current);
    return respond({
      ...page,
      can_change_exchange_rate: canChange,
      current_rate: {
        from_currency: business.currency,
        to_currency: business.currency === "USD" ? "KHR" : "USD",
        exchange_rate: current,
        exchange_rate_decimal: currentDecimal,
        inverse_rate_decimal:
          (forward
            ? latest?.inverse_rate_decimal
            : latest?.exchange_rate_decimal) ??
          storedExchangeRate(currentDecimal)?.inverse,
        source: latest ? "history" : "business",
        record_id: latest?.id ?? null,
        created_at: latest?.created_at ?? null,
      },
    });
  }
  if (request.method !== "POST")
    return respond(
      {
        code: "METHOD_NOT_ALLOWED",
        error:
          "Exchange rate history is append-only. Add a new record to change the rate.",
      },
      405,
    );
  const body = await bodyOf(request);
  if ("khr_per_usd" in body || "base_currency" in body) {
    const { base, rate } = khrPerUsdInput(body);
    return appendCurrencyExchange(request, env, auth, base, base === "USD" ? "KHR" : "USD", rate, execution, base);
  }
  if (
    Object.keys(body).some(
      (key) => !["from_currency", "to_currency", "exchange_rate"].includes(key),
    )
  )
    invalid(
      "Only from_currency, to_currency and exchange_rate may be supplied",
    );
  const from = currencyOf(body.from_currency),
    to = currencyOf(body.to_currency),
    rate = rateOf(body.exchange_rate);
  if (from === to) invalid("Choose two different currencies");
  return appendCurrencyExchange(request, env, auth, from, to, rate, execution);
}

export async function changeRegisterExchangeRate(
  request: Request, env: Env, identity: PosIdentity, execution?: ExecutionContext,
) {
  const { base, rate } = khrPerUsdInput(await bodyOf(request));
  if (identity.currency !== base) conflict("The base currency changed. Reopen exchange rate settings.", "SETTINGS_CHANGED");
  return appendCurrencyExchange(request, env,
    { businessId: identity.business_id, userId: identity.user_id },
    base, base === "USD" ? "KHR" : "USD", rate, execution, base);
}

function khrPerUsdInput(body: Record<string, unknown>) {
  if (Object.keys(body).some(key => !["base_currency", "khr_per_usd"].includes(key)))
    invalid("Supply only the base currency and KHR per USD.");
  const base = currencyOf(body.base_currency);
  const quote = storedExchangeRate(body.khr_per_usd);
  if (!quote || quote.direct.startsWith("0."))
    invalid("Enter KHR per USD between 1 and 1,000,000,000.");
  const rate = base === "USD" ? quote : { direct: quote.inverse, inverse: quote.direct };
  return { base, rate };
}

async function appendCurrencyExchange(
  request: Request, env: Env, auth: ExchangeActor,
  from: PosCurrency, to: PosCurrency, rate: NonNullable<ReturnType<typeof storedExchangeRate>>,
  execution?: ExecutionContext, expectedBase?: PosCurrency,
) {
  const { DB: db } = env;
  const { businessId } = auth;
  if (!await canChangeExchange(db, auth)) deniedExchange();
  const key = string(
    request.headers.get("idempotency-key"),
    "idempotency key",
    128,
  );
  const replay = async () => {
    const existing = await sql(
      db,
      `SELECT ${fields} FROM currency_exchanges WHERE business_id=? AND idempotency_key=?`,
      businessId,
      key,
    ).first<Exchange>();
    if (!existing) return null;
    if (
      existing.created_by !== auth.userId ||
      (existing.inverse_rate_decimal !== null && existing.inverse_rate_decimal !== rate.inverse) ||
      existing.from_currency !== from ||
      existing.to_currency !== to ||
      (existing.exchange_rate_decimal ??
        posExchangeRateString(existing.exchange_rate)) !== rate.direct
    )
      conflict(
        "This idempotency key was already used for a different exchange rate",
        "IDEMPOTENCY_CONFLICT",
      );
    return respond(existing);
  };
  const previous = await replay();
  if (previous) return previous;
  const actor = await sql(
    db,
    "SELECT display_name FROM users WHERE id=?",
    auth.userId,
  ).first<string>("display_name");
  const id = newId("fx");
  try {
    const permitted = auth.sessionType === "support" ? "1" : `EXISTS (SELECT 1 FROM users u JOIN memberships m ON m.user_id=u.id
      WHERE m.business_id=? AND u.id=? AND ${permissionSql("allow_change_currency_exchange_rate")})`;
    const inserted = await sql(
      db,
      `INSERT INTO currency_exchanges(id,business_id,from_currency,to_currency,exchange_rate,exchange_rate_decimal,inverse_rate_decimal,created_by,created_by_name,idempotency_key)
      SELECT ?,?,?,?,?,?,?,?,?,? FROM businesses WHERE id=? AND (? IS NULL OR currency=?) AND ${permitted}`,
      id,
      businessId,
      from,
      to,
      Number(rate.direct),
      rate.direct,
      rate.inverse,
      auth.userId,
      actor ?? auth.userId,
      key, businessId, expectedBase ?? null, expectedBase ?? null,
      ...(auth.sessionType === "support" ? [] : [businessId, auth.userId]),
    ).run();
    if (!inserted.meta.changes) {
      if (!await canChangeExchange(db, auth)) deniedExchange();
      conflict("The business currency changed. Reopen settings.", "SETTINGS_CHANGED");
    }
  } catch (error) {
    const repeated = await replay();
    if (repeated) return repeated;
    throw error;
  }
  const channel = env.ORDER_EVENTS?.getByName(businessId);
  if (channel) {
    const notify = channel.broadcast(businessId, { type: "exchange_rate.changed" })
      .catch(error => console.error("Exchange rate notification failed", error));
    if (execution) execution.waitUntil(notify);
    else await notify;
  }
  return respond(
    await sql(
      db,
      `SELECT ${fields} FROM currency_exchanges WHERE business_id=? AND id=?`,
      businessId,
      id,
    ).first(),
    201,
  );
}
