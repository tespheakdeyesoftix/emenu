import { errorResponse, invalid, respond } from "./posApiCore";

type TableRow = Record<string, unknown> & { id: string; code: string; sortOrder: number; groupSortOrder: number };
function encodeCursor(value: unknown) {
  return btoa(String.fromCharCode(...new TextEncoder().encode(JSON.stringify(value))))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
function decodeCursor(text: string, scope: string[]) {
  try {
    if (text.length > 4096) throw new Error();
    const encoded = text.replace(/-/g, "+").replace(/_/g, "/");
    const value = JSON.parse(new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(
      Uint8Array.from(atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, "=")), char => char.charCodeAt(0))));
    if (!Array.isArray(value) || value.length !== 8 || scope.some((part, i) => part !== value[i]) ||
      !Number.isSafeInteger(value[4]) || !Number.isSafeInteger(value[5]) ||
      typeof value[6] !== "string" || value[6].length > 120 || typeof value[7] !== "string" || value[7].length > 120) throw new Error();
    return value.slice(4) as [number, number, string, string];
  } catch { invalid("Invalid table page cursor"); }
}

export async function readManagementTables(db: D1Database, businessId: string, url: URL) {
  try {
    const branch = url.searchParams.get("branchId") || "", group = url.searchParams.get("groupId") || "";
    const search = (url.searchParams.get("q") || "").trim();
    if (branch.length > 120 || group.length > 120 || search.length > 200) invalid("Invalid table filters");
    const paged = url.searchParams.has("page") || url.searchParams.has("pageSize") || url.searchParams.has("cursor");
    const pageText = url.searchParams.get("page") || "1", sizeText = url.searchParams.get("pageSize") || "10";
    if (paged && (!/^\d+$/.test(pageText) || !/^\d+$/.test(sizeText) || Number(pageText) < 1 || Number(pageText) > 1000000 || Number(sizeText) < 1 || Number(sizeText) > 100))
      invalid("Invalid table pagination");
    const page = Number(pageText), pageSize = Number(sizeText);
    const scope = [businessId, branch, group, search];
    const where = ["tables.business_id=?"], bindings: (string | number)[] = [businessId];
    if (branch) { where.push("tables.branch_id=?"); bindings.push(branch); }
    if (group) { where.push("tables.group_id=?"); bindings.push(group); }
    if (search) {
      const literal = "%" + search.replace(/[\\%_]/g, "\\$&") + "%";
      where.push("(tables.code LIKE ? ESCAPE '\\' OR tables.label LIKE ? ESCAPE '\\' OR groups.name LIKE ? ESCAPE '\\')");
      bindings.push(literal, literal, literal);
    }
    const cursor = url.searchParams.get("cursor");
    if (cursor) {
      const values = decodeCursor(cursor, scope);
      where.push(group ? "(tables.sort_order,tables.code,tables.id)>(?,?,?)"
        : "(tables.group_sort_order,tables.sort_order,tables.code,tables.id)>(?,?,?,?)");
      bindings.push(...(group ? values.slice(1) : values));
    }
    const index = group ? "idx_tables_management_group_page" : branch ? "idx_tables_management_branch_page" : "idx_tables_management_page";
    const order = (group ? "" : "tables.group_sort_order,") + "tables.sort_order,tables.code,tables.id";
    const statement = `SELECT tables.id,tables.group_id AS groupId,tables.branch_id AS branchId,tables.code,tables.label,
      tables.public_token AS publicToken,tables.sort_order AS sortOrder,tables.is_active AS isActive,
      tables.group_sort_order AS groupSortOrder,groups.name AS groupName,groups.is_active AS groupIsActive
      FROM restaurant_tables tables INDEXED BY ${index}
      JOIN table_groups groups ON groups.id=tables.group_id AND groups.business_id=tables.business_id
      WHERE ${where.join(" AND ")} ORDER BY ${order}`;
    const query = paged ? statement + " LIMIT ? OFFSET ?" : statement;
    if (paged) bindings.push(pageSize + 1, cursor ? 0 : (page - 1) * pageSize);
    const result = await db.prepare(query).bind(...bindings).all<TableRow>();
    const rows = paged ? result.results.slice(0, pageSize) : result.results;
    const last = rows.at(-1), hasMore = paged && result.results.length > pageSize;
    return respond({
      tables: rows.map(({ groupSortOrder: _, ...table }) => table),
      ...(paged ? { pagination: { page, pageSize, hasMore,
        nextCursor: hasMore && last ? encodeCursor([...scope, last.groupSortOrder, last.sortOrder, last.code, last.id]) : null } } : {}),
    });
  } catch (error) { return errorResponse(error); }
}
