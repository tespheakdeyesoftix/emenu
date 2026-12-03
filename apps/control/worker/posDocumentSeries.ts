import { nextProductCode } from "./categoryDefaults";
import {
  managedSeriesPreview,
  renderSeriesTemplate,
  seriesConfigFields,
  seriesPeriod,
  seriesResets,
  seriesTableByKind,
  seriesTables,
  validSeriesTemplate,
  type ManagedDocumentSeries,
} from "../../../shared/managedDocumentSeries";
import {
  bodyOf,
  boolean,
  choice,
  conflict,
  integer,
  invalid,
  missing,
  newId,
  object,
  recordId,
  respond,
  sql,
  string,
  type ProfileConfig,
} from "./posApiCore";

type StoredSeries = Omit<ManagedDocumentSeries, "allow_duplicate_numbers"> & {
  allow_duplicate_numbers: number;
};
const select = "SELECT * FROM document_series WHERE business_id=?";
const inUse = `(EXISTS(SELECT 1 FROM categories WHERE business_id=document_series.business_id AND product_code_series_id=document_series.id) OR EXISTS(SELECT 1 FROM pos_profiles p,json_each(json_array(p.config_json,p.pending_config_json)) config
  WHERE p.business_id=document_series.business_id AND document_series.id IN (
    json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id'))))`;

export async function documentSeriesOptions(
  db: D1Database,
  businessId: string,
) {
  const { results } = await sql(
    db,
    select + " ORDER BY table_name,name COLLATE NOCASE,id",
    businessId,
  ).all<StoredSeries>();
  return results.map((row) => ({
    ...row,
    allow_duplicate_numbers: Boolean(row.allow_duplicate_numbers),
  }));
}
async function bounds(
  db: D1Database,
  row: ManagedDocumentSeries | StoredSeries,
  date: string,
) {
  const prefix = renderSeriesTemplate(row.template, date),
    period = seriesPeriod(row.reset, date);
  const kind =
    Object.keys(seriesTableByKind).find(
      (key) =>
        seriesTableByKind[key as keyof typeof seriesTableByKind] ===
        row.table_name,
    ) ?? "order";
  const values = await sql(
    db,
    `SELECT
    COALESCE(max(CASE WHEN r.prefix=?2 THEN r.last_value END),0) AS floor,
    COALESCE(max(CASE WHEN r.series_id=?3 AND r.series_epoch=?4 AND r.period=?5 THEN r.last_value END),0) AS period_high
    FROM pos_document_ranges r JOIN branches b ON b.id=r.branch_id WHERE b.business_id=?1 AND r.kind=?6`,
    row.business_id,
    prefix,
    row.id,
    row.counter_epoch,
    period,
    kind,
  ).first<{ floor: number; period_high: number }>();
  return {
    floor: values?.floor ?? 0,
    high: Math.max(
      row.allow_duplicate_numbers ? 0 : (values?.floor ?? 0),
      values?.period_high ?? 0,
      row.current_period === period ? row.current : 0,
    ),
  };
}
async function view(
  db: D1Database,
  row: ManagedDocumentSeries | StoredSeries,
  date: string,
  previewCurrent?: number,
) {
  const { floor, high } = row.table_name === "products" ? { floor: 0, high: row.current } : await bounds(db, row, date);
  const categories = await sql(db, "SELECT count(*) AS count FROM categories WHERE business_id=? AND product_code_series_id=?", row.business_id, row.id).first<number>("count");
  const assigned = await sql(
    db,
    `SELECT count(*) AS count FROM pos_profiles p WHERE p.business_id=? AND EXISTS(
    SELECT 1 FROM json_each(json_array(p.config_json,p.pending_config_json)) config WHERE ? IN (
      json_extract(config.value,'$.working_day_series_id'),json_extract(config.value,'$.cashier_shift_series_id'),json_extract(config.value,'$.sale_series_id')))`,
    row.business_id,
    row.id,
  ).first<number>("count");
  return {
    ...row,
    allow_duplicate_numbers: Boolean(row.allow_duplicate_numbers),
    minimum_current: 0,
    previous_highest: floor,
    next_number:
      row.table_name === "products" ? await nextProductCode(db, row, date, previewCurrent) : high >= 999999999999 ? null : managedSeriesPreview(row, date, high + 1),
    assigned_profiles: assigned ?? 0,
    assigned_categories: categories ?? 0,
  };
}
export async function manageDocumentSeries(
  request: Request,
  db: D1Database,
  businessId: string,
  date: string,
  id?: string,
  action?: string,
) {
  const existing = id
    ? await sql(db, select + " AND id=?", businessId, id).first<StoredSeries>()
    : null;
  if (id && !existing) missing("Document series");
  if (request.method === "GET" && !action) {
    if (existing) {
      const input = new URL(request.url).searchParams.get("preview_current");
      const current = input === null ? undefined : integer(Number(input), "preview_current", 0, 999999999999);
      return respond(await view(db, existing, date, current));
    }
    const rows = await documentSeriesOptions(db, businessId);
    return respond({
      document_series: await Promise.all(
        rows.map((row) => view(db, row, date)),
      ),
      local_date: date,
    });
  }
  if (request.method === "DELETE" && existing && !action) {
    const deleted = await sql(
      db,
      `DELETE FROM document_series WHERE business_id=? AND id=? AND NOT (${inUse})`,
      businessId,
      id,
    ).run();
    if (!deleted.meta.changes)
      conflict(
        "This series is selected by a category or POS profile. Unassign it before deleting it.",
        "DOCUMENT_SERIES_IN_USE",
      );
    return respond({ deleted: true });
  }
  if (
    (!id && request.method !== "POST") ||
    (id && request.method !== (action === "reset" ? "POST" : "PATCH")) ||
    (action && action !== "reset")
  )
    return respond(
      { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
      405,
    );
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("Use the current business");
  if (existing && integer(body.revision, "revision", 1) !== existing.revision)
    conflict(
      "The series changed. Refresh and retry.",
      "DOCUMENT_SERIES_CHANGED",
    );
  let warning: string | undefined;
  if (action === "reset" && existing) {
    const current = integer(body.current, "current", 0, 999999999999);
    const expected = integer(
      body.expected_current,
      "expected_current",
      0,
      999999999999,
    );
    const { floor } = existing.table_name === "products" ? { floor: 0 } : await bounds(db, existing, date);
    if (current < floor)
      warning =
        "This reset may create duplicate document numbers. Records keep their unique internal IDs.";
    const result = await sql(
      db,
      `UPDATE document_series SET current=?,current_period=?,allow_duplicate_numbers=?,counter_epoch=counter_epoch+1,revision=revision+1,updated_at=CURRENT_TIMESTAMP
      WHERE business_id=? AND id=? AND revision=? AND current=? AND current_period=?`,
      current,
      seriesPeriod(existing.reset, date),
      Number(existing.table_name !== "products" && current < floor),
      businessId,
      id,
      existing.revision,
      expected,
      existing.current_period,
    ).run();
    if (!result.meta.changes)
      conflict(
        "A number was issued or the series changed. Refresh before resetting.",
        "DOCUMENT_SERIES_CHANGED",
      );
  } else {
    const name = string(body.name ?? existing?.name, "name", 120);
    const table = choice(
      body.table_name ?? existing?.table_name,
      "table_name",
      seriesTables,
    );
    const template = string(
      body.template ?? existing?.template,
      "template",
      80,
    );
    const reset = choice(body.reset ?? existing?.reset, "reset", seriesResets);
    if (!validSeriesTemplate(template))
      invalid(
        "Use a prefix up to 80 characters. Date tokens are optional: {YYYY}, {MM}, {DD}, {YYYYMM} or {YYYYMMDD}.",
      );
    const digits = integer(body.digits ?? existing?.digits, "digits", 1, 12);
    if (table === "products" && renderSeriesTemplate(template, date).length + 12 > 64)
      invalid("Product code prefixes must leave room for the sequence within 64 characters");
    if (existing) {
      if (body.current !== undefined)
        invalid("Use Reset current number to change the counter");
      const result = await sql(
        db,
        `UPDATE document_series SET name=?,table_name=?,template=?,reset=?,digits=?,revision=revision+1,updated_at=CURRENT_TIMESTAMP
        WHERE business_id=? AND id=? AND revision=?`,
        name,
        table,
        template,
        reset,
        digits,
        businessId,
        id,
        existing.revision,
      ).run();
      if (!result.meta.changes)
        conflict(
          "The series changed. Refresh and retry.",
          "DOCUMENT_SERIES_CHANGED",
        );
    } else {
      id = newId("ds");
      const current = integer(body.current ?? 0, "current", 0, 999999999999);
      await sql(
        db,
        `INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits,current,current_period) VALUES (?,?,?,?,?,?,?,?,?)`,
        id,
        businessId,
        name,
        table,
        template,
        reset,
        digits,
        current,
        seriesPeriod(reset, date),
      ).run();
    }
  }
  const updated = (await sql(
    db,
    select + " AND id=?",
    businessId,
    id,
  ).first<StoredSeries>())!;
  return respond(
    { ...(await view(db, updated, date)), ...(warning ? { warning } : {}) },
    existing ? 200 : 201,
  );
}

export async function readProfileSeries(
  db: D1Database,
  businessId: string,
  input: Record<string, unknown>,
  saved: ProfileConfig | undefined,
  working: boolean,
  shifts: boolean,
) {
  const config: Pick<
    ProfileConfig,
    | "working_day_series_id"
    | "cashier_shift_series_id"
    | "sale_series_id"
    | "allow_close_working_day"
    | "sale_document_number_on"
  > = {
    allow_close_working_day: boolean(
      input.allow_close_working_day ?? saved?.allow_close_working_day ?? true,
      "allow_close_working_day",
    ),
    sale_document_number_on: choice(
      input.sale_document_number_on ??
        saved?.sale_document_number_on ??
        "print_bill",
      "sale_document_number_on",
      ["print_bill", "close_order"] as const,
    ),
  };
  for (const kind of Object.keys(
    seriesConfigFields,
  ) as (keyof typeof seriesConfigFields)[]) {
    const field = seriesConfigFields[kind],
      value = input[field] === undefined ? saved?.[field] : input[field];
    const required =
      kind === "sale" || working || (kind === "cashier_shift" && shifts);
    if (value == null || value === "") {
      if (required)
        invalid(`Choose a ${kind.replaceAll("_", " ")} document series`);
      config[field] = null;
      continue;
    }
    const id = recordId(value, field);
    if (
      !(await sql(
        db,
        "SELECT 1 FROM document_series WHERE business_id=? AND id=? AND table_name=?",
        businessId,
        id,
        seriesTableByKind[kind],
      ).first())
    )
      invalid(
        `Choose a ${kind.replaceAll("_", " ")} series from this business`,
      );
    config[field] = id;
  }
  return config;
}
export function unavailableDocumentSeries(config: string, business: string) {
  return (
    `${config} IS NOT NULL AND (` +
    Object.entries(seriesConfigFields)
      .map(([kind, field]) => {
        const value = `json_extract(${config},'$.${field}')`;
        const required =
          kind === "sale"
            ? "1"
            : kind === "working_day"
              ? `json_extract(${config},'$.working_day_enabled')=1`
              : `(json_extract(${config},'$.working_day_enabled')=1 OR json_extract(${config},'$.cashier_shift_enabled')=1)`;
        return `(((${required}) OR ${value} IS NOT NULL) AND NOT EXISTS(SELECT 1 FROM document_series s WHERE s.business_id=${business} AND s.id=${value} AND s.table_name='${seriesTableByKind[kind as keyof typeof seriesTableByKind]}'))`;
      })
      .join(" OR ") +
    ")"
  );
}
