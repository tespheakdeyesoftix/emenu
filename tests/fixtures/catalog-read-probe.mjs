import worker from "../../apps/control/worker/index.ts";
export { OrderEvents, SuperAdminService } from "../../apps/control/worker/index.ts";

// Only the local test Worker exposes D1's per-statement row counters.
export default {
  ...worker,
  async fetch(request, env, ctx) {
    if (!request.headers.has("x-test-d1-reads")) return worker.fetch(request, env, ctx);
    let statements = 0;
    let rows = 0;
    let directoryQueries = 0;
    let scheduleQueries = 0;
    let bookingQueries = 0;
    let salesQueries = 0;
    function count(result, sql) {
      statements++;
      rows += result.meta.rows_read;
      if (/\b(from|join)\s+(restaurant_tables|table_groups)\b/i.test(sql)) directoryQueries++;
      if (/ORDER BY b\.arrival_date,b\.arrival_time,b\.id LIMIT 101 OFFSET/i.test(sql)) scheduleQueries++;
      if (/\bFROM bookings b\b/i.test(sql)) bookingQueries++;
      if (/\b(?:from|join)\s+(?:sales|sale_products|active_sale_payments)\b/i.test(sql)) salesQueries++;
      return result;
    }
    function track(statement, sql) {
      return {
        statement, sql,
        bind: (...args) => track(statement.bind(...args), sql),
        all: async () => count(await statement.all(), sql),
        run: async () => count(await statement.run(), sql),
        first: async (column) => {
          const [row] = count(await statement.all(), sql).results;
          return (column === undefined ? row : row?.[column]) ?? null;
        },
      };
    }
    const db = {
      prepare: sql => track(env.DB.prepare(sql), sql),
      batch: async entries => (await env.DB.batch(entries.map(entry => entry.statement))).map((result, i) => count(result, entries[i].sql)),
    };
    const response = await worker.fetch(request, { ...env, DB: db }, ctx);
    response.headers.set("x-test-statements", String(statements));
    response.headers.set("x-test-rows-read", String(rows));
    response.headers.set("x-test-table-queries", String(directoryQueries));
    response.headers.set("x-test-schedule-queries", String(scheduleQueries));
    response.headers.set("x-test-booking-queries", String(bookingQueries));
    response.headers.set("x-test-sale-queries", String(salesQueries));
    return response;
  },
};
