import { bookingDateAt } from "../../../shared/booking";
import {
  defaultEmployeeCommissionDetailSort,
  employeeCommissionDetailColumns,
  employeeCommissionDetailPageSize,
  employeeCommissionMetrics,
  employeeCommissionRateTypes,
  type EmployeeCommissionDetails,
  type EmployeeCommissionDetailRow,
  type EmployeeCommissionDetailSort,
  type EmployeeCommissionFigures,
  type EmployeeCommissionFilters,
  type EmployeeCommissionKpis,
  type EmployeeCommissionRate,
  type EmployeeCommissionReport,
} from "../../../shared/employeeCommissionSummary";
import { validPayrollSummaryRange } from "../../../shared/payrollSummaryReport";
import type { PayrollCurrency } from "../../../shared/employeePayroll";
import type { AttendanceActor } from "./attendanceAccess";
import {
  employeeCommissionDescriptions,
  employeeCommissionKpiAmounts,
  employeeCommissionPageKeys,
  loadCommissionBillBatch,
  scanCommissionBills,
  type CommissionBillData,
  type CommissionDetailKeySort,
} from "./employeeCommissionReportSource";
import {
  allocateDashboardNet,
  convertDashboardLines,
  convertDashboardMoney,
  roundRatio,
} from "./posDashboardMath";
import {
  choice,
  invalid,
  missing,
  pagination,
  recordId,
  respond,
  sql,
} from "./posApiCore";
import { saleSummaryLineAmounts } from "./saleSummaryMath";

const empty = (): EmployeeCommissionFigures => ({
  employees: 0,
  sessions: 0,
  minutes: 0,
  standard_minor: 0,
  overtime_minor: 0,
  commission_minor: 0,
  service_minor: 0,
  included_minor: 0,
  pending_minor: 0,
});

function add(
  target: EmployeeCommissionFigures,
  source: EmployeeCommissionFigures,
) {
  for (const key of employeeCommissionMetrics) {
    target[key] += source[key];
    if (!Number.isSafeInteger(target[key]))
      invalid("Choose a smaller report date range.");
  }
}

type Earnings = {
  minutes: number;
  standardMinutes: number | null;
  standard: number;
  overtime: number;
  included: number;
  standardInPayroll: boolean;
  overtimeInPayroll: boolean;
  hasStandard: boolean;
  hasOvertime: boolean;
};

type CommissionService = Earnings & {
  lineId: string;
  employeeId: string;
  sessions: number;
  serviceMinor: number;
};

function* commissionBillServices(
  { bill, lines, live, included }: CommissionBillData,
  currency: PayrollCurrency,
): Generator<CommissionService> {
  const convert = (
    amount: number,
    source = bill.currency,
    original = bill.currency,
    rate = bill.secondary_exchange_rate,
  ) => {
    const value = convertDashboardMoney(
      amount,
      source,
      currency,
      original,
      rate,
    );
    if (value === null)
      invalid("A sale or payroll commission has no valid saved exchange rate.");
    return value;
  };
  const lineEmployees = new Map<string, Map<string, Earnings>>();
  function earnings(line: string, employee: string) {
    const employees = lineEmployees.get(line) ?? new Map<string, Earnings>();
    lineEmployees.set(line, employees);
    const value = employees.get(employee) ?? {
      minutes: 0,
      standardMinutes: null,
      standard: 0,
      overtime: 0,
      included: 0,
      standardInPayroll: false,
      overtimeInPayroll: false,
      hasStandard: false,
      hasOvertime: false,
    };
    employees.set(employee, value);
    return value;
  }
  for (const claim of included) {
    const value = earnings(claim.line_id, claim.employee_id);
    const amount = convert(
      claim.amount_minor,
      claim.currency,
      claim.original_currency,
      claim.exchange_rate ?? "",
    );
    value.included += amount;
    if (claim.rate_type === "standard_rate") {
      value.standard += amount;
      value.standardInPayroll = true;
      value.hasStandard = true;
    } else {
      value.overtime += amount;
      value.overtimeInPayroll = true;
      value.hasOvertime = true;
    }
  }
  for (const entry of live) {
    const value = earnings(entry.line_id, entry.employee_id);
    value.minutes = Math.max(value.minutes, entry.duration_min ?? 0);
    if (entry.rate_type === "standard_rate") {
      value.standardMinutes = entry.duration_min;
      value.hasStandard = true;
    } else {
      value.hasOvertime = true;
    }
    if (
      entry.rate_type === "standard_rate"
        ? value.standardInPayroll
        : value.overtimeInPayroll
    )
      continue;
    const amount = convert(entry.rate_minor);
    if (entry.rate_type === "standard_rate") value.standard += amount;
    else value.overtime += amount;
  }

  // Allocate bill discounts, tax and any rounding before selecting the commissioned services.
  lines.sort((a, b) => a.line_number - b.line_number);
  const serviceAmounts = new Map<
    string,
    { total: number; duration: number | null }
  >();
  if (live.length || (included.length && lines.length)) {
    const net = allocateDashboardNet(lines, bill.discount_minor);
    const { totalLines } = saleSummaryLineAmounts(bill, lines, net);
    const amounts = convertDashboardLines(totalLines, (value) =>
      convert(value),
    )!;
    lines.forEach((line, index) => {
      serviceAmounts.set(line.id, {
        total: amounts[index],
        duration: line.service_duration_min,
      });
    });
  }
  for (const [lineId, employees] of lineEmployees) {
    const service = serviceAmounts.get(lineId);
    const ids = [...employees.keys()].sort();
    let allocated = 0;
    for (const [index, id] of ids.entries()) {
      const value = employees.get(id)!;
      // Divide shared service revenue once across its employees, preserving the whole amount.
      const cumulative = service
        ? roundRatio(
            BigInt(service.total) * BigInt(index + 1),
            BigInt(ids.length),
          )
        : 0;
      yield {
        lineId,
        employeeId: id,
        ...value,
        sessions: Number(Boolean(service)),
        minutes: service
          ? (service.duration ?? value.standardMinutes ?? value.minutes)
          : 0,
        serviceMinor: cumulative - allocated,
      };
      allocated = cumulative;
    }
  }
}

async function commissionReportContext(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
) {
  const params = url.searchParams;
  const from = params.get("from") || "";
  const to = params.get("to") || "";
  if (!validPayrollSummaryRange(from, to))
    invalid("Invalid commission report date range.");
  const branch = params.get("branchId") || "";
  const filters: EmployeeCommissionFilters = {
    from,
    to,
    branchId: branch ? recordId(branch, "branch") : "",
  };
  return { filters, currency: await commissionCurrency(db, actor) };
}

async function commissionCurrency(db: D1Database, actor: AttendanceActor) {
  const business = await sql(
    db,
    "SELECT currency FROM businesses WHERE id=?",
    actor.businessId,
  ).first<{ currency: PayrollCurrency }>();
  if (!business) missing("Business");
  return business.currency;
}

export async function readEmployeeCommissionKpis(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
) {
  const employeeId = recordId(url.searchParams.get("employeeId"), "employee");
  const date = bookingDateAt(Date.now(), actor.timezone);
  const monthStart = `${date.slice(0, 7)}-01`;
  const [currency, { results }] = await Promise.all([
    commissionCurrency(db, actor),
    employeeCommissionKpiAmounts(db, actor, employeeId, monthStart, date),
  ]);
  const today = { standardMinor: 0, otMinor: 0 };
  const monthToDate = { standardMinor: 0, otMinor: 0 };
  const unpaid = { standardMinor: 0, otMinor: 0 };
  for (const row of results) {
    const converted = convertDashboardMoney(
      row.amount,
      row.currency,
      currency,
      row.originalCurrency,
      row.exchangeRate ?? "",
    );
    if (converted === null)
      invalid("A sale or payroll commission has no valid saved exchange rate.");
    const amount = converted * row.quantity;
    const key = row.rate === "standard_rate" ? "standardMinor" : "otMinor";
    if (row.isMonthToDate) monthToDate[key] += amount;
    if (row.isToday) today[key] += amount;
    if (row.isUnpaid) unpaid[key] += amount;
  }
  for (const totals of [today, monthToDate, unpaid])
    if (!Number.isSafeInteger(totals.standardMinor + totals.otMinor))
      invalid("Commission total exceeds the report amount limit.");
  return respond({
    currency,
    date,
    monthStart,
    today,
    monthToDate,
    unpaid,
  } satisfies EmployeeCommissionKpis);
}

export async function readEmployeeCommissionSummary(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
) {
  const { filters, currency } = await commissionReportContext(db, actor, url);
  const { from, to } = filters;
  const interval =
    (Date.parse(to) - Date.parse(from)) / 86_400_000 < 31 ? "date" : "month";
  const totals = empty();
  const employees = new Map<string, EmployeeCommissionFigures>();
  const periods = new Map<
    string,
    { figures: EmployeeCommissionFigures; employees: Set<string> }
  >();
  for await (const data of scanCommissionBills(db, actor, filters)) {
    const key =
      interval === "date"
        ? data.bill.business_date
        : data.bill.business_date.slice(0, 7) + "-01";
    const period = periods.get(key) ?? {
      figures: empty(),
      employees: new Set<string>(),
    };
    for (const service of commissionBillServices(data, currency)) {
      const {
        employeeId,
        sessions,
        minutes,
        standard,
        overtime,
        included,
        serviceMinor,
      } = service;
      const commission = standard + overtime;
      const amount: EmployeeCommissionFigures = {
        employees: 0,
        sessions,
        minutes,
        standard_minor: standard,
        overtime_minor: overtime,
        commission_minor: commission,
        service_minor: serviceMinor,
        included_minor: included,
        pending_minor: commission - included,
      };
      add(totals, amount);
      add(period.figures, amount);
      period.employees.add(employeeId);
      const employee = employees.get(employeeId) ?? empty();
      add(employee, amount);
      employees.set(employeeId, employee);
    }
    periods.set(key, period);
  }
  totals.employees = employees.size;
  const names = employees.size
    ? (
        await sql(
          db,
          `SELECT e.id,e.employee_name AS label,e.employee_code AS code
    FROM json_each(?) ids CROSS JOIN employee e ON e.business_id=? AND e.id=ids.value`,
          JSON.stringify([...employees.keys()]),
          actor.businessId,
        ).all<{ id: string; label: string; code: string }>()
      ).results
    : [];
  const labels = new Map(names.map((row) => [row.id, row]));
  const date = new Date(from);
  if (interval === "month") date.setUTCDate(1);
  const chart: EmployeeCommissionReport["chart"] = [];
  while (date.getTime() <= Date.parse(to)) {
    const key = date.toISOString().slice(0, 10);
    const period = periods.get(key);
    chart.push({
      ...(period?.figures ?? empty()),
      employees: period?.employees.size ?? 0,
      period: key,
    });
    if (interval === "date") date.setUTCDate(date.getUTCDate() + 1);
    else date.setUTCMonth(date.getUTCMonth() + 1);
  }
  return respond({
    filters,
    currency,
    timezone: actor.timezone,
    generatedAt: new Date().toISOString(),
    totals,
    interval,
    chart,
    rows: [...employees.entries()].map(([id, amount]) => ({
      ...amount,
      id,
      label: labels.get(id)?.label || id,
      code: labels.get(id)?.code || "",
      employees: 1,
    })),
  } satisfies EmployeeCommissionReport);
}

export async function readEmployeeCommissionDetails(
  db: D1Database,
  actor: AttendanceActor,
  url: URL,
) {
  const params = url.searchParams;
  const employeeId = recordId(params.get("employeeId"), "employee");
  const rate = choice(params.get("rate") || "all", "commission rate", [
    "all",
    ...employeeCommissionRateTypes,
  ] as const);
  const by = choice(
    params.get("sortBy") ?? defaultEmployeeCommissionDetailSort.by,
    "sort column",
    employeeCommissionDetailColumns,
  );
  const direction = choice(
    params.get("sortDir") ?? defaultEmployeeCommissionDetailSort.direction,
    "sort direction",
    ["asc", "desc"] as const,
  );
  const { page: requestedPage } = pagination(url);
  const { filters, currency } = await commissionReportContext(db, actor, url);
  const results =
    by === "serviceMinor" || by === "commissionMinor"
      ? await readDetailsByAmount(
          db,
          actor,
          filters,
          currency,
          { employeeId, rate, requestedPage },
          { by, direction },
        )
      : await readDetailsPage(
          db,
          actor,
          filters,
          currency,
          { employeeId, rate, requestedPage },
          { by, direction },
        );

  return respond({
    currency,
    timezone: actor.timezone,
    ...results,
  } satisfies EmployeeCommissionDetails);
}

type DetailRequest = {
  employeeId: string;
  rate: EmployeeCommissionRate | "all";
  requestedPage: number;
};

function detailAmounts(
  allocation: CommissionService,
  rate: EmployeeCommissionRate,
) {
  const standard = rate === "standard_rate";
  if (!(standard ? allocation.hasStandard : allocation.hasOvertime)) return;
  return {
    serviceMinor: allocation.serviceMinor,
    commissionMinor: standard ? allocation.standard : allocation.overtime,
    included: standard
      ? allocation.standardInPayroll
      : allocation.overtimeInPayroll,
  };
}

async function readDetailsPage(
  db: D1Database,
  actor: AttendanceActor,
  filters: EmployeeCommissionFilters,
  currency: PayrollCurrency,
  { employeeId, rate, requestedPage }: DetailRequest,
  sort: CommissionDetailKeySort,
) {
  const { keys, total, page, pages } = await employeeCommissionPageKeys(
    db,
    actor,
    filters,
    employeeId,
    rate,
    requestedPage,
    sort,
  );
  if (!keys.length) return { total, page, pages, rows: [] };
  const bills = await loadCommissionBillBatch(db, actor, filters, {
    saleIds: [...new Set(keys.map(({ saleId }) => saleId))],
  });
  const allocations = new Map<string, CommissionService>();
  for (const bill of bills.values()) {
    for (const service of commissionBillServices(bill, currency)) {
      if (service.employeeId === employeeId)
        allocations.set(service.lineId, service);
    }
  }
  const rows = keys.flatMap(({ lineId, saleId: _saleId, ...key }) => {
    const allocation = allocations.get(lineId);
    const amounts = allocation && detailAmounts(allocation, key.rate);
    return amounts ? [{ id: `${lineId}:${key.rate}`, ...key, ...amounts }] : [];
  });
  return { total, page, pages, rows };
}

async function readDetailsByAmount(
  db: D1Database,
  actor: AttendanceActor,
  filters: EmployeeCommissionFilters,
  currency: PayrollCurrency,
  { employeeId, rate, requestedPage }: DetailRequest,
  {
    by,
    direction,
  }: {
    by: "serviceMinor" | "commissionMinor";
    direction: EmployeeCommissionDetailSort["direction"];
  },
) {
  // Rank the same allocated and converted amounts shown in the summary and details.
  const ranked: (Omit<
    EmployeeCommissionDetailRow,
    "service" | "portion" | "minutes"
  > & {
    saleId: string;
    lineId: string;
  })[] = [];
  const rates = rate === "all" ? employeeCommissionRateTypes : [rate];
  for await (const bill of scanCommissionBills(db, actor, filters, {
    employeeId,
    rate,
  })) {
    for (const allocation of commissionBillServices(bill, currency)) {
      if (allocation.employeeId !== employeeId) continue;
      for (const type of rates) {
        const amounts = detailAmounts(allocation, type);
        if (!amounts) continue;
        ranked.push({
          ...amounts,
          id: `${allocation.lineId}:${type}`,
          date: bill.bill.business_date,
          createdAt: bill.bill.created_at,
          saleId: bill.bill.id,
          lineId: allocation.lineId,
          rate: type,
        });
      }
    }
  }
  const total = ranked.length;
  const size = employeeCommissionDetailPageSize;
  const pages = Math.max(1, Math.ceil(total / size));
  const page = Math.min(pages, requestedPage);
  if (!total) return { total, page, pages, rows: [] };
  const sign = direction === "asc" ? 1 : -1;
  ranked.sort(
    (a, b) =>
      sign * (a[by] - b[by]) ||
      Date.parse(a.createdAt) - Date.parse(b.createdAt) ||
      a.saleId.localeCompare(b.saleId) ||
      a.lineId.localeCompare(b.lineId) ||
      b.rate.localeCompare(a.rate),
  );
  const keys = ranked.slice((page - 1) * size, page * size);
  const descriptions = await employeeCommissionDescriptions(
    db,
    actor.businessId,
    employeeId,
    keys,
  );
  const rows = keys.map(({ saleId: _saleId, lineId: _lineId, ...key }) => ({
    ...key,
    ...descriptions.get(key.id)!,
  }));
  return { total, page, pages, rows };
}
