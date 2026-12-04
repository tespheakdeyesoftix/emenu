import {
  Command, PosError, boolean, choice, conflict, integer, jsonRow, missing, pageOf,
  recordId, requireManager, respond, sql, string, type PosContext,
} from "./posApiCore";
import { posTableGroupScope, readTableAppearance } from "./posTableLayouts";

type TableRow = { group_id: string; table_layout_revision: number; table_layout_config: string | null };
type Appearance = ReturnType<typeof readTableAppearance>;
type Placement = { table_id: string; x: number; y: number; width: number; height: number; shape: Appearance["shape"]; background_color?: string };
type Layout = { version: number; canvas: { width: number; height: number }; tables: Placement[] };

const groupJson = jsonRow("g", "id name branch_id table_layout_revision", { table_layout_config: "json(g.table_layout_config)" });
const tableJson = jsonRow("t", "id code label group_id is_active", { group_name: "g.name", layout_appearance: "json(t.layout_appearance)" });
const tableGroupJoin = `FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id
  AND g.business_id=t.business_id AND g.branch_id=t.branch_id`;

function placementChange(table: TableRow, id: string, appearance?: Appearance) {
  if (table.table_layout_config === null) return null;
  const layout = JSON.parse(table.table_layout_config) as Layout;
  if (layout.version !== 1 || !Array.isArray(layout.tables)) return null;
  const index = layout.tables.findIndex(table => table.table_id === id);
  if (index < 0) return null;
  if (!appearance) {
    layout.tables.splice(index, 1);
  } else {
    const placement = layout.tables[index];
    placement.shape = appearance.shape;
    if (appearance.background_color === null) delete placement.background_color;
    else placement.background_color = appearance.background_color;
    if (appearance.shape === "circle") {
      const size = Math.min(Math.max(placement.width, placement.height), layout.canvas.width, layout.canvas.height);
      placement.x = Math.min(placement.x, layout.canvas.width - size);
      placement.y = Math.min(placement.y, layout.canvas.height - size);
      placement.width = placement.height = size;
    }
  }
  const changed = JSON.stringify(layout);
  return changed === table.table_layout_config ? null : changed;
}

function tableDependencies(context: PosContext, id: string, preserveLocal: boolean) {
  return {
    query: `SELECT CASE WHEN linked=1 OR offline_store=1 OR preserve_local=1 THEN 'disable' ELSE 'delete' END AS mode,
      linked, offline_store FROM (
        SELECT EXISTS(SELECT 1 FROM bookings WHERE business_id=x.business AND table_id=x.id)
          OR EXISTS(SELECT 1 FROM booking_tables WHERE table_id=x.id)
          OR EXISTS(SELECT 1 FROM orders WHERE business_id=x.business AND table_id=x.id)
          OR EXISTS(SELECT 1 FROM sales WHERE business_id=x.business AND table_id=x.id) AS linked,
          EXISTS(SELECT 1 FROM pos_store_authorities WHERE business_id=x.business AND branch_id=x.branch) AS offline_store,
          x.preserve_local FROM (SELECT ? AS business, ? AS id, ? AS branch, ? AS preserve_local) x
      )`,
    params: [context.identity.business_id, id, context.profile.branch_id, Number(preserveLocal)],
  };
}

async function assertRemovalMode(db: D1Database, check: ReturnType<typeof tableDependencies>, mode: string) {
  if ((await sql(db, check.query, ...check.params).first<string>("mode")) !== mode)
    conflict("Table references changed. Review the removal again.", "TABLE_REMOVAL_CHANGED");
}

export async function readDisabledRegisterTables(context: PosContext, url: URL) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table");
  const scope = posTableGroupScope(context);
  const result = await pageOf(
    context.db, url, "tables",
    `SELECT ${tableJson} AS detail ${tableGroupJoin}
      WHERE ${scope.query} AND t.is_active=0
      ORDER BY g.sort_order,g.name,g.id,t.sort_order,t.id`,
    scope.params,
  );
  return respond({
    ...result,
    tables: (result.tables as { detail: string }[]).map(row => JSON.parse(row.detail)),
  });
}

export async function enableRegisterTable(context: PosContext, request: Request, id: string, readOnly: boolean) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const { db, identity, profile, now } = context;
  const scope = posTableGroupScope(context);
  const scoped = `${tableGroupJoin} WHERE ${scope.query} AND t.id=?`;
  const params = [...scope.params, id];
  if (!await sql(db, `SELECT t.id ${scoped}`, ...params).first()) missing("Table");
  try {
    return await command.commit(200, {
      query: `EXISTS (SELECT 1 ${scoped})`,
      params,
      manager: true,
      allowStoreAuthority: true,
    }, [
      sql(db, `UPDATE restaurant_tables SET is_active=1,updated_at=?
        WHERE business_id=? AND branch_id=? AND id=? AND is_active=0`,
        now, identity.business_id, profile.branch_id, id),
    ], {
      query: `SELECT ${tableJson} ${scoped}`,
      params,
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    throw error;
  }
}

export async function manageRegisterTable(context: PosContext, request: Request, id: string, readOnly: boolean) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table");
  const { db, identity, profile } = context;
  const business = identity.business_id, branch = profile.branch_id;
  const filter = posTableGroupScope(context);
  const scoped = `${tableGroupJoin} WHERE ${filter.query} AND t.id=? AND t.is_active=1`;
  const scopedParams = [...filter.params, id];
  const preview = request.method === "GET";
  if (readOnly && !preview) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = preview ? null : await Command.read(request, context);
  if (command instanceof Response) return command;
  const table = await sql(db, `SELECT t.group_id,g.table_layout_revision,g.table_layout_config ${scoped}`,
    ...scopedParams).first<TableRow>();
  if (!table) missing("Table");
  if (!command) {
    const check = tableDependencies(context, id, false);
    return respond(await sql(db, check.query, ...check.params).first());
  }

  const writes: D1PreparedStatement[] = [];
  let updateLayout: string | null;
  let extraGuard: string;
  let extraParams: unknown[];
  let removal: ReturnType<typeof tableDependencies> | undefined;
  let mode: string | undefined;
  if (request.method === "PUT") {
    const group = recordId(command.body.group_id, "group_id");
    const code = string(command.body.code, "table number", 30);
    const revision = integer(command.body.layout_revision, "layout_revision", 0);
    const appearance = readTableAppearance(command.body.shape, command.body.background_color);
    if (revision !== table.table_layout_revision) conflict("Refresh the table layout before editing.", "TABLE_LAYOUT_CONFLICT");
    const target = `SELECT 1 FROM table_groups g WHERE ${filter.query} AND g.id=?`;
    extraGuard = `EXISTS (${target})`;
    extraParams = [...filter.params, group];
    if (!await sql(db, target, ...extraParams).first()) missing("Table group");
    updateLayout = placementChange(table, id, group === table.group_id ? appearance : undefined);
    writes.push(sql(db, `UPDATE restaurant_tables SET
      sort_order=CASE WHEN group_id=?1 THEN sort_order ELSE
        (SELECT COALESCE(MAX(sort_order),-1)+1 FROM restaurant_tables WHERE business_id=?2 AND group_id=?1) END,
      group_id=?1, label=CASE WHEN label=code THEN ?3 ELSE label END, code=?3, layout_appearance=?4, updated_at=?5
      WHERE business_id=?2 AND branch_id=?6 AND id=?7`,
      group, business, code, JSON.stringify(appearance), context.now, branch, id));
  } else {
    mode = choice(command.body.mode, "mode", ["disable", "delete"] as const);
    removal = tableDependencies(context, id, boolean(command.body.preserve_local ?? false, "preserve_local"));
    await assertRemovalMode(db, removal, mode);
    extraGuard = `(SELECT mode FROM (${removal.query}))=?`;
    extraParams = [...removal.params, mode];
    updateLayout = placementChange(table, id);
    writes.push(mode === "disable"
      ? sql(db, "UPDATE restaurant_tables SET is_active=0,updated_at=? WHERE business_id=? AND branch_id=? AND id=?",
          context.now, business, branch, id)
      : sql(db, "DELETE FROM restaurant_tables WHERE business_id=? AND branch_id=? AND id=?", business, branch, id));
  }
  if (updateLayout !== null) {
    writes.push(sql(db, `UPDATE table_groups SET table_layout_config=?,table_layout_revision=table_layout_revision+1,updated_at=?
      WHERE business_id=? AND id=?`, updateLayout, context.now, business, table.group_id));
  }
  const detail = mode
    ? "'mode',?2"
    : `'table',json((SELECT ${tableJson} FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id WHERE t.id=?2))`;
  try {
    return await command.commit(200, {
      query: `EXISTS (SELECT 1 ${scoped} AND g.id=? AND g.table_layout_revision=?) AND (${extraGuard})`,
      params: [...scopedParams, table.group_id, table.table_layout_revision, ...extraParams],
      manager: true, allowStoreAuthority: true,
    }, writes, {
      query: `SELECT json_object('previous_revision',?1,${detail},
        'group',json((SELECT ${groupJson} FROM table_groups g WHERE g.id=?3 AND g.business_id=?4)))`,
      params: [table.table_layout_revision, mode ?? id, table.group_id, business],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    if (removal && mode) await assertRemovalMode(db, removal, mode);
    if (String(error).includes("UNIQUE constraint failed: restaurant_tables.business_id, restaurant_tables.branch_id, restaurant_tables.code"))
      conflict("This table number already exists in the branch.", "TABLE_NUMBER_EXISTS");
    throw error;
  }
}

