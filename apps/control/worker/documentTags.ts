import {
  maxBusinessTags,
  maxDocumentTags,
  taggedDocumentTables,
  tagColorPattern,
  type DocumentTag,
  type TaggedDocumentTable,
} from "../../../shared/documentTags";
import {
  bodyOf,
  boolean,
  conflict,
  invalid,
  list,
  missing,
  newId,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";
import { publicMenuVersionStatement } from "./catalogCache";

export function taggedTable(value: unknown): TaggedDocumentTable {
  if (!taggedDocumentTables.includes(value as TaggedDocumentTable))
    invalid("Choose a supported document table");
  return value as TaggedDocumentTable;
}
export async function businessTags(db: D1Database, businessId: string) {
  const json = await sql(
    db,
    "SELECT selling_settings_json FROM businesses WHERE id=?",
    businessId,
  ).first<string>("selling_settings_json");
  if (json == null) missing("Business");
  return { json, tags: (JSON.parse(json).tags ?? []) as DocumentTag[] };
}
async function revision(json: string) {
  return [
    ...new Uint8Array(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(json)),
    ),
  ]
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}
export async function manageBusinessTags(
  request: Request,
  db: D1Database,
  businessId: string,
  id?: string,
) {
  const saved = await businessTags(db, businessId),
    current = id ? saved.tags.find((tag) => tag.id === id) : undefined;
  if (id && !current) missing("Tag");
  const view = async () => {
    const value = await businessTags(db, businessId);
    return { tags: value.tags, revision: await revision(value.json) };
  };
  if (request.method === "GET")
    return respond(
      id
        ? { tag: current, revision: await revision(saved.json) }
        : await view(),
    );
  if (
    (!id && request.method !== "POST") ||
    (id && !["PATCH", "DELETE"].includes(request.method))
  )
    return respond(
      { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
      405,
    );
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("Use the current business");
  if (body.revision !== (await revision(saved.json)))
    conflict("Tags changed. Refresh and retry.");
  const removing = request.method === "DELETE";
  let tag: DocumentTag | undefined;
  if (!removing) {
    const color =
      body.color === undefined ? (current?.color ?? "#3B82F6") : body.color;
    if (typeof color !== "string" || !tagColorPattern.test(color))
      invalid("Choose a six-digit hex color");
    tag = {
      id: id ?? newId("tag"),
      name: string(
        body.name === undefined ? current?.name : body.name,
        "tag name",
        80,
      ),
      color: color.toUpperCase(),
      enabled: boolean(
        body.enabled === undefined ? (current?.enabled ?? true) : body.enabled,
        "enabled",
      ),
    };
    if (
      saved.tags.some(
        (row) =>
          row.id !== id && row.name.toLowerCase() === tag!.name.toLowerCase(),
      )
    )
      invalid("A tag with this name already exists");
    if (!id && saved.tags.length >= maxBusinessTags)
      invalid("A business can have up to " + maxBusinessTags + " tags");
  }
  const tags = removing
    ? saved.tags.filter((row) => row.id !== id)
    : current
      ? saved.tags.map((row) => (row.id === id ? tag! : row))
      : [...saved.tags, tag!];
  const result = await sql(
    db,
    "UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.tags',json(?2)),updated_at=CURRENT_TIMESTAMP WHERE id=?1 AND selling_settings_json=?3" +
      (removing
        ? " AND NOT EXISTS(SELECT 1 FROM document_tags WHERE business_id=?1 AND tag_id=?4)"
        : ""),
    businessId,
    JSON.stringify(tags),
    saved.json,
    ...(removing ? [id!] : []),
  ).run();
  if (!result.meta.changes) {
    if (
      removing &&
      (await sql(
        db,
        "SELECT 1 FROM document_tags WHERE business_id=? AND tag_id=?",
        businessId,
        id,
      ).first())
    )
      conflict(
        "This tag is assigned to documents. Remove its assignments or disable it instead.",
      );
    conflict("Tags changed. Refresh and retry.");
  }
  return respond(
    { ...(await view()), ...(removing ? { deleted: true } : { tag }) },
    id ? 200 : 201,
  );
}
export async function assertTaggedDocument(
  db: D1Database,
  businessId: string,
  table: TaggedDocumentTable,
  id: string,
) {
  // table is restricted by taggedTable; no caller-supplied SQL identifiers are accepted.
  if (
    !(await sql(
      db,
      "SELECT 1 FROM " + table + " WHERE business_id=? AND id=?",
      businessId,
      id,
    ).first())
  )
    missing("Document");
}
export async function readDocumentTags(
  db: D1Database,
  businessId: string,
  table: TaggedDocumentTable,
  ids: string[],
) {
  const definitions = await businessTags(db, businessId),
    byId = new Map(definitions.tags.map((tag) => [tag.id, tag]));
  const grouped = new Map<string, DocumentTag[]>();
  if (ids.length) {
    const { results } = await sql(
      db,
      "SELECT document_id,tag_id FROM document_tags WHERE business_id=? AND table_name=? AND document_id IN (SELECT value FROM json_each(?)) ORDER BY created_at,tag_id",
      businessId,
      table,
      JSON.stringify(ids),
    ).all<{ document_id: string; tag_id: string }>();
    for (const row of results) {
      const tag = byId.get(row.tag_id);
      if (tag)
        grouped.set(row.document_id, [
          ...(grouped.get(row.document_id) ?? []),
          tag,
        ]);
    }
  }
  return { definitions: definitions.tags, byDocument: grouped };
}
export async function documentTagStatements(
  db: D1Database,
  businessId: string,
  table: TaggedDocumentTable,
  id: string,
  value: unknown,
) {
  const current = await readDocumentTags(db, businessId, table, [id]),
    existing = current.byDocument.get(id) ?? [];
  if (value === undefined)
    return {
      statements: [] as D1PreparedStatement[],
      tagIds: existing.map((tag) => tag.id),
      tags: existing,
    };
  const ids = [
    ...new Set(
      list(value, "tag IDs", maxDocumentTags).map((value) =>
        recordId(value, "tag ID"),
      ),
    ),
  ];
  const byId = new Map(current.definitions.map((tag) => [tag.id, tag]));
  for (const tagId of ids)
    if (
      !byId.has(tagId) ||
      (!byId.get(tagId)!.enabled && !existing.some((tag) => tag.id === tagId))
    )
      invalid("Choose active tags from this business");
  const statements = [
    sql(
      db,
      "DELETE FROM document_tags WHERE business_id=? AND table_name=? AND document_id=? AND tag_id NOT IN (SELECT value FROM json_each(?))",
      businessId,
      table,
      id,
      JSON.stringify(ids),
    ),
    ...ids.map((tagId) =>
      sql(
        db,
        "INSERT INTO document_tags(business_id,table_name,document_id,tag_id) SELECT ?1,?2,?3,?4 WHERE NOT EXISTS(SELECT 1 FROM document_tags WHERE business_id=?1 AND table_name=?2 AND document_id=?3 AND tag_id=?4) ON CONFLICT(business_id,table_name,document_id,tag_id) DO NOTHING",
        businessId,
        table,
        id,
        tagId,
      ),
    ),
  ];
  return {
    statements,
    tagIds: ids,
    tags: ids.map((tagId) => byId.get(tagId)!),
  };
}
export async function manageDocumentTags(
  request: Request,
  db: D1Database,
  businessId: string,
  table: TaggedDocumentTable,
  id: string,
) {
  await assertTaggedDocument(db, businessId, table, id);
  if (request.method === "GET") {
    const result = await readDocumentTags(db, businessId, table, [id]);
    return respond({
      tags: result.byDocument.get(id) ?? [],
      tag_ids: (result.byDocument.get(id) ?? []).map((tag) => tag.id),
    });
  }
  if (request.method !== "PUT")
    return respond(
      { error: "Method not allowed", code: "METHOD_NOT_ALLOWED" },
      405,
    );
  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("Use the current business");
  if (body.tag_ids === undefined)
    invalid("Provide tag_ids, or an empty list to clear tags");
  const assignments = await documentTagStatements(
    db,
    businessId,
    table,
    id,
    body.tag_ids,
  );
  await db.batch([
    ...assignments.statements,
    ...(table === "products" ? [publicMenuVersionStatement(db, businessId)] : []),
  ]);
  return respond({ tags: assignments.tags, tag_ids: assignments.tagIds });
}

// A comma-separated list or repeated tagIds parameters use OR matching. The
// enclosing catalog query supplies the tenant and other filters before pagination.
export function catalogTagIds(url: URL): string[] {
  const values = url.searchParams
    .getAll("tagIds")
    .flatMap((value) => value.split(","))
    .map((value) => value.trim())
    .filter(Boolean);
  return [
    ...new Set(
      list(values, "tagIds", maxDocumentTags).map((value) =>
        recordId(value, "tag ID"),
      ),
    ),
  ];
}
