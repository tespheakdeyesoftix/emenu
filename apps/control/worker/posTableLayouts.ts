import type { Env } from "./index";
import {
  Command, bodyOf, choice, conflict, integer, invalid, jsonRow, missing, object, pageOf,
  newId, pagination, PosError, recordId, requireManager, respond, sql, string, type PosContext,
} from "./posApiCore";

// Logical canvas units are independent of device pixels and viewport size.
function dimension(value: unknown, field: string, minimum: number, maximum = 10000) {
  if (typeof value !== "number" || !Number.isFinite(value) || value < minimum || value > maximum)
    invalid(`${field} must be a number from ${minimum} to ${maximum}`);
  return value;
}

function layoutConfig(value: unknown) {
  if (value === null) return null;
  const config = object(value);
  if (config.version !== 1) invalid("Unsupported table layout version");
  const canvas = object(config.canvas);
  const width = dimension(canvas.width, "canvas.width", 1);
  const height = dimension(canvas.height, "canvas.height", 1);
  const image = canvas.image === undefined ? undefined : imageReference(canvas.image);
  const background = canvas.background;
  if (background !== undefined && (typeof background !== "string" ||
      ![
        "plain", "wood", "tile", "brick", "concrete", "terrazzo", "garden",
        "krama", "lotus", "hol",
        "terracotta", "cobalt", "emerald", "plum", "amber", "ruby",
      ].includes(background)))
    invalid("Unsupported table plan background");
  if (!Array.isArray(config.tables) || config.tables.length > 500)
    invalid("Send up to 500 table placements");
  const ids = new Set<string>();
  const tables = config.tables.map((entry) => {
    const table = object(entry);
    const table_id = recordId(table.table_id, "table_id");
    if (ids.has(table_id)) invalid("Table placements must have unique table IDs");
    ids.add(table_id);
    const x = dimension(table.x, "x", 0);
    const y = dimension(table.y, "y", 0);
    const tableWidth = dimension(table.width, "width", 1);
    const tableHeight = dimension(table.height, "height", 1);
    if (x + tableWidth > width || y + tableHeight > height)
      invalid("Table placements must fit inside the logical canvas");
    if (typeof table.shape !== "string" || !["rectangle", "rounded_rectangle", "circle", "oval"].includes(table.shape))
      invalid("Unsupported table shape");
    if (table.shape === "circle" && tableWidth !== tableHeight)
      invalid("Circle width and height must match");
    const backgroundColor = table.background_color;
    if (backgroundColor !== undefined && (typeof backgroundColor !== "string" || !/^#[0-9a-fA-F]{6}$/.test(backgroundColor)))
      invalid("Table background color must be #RRGGBB");
    return { table_id, x, y, width: tableWidth, height: tableHeight, shape: table.shape as string,
      ...(backgroundColor === undefined ? {} : { background_color: backgroundColor.toUpperCase() }) };
  });
  return { version: 1, canvas: { width, height,
    ...(background === undefined ? {} : { background }), ...(image ? { image } : {}) }, tables };
}

const columns = "g.id,g.name,g.branch_id,g.table_layout_config,g.table_layout_revision";
export function posTableGroupScope(context: PosContext) {
  return {
    query: `g.business_id=? AND g.branch_id=? AND g.is_active=1
      AND (? IS NULL OR g.id IN (SELECT value FROM json_each(?)))`,
    params: [context.identity.business_id, context.profile.branch_id,
      context.config.table_group_ids ? JSON.stringify(context.config.table_group_ids) : null,
      context.config.table_group_ids ? JSON.stringify(context.config.table_group_ids) : null],
  };
}

type Group = { table_layout_config: string | null; table_layout_revision: number };
function view(row: Group) {
  return { ...row, table_layout_config: row.table_layout_config === null ? null : JSON.parse(row.table_layout_config) };
}

export async function readTableGroups(context: PosContext, url: URL) {
  if (context.config.table_mode === "disabled") {
    const { page, limit } = pagination(url);
    return respond({ table_groups: [], page, page_size: limit, has_more: false });
  }
  const filter = posTableGroupScope(context);
  const result = await pageOf(context.db, url, "table_groups",
    `SELECT ${columns} FROM table_groups g WHERE ${filter.query}
      ORDER BY (SELECT key FROM json_each(?) WHERE value=g.id),g.sort_order,g.name,g.id`,
    [...filter.params, filter.params[2]]);
  return respond({ ...result, table_groups: (result.table_groups as Group[]).map(view) });
}

function updateProfileGroupSelection(context: PosContext, current: string[], next: string[]) {
  const nextJson = JSON.stringify(next);
  return sql(context.db, `UPDATE pos_profiles SET
    config_json=json_set(config_json,'$.table_group_ids',json(?1)),
    pending_config_json=CASE WHEN json_extract(pending_config_json,'$.table_group_ids')=?2
      THEN json_set(pending_config_json,'$.table_group_ids',json(?1)) ELSE pending_config_json END,
    version=version+1 WHERE business_id=?3 AND id=?4`,
    nextJson, JSON.stringify(current), context.identity.business_id, context.profile.id);
}

export async function createRegisterTableGroup(context: PosContext, request: Request, readOnly: boolean) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table group");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const name = string(command.body.name, "group name", 80);
  const { db, identity, profile } = context;
  const business = identity.business_id, branch = profile.branch_id;
  const selected = context.config.table_group_ids;
  if (selected && selected.length >= 500) invalid("A profile can select up to 500 table groups.");
  const id = newId("grp");
  const writes = [sql(db, `INSERT INTO table_groups (id,business_id,branch_id,name,sort_order,is_active)
    VALUES (?,?,?,?,(SELECT COALESCE(MAX(sort_order),-1)+1 FROM table_groups WHERE business_id=? AND branch_id=?),1)`,
    id, business, branch, name, business, branch)];
  if (selected) writes.push(updateProfileGroupSelection(context, selected, [...selected, id]));
  try {
    return await command.commit(201, { query: "1", params: [], manager: true, allowStoreAuthority: true }, writes, {
      query: `SELECT ${jsonRow("g", "id name branch_id table_layout_revision", {
        table_layout_config: "json(g.table_layout_config)",
      })} FROM table_groups g WHERE g.business_id=? AND g.id=?`,
      params: [business, id],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    if (String(error).includes("UNIQUE constraint failed: table_groups.business_id, table_groups.branch_id, table_groups.name"))
      conflict("This table group name already exists in the branch.", "TABLE_GROUP_NAME_EXISTS");
    throw error;
  }
}

export async function reorderRegisterTableGroups(context: PosContext, request: Request, readOnly: boolean) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table group");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const input = command.body.group_ids;
  if (!Array.isArray(input) || input.length === 0) invalid("Send the table groups in the new order.");
  const ids = input.map(id => recordId(id, "table group ID"));
  const visible = new Set(ids);
  if (visible.size !== ids.length) invalid("Table groups must be unique.");
  const encoded = JSON.stringify(ids);
  const filter = posTableGroupScope(context);
  const matches = `SELECT COUNT(*)=? AND COALESCE(SUM(g.id IN (SELECT value FROM json_each(?))),0)=?
    AS valid FROM table_groups g WHERE ${filter.query}`;
  const params = [ids.length, encoded, ids.length, ...filter.params];
  if (!await sql(context.db, matches, ...params).first<number>("valid"))
    conflict("The visible table groups changed. Reload the groups before reordering.", "TABLE_GROUPS_CHANGED");
  const selected = context.config.table_group_ids;
  let index = 0;
  const write = selected
    ? updateProfileGroupSelection(context, selected, selected.map(id => visible.has(id) ? ids[index++] : id))
    : sql(context.db, `UPDATE table_groups SET sort_order=(SELECT key FROM json_each(?1) WHERE value=table_groups.id),
        updated_at=?2 WHERE business_id=?3 AND branch_id=?4 AND is_active=1
        AND id IN (SELECT value FROM json_each(?1))`,
        encoded, context.now, context.identity.business_id, context.profile.branch_id);
  try {
    return await command.commit(200, { query: `(${matches})`, params, manager: true, allowStoreAuthority: true },
      [write], { query: "SELECT json_object('ok',json('true'))", params: [] });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    throw error;
  }
}

export function readTableAppearance(shapeValue: unknown, color: unknown) {
  const shape = choice(shapeValue, "shape", ["rectangle", "rounded_rectangle", "circle", "oval"] as const);
  if (color !== null && (typeof color !== "string" || !/^#[0-9a-fA-F]{6}$/.test(color)))
    invalid("Use a color in #RRGGBB format.");
  return { shape, background_color: color?.toUpperCase() ?? null };
}


export async function createRegisterTable(context: PosContext, request: Request, readOnly: boolean) {
  requireManager(context.identity.role);
  if (context.config.table_mode === "disabled") missing("Table group");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const groupId = recordId(command.body.group_id, "group_id");
  const code = string(command.body.code, "table number", 30);
  const appearance = command.body.shape === undefined && command.body.background_color === undefined
    ? null
    : readTableAppearance(
        command.body.shape === undefined ? "rounded_rectangle" : command.body.shape,
        command.body.background_color ?? null,
      );
  const { db, identity, profile } = context;
  const business = identity.business_id, branch = profile.branch_id;
  const filter = posTableGroupScope(context);
  const groupQuery = `SELECT 1 FROM table_groups g WHERE ${filter.query} AND g.id=?`;
  const groupParams = [...filter.params, groupId];
  if (!await sql(db, groupQuery, ...groupParams).first()) missing("Table group");
  const id = newId("tbl");
  try {
    return await command.commit(201, {
      query: `EXISTS (${groupQuery})`,
      params: groupParams,
      manager: true,
      allowStoreAuthority: true,
    }, [sql(db, `INSERT INTO restaurant_tables
      (id,business_id,group_id,branch_id,code,label,public_token,layout_appearance,sort_order,is_active)
      VALUES (?,?,?,?,?,?,?,?,
        (SELECT COALESCE(MAX(sort_order),-1)+1 FROM restaurant_tables WHERE business_id=? AND group_id=?),1)`,
      id, business, groupId, branch, code, code, newId("scan"), appearance === null ? null : JSON.stringify(appearance), business, groupId,
    )], {
      query: `SELECT ${jsonRow("t", "id code label group_id is_active", { group_name: "g.name", layout_appearance: "json(t.layout_appearance)" })}
        FROM restaurant_tables t JOIN table_groups g ON g.id=t.group_id
        WHERE t.id=? AND t.business_id=?`,
      params: [id, business],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    if (String(error).includes("UNIQUE constraint failed: restaurant_tables.business_id, restaurant_tables.branch_id, restaurant_tables.code"))
      conflict("This table number already exists in the branch.", "TABLE_NUMBER_EXISTS");
    throw error;
  }
}

export async function tableGroupLayout(context: PosContext, request: Request, id: string, readOnly: boolean, env: Env) {
  if (context.config.table_mode === "disabled") missing("Table group");
  const { db } = context;
  const filter = posTableGroupScope(context);
  const query = `SELECT ${columns} FROM table_groups g WHERE ${filter.query} AND g.id=?`;
  const params = [...filter.params, id];
  const group = await sql(db, query, ...params).first<Group>();
  if (!group) missing("Table group");
  if (request.method === "GET") return respond(view(group));
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  const revision = integer(command.body.revision, "revision", 0, Number.MAX_SAFE_INTEGER - 1);
  const config = layoutConfig(command.body.table_layout_config);
  if (config?.canvas.image) {
    const image = config.canvas.image;
    const stored = await env.MEDIA.head(imageKey(context, id, image.id));
    if (!stored || stored.customMetadata?.width !== String(image.width) || stored.customMetadata?.height !== String(image.height))
      invalid("Use a floor-plan image uploaded for this table group");
  }
  if (group.table_layout_revision !== revision)
    conflict("The table layout changed. Reload it before saving.", "TABLE_LAYOUT_CONFLICT");
  const ids = JSON.stringify(config?.tables.map(table => table.table_id) ?? []);
  // Recheck membership in the same transaction as the write, including table moves/deletions.
  const validTables = `NOT EXISTS (SELECT 1 FROM json_each(?) placement WHERE NOT EXISTS (
    SELECT 1 FROM restaurant_tables t WHERE t.id=placement.value AND t.group_id=?
      AND t.business_id=? AND t.branch_id=? AND t.is_active=1))`;
  const tableParams = [ids, id, context.identity.business_id, context.profile.branch_id];
  const valid = await sql(db, `SELECT ${validTables} AS valid`, ...tableParams).first<number>("valid");
  if (!valid) invalid("Every placement must reference an active table in this group");
  return command.commit(200, {
    query: `EXISTS (${query} AND g.table_layout_revision=?) AND ${validTables}`,
    params: [...params, revision, ...tableParams],
    // This is an online setting, independent of the branch's offline sales authority.
    allowStoreAuthority: true,
  }, [sql(db, `UPDATE table_groups SET table_layout_config=?,table_layout_revision=table_layout_revision+1,
      updated_at=? WHERE business_id=? AND id=?`,
    config === null ? null : JSON.stringify(config), context.now, context.identity.business_id, id)], {
    query: `SELECT ${jsonRow("g", "id name branch_id table_layout_revision", {
      table_layout_config: "json(g.table_layout_config)",
    })} FROM table_groups g WHERE g.business_id=? AND g.id=?`,
    params: [context.identity.business_id, id],
  });
}


function imageReference(value: unknown) {
  const image = object(value);
  if (typeof image.id !== "string" || !/^[0-9a-f]{64}$/.test(image.id)) invalid("Invalid floor-plan image ID");
  return { id: image.id, width: integer(image.width, "image.width", 1, 2400), height: integer(image.height, "image.height", 1, 2400) };
}

function imageKey(context: PosContext, group: string, id: string) {
  return "private/table-plans/" + context.identity.business_id + "/" + group + "/" + id + ".bin";
}

function floorPlanPng(bytes: Uint8Array) {
  if (bytes.length < 57 || bytes.length > 2 * 1024 * 1024) invalid("Floor-plan PNG must be at most 2 MiB");
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (view.getUint32(0) !== 0x89504e47 || view.getUint32(4) !== 0x0d0a1a0a ||
      view.getUint32(8) !== 13 || view.getUint32(12) !== 0x49484452) invalid("Choose a valid PNG image");
  const width = view.getUint32(16), height = view.getUint32(20);
  if (width < 1 || height < 1 || width > 2400 || height > 2400) invalid("Floor-plan images must be at most 2400 pixels per side");
  let position = 8, data = false, ended = false;
  while (position + 12 <= bytes.length) {
    const length = view.getUint32(position), kind = view.getUint32(position + 4);
    if (position + length + 12 > bytes.length || kind === 0x6163544c) invalid("Invalid or animated floor-plan PNG");
    if (kind === 0x49444154 && length > 0) data = true;
    position += length + 12;
    if (kind === 0x49454e44) { ended = length === 0 && position === bytes.length; break; }
  }
  if (!data || !ended) invalid("Invalid floor-plan PNG");
  return { width, height };
}

export async function tableGroupImage(context: PosContext, request: Request, group: string, imageId: string | undefined, readOnly: boolean, env: Env) {
  if (context.config.table_mode === "disabled") missing("Table group");
  const filter = posTableGroupScope(context);
  const allowed = await sql(context.db, "SELECT 1 FROM table_groups g WHERE " + filter.query + " AND g.id=?", ...filter.params, group).first();
  if (!allowed) missing("Table group");
  if (request.method === "GET" && imageId) {
    const stored = await env.MEDIA.get(imageKey(context, group, imageId));
    if (!stored) missing("Floor-plan image");
    if (stored.size > 2 * 1024 * 1024 + 28) invalid("Floor-plan image is too large");
    const packed = new Uint8Array(await stored.arrayBuffer());
    const bytes = new Uint8Array(await crypto.subtle.decrypt({ name: "AES-GCM",
      iv: packed.slice(0, 12), additionalData: new TextEncoder().encode(imageKey(context, group, imageId)) },
      await imageEncryptionKey(env), packed.slice(12)));
    let text = "";
    for (let i = 0; i < bytes.length; i += 4096) text += String.fromCharCode(...bytes.subarray(i, i + 4096));
    return respond({ image: btoa(text) });
  }
  if (request.method !== "POST" || imageId) return respond({ error: "Method not allowed", code: "METHOD_NOT_ALLOWED" }, 405);
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const body = await bodyOf(request, 2800000);
  if (typeof body.image !== "string" || body.image.length > 2796204) invalid("Floor-plan PNG must be at most 2 MiB");
  let bytes: Uint8Array;
  try { bytes = Uint8Array.from(atob(body.image), c => c.charCodeAt(0)); }
  catch { invalid("Invalid floor-plan image encoding"); }
  const dimensions = floorPlanPng(bytes);
  const id = [...new Uint8Array(await crypto.subtle.digest("SHA-256", bytes))].map(b => b.toString(16).padStart(2, "0")).join("");
  const key = imageKey(context, group, id);
  if (!(await env.MEDIA.head(key))) {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const encrypted = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv,
      additionalData: new TextEncoder().encode(key) }, await imageEncryptionKey(env), bytes));
    const packed = new Uint8Array(iv.length + encrypted.length);
    packed.set(iv); packed.set(encrypted, iv.length);
    await env.MEDIA.put(key, packed, {
      httpMetadata: { contentType: "application/octet-stream" },
      customMetadata: { width: String(dimensions.width), height: String(dimensions.height), encryption: "aes-gcm-v1" },
    });
  }
  return respond({ id, ...dimensions }, 201);
}

// The MEDIA bucket may also have a public CDN. Encrypt floor plans so only the
// scoped POS endpoint can return image bytes; never expose a public image URL.
async function imageEncryptionKey(env: Env) {
  const raw = await crypto.subtle.digest("SHA-256", new TextEncoder().encode("floor-plan-image:v1:" + env.AUTH_PEPPER));
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
}
